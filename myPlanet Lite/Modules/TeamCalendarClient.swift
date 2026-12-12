import Foundation

enum TeamCalendarError: Error {
    case accessDenied, conflict, invalidResponse, server(Int)

    var messageKey: String {
        switch self {
        case .accessDenied: return "calendar_access_denied"
        case .conflict: return "calendar_edit_conflict"
        default: return "calendar_load_error"
        }
    }
}

/// What the signed-in user may do with one event.
struct TeamEventPermissions {
    let canEdit: Bool
    let canDelete: Bool
}

/// Reads and writes a team's `meetups`, following myPlanet Lite for Android:
/// - private teams show their calendar only to members;
/// - new events carry `link.teams`, `teamId` and `sync` (team type and planet) so they replicate;
/// - edits start from the latest document and stop if it changed on the server;
/// - only the creator edits; the creator, an administrator or the team owner deletes, and the
///   deleted document keeps its fields so the deletion replicates like Planet's.
struct TeamCalendarClient {
    let baseURL: String
    let username: String
    let password: String
    let sessionCookie: String

    private var userId: String {
        username.lowercased().hasPrefix("org.couchdb.user:") ? username : "org.couchdb.user:\(username)"
    }
    private var plainUsername: String {
        username.replacingOccurrences(of: "org.couchdb.user:", with: "", options: .caseInsensitive)
    }

    /// Planet community calendars use `code@parentCode` instead of a team document ID.
    static func communityCalendarCode(_ calendarId: String) -> String? {
        let parts = calendarId.split(separator: "@", omittingEmptySubsequences: false)
        guard parts.count == 2, parts.allSatisfy({ !$0.trimmingCharacters(in: .whitespaces).isEmpty }) else { return nil }
        return String(parts[0])
    }

    func events(teamId: String) async throws -> [TeamMeetup] {
        guard !teamId.isEmpty else { return [] }
        if Self.communityCalendarCode(teamId) == nil {
          let team = try await object("db/teams/\(Self.segment(teamId))", method: "GET", body: nil)
          if (team["public"] as? Bool) != true {
            let members = try await find("teams", selector: [
                "docType": "membership", "teamId": teamId, "userId": userId
            ], limit: 1)
            if members.isEmpty { throw TeamCalendarError.accessDenied }
          }
        }
        var events: [String: TeamMeetup] = [:]
        var bookmark: String?
        repeat {
            var body: [String: Any] = ["selector": ["link": ["teams": teamId]], "limit": 1000]
            if let bookmark { body["bookmark"] = bookmark }
            let response = try await object("db/meetups/_find", method: "POST", body: body)
            let docs = response["docs"] as? [[String: Any]] ?? []
            for doc in docs where ((doc["link"] as? [String: Any])?["teams"] as? String) == teamId
                && (doc["_deleted"] as? Bool) != true {
                if let meetup = TeamMeetup(document: doc) { events[meetup.id] = meetup }
            }
            let next = response["bookmark"] as? String
            if docs.count < 1000 || next == nil || next == bookmark { break }
            bookmark = next
        } while true
        return Array(events.values)
    }

    func create(teamId: String, planetCode: String, draft: TeamEventDraft) async throws {
        var document = try draft.json(isNew: true)
        let type: String
        let teamPlanet: String
        if let communityCode = Self.communityCalendarCode(teamId) {
            guard planetCode == communityCode else { throw TeamCalendarError.invalidResponse }
            type = "sync"
            teamPlanet = communityCode
        } else {
            let team = try await object("db/teams/\(Self.segment(teamId))", method: "GET", body: nil)
            guard let teamType = team["teamType"] as? String, !teamType.isEmpty,
                  let code = (team["teamPlanetCode"] as? String).flatMap({ $0.isEmpty ? nil : $0 }) ?? team["planetCode"] as? String,
                  !code.isEmpty else { throw TeamCalendarError.invalidResponse }
            type = teamType
            teamPlanet = code
        }
        document["createdBy"] = plainUsername
        document["sourcePlanet"] = planetCode
        document["createdDate"] = Int64(Date().timeIntervalSince1970 * 1000)
        document["link"] = ["teams": teamId]
        // myPlanet also stores the team at the top level of the event
        document["teamId"] = teamId
        document["sync"] = ["type": type, "planetCode": teamPlanet]
        let response = try await object("db/meetups", method: "POST", body: document)
        guard response["ok"] as? Bool == true else { throw TeamCalendarError.invalidResponse }
    }

    func update(_ meetup: TeamMeetup, teamId: String, draft: TeamEventDraft) async throws {
        let changes = try draft.json(isNew: false)
        var latest = try await checkedDocument(eventId: meetup.id, teamId: teamId, forDeletion: false)
        guard latest["_rev"] as? String == meetup.revision else { throw TeamCalendarError.conflict }
        for (key, value) in changes { latest[key] = value }
        do {
            let response = try await object("db/meetups", method: "POST", body: latest)
            guard response["ok"] as? Bool == true else { throw TeamCalendarError.invalidResponse }
        } catch TeamCalendarError.server(409) {
            throw TeamCalendarError.conflict
        }
    }

    func delete(_ meetup: TeamMeetup, teamId: String) async throws {
        var latest = try await checkedDocument(eventId: meetup.id, teamId: teamId, forDeletion: true)
        guard latest["_rev"] as? String == meetup.revision else { throw TeamCalendarError.conflict }
        // The deleted event keeps its fields (link, sync…) so the deletion replicates like Planet's
        latest["_deleted"] = true
        let data = try await send("db/meetups/_bulk_docs", method: "POST", body: ["docs": [latest]])
        let rows = (try? JSONSerialization.jsonObject(with: data)) as? [[String: Any]] ?? []
        guard let row = rows.first else { throw TeamCalendarError.invalidResponse }
        switch row["error"] as? String {
        case "conflict": throw TeamCalendarError.conflict
        case "forbidden", "unauthorized": throw TeamCalendarError.accessDenied
        case .some: throw TeamCalendarError.invalidResponse
        case .none: break
        }
    }

    /// The creator edits; the creator, an administrator or the team owner deletes.
    func permissions(for meetup: TeamMeetup, teamId: String) async -> TeamEventPermissions {
        let isCreator = meetup.createdBy == plainUsername
        if isCreator { return TeamEventPermissions(canEdit: true, canDelete: true) }
        let allowed = (try? await checkedDocument(eventId: meetup.id, teamId: teamId, forDeletion: true)) != nil
        return TeamEventPermissions(canEdit: false, canDelete: allowed)
    }

    private func checkedDocument(eventId: String, teamId: String, forDeletion: Bool) async throws -> [String: Any] {
        let document = try await object("db/meetups/\(Self.segment(eventId))", method: "GET", body: nil)
        guard document["_id"] as? String == eventId, (document["_deleted"] as? Bool) != true else {
            throw TeamCalendarError.invalidResponse
        }
        guard ((document["link"] as? [String: Any])?["teams"] as? String) == teamId else { throw TeamCalendarError.accessDenied }
        if document["createdBy"] as? String == plainUsername { return document }
        guard forDeletion else { throw TeamCalendarError.accessDenied }
        let user = try await object("db/_users/\(Self.segment(userId))", method: "GET", body: nil)
        let roles = user["roles"] as? [String] ?? []
        if (user["isUserAdmin"] as? Bool) == true || roles.contains("_admin") { return document }
        let team = try await object("db/teams/\(Self.segment(teamId))", method: "GET", body: nil)
        let owner = team["createdBy"] as? String
        guard owner == plainUsername || owner == userId else { throw TeamCalendarError.accessDenied }
        return document
    }

    private func find(_ db: String, selector: [String: Any], limit: Int) async throws -> [[String: Any]] {
        let response = try await object("db/\(db)/_find", method: "POST", body: ["selector": selector, "limit": limit])
        return response["docs"] as? [[String: Any]] ?? []
    }

    private func object(_ path: String, method: String, body: [String: Any]?) async throws -> [String: Any] {
        let data = try await send(path, method: method, body: body)
        guard let value = (try? JSONSerialization.jsonObject(with: data)) as? [String: Any] else {
            throw TeamCalendarError.invalidResponse
        }
        return value
    }

    private func send(_ path: String, method: String, body: [String: Any]?) async throws -> Data {
        guard let root = URL(string: baseURL.hasSuffix("/") ? baseURL : "\(baseURL)/"),
              let url = URL(string: path, relativeTo: root)?.absoluteURL else { throw TeamCalendarError.invalidResponse }
        var request = URLRequest(url: url)
        request.httpMethod = method
        request.timeoutInterval = 30
        request.setValue("application/json", forHTTPHeaderField: "Accept")
        request.setValue("application/json", forHTTPHeaderField: "Content-Type")
        if !username.isEmpty, !password.isEmpty {
            request.setValue("Basic \(Data("\(plainUsername):\(password)".utf8).base64EncodedString())", forHTTPHeaderField: "Authorization")
        }
        if !sessionCookie.isEmpty {
            request.setValue(sessionCookie.hasPrefix("AuthSession=") ? sessionCookie : "AuthSession=\(sessionCookie)", forHTTPHeaderField: "Cookie")
        }
        if let body { request.httpBody = try JSONSerialization.data(withJSONObject: body) }
        let (data, response) = try await URLSession.shared.data(for: request)
        guard let http = response as? HTTPURLResponse else { throw TeamCalendarError.invalidResponse }
        switch http.statusCode {
        case 200...299: return data
        case 401, 403: throw TeamCalendarError.accessDenied
        default: throw TeamCalendarError.server(http.statusCode)
        }
    }

    private static func segment(_ value: String) -> String {
        var allowed = CharacterSet.urlPathAllowed
        allowed.remove(charactersIn: "/?#@:+&=")
        return value.addingPercentEncoding(withAllowedCharacters: allowed) ?? value
    }
}
