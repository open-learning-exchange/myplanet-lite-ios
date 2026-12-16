import Foundation

struct ResourceDocument: Decodable, Identifiable, Hashable {
    let id: String
    let title: String
    let filename: String?
    let mediaType: String?
    let createdDate: Int64?
    let isDownloadable: Bool
    let attachmentNames: [String]

    enum CodingKeys: String, CodingKey {
        case id = "_id", title, filename, mediaType, createdDate, isDownloadable
        case attachments = "_attachments"
    }

    init(id: String, title: String, fileName: String?, mediaType: String?, createdDate: Int64?) {
        self.id = id
        self.title = title
        self.filename = fileName
        self.mediaType = mediaType
        self.createdDate = createdDate
        self.isDownloadable = true
        self.attachmentNames = fileName.map { [$0] } ?? []
    }

    init(from decoder: Decoder) throws {
        let box = try decoder.container(keyedBy: CodingKeys.self)
        id = try box.decode(String.self, forKey: .id)
        title = (try? box.decode(String.self, forKey: .title)) ?? ""
        filename = try? box.decodeIfPresent(String.self, forKey: .filename)
        mediaType = try? box.decodeIfPresent(String.self, forKey: .mediaType)
        if let value = try? box.decodeIfPresent(Int64.self, forKey: .createdDate) {
            createdDate = value
        } else if let value = try? box.decodeIfPresent(Double.self, forKey: .createdDate) {
            createdDate = Int64(value)
        } else {
            createdDate = nil
        }
        if let value = try? box.decodeIfPresent(Bool.self, forKey: .isDownloadable) {
            isDownloadable = value
        } else if let value = try? box.decodeIfPresent(String.self, forKey: .isDownloadable) {
            isDownloadable = value.lowercased() != "false"
        } else {
            isDownloadable = true
        }
        let attachments = try? box.decodeIfPresent([String: ResourceAttachmentStub].self, forKey: .attachments)
        attachmentNames = (attachments ?? [:]).keys.sorted()
    }

    /// The file to open: the document's `filename` when it is attached, else its first attachment.
    var fileName: String? {
        if let filename, !filename.isEmpty, attachmentNames.isEmpty || attachmentNames.contains(filename) { return filename }
        return attachmentNames.first
    }

    var normalizedType: String {
        let value = (mediaType ?? "").lowercased()
        if value.contains("video") { return "video" }
        if value.contains("audio") { return "audio" }
        if value.contains("image") { return "image" }
        if value.contains("pdf") { return "pdf" }
        let ext = (fileName as NSString?)?.pathExtension.lowercased() ?? ""
        switch ext {
        case "mp4", "mov", "m4v", "webm": return "video"
        case "mp3", "m4a", "aac", "wav", "ogg": return "audio"
        case "jpg", "jpeg", "png", "gif", "heic", "webp": return "image"
        case "pdf": return "pdf"
        default: return "other"
        }
    }
}

private struct ResourceAttachmentStub: Decodable {}

enum ResourceTypeFilter: String, CaseIterable, Identifiable {
    case all, pdf, video, image, audio
    var id: String { rawValue }
    var titleKey: String { "resources_filter_type_\(rawValue)" }
}

enum ResourceSort: String, CaseIterable, Identifiable {
    case name, date
    var id: String { rawValue }
    var titleKey: String { "resources_sort_by_\(rawValue)" }
}

/// File and details of a resource to upload, as in Android's upload form.
struct ResourceUpload {
    let title: String
    let description: String
    let language: String
    let isDownloadable: Bool
    let data: Data
    let fileExtension: String
    let mimeType: String
}

enum ResourcesAPIError: LocalizedError {
    case invalidConfiguration, invalidResponse, server(Int), notFound
    var errorDescription: String? {
        switch self {
        case .invalidResponse: return "resources_error_invalid_server_response"
        default: return "resources_error_generic"
        }
    }
}

/// Planet's resources: the community library, the selected team's resources, downloads and
/// uploads, following myPlanet Lite for Android.
struct ResourcesAPIClient {
    let baseURL: String
    let username: String
    let password: String
    let sessionCookie: String

    // MARK: Lists

    func communityResources(query: String, type: ResourceTypeFilter, descending: Bool, skip: Int, limit: Int) async throws -> [ResourceDocument] {
        var selector: [String: Any] = ["_id": ["$gt": NSNull()], "privateFor": ["$exists": false]]
        applyFilters(to: &selector, query: query, type: type)
        return try await findResources(selector: selector, descending: descending, skip: skip, limit: limit)
    }

    /// Resources linked to the team (`resourceLink` documents) and resources uploaded privately for it.
    func teamResources(teamId: String, query: String, type: ResourceTypeFilter, descending: Bool) async throws -> [ResourceDocument] {
        guard !teamId.isEmpty else { return [] }
        let links = (try? await object(path: "db/teams/_find", method: "POST", body: [
            "selector": ["docType": "resourceLink", "teamId": teamId], "fields": ["resourceId"], "limit": 1000
        ]))?["docs"] as? [[String: Any]] ?? []
        var seen = Set<String>()
        let ids = links.compactMap { ($0["resourceId"] as? String)?.trimmingCharacters(in: .whitespaces) }
            .filter { !$0.isEmpty && seen.insert($0).inserted }
        var alternatives: [[String: Any]] = [["privateFor.teams": teamId]]
        if !ids.isEmpty { alternatives.insert(["_id": ["$in": ids]], at: 0) }
        var selector: [String: Any] = ["$or": alternatives]
        applyFilters(to: &selector, query: query, type: type)
        return try await findResources(selector: selector, descending: descending, skip: 0, limit: 1000)
    }

    private func applyFilters(to selector: inout [String: Any], query: String, type: ResourceTypeFilter) {
        let trimmed = query.trimmingCharacters(in: .whitespacesAndNewlines)
        if !trimmed.isEmpty {
            selector["title"] = ["$regex": "(?i)\(NSRegularExpression.escapedPattern(for: trimmed))"]
        }
        if type != .all { selector["mediaType"] = type.rawValue }
    }

    private func findResources(selector: [String: Any], descending: Bool, skip: Int, limit: Int) async throws -> [ResourceDocument] {
        let body: [String: Any] = [
            "selector": selector, "skip": skip, "limit": limit,
            "sort": [["title": descending ? "desc" : "asc"]]
        ]
        let data = try await send(path: "db/resources/_find", method: "POST", body: body)
        struct Response: Decodable { let docs: [ResourceDocument]? }
        guard let response = try? JSONDecoder().decode(Response.self, from: data) else {
            throw ResourcesAPIError.invalidResponse
        }
        return response.docs ?? []
    }

    // MARK: Files

    func fileData(resourceId: String, fileName: String) async throws -> Data {
        try await send(path: "db/resources/\(Self.segment(resourceId))/\(Self.segment(fileName))", method: "GET", body: nil)
    }

    /// Downloads the file to a temporary location and reports how much has arrived:
    /// a fraction from 0 to 1, or nil while the server hasn't said how big the file is.
    func downloadFile(resourceId: String, fileName: String,
                      progress: @escaping @MainActor (Double?) -> Void) async throws -> URL {
        let request = try makeRequest(path: "db/resources/\(Self.segment(resourceId))/\(Self.segment(fileName))",
                                      method: "GET", rawBody: nil, contentType: "application/json")
        let box = DownloadBox()
        return try await withTaskCancellationHandler {
            try await withCheckedThrowingContinuation { (continuation: CheckedContinuation<URL, Error>) in
                let task = URLSession.shared.downloadTask(with: request) { @Sendable location, response, error in
                    box.observation?.invalidate()
                    if let error { continuation.resume(throwing: error); return }
                    guard let location, let http = response as? HTTPURLResponse else {
                        continuation.resume(throwing: ResourcesAPIError.invalidResponse); return
                    }
                    switch http.statusCode {
                    case 200...299:
                        // The system deletes `location` when this handler returns, so move it now.
                        let kept = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString)
                        do {
                            try FileManager.default.moveItem(at: location, to: kept)
                            continuation.resume(returning: kept)
                        } catch {
                            continuation.resume(throwing: error)
                        }
                    case 404: continuation.resume(throwing: ResourcesAPIError.notFound)
                    default: continuation.resume(throwing: ResourcesAPIError.server(http.statusCode))
                    }
                }
                box.observation = task.progress.observe(\.fractionCompleted, options: [.initial, .new]) { @Sendable value, _ in
                    let fraction: Double? = value.totalUnitCount > 0 ? value.fractionCompleted : nil
                    Task { @MainActor in progress(fraction) }
                }
                box.task = task
                task.resume()
            }
        } onCancel: {
            box.task?.cancel()
        }
    }

    // MARK: Upload

    /// Creates the resource, renames its file to `{id}.{ext}`, attaches it and, on the team tab,
    /// links it to the team. When the team lives on another planet (for example the parent planet
    /// of a sync team), the resource is also queued in `send_items` for that planet, like Planet's
    /// `linkResourcesToTeam`.
    func upload(_ upload: ResourceUpload, addedBy: String, planetCode: String, teamId: String?) async throws {
        var team: (planet: String, type: String)?
        if let teamId, !teamId.isEmpty {
            let document = try await object(path: "db/teams/\(Self.segment(teamId))", method: "GET", body: nil)
            let planet = (document["teamPlanetCode"] as? String).flatMap { $0.isEmpty ? nil : $0 } ?? document["planetCode"] as? String ?? ""
            let type = document["teamType"] as? String ?? ""
            guard !planet.isEmpty, !type.isEmpty else { throw ResourcesAPIError.invalidResponse }
            team = (planet, type)
        }

        let now = Int64(Date().timeIntervalSince1970 * 1000)
        let mediaType = Self.normalizedMediaType(upload.mimeType)
        var payload: [String: Any] = [
            "title": upload.title, "description": upload.description,
            "subject": ["Planet Learning"], "level": ["Early Education"],
            "language": upload.language, "addedBy": addedBy,
            "sourcePlanet": planetCode, "resideOn": planetCode,
            "isDownloadable": upload.isDownloadable, "private": false,
            "author": "", "year": "", "publisher": "", "linkToLicense": "", "openWith": "",
            "resourceFor": [Any](), "medium": "", "resourceType": "",
            "mediaType": mediaType, "createdDate": now, "updatedDate": now
        ]
        if let teamId, !teamId.isEmpty {
            payload["private"] = true
            payload["privateFor"] = ["teams": teamId]
        }

        let created = try await object(path: "db/resources", method: "POST", body: payload)
        guard let resourceId = created["id"] as? String, !resourceId.isEmpty,
              let createdRevision = created["rev"] as? String, !createdRevision.isEmpty else {
            throw ResourcesAPIError.invalidResponse
        }
        let fileName = "\(resourceId).\(upload.fileExtension.lowercased())"
        var updated = payload
        updated["_id"] = resourceId
        updated["_rev"] = createdRevision
        updated["filename"] = fileName
        let update = try await object(path: "db/resources/\(Self.segment(resourceId))", method: "PUT", body: updated)
        let revision = (update["rev"] as? String).flatMap { $0.isEmpty ? nil : $0 } ?? createdRevision

        let revQuery = revision.addingPercentEncoding(withAllowedCharacters: .alphanumerics) ?? revision
        _ = try await send(
            path: "db/resources/\(Self.segment(resourceId))/\(Self.segment(fileName))?rev=\(revQuery)",
            method: "PUT", rawBody: upload.data, contentType: upload.mimeType
        )

        guard let teamId, !teamId.isEmpty, let team else { return }
        _ = try await object(path: "db/teams", method: "POST", body: [
            "resourceId": resourceId, "sourcePlanet": planetCode, "title": upload.title,
            "teamId": teamId, "teamPlanetCode": team.planet, "teamType": team.type, "docType": "resourceLink"
        ])
        if !planetCode.isEmpty, team.planet != planetCode {
            var document = updated
            document["_rev"] = revision
            // Not fatal: the resource and its link are already saved.
            _ = try? await object(path: "db/send_items", method: "POST", body: [
                "db": "resources", "sendTo": team.planet,
                "item": ["_id": resourceId, "doc": document],
                "time": Int64(Date().timeIntervalSince1970 * 1000)
            ])
        }
    }

    static func normalizedMediaType(_ mimeType: String) -> String {
        let value = mimeType.lowercased()
        if value.contains("image") { return "image" }
        if value.contains("video") { return "video" }
        if value.contains("audio") { return "audio" }
        if value.contains("pdf") { return "pdf" }
        return value
    }

    // MARK: HTTP

    private func object(path: String, method: String, body: [String: Any]?) async throws -> [String: Any] {
        let data = try await send(path: path, method: method, body: body)
        guard let value = (try? JSONSerialization.jsonObject(with: data)) as? [String: Any] else {
            throw ResourcesAPIError.invalidResponse
        }
        return value
    }

    private func send(path: String, method: String, body: [String: Any]?) async throws -> Data {
        let data = try body.map { try JSONSerialization.data(withJSONObject: $0) }
        return try await send(path: path, method: method, rawBody: data, contentType: "application/json")
    }

    private func send(path: String, method: String, rawBody: Data?, contentType: String) async throws -> Data {
        let request = try makeRequest(path: path, method: method, rawBody: rawBody, contentType: contentType)
        let (data, response) = try await URLSession.shared.data(for: request)
        guard let http = response as? HTTPURLResponse else { throw ResourcesAPIError.invalidResponse }
        switch http.statusCode {
        case 200...299: return data
        case 404: throw ResourcesAPIError.notFound
        default: throw ResourcesAPIError.server(http.statusCode)
        }
    }

    private func makeRequest(path: String, method: String, rawBody: Data?, contentType: String) throws -> URLRequest {
        guard let root = URL(string: baseURL.hasSuffix("/") ? baseURL : "\(baseURL)/"),
              let url = URL(string: path, relativeTo: root)?.absoluteURL else {
            throw ResourcesAPIError.invalidConfiguration
        }
        var request = URLRequest(url: url)
        request.httpMethod = method
        request.timeoutInterval = (rawBody?.count ?? 0) > 1_000_000 ? 300 : 60
        request.setValue("application/json", forHTTPHeaderField: "Accept")
        request.setValue(contentType, forHTTPHeaderField: "Content-Type")
        if !username.isEmpty, !password.isEmpty {
            request.setValue("Basic \(Data("\(username):\(password)".utf8).base64EncodedString())", forHTTPHeaderField: "Authorization")
        }
        if !sessionCookie.isEmpty {
            request.setValue(sessionCookie.hasPrefix("AuthSession=") ? sessionCookie : "AuthSession=\(sessionCookie)", forHTTPHeaderField: "Cookie")
        }
        request.httpBody = rawBody
        return request
    }

    private static func segment(_ value: String) -> String {
        var allowed = CharacterSet.urlPathAllowed
        allowed.remove(charactersIn: "/?#@:+&=")
        return value.addingPercentEncoding(withAllowedCharacters: allowed) ?? value
    }
}

/// Holds the running download and its progress observer for `downloadFile`.
/// It is used from URLSession's queues, so it stays off the main actor.
nonisolated private final class DownloadBox: @unchecked Sendable {
    var task: URLSessionDownloadTask?
    var observation: NSKeyValueObservation?
}

/// Resources saved on the device, so they open without a connection. An index keeps their
/// titles and types for the offline list.
enum ResourceDownloadsStore {
    private struct Saved: Codable {
        let id: String
        let title: String
        let fileName: String?
        let mediaType: String?
        let createdDate: Int64?
    }

    static var root: URL {
        FileManager.default.urls(for: .documentDirectory, in: .userDomainMask)[0]
            .appendingPathComponent("resources", isDirectory: true)
    }

    private static var indexURL: URL { root.appendingPathComponent("index.json") }

    static func localURL(for resource: ResourceDocument) -> URL? {
        guard let name = resource.fileName else { return nil }
        let url = root.appendingPathComponent(resource.id, isDirectory: true).appendingPathComponent(name)
        return FileManager.default.fileExists(atPath: url.path) ? url : nil
    }

    static func savedResources() -> [ResourceDocument] {
        readIndex().values.map {
            ResourceDocument(id: $0.id, title: $0.title, fileName: $0.fileName, mediaType: $0.mediaType, createdDate: $0.createdDate)
        }.filter { localURL(for: $0) != nil }
    }

    @discardableResult
    static func save(_ data: Data, for resource: ResourceDocument) throws -> URL {
        let name = resource.fileName ?? resource.id
        let folder = root.appendingPathComponent(resource.id, isDirectory: true)
        try FileManager.default.createDirectory(at: folder, withIntermediateDirectories: true)
        let url = folder.appendingPathComponent(name)
        try data.write(to: url, options: .atomic)
        var index = readIndex()
        index[resource.id] = Saved(
            id: resource.id, title: resource.title, fileName: name,
            mediaType: resource.mediaType, createdDate: resource.createdDate
        )
        writeIndex(index)
        return url
    }

    /// Moves a downloaded file into the saved resources.
    @discardableResult
    static func save(fileAt file: URL, for resource: ResourceDocument) throws -> URL {
        let name = resource.fileName ?? resource.id
        let folder = root.appendingPathComponent(resource.id, isDirectory: true)
        try FileManager.default.createDirectory(at: folder, withIntermediateDirectories: true)
        let url = folder.appendingPathComponent(name)
        try? FileManager.default.removeItem(at: url)
        try FileManager.default.moveItem(at: file, to: url)
        var index = readIndex()
        index[resource.id] = Saved(
            id: resource.id, title: resource.title, fileName: name,
            mediaType: resource.mediaType, createdDate: resource.createdDate
        )
        writeIndex(index)
        return url
    }

    static func remove(_ resource: ResourceDocument) {
        try? FileManager.default.removeItem(at: root.appendingPathComponent(resource.id, isDirectory: true))
        var index = readIndex()
        index.removeValue(forKey: resource.id)
        writeIndex(index)
    }

    private static func readIndex() -> [String: Saved] {
        guard let data = try? Data(contentsOf: indexURL) else { return [:] }
        return (try? JSONDecoder().decode([String: Saved].self, from: data)) ?? [:]
    }

    private static func writeIndex(_ index: [String: Saved]) {
        try? FileManager.default.createDirectory(at: root, withIntermediateDirectories: true)
        if let data = try? JSONEncoder().encode(index) { try? data.write(to: indexURL, options: .atomic) }
    }
}
