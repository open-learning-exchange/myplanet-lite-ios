import Foundation

struct ProfileDocument: Codable {
    var fields: [String: VoiceJSONValue]

    subscript(string key: String) -> String {
        get { fields[key]?.stringValue ?? "" }
        set { fields[key] = .string(newValue) }
    }

    var id: String { self[string: "_id"] }
    var revision: String { self[string: "_rev"] }

    mutating func setOptional(_ key: String, _ value: String) {
        let trimmed = value.trimmingCharacters(in: .whitespacesAndNewlines)
        if trimmed.isEmpty { fields.removeValue(forKey: key) }
        else { fields[key] = .string(trimmed) }
    }

    mutating func setAvatar(base64: String) {
        var attachments = fields["_attachments"]?.objectValue ?? [:]
        attachments["img"] = .object(["content_type": .string("image/jpeg"), "data": .string(base64)])
        fields["_attachments"] = .object(attachments)
    }
}

struct ProfileSaveResponse: Decodable {
    let ok: Bool
    let id: String
    let rev: String
}

enum ProfileClientError: LocalizedError {
    case invalidURL, unauthorized, forbidden, notFound, conflict, avatarTooLarge, server(Int), invalidResponse
    var errorDescription: String? {
        switch self {
        case .invalidURL: return NSLocalizedString("profile_error_url", comment: "")
        case .unauthorized: return NSLocalizedString("profile_error_session", comment: "")
        case .forbidden: return NSLocalizedString("profile_error_forbidden", comment: "")
        case .notFound: return NSLocalizedString("profile_error_not_found", comment: "")
        case .conflict: return NSLocalizedString("profile_error_conflict", comment: "")
        case .avatarTooLarge: return NSLocalizedString("profile_error_avatar", comment: "")
        case .server(let code): return "\(NSLocalizedString("profile_error_server", comment: "")) (\(code))"
        case .invalidResponse: return NSLocalizedString("profile_error_response", comment: "")
        }
    }
}

struct ProfileClient {
    let session: VoiceEditingSession
    init(session: VoiceEditingSession = URLSession.shared) { self.session = session }

    func renewSession(baseURL: String, username: String, password: String) async throws -> String {
        let url = try endpoint(baseURL, "db/_session")
        var request = URLRequest(url: url)
        request.httpMethod = "POST"
        request.setValue("application/json", forHTTPHeaderField: "Content-Type")
        request.httpBody = try JSONSerialization.data(withJSONObject: ["name": username, "password": password])
        let (data, response) = try await session.data(for: request)
        let http = try validate(response)
        guard let json = try? JSONSerialization.jsonObject(with: data) as? [String: Any], json["ok"] as? Bool == true else {
            throw ProfileClientError.invalidResponse
        }
        let headers = http.allHeaderFields.reduce(into: [String: String]()) { result, entry in
            if let key = entry.key as? String, let value = entry.value as? String { result[key] = value }
        }
        let cookies = HTTPCookie.cookies(withResponseHeaderFields: headers, for: url)
        guard let value = cookies.first(where: { $0.name == "AuthSession" })?.value else {
            throw ProfileClientError.invalidResponse
        }
        return value
    }

    func fetch(baseURL: String, username: String, cookie: String) async throws -> ProfileDocument {
        let url = try userURL(baseURL, username: username)
        var request = cookieRequest(url: url, cookie: cookie)
        request.setValue("application/json", forHTTPHeaderField: "Accept")
        let (data, response) = try await session.data(for: request)
        _ = try validate(response)
        return ProfileDocument(fields: try JSONDecoder().decode([String: VoiceJSONValue].self, from: data))
    }

    func fetchAvatar(baseURL: String, username: String, cookie: String) async throws -> Data {
        let base = try userURL(baseURL, username: username)
        guard let url = URL(string: base.absoluteString + "/img") else { throw ProfileClientError.invalidURL }
        let (data, response) = try await session.data(for: cookieRequest(url: url, cookie: cookie))
        _ = try validate(response)
        return data
    }

    func save(_ document: ProfileDocument, baseURL: String, username: String, cookie: String) async throws -> ProfileSaveResponse {
        let url = try userURL(baseURL, username: username)
        var request = cookieRequest(url: url, cookie: cookie)
        request.httpMethod = "PUT"
        request.setValue("application/json", forHTTPHeaderField: "Content-Type")
        request.httpBody = try JSONEncoder().encode(document.fields)
        let (data, response) = try await session.data(for: request)
        _ = try validate(response)
        guard let result = try? JSONDecoder().decode(ProfileSaveResponse.self, from: data), result.ok else {
            throw ProfileClientError.invalidResponse
        }
        return result
    }

    private func endpoint(_ baseURL: String, _ path: String) throws -> URL {
        let base = baseURL.hasSuffix("/") ? baseURL : "\(baseURL)/"
        guard let url = URL(string: base + path), url.scheme != nil, url.host != nil else { throw ProfileClientError.invalidURL }
        return url
    }

    private func userURL(_ baseURL: String, username: String) throws -> URL {
        let id = "org.couchdb.user:\(username)"
        let encoded = id.addingPercentEncoding(withAllowedCharacters: .urlPathAllowed) ?? id
        return try endpoint(baseURL, "db/_users/\(encoded)")
    }

    private func cookieRequest(url: URL, cookie: String) -> URLRequest {
        var request = URLRequest(url: url)
        request.setValue(cookie.contains("=") ? cookie : "AuthSession=\(cookie)", forHTTPHeaderField: "Cookie")
        return request
    }

    private func validate(_ response: URLResponse) throws -> HTTPURLResponse {
        guard let http = response as? HTTPURLResponse else { throw ProfileClientError.invalidResponse }
        switch http.statusCode {
        case 200...299: return http
        case 401: throw ProfileClientError.unauthorized
        case 403: throw ProfileClientError.forbidden
        case 404: throw ProfileClientError.notFound
        case 409: throw ProfileClientError.conflict
        case 413: throw ProfileClientError.avatarTooLarge
        default: throw ProfileClientError.server(http.statusCode)
        }
    }
}

enum ProfileCache {
    static func load(username: String) -> (ProfileDocument, Data?)? {
        guard let data = UserDefaults.standard.data(forKey: "profile_document_\(username)"),
              let document = try? JSONDecoder().decode(ProfileDocument.self, from: data) else { return nil }
        return (document, UserDefaults.standard.data(forKey: "profile_avatar_\(username)"))
    }
    static func save(_ document: ProfileDocument, avatar: Data?, username: String) {
        UserDefaults.standard.set(try? JSONEncoder().encode(document), forKey: "profile_document_\(username)")
        if let avatar { UserDefaults.standard.set(avatar, forKey: "profile_avatar_\(username)") }
    }
}
