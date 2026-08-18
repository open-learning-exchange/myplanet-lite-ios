import Foundation

protocol VoiceEditingSession {
    func data(for request: URLRequest) async throws -> (Data, URLResponse)
}

extension URLSession: VoiceEditingSession {}

struct VoiceEditSuccess: Decodable, Equatable {
    let ok: Bool
    let id: String
    let rev: String
}

enum VoiceEditingError: LocalizedError, Equatable {
    case invalidURL
    case missingRevision
    case sessionExpired
    case revisionConflict
    case server(statusCode: Int)
    case invalidSuccessResponse
    case invalidImage

    var errorDescription: String? {
        switch self {
        case .invalidURL: return "La URL del servidor no es válida."
        case .missingRevision: return "La Voz no tiene una revisión válida para editar."
        case .sessionExpired: return "La sesión expiró. Inicia sesión nuevamente."
        case .revisionConflict: return "La Voz cambió en el servidor. Actualiza e intenta nuevamente."
        case .server(let statusCode): return "El servidor devolvió el código \(statusCode)."
        case .invalidSuccessResponse: return "El servidor devolvió una respuesta de edición inválida."
        case .invalidImage: return "No se pudo preparar la imagen para subirla."
        }
    }
}

struct VoiceResourceMetadata: Encodable {
    let title: String
    let createdDate: Int64
    let filename: String
    let isPrivate: Bool
    let addedBy: String
    let resideOn: String
    let sourcePlanet: String
    let androidId: String
    let deviceName: String
    let customDeviceName: String
    let mediaType: String
    let privateFor: String

    enum CodingKeys: String, CodingKey {
        case title, createdDate, filename, addedBy, resideOn, sourcePlanet
        case androidId, deviceName, customDeviceName, mediaType, privateFor
        case isPrivate = "private"
    }
}

struct VoiceEditPayload: Encodable {
    let document: VoiceDocument
    let message: String
    let images: [VoiceImageReference]
    let updatedDate: Int64

    func encode(to encoder: Encoder) throws {
        guard let revision = document.rev, !revision.isEmpty else { throw VoiceEditingError.missingRevision }
        var fields = document.originalFields
        fields["_id"] = .string(document.id)
        fields["_rev"] = .string(revision)
        if let value = document.docType { fields["docType"] = .string(value) }
        if let value = document.time { fields["time"] = .number(Double(value)) }
        if let value = document.createdOn { fields["createdOn"] = .string(value) }
        if let value = document.parentCode { fields["parentCode"] = .string(value) }
        if let value = document.replyTo { fields["replyTo"] = value }
        if let value = document.user { fields["user"] = value }
        if let value = document.viewIn { fields["viewIn"] = value }
        if let value = document.messageType { fields["messageType"] = .string(value) }
        if let value = document.messagePlanetCode { fields["messagePlanetCode"] = .string(value) }
        fields["message"] = .string(message)
        fields["updatedDate"] = .number(Double(updatedDate))
        if images.isEmpty {
            fields.removeValue(forKey: "images")
        } else {
            fields["images"] = .array(images.map {
                .object(["resourceId": .string($0.resourceId), "filename": .string($0.filename), "markdown": .string($0.markdown)])
            })
        }
        try fields.encode(to: encoder)
    }
}

struct VoiceEditingClient {
    let session: VoiceEditingSession

    init(session: VoiceEditingSession = URLSession.shared) {
        self.session = session
    }

    func update(
        document: VoiceDocument,
        message: String,
        images: [VoiceImageReference],
        baseURL: String,
        sessionCookie: String,
        updatedDate: Int64 = Int64(Date().timeIntervalSince1970 * 1000)
    ) async throws -> VoiceEditSuccess {
        let base = baseURL.hasSuffix("/") ? baseURL : "\(baseURL)/"
        guard let url = URL(string: "\(base)db/news/") else { throw VoiceEditingError.invalidURL }
        var request = URLRequest(url: url)
        request.httpMethod = "POST"
        request.setValue("application/json", forHTTPHeaderField: "Content-Type")
        request.setValue(cookieHeader(sessionCookie), forHTTPHeaderField: "Cookie")
        request.httpBody = try JSONEncoder().encode(
            VoiceEditPayload(document: document, message: message, images: images, updatedDate: updatedDate)
        )

        let (data, response) = try await session.data(for: request)
        try validate(response)
        guard let result = try? JSONDecoder().decode(VoiceEditSuccess.self, from: data), result.ok else {
            throw VoiceEditingError.invalidSuccessResponse
        }
        return result
    }

    func uploadImage(
        jpegData: Data,
        filename: String,
        metadata: VoiceResourceMetadata,
        baseURL: String,
        username: String,
        password: String
    ) async throws -> VoiceImageReference {
        let base = baseURL.hasSuffix("/") ? baseURL : "\(baseURL)/"
        guard let metadataURL = URL(string: "\(base)db/resources") else { throw VoiceEditingError.invalidURL }
        let authorization = basicAuthorization(username: username, password: password)
        var metadataRequest = URLRequest(url: metadataURL)
        metadataRequest.httpMethod = "POST"
        metadataRequest.setValue("application/json", forHTTPHeaderField: "Content-Type")
        metadataRequest.setValue(authorization, forHTTPHeaderField: "Authorization")
        metadataRequest.httpBody = try JSONEncoder().encode(metadata)
        let (metadataData, metadataResponse) = try await session.data(for: metadataRequest)
        try validate(metadataResponse)
        guard let creation = try? JSONDecoder().decode(VoiceEditSuccess.self, from: metadataData), creation.ok else {
            throw VoiceEditingError.invalidSuccessResponse
        }

        let encodedID = creation.id.addingPercentEncoding(withAllowedCharacters: .urlPathAllowed) ?? creation.id
        let encodedFilename = filename.addingPercentEncoding(withAllowedCharacters: .urlPathAllowed) ?? filename
        guard let uploadURL = URL(string: "\(base)db/resources/\(encodedID)/\(encodedFilename)") else {
            throw VoiceEditingError.invalidURL
        }
        var uploadRequest = URLRequest(url: uploadURL)
        uploadRequest.httpMethod = "PUT"
        uploadRequest.setValue("application/octet-stream", forHTTPHeaderField: "Content-Type")
        uploadRequest.setValue(authorization, forHTTPHeaderField: "Authorization")
        uploadRequest.setValue(creation.rev, forHTTPHeaderField: "If-Match")
        uploadRequest.httpBody = jpegData
        let (uploadData, uploadResponse) = try await session.data(for: uploadRequest)
        try validate(uploadResponse)
        guard let uploadResult = try? JSONDecoder().decode(VoiceEditSuccess.self, from: uploadData), uploadResult.ok else {
            throw VoiceEditingError.invalidSuccessResponse
        }

        let markdown = "![](resources/\(creation.id)/\(filename))"
        return VoiceImageReference(resourceId: creation.id, filename: filename, markdown: markdown)
    }

    private func validate(_ response: URLResponse) throws {
        guard let http = response as? HTTPURLResponse else { throw VoiceEditingError.server(statusCode: -1) }
        switch http.statusCode {
        case 200...299: return
        case 401, 403: throw VoiceEditingError.sessionExpired
        case 409: throw VoiceEditingError.revisionConflict
        default: throw VoiceEditingError.server(statusCode: http.statusCode)
        }
    }

    private func cookieHeader(_ cookie: String) -> String {
        cookie.contains("=") ? cookie : "AuthSession=\(cookie)"
    }

    private func basicAuthorization(username: String, password: String) -> String {
        let value = Data("\(username):\(password)".utf8).base64EncodedString()
        return "Basic \(value)"
    }
}
