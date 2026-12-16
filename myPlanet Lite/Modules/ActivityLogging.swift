import Foundation
import UIKit

/// Small CouchDB writer shared by the activity logs and feedback.
struct PlanetDocumentWriter {
    let baseURL: String
    let username: String
    let password: String
    let sessionCookie: String

    func url(_ path: String) -> URL? {
        guard let root = URL(string: baseURL.hasSuffix("/") ? baseURL : "\(baseURL)/") else { return nil }
        return URL(string: path, relativeTo: root)?.absoluteURL
    }

    @discardableResult
    func send(_ url: URL, method: String, body: [String: Any]?) async throws -> [String: Any] {
        var request = URLRequest(url: url)
        request.httpMethod = method
        request.timeoutInterval = 30
        request.setValue("application/json", forHTTPHeaderField: "Accept")
        request.setValue("application/json", forHTTPHeaderField: "Content-Type")
        if !username.isEmpty, !password.isEmpty {
            request.setValue("Basic \(Data("\(username):\(password)".utf8).base64EncodedString())", forHTTPHeaderField: "Authorization")
        }
        if !sessionCookie.isEmpty {
            request.setValue(sessionCookie.hasPrefix("AuthSession=") ? sessionCookie : "AuthSession=\(sessionCookie)", forHTTPHeaderField: "Cookie")
        }
        if let body { request.httpBody = try JSONSerialization.data(withJSONObject: body) }
        let (data, response) = try await URLSession.shared.data(for: request)
        guard let http = response as? HTTPURLResponse else { throw URLError(.badServerResponse) }
        guard (200...299).contains(http.statusCode) else { throw PlanetWriteError.status(http.statusCode) }
        return (try? JSONSerialization.jsonObject(with: data)) as? [String: Any] ?? [:]
    }

    static var deviceName: String { UIDevice.current.model }
    static let appId = PlanetAppIdentity.appId
    static var now: Int64 { Int64(Date().timeIntervalSince1970 * 1000) }
}

enum PlanetWriteError: Error { case status(Int) }

/// Remembers the `login_activities` document of the current session so the logout can write its
/// `logoutTime`, as myPlanet does. Planet's usage reports read the time between both values.
enum LoginActivitySession {
    private static let key = "open_login_activity_url"

    static func remember(_ documentURL: URL?) {
        guard let documentURL else { return }
        UserDefaults.standard.set(documentURL.absoluteString, forKey: key)
    }

    /// Call with the session cookie before it is cleared: the update needs it.
    static func close(sessionCookie: String) async {
        guard let raw = UserDefaults.standard.string(forKey: key), let url = URL(string: raw) else { return }
        UserDefaults.standard.removeObject(forKey: key)
        let writer = PlanetDocumentWriter(baseURL: "", username: "", password: "", sessionCookie: sessionCookie)
        guard var document = try? await writer.send(url, method: "GET", body: nil), document["_id"] != nil else { return }
        document["logoutTime"] = PlanetDocumentWriter.now
        _ = try? await writer.send(url, method: "PUT", body: document)
    }
}

/// Logs team visits in `team_activities` with the fields of Planet's `teamActivity` (plus the
/// device fields myPlanet adds), so Planet's visit counts and "last visit" include this app.
enum TeamActivityLogger {
    static func recordVisit(
        writer: PlanetDocumentWriter, teamId: String, teamName: String?, teamType: String?,
        teamPlanetCode: String?, planetCode: String?, parentCode: String?
    ) async {
        guard !teamId.isEmpty, let url = writer.url("db/team_activities") else { return }
        var document: [String: Any] = [
            "teamId": teamId, "user": writer.username, "type": "teamVisit",
            "time": PlanetDocumentWriter.now, "deviceName": PlanetDocumentWriter.deviceName,
            "app": PlanetDocumentWriter.appId
        ]
        if let teamName, !teamName.isEmpty { document["title"] = teamName }
        if let teamType, !teamType.isEmpty { document["teamType"] = teamType }
        if let teamPlanetCode, !teamPlanetCode.isEmpty { document["teamPlanetCode"] = teamPlanetCode }
        if let planetCode, !planetCode.isEmpty { document["createdOn"] = planetCode }
        if let parentCode, !parentCode.isEmpty { document["parentCode"] = parentCode }
        _ = try? await writer.send(url, method: "POST", body: document)
    }
}

/// Saves feedback in the `feedback` database with the fields Planet's feedback directive writes,
/// so managers see and answer it in Planet like any other feedback.
enum FeedbackClient {
    static let types = ["question", "bug", "suggestion"]

    static func submit(
        writer: PlanetDocumentWriter, type: String, urgent: Bool, message: String,
        screen: String, planetCode: String?, parentCode: String?
    ) async throws {
        guard let url = writer.url("db/feedback") else { throw PlanetWriteError.status(0) }
        let now = PlanetDocumentWriter.now
        let safeType = types.contains(type) ? type : "question"
        let path = "/" + screen.trimmingCharacters(in: CharacterSet(charactersIn: "/"))
        var document: [String: Any] = [
            "owner": writer.username,
            "title": "\(safeType.prefix(1).uppercased() + safeType.dropFirst()) regarding \(path)",
            "type": safeType, "priority": urgent ? "yes" : "no", "status": "open",
            "openTime": now, "url": path,
            "messages": [["message": message.trimmingCharacters(in: .whitespacesAndNewlines), "time": now, "user": writer.username]],
            "app": PlanetDocumentWriter.appId
        ]
        if let planetCode, !planetCode.isEmpty { document["source"] = planetCode }
        if let parentCode, !parentCode.isEmpty { document["parentCode"] = parentCode }
        try await writer.send(url, method: "POST", body: document)
    }
}
