import Foundation

enum TeamsManageError: LocalizedError {
    case invalidConfiguration, duplicateName, missingName, notFound, invalidResponse, server(Int), bulk(String)

    var errorDescription: String? {
        switch self {
        case .duplicateName: return "teams_error_duplicate_name"
        case .missingName: return "teams_error_missing_name"
        default: return "teams_error_generic"
        }
    }
}

/// Cover image picked for a team. It is sent inline as a CouchDB attachment and referenced through
/// the team document's `coverFileName`, the same contract used by Planet web and myPlanet.
struct TeamCoverImage {
    let fileName: String
    let data: Data
    var contentType = "image/jpeg"
}

/// Creates, edits and deletes teams, following myPlanet Lite for Android.
/// - Edits read the latest team document first, so fields this app does not know survive.
/// - "Delete" works like Planet's `archiveTeam` (`status: archived`) plus `deleteCommunityLink`, and
///   also clears what hangs from the team (events, own surveys and their answers, team voices,
///   private resources, memberships, requests and resource links). Deleted documents keep their
///   fields so the deletion replicates to the parent planet like Planet's.
struct TeamsManageClient {
    let baseURL: String
    let username: String
    let password: String
    let sessionCookie: String

    private static let pageSize = 500
    private static let maxRounds = 200
    private static let adminRoles: Set<String> = ["_admin", "manager"]

    var userId: String {
        username.lowercased().hasPrefix("org.couchdb.user:") ? username : "org.couchdb.user:\(username)"
    }

    // MARK: Create

    /// Creates a team, or an enterprise with `type` "enterprise", `teamType` "sync", and its
    /// services and rules, as Android's create dialog does.
    func createTeam(
        name rawName: String, description: String, isPublic: Bool,
        planetCode: String, parentCode: String, cover: TeamCoverImage?,
        type entityType: String = "team", teamType: String = "local",
        services: String = "", rules: String = ""
    ) async throws -> String {
        let name = rawName.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !name.isEmpty else { throw TeamsManageError.missingName }
        guard !planetCode.isEmpty, !parentCode.isEmpty else { throw TeamsManageError.invalidConfiguration }
        if try await nameTaken(name, type: entityType, excludingId: "") { throw TeamsManageError.duplicateName }

        var team: [String: Any] = [
            "name": name, "description": description.trimmingCharacters(in: .whitespacesAndNewlines),
            "services": services.trimmingCharacters(in: .whitespacesAndNewlines),
            "rules": rules.trimmingCharacters(in: .whitespacesAndNewlines),
            "requests": [Any](), "teamType": teamType,
            "public": isPublic, "limit": 12, "status": "active",
            "createdDate": Int64(Date().timeIntervalSince1970 * 1000),
            "teamPlanetCode": planetCode, "parentCode": parentCode,
            "createdBy": userId, "type": entityType
        ]
        if let cover { Self.putCover(cover, into: &team) }
        let created = try await object(path: "db/teams", method: "POST", body: team)
        guard let teamId = created["id"] as? String, !teamId.isEmpty else { throw TeamsManageError.invalidResponse }

        let membership: [String: Any] = [
            "teamId": teamId, "teamPlanetCode": planetCode, "teamType": teamType,
            "userId": userId, "userPlanetCode": planetCode, "docType": "membership", "isLeader": true
        ]
        if try await find(db: "teams", selector: membership, limit: 1).isEmpty {
            try await bulk(db: "teams", docs: [membership])
        }
        return teamId
    }

    // MARK: Edit

    func updateTeam(
        id: String, name rawName: String, description: String, isPublic: Bool, cover: TeamCoverImage?,
        services: String? = nil, rules: String? = nil
    ) async throws {
        let name = rawName.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !name.isEmpty else { throw TeamsManageError.missingName }
        var team = try await fetchTeam(id: id)
        let type = (team["type"] as? String).flatMap { $0.isEmpty ? nil : $0 } ?? "team"
        let currentName = (team["name"] as? String ?? "").trimmingCharacters(in: .whitespacesAndNewlines)
        if name.caseInsensitiveCompare(currentName) != .orderedSame,
           try await nameTaken(name, type: type, excludingId: id) {
            throw TeamsManageError.duplicateName
        }
        team["name"] = name
        team["description"] = description.trimmingCharacters(in: .whitespacesAndNewlines)
        team["public"] = isPublic
        if let services { team["services"] = services.trimmingCharacters(in: .whitespacesAndNewlines) }
        if let rules { team["rules"] = rules.trimmingCharacters(in: .whitespacesAndNewlines) }
        if let cover {
            var attachments = team["_attachments"] as? [String: Any] ?? [:]
            if let old = team["coverFileName"] as? String, !old.isEmpty { attachments.removeValue(forKey: old) }
            team["_attachments"] = attachments
            Self.putCover(cover, into: &team)
        }
        _ = try await object(path: "db/teams", method: "POST", body: team)
    }

    // MARK: Delete

    func archiveTeam(id: String, communityId: String?) async throws {
        var team = try await fetchTeam(id: id)
        try await removeContent(teamId: id)
        team["status"] = "archived"
        _ = try await object(path: "db/teams", method: "POST", body: team)
        try await deleteAll(db: "teams", selector: [
            "teamId": id, "docType": ["$in": ["membership", "request", "resourceLink"]]
        ])
        if let communityId, !communityId.isEmpty {
            let type = (team["type"] as? String).flatMap { $0.isEmpty ? nil : $0 } ?? "team"
            // Best effort, like Planet: the team is already archived even if the link stays.
            try? await deleteAll(db: "teams", selector: [
                "teamId": communityId, "docType": "link", "route": "/\(type)s/view/\(id)"
            ])
        }
    }

    private func removeContent(teamId: String) async throws {
        try await deleteAll(db: "meetups", selector: ["link.teams": teamId])
        // The team's own surveys and their answers. Adopted copies (sourceSurveyId) are kept,
        // because the source survey's results still read their answers.
        try await repeatUntilEmpty(db: "exams", selector: [
            "teamId": teamId, "type": "survey", "sourceSurveyId": ["$exists": false]
        ]) { surveys in
            for survey in surveys {
                if let surveyId = survey["_id"] as? String {
                    try await deleteAll(db: "submissions", selector: ["parentId": surveyId])
                }
            }
            try await bulk(db: "exams", docs: surveys.map(Self.deletion))
        }
        // Voices posted in the team. A voice also shared elsewhere only loses the team.
        try await repeatUntilEmpty(db: "news", selector: ["$or": [
            ["viewableBy": "teams", "viewableId": teamId],
            ["viewIn": ["$elemMatch": ["_id": teamId, "section": "teams"]]]
        ]]) { posts in
            try await bulk(db: "news", docs: posts.map { Self.withoutTeam($0, teamId: teamId) })
        }
        try await deleteAll(db: "resources", selector: ["privateFor.teams": teamId])
    }

    private static func withoutTeam(_ post: [String: Any], teamId: String) -> [String: Any] {
        var post = post
        let views = (post["viewIn"] as? [[String: Any]] ?? []).filter {
            !(($0["_id"] as? String) == teamId && ($0["section"] as? String) == "teams")
        }
        if views.isEmpty { return deletion(post) }
        if (post["viewableId"] as? String) == teamId {
            post.removeValue(forKey: "viewableBy")
            post.removeValue(forKey: "viewableId")
        }
        post["viewIn"] = views
        return post
    }

    // MARK: Permissions

    /// Planet's super admin rule: `isUserAdmin` on the user document, or the `_admin` / `manager`
    /// role on that document or on the CouchDB session. Each source is tried on its own because a
    /// server may refuse one of them.
    func hasAdminRights() async -> Bool {
        if let session = try? await object(path: "db/_session", method: "GET", body: nil),
           let roles = (session["userCtx"] as? [String: Any])?["roles"] as? [String],
           roles.contains(where: { Self.adminRoles.contains($0) }) {
            return true
        }
        if let user = try? await object(path: "db/_users/\(Self.segment(userId))", method: "GET", body: nil),
           Self.isAdminUser(user) {
            return true
        }
        if let user = try? await find(db: "_users", selector: ["_id": userId], limit: 1).first, Self.isAdminUser(user) {
            return true
        }
        return false
    }

    private static func isAdminUser(_ user: [String: Any]) -> Bool {
        (user["isUserAdmin"] as? Bool) == true
            || (user["roles"] as? [String] ?? []).contains(where: { adminRoles.contains($0) })
    }

    // MARK: Join requests

    /// Copies the user's profile image into the `attachments` database, as Planet's
    /// `UserService.addImageForReplication` does, so a sync team's leaders on another planet can
    /// see who is asking to join. Returns false when there was nothing to replicate.
    @discardableResult
    func replicateProfileImage() async throws -> Bool {
        let user: [String: Any]
        do { user = try await object(path: "db/_users/\(Self.segment(userId))?attachments=true", method: "GET", body: nil) }
        catch TeamsManageError.notFound { return false }
        guard let attachments = user["_attachments"] as? [String: Any],
              let image = attachments["img"] as? [String: Any],
              let planetCode = user["planetCode"] as? String, !planetCode.isEmpty else { return false }

        let attachmentId = "\(userId)@\(planetCode)"
        let existing = try? await object(path: "db/attachments/\(Self.segment(attachmentId))", method: "GET", body: nil)
        let replicatedDigest = ((existing?["_attachments"] as? [String: Any])?["img"] as? [String: Any])?["digest"] as? String
        if existing != nil, replicatedDigest == image["digest"] as? String { return false }

        var document: [String: Any] = [
            "_id": attachmentId, "userId": userId, "planetCode": planetCode, "_attachments": attachments
        ]
        if let parentCode = user["parentCode"] as? String, !parentCode.isEmpty { document["parentCode"] = parentCode }
        if let revision = existing?["_rev"] as? String, !revision.isEmpty { document["_rev"] = revision }
        _ = try await object(path: "db/attachments/\(Self.segment(attachmentId))", method: "PUT", body: document)
        return true
    }

    // MARK: Cover

    func coverData(teamId: String, fileName: String) async throws -> Data {
        try await send(path: "db/teams/\(Self.segment(teamId))/\(Self.segment(fileName))", method: "GET", body: nil)
    }

    // MARK: CouchDB helpers

    func fetchTeam(id: String) async throws -> [String: Any] {
        guard !id.isEmpty else { throw TeamsManageError.invalidConfiguration }
        return try await object(path: "db/teams/\(Self.segment(id))", method: "GET", body: nil)
    }

    private func nameTaken(_ name: String, type: String, excludingId: String) async throws -> Bool {
        let selector: [String: Any] = [
            "name": ["$regex": "(?i)^\\s*\(NSRegularExpression.escapedPattern(for: name))\\s*$"],
            "_id": ["$ne": excludingId], "status": "active", "type": type
        ]
        let matches = try await find(db: "teams", selector: selector, fields: ["_id"], limit: 1)
        return !matches.isEmpty
    }

    private func find(db: String, selector: [String: Any], fields: [String]? = nil, limit: Int) async throws -> [[String: Any]] {
        var body: [String: Any] = ["selector": selector, "limit": limit]
        if let fields { body["fields"] = fields }
        let response = try await object(path: "db/\(db)/_find", method: "POST", body: body)
        return response["docs"] as? [[String: Any]] ?? []
    }

    private func bulk(db: String, docs: [[String: Any]]) async throws {
        guard !docs.isEmpty else { return }
        let data = try await send(path: "db/\(db)/_bulk_docs", method: "POST", body: ["docs": docs])
        let results = (try? JSONSerialization.jsonObject(with: data)) as? [[String: Any]] ?? []
        if let failed = results.first(where: { $0["error"] != nil }) {
            throw TeamsManageError.bulk("\(db): \(failed["error"] ?? "")")
        }
    }

    private func deleteAll(db: String, selector: [String: Any]) async throws {
        try await repeatUntilEmpty(db: db, selector: selector) { docs in
            try await bulk(db: db, docs: docs.map(Self.deletion))
        }
    }

    /// Deleted or changed documents stop matching, so the same query is repeated until it is empty.
    private func repeatUntilEmpty(
        db: String, selector: [String: Any], handle: ([[String: Any]]) async throws -> Void
    ) async throws {
        for _ in 0..<Self.maxRounds {
            let docs = try await find(db: db, selector: selector, limit: Self.pageSize)
            if docs.isEmpty { return }
            try await handle(docs)
        }
        throw TeamsManageError.bulk("Too many documents left in \(db)")
    }

    /// Keeps the document's fields, as Planet does, so the deletion still matches the replication
    /// selectors and reaches the parent or child planet.
    nonisolated private static func deletion(_ document: [String: Any]) -> [String: Any] {
        var document = document
        document["_deleted"] = true
        return document
    }

    private static func putCover(_ cover: TeamCoverImage, into team: inout [String: Any]) {
        var attachments = team["_attachments"] as? [String: Any] ?? [:]
        attachments[cover.fileName] = ["content_type": cover.contentType, "data": cover.data.base64EncodedString()]
        team["_attachments"] = attachments
        team["coverFileName"] = cover.fileName
    }

    private func object(path: String, method: String, body: [String: Any]?) async throws -> [String: Any] {
        let data = try await send(path: path, method: method, body: body)
        guard let value = (try? JSONSerialization.jsonObject(with: data)) as? [String: Any] else {
            throw TeamsManageError.invalidResponse
        }
        if let ok = value["ok"] as? Bool, !ok { throw TeamsManageError.bulk(value["error"] as? String ?? "") }
        return value
    }

    private func send(path: String, method: String, body: [String: Any]?) async throws -> Data {
        guard !username.isEmpty, !password.isEmpty,
              let root = URL(string: baseURL.hasSuffix("/") ? baseURL : "\(baseURL)/"),
              let url = URL(string: path, relativeTo: root)?.absoluteURL else {
            throw TeamsManageError.invalidConfiguration
        }
        var request = URLRequest(url: url)
        request.httpMethod = method
        request.timeoutInterval = 30
        request.setValue("application/json", forHTTPHeaderField: "Accept")
        request.setValue("application/json", forHTTPHeaderField: "Content-Type")
        request.setValue("Basic \(Data("\(username):\(password)".utf8).base64EncodedString())", forHTTPHeaderField: "Authorization")
        if !sessionCookie.isEmpty {
            request.setValue(sessionCookie.hasPrefix("AuthSession=") ? sessionCookie : "AuthSession=\(sessionCookie)", forHTTPHeaderField: "Cookie")
        }
        if let body { request.httpBody = try JSONSerialization.data(withJSONObject: body) }
        let (data, response) = try await URLSession.shared.data(for: request)
        guard let http = response as? HTTPURLResponse else { throw TeamsManageError.invalidResponse }
        switch http.statusCode {
        case 200...299: return data
        case 404: throw TeamsManageError.notFound
        default: throw TeamsManageError.server(http.statusCode)
        }
    }

    private static func segment(_ value: String) -> String {
        var allowed = CharacterSet.urlPathAllowed
        allowed.remove(charactersIn: "/?#@:+&=")
        return value.addingPercentEncoding(withAllowedCharacters: allowed) ?? value
    }
}
