import Foundation

struct ResourceDocument: Decodable, Identifiable, Hashable {
    let id: String
    let title: String
    let filename: String?
    let mediaType: String?
    let createdDate: Int64?
    let isDownloadable: Bool
    let attachmentNames: [String]
    let subjects: [String]
    let levels: [String]
    let openWhichFile: String?

    enum CodingKeys: String, CodingKey {
        case id = "_id", title, filename, mediaType, createdDate, isDownloadable, subject, level, openWhichFile
        case attachments = "_attachments"
    }

    init(id: String, title: String, fileName: String?, mediaType: String?, createdDate: Int64?,
         subjects: [String] = [], levels: [String] = []) {
        self.id = id
        self.title = title
        self.filename = fileName
        self.mediaType = mediaType
        self.createdDate = createdDate
        self.isDownloadable = true
        self.attachmentNames = fileName.map { [$0] } ?? []
        self.subjects = subjects
        self.levels = levels
        self.openWhichFile = nil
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
        subjects = Self.values(in: box, for: .subject)
        levels = Self.values(in: box, for: .level)
        openWhichFile = try? box.decodeIfPresent(String.self, forKey: .openWhichFile)
    }

    private static func values(in box: KeyedDecodingContainer<CodingKeys>, for key: CodingKeys) -> [String] {
        if let list = try? box.decodeIfPresent([String].self, forKey: key) { return list }
        if let value = try? box.decodeIfPresent(String.self, forKey: key), !value.isEmpty { return [value] }
        return []
    }

    var fileName: String? {
        for candidate in [openWhichFile, filename] {
            guard let name = candidate?.trimmingCharacters(in: CharacterSet(charactersIn: "/ ")), !name.isEmpty else { continue }
            if attachmentNames.isEmpty || attachmentNames.contains(name) { return name }
        }
        return attachmentNames.first { $0.lowercased() == "index.html" }
            ?? attachmentNames.first { ["html", "htm"].contains(($0 as NSString).pathExtension.lowercased()) }
            ?? attachmentNames.first
    }

    var format: ResourceFormat { ResourceFormat.detect(mediaType: mediaType, fileName: fileName) }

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

struct ResourceQuery: Equatable {
    var source: ResourcesSource = .community
    var teamId = ""
    var text = ""
    var type: ResourceTypeFilter = .all
    var sort: ResourceSort = .name
    var descending = false
    var isOffline = false
    var subject: String?
    var level: String?
    var isShelfOnly = false

    func matches(_ resource: ResourceDocument, shelf: Set<String>) -> Bool {
        let trimmed = text.trimmingCharacters(in: .whitespacesAndNewlines)
        return (trimmed.isEmpty || resource.title.localizedCaseInsensitiveContains(trimmed))
            && (type == .all || resource.normalizedType == type.rawValue)
            && (subject == nil || resource.subjects.contains { $0.caseInsensitiveCompare(subject ?? "") == .orderedSame })
            && (level == nil || resource.levels.contains { $0.caseInsensitiveCompare(level ?? "") == .orderedSame })
            && (!isShelfOnly || shelf.contains(resource.id))
    }
}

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

struct ResourcesAPIClient {
    let baseURL: String
    let username: String
    let password: String
    let sessionCookie: String

    func communityResources(_ query: ResourceQuery, shelf: Set<String>, skip: Int, limit: Int) async throws -> [ResourceDocument] {
        var selector: [String: Any]
        if query.isShelfOnly {
            guard !shelf.isEmpty else { return [] }
            selector = ["_id": ["$in": shelf.sorted()]]
        } else {
            selector = ["_id": ["$gt": NSNull()], "privateFor": ["$exists": false]]
        }
        applyFilters(to: &selector, query: query)
        return try await findResources(selector: selector, descending: query.descending, skip: skip, limit: limit)
    }

    func teamResources(_ query: ResourceQuery, shelf: Set<String>) async throws -> [ResourceDocument] {
        let teamId = query.teamId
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
        applyFilters(to: &selector, query: query)
        let docs = try await findResources(selector: selector, descending: query.descending, skip: 0, limit: 1000)
        return query.isShelfOnly ? docs.filter { shelf.contains($0.id) } : docs
    }

    private func applyFilters(to selector: inout [String: Any], query: ResourceQuery) {
        let trimmed = query.text.trimmingCharacters(in: .whitespacesAndNewlines)
        if !trimmed.isEmpty {
            selector["title"] = ["$regex": "(?i)\(NSRegularExpression.escapedPattern(for: trimmed))"]
        }
        if query.type != .all { selector["mediaType"] = query.type.rawValue }
        if let subject = query.subject { selector["subject"] = ["$in": [subject]] }
        if let level = query.level { selector["level"] = ["$in": [level]] }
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

    func fileData(resourceId: String, fileName: String) async throws -> Data {
        try await send(path: "db/resources/\(Self.segment(resourceId))/\(Self.segment(fileName))", method: "GET", body: nil)
    }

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

nonisolated private final class DownloadBox: @unchecked Sendable {
    var task: URLSessionDownloadTask?
    var observation: NSKeyValueObservation?
}

enum ResourceDownloadsStore {
    private struct Saved: Codable {
        let id: String
        let title: String
        let fileName: String?
        let mediaType: String?
        let createdDate: Int64?
        let subjects: [String]?
        let levels: [String]?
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
            ResourceDocument(
                id: $0.id, title: $0.title, fileName: $0.fileName, mediaType: $0.mediaType, createdDate: $0.createdDate,
                subjects: $0.subjects ?? [], levels: $0.levels ?? []
            )
        }.filter { localURL(for: $0) != nil }
    }

    @discardableResult
    static func save(_ data: Data, for resource: ResourceDocument) throws -> URL {
        let name = resource.fileName ?? resource.id
        let url = root.appendingPathComponent(resource.id, isDirectory: true).appendingPathComponent(name)
        try FileManager.default.createDirectory(at: url.deletingLastPathComponent(), withIntermediateDirectories: true)
        try data.write(to: url, options: .atomic)
        var index = readIndex()
        index[resource.id] = Saved(
            id: resource.id, title: resource.title, fileName: name,
            mediaType: resource.mediaType, createdDate: resource.createdDate,
            subjects: resource.subjects, levels: resource.levels
        )
        writeIndex(index)
        return url
    }

    @discardableResult
    static func save(fileAt file: URL, for resource: ResourceDocument) throws -> URL {
        let name = resource.fileName ?? resource.id
        let url = root.appendingPathComponent(resource.id, isDirectory: true).appendingPathComponent(name)
        try FileManager.default.createDirectory(at: url.deletingLastPathComponent(), withIntermediateDirectories: true)
        try? FileManager.default.removeItem(at: url)
        try FileManager.default.moveItem(at: file, to: url)
        var index = readIndex()
        index[resource.id] = Saved(
            id: resource.id, title: resource.title, fileName: name,
            mediaType: resource.mediaType, createdDate: resource.createdDate,
            subjects: resource.subjects, levels: resource.levels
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
