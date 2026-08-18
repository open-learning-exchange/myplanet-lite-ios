import Foundation

enum VoiceDeletionError: LocalizedError, Equatable {
    case invalidURL
    case missingIdentity
    case sessionExpired
    case notFound
    case revisionConflict
    case server(Int)
    case invalidSuccessResponse
    case duplicateRequest

    var errorDescription: String? {
        switch self {
        case .invalidURL: return NSLocalizedString("voice_delete_invalid_url", comment: "")
        case .missingIdentity: return NSLocalizedString("voice_delete_missing_identity", comment: "")
        case .sessionExpired: return NSLocalizedString("voice_delete_session_expired", comment: "")
        case .notFound: return NSLocalizedString("voice_delete_not_found", comment: "")
        case .revisionConflict: return NSLocalizedString("voice_delete_conflict", comment: "")
        case .server(let code):
            return String(format: NSLocalizedString("voice_delete_server_error", comment: ""), code)
        case .invalidSuccessResponse: return NSLocalizedString("voice_delete_invalid_response", comment: "")
        case .duplicateRequest: return NSLocalizedString("voice_delete_in_progress", comment: "")
        }
    }
}

struct VoiceDeletePayload: Encodable {
    let document: VoiceDocument
    let updatedDate: Int64

    func encode(to encoder: Encoder) throws {
        guard !document.id.isEmpty, let revision = document.rev, !revision.isEmpty else {
            throw VoiceDeletionError.missingIdentity
        }
        var fields = document.originalFields
        fields["_id"] = .string(document.id)
        fields["_rev"] = .string(revision)
        if let value = document.docType { fields["docType"] = .string(value) }
        if let value = document.time { fields["time"] = .number(Double(value)) }
        if let value = document.createdOn { fields["createdOn"] = .string(value) }
        if let value = document.parentCode { fields["parentCode"] = .string(value) }
        if let value = document.user { fields["user"] = value }
        if let value = document.viewIn { fields["viewIn"] = value }
        if let value = document.messageType { fields["messageType"] = .string(value) }
        if let value = document.messagePlanetCode { fields["messagePlanetCode"] = .string(value) }
        fields["message"] = .string(document.message)
        if let images = document.images {
            fields["images"] = .array(images.map {
                .object(["resourceId": .string($0.resourceId), "filename": .string($0.filename), "markdown": .string($0.markdown)])
            })
        }
        fields["updatedDate"] = .number(Double(updatedDate))
        fields["_deleted"] = .bool(true)
        try fields.encode(to: encoder)
    }
}

struct VoiceDeletionClient {
    let session: VoiceEditingSession

    init(session: VoiceEditingSession = URLSession.shared) {
        self.session = session
    }

    func delete(
        document: VoiceDocument,
        baseURL: String,
        sessionCookie: String,
        updatedDate: Int64 = Int64(Date().timeIntervalSince1970 * 1000)
    ) async throws -> VoiceEditSuccess {
        let base = baseURL.hasSuffix("/") ? baseURL : "\(baseURL)/"
        guard let components = URLComponents(string: base),
              ["http", "https"].contains(components.scheme?.lowercased() ?? ""),
              components.host != nil,
              let url = URL(string: "\(base)db/news/") else {
            throw VoiceDeletionError.invalidURL
        }
        var request = URLRequest(url: url)
        request.httpMethod = "POST"
        request.setValue("application/json", forHTTPHeaderField: "Content-Type")
        request.setValue(sessionCookie.contains("=") ? sessionCookie : "AuthSession=\(sessionCookie)", forHTTPHeaderField: "Cookie")
        request.httpBody = try JSONEncoder().encode(VoiceDeletePayload(document: document, updatedDate: updatedDate))

        let (data, response) = try await session.data(for: request)
        guard let http = response as? HTTPURLResponse else { throw VoiceDeletionError.server(-1) }
        switch http.statusCode {
        case 200...299: break
        case 401, 403: throw VoiceDeletionError.sessionExpired
        case 404: throw VoiceDeletionError.notFound
        case 409: throw VoiceDeletionError.revisionConflict
        default: throw VoiceDeletionError.server(http.statusCode)
        }
        guard let result = try? JSONDecoder().decode(VoiceEditSuccess.self, from: data), result.ok else {
            throw VoiceDeletionError.invalidSuccessResponse
        }
        guard result.id == document.id, !result.rev.isEmpty else {
            throw VoiceDeletionError.invalidSuccessResponse
        }
        return result
    }
}

actor VoiceDeletionCoordinator {
    static let shared = VoiceDeletionCoordinator()
    private var inFlightIDs: Set<String> = []

    func delete(
        document: VoiceDocument,
        baseURL: String,
        sessionCookie: String,
        client: VoiceDeletionClient
    ) async throws -> VoiceEditSuccess {
        guard !inFlightIDs.contains(document.id) else { throw VoiceDeletionError.duplicateRequest }
        inFlightIDs.insert(document.id)
        defer { inFlightIDs.remove(document.id) }
        return try await client.delete(document: document, baseURL: baseURL, sessionCookie: sessionCookie)
    }
}
