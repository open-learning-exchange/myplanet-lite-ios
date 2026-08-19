import Foundation

enum TeamMembersClientError: LocalizedError {
    case invalidConfiguration
    case unauthorized
    case forbidden
    case notFound
    case conflict
    case server(Int)
    case invalidResponse
    case bulk(String)

    var errorDescription: String? {
        switch self {
        case .invalidConfiguration: return "team_members_error_configuration"
        case .unauthorized: return "team_members_error_session"
        case .forbidden: return "team_members_error_forbidden"
        case .notFound: return "team_members_error_not_found"
        case .conflict: return "team_members_error_conflict"
        case .server: return "team_members_error_server"
        case .invalidResponse: return "team_members_error_response"
        case .bulk(let reason): return reason
        }
    }
}

struct TeamMembersClient {
    let baseURL: String
    let username: String
    let password: String
    let sessionCookie: String

    func fetchMemberships(teamId: String) async throws -> [TeamMembershipDocument] {
        let selector: [String: Any] = [
            "teamId": teamId,
            "docType": "membership",
            "status": ["$or": [["$exists": false], ["$ne": "archived"]]]
        ]
        return try await find(path: "db/teams/_find", selector: selector)
    }

    func fetchUsers(ids: [String]) async throws -> [TeamUserDocument] {
        guard !ids.isEmpty else { return [] }
        return try await find(path: "db/_users/_find", selector: ["_id": ["$in": ids]])
    }

    func fetchProfile(username: String) async throws -> TeamUserDocument {
        let id = normalizedUserId(username)
        return try await send(path: "db/_users/\(encoded(id))", method: "GET", body: nil)
    }

    func fetchAvatar(username: String) async throws -> Data {
        let id = normalizedUserId(username)
        return try await sendData(path: "db/_users/\(encoded(id))/img", method: "GET", body: nil)
    }

    func fetchRequests(teamId: String, teamPlanetCode: String) async throws -> [TeamJoinRequestDocument] {
        let selector: [String: Any] = [
            "teamId": teamId,
            "teamPlanetCode": teamPlanetCode,
            "docType": "request",
            "status": ["$or": [["$exists": false], ["$ne": "archived"]]]
        ]
        return try await find(path: "db/teams/_find", selector: selector)
    }

    func searchCandidates(
        planetCode: String,
        parentCode: String,
        excludedIds: [String],
        query: String,
        skip: Int,
        limit: Int
    ) async throws -> [TeamUserDocument] {
        var selector: [String: Any] = [
            "planetCode": planetCode,
            "parentCode": parentCode,
            "_id": ["$nin": excludedIds]
        ]
        let trimmed = query.trimmingCharacters(in: .whitespacesAndNewlines)
        if !trimmed.isEmpty {
            let escaped = NSRegularExpression.escapedPattern(for: trimmed)
            selector["$or"] = ["name", "firstName", "middleName", "lastName"].map {
                [$0: ["$regex": "(?i)\(escaped)"]]
            }
        }
        let body: [String: Any] = ["selector": selector, "skip": skip, "limit": limit]
        let response: TeamFindResponse<TeamUserDocument> = try await send(
            path: "db/_users/_find", method: "POST", body: body
        )
        return response.docs
    }

    func addMembership(
        teamId: String,
        teamPlanetCode: String,
        teamType: String,
        userId: String,
        userPlanetCode: String
    ) async throws {
        let document: [String: Any] = [
            "teamId": teamId, "teamPlanetCode": teamPlanetCode, "teamType": teamType,
            "userId": userId, "userPlanetCode": userPlanetCode,
            "docType": "membership", "isLeader": false
        ]
        try await bulk(document)
    }

    func deleteRequest(_ request: TeamJoinRequestDocument) async throws {
        guard let id = request.id, let revision = request.revision else {
            throw TeamMembersClientError.invalidConfiguration
        }
        let body: [String: Any] = ["_id": id, "_rev": revision, "_deleted": true]
        let result: TeamBulkResult = try await send(path: "db/teams", method: "POST", body: body)
        guard result.ok == true else { throw TeamMembersClientError.invalidResponse }
    }

    func deleteMembership(_ membership: TeamMembershipDocument) async throws {
        guard let id = membership.id, let rev = membership.revision,
              let teamId = membership.teamId, let userId = membership.userId,
              let teamPlanetCode = membership.teamPlanetCode,
              let userPlanetCode = membership.userPlanetCode else {
            throw TeamMembersClientError.invalidConfiguration
        }
        let document: [String: Any] = [
            "_id": id, "_rev": rev, "teamId": teamId,
            "teamPlanetCode": teamPlanetCode, "teamType": membership.teamType ?? "local",
            "userId": userId, "userPlanetCode": userPlanetCode,
            "docType": "membership", "isLeader": false, "_deleted": true
        ]
        try await bulk(document)
    }

    private func bulk(_ document: [String: Any]) async throws {
        let results: [TeamBulkResult] = try await send(
            path: "db/teams/_bulk_docs", method: "POST", body: ["docs": [document]]
        )
        guard results.count == 1, results[0].ok == true, results[0].error == nil else {
            throw TeamMembersClientError.bulk(results.first?.reason ?? "Bulk operation failed")
        }
    }

    private func find<T: Decodable>(path: String, selector: [String: Any]) async throws -> [T] {
        let response: TeamFindResponse<T> = try await send(
            path: path, method: "POST", body: ["selector": selector]
        )
        return response.docs
    }

    private func send<T: Decodable>(path: String, method: String, body: [String: Any]?) async throws -> T {
        let data = try await sendData(path: path, method: method, body: body)
        guard let value = try? JSONDecoder().decode(T.self, from: data) else {
            throw TeamMembersClientError.invalidResponse
        }
        return value
    }

    private func sendData(path: String, method: String, body: [String: Any]?) async throws -> Data {
        guard !username.isEmpty, !password.isEmpty,
              let root = URL(string: baseURL.hasSuffix("/") ? baseURL : "\(baseURL)/"),
              let url = URL(string: path, relativeTo: root)?.absoluteURL else {
            throw TeamMembersClientError.invalidConfiguration
        }
        var request = URLRequest(url: url)
        request.httpMethod = method
        request.timeoutInterval = 20
        request.setValue("application/json", forHTTPHeaderField: "Accept")
        request.setValue("application/json", forHTTPHeaderField: "Content-Type")
        request.setValue("Basic \(Data("\(username):\(password)".utf8).base64EncodedString())", forHTTPHeaderField: "Authorization")
        if !sessionCookie.isEmpty {
            request.setValue(sessionCookie.hasPrefix("AuthSession=") ? sessionCookie : "AuthSession=\(sessionCookie)", forHTTPHeaderField: "Cookie")
        }
        if let body { request.httpBody = try JSONSerialization.data(withJSONObject: body) }
        let (data, response) = try await URLSession.shared.data(for: request)
        guard let http = response as? HTTPURLResponse else { throw TeamMembersClientError.invalidResponse }
        switch http.statusCode {
        case 200...299: return data
        case 401: throw TeamMembersClientError.unauthorized
        case 403: throw TeamMembersClientError.forbidden
        case 404: throw TeamMembersClientError.notFound
        case 409: throw TeamMembersClientError.conflict
        default: throw TeamMembersClientError.server(http.statusCode)
        }
    }

    private func normalizedUserId(_ username: String) -> String {
        username.lowercased().hasPrefix("org.couchdb.user:") ? username : "org.couchdb.user:\(username)"
    }

    private func encoded(_ value: String) -> String {
        value.addingPercentEncoding(withAllowedCharacters: .urlPathAllowed) ?? value
    }
}
