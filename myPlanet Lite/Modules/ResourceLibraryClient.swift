import Foundation

struct ResourceRating: Equatable {
    let average: Double
    let count: Int
    let ownRate: Int
    let ownComment: String
}

enum RatingType: String {
    case resource, course
}

struct ResourceLibraryClient {
    let writer: PlanetDocumentWriter
    let planetCode: String
    let parentCode: String

    private static let privateUserFields = [
        "derived_key", "iterations", "password_scheme", "salt", "key", "iv", "password", "password_sha", "_attachments"
    ]

    var account: String { "\(username)|\(writer.baseURL.trimmingCharacters(in: CharacterSet(charactersIn: "/")))" }

    private var userId: String {
        writer.username.lowercased().hasPrefix("org.couchdb.user:") ? writer.username : "org.couchdb.user:\(writer.username)"
    }

    private var username: String { String(userId.dropFirst("org.couchdb.user:".count)) }

    func shelf() async throws -> Set<String> { Self.resourceIds(try await shelfDocument()) }

    func setInShelf(_ resourceId: String, inShelf: Bool) async throws -> Set<String> {
        try await retryingConflict {
            var document = try await shelfDocument()
            var ids = Self.resourceIds(document)
            let isChanged = inShelf ? ids.insert(resourceId).inserted : ids.remove(resourceId) != nil
            guard isChanged else { return ids }
            document["resourceIds"] = Array(ids)
            try await writer.send(try url("db/shelf/\(segment(userId))"), method: "PUT", body: document)
            return ids
        }
    }

    func ratings(for ids: [String], type: RatingType = .resource) async throws -> [String: ResourceRating] {
        guard !ids.isEmpty else { return [:] }
        let selector: [String: Any] = ["type": type.rawValue, "item": ["$in": ids]]
        let docs = try await find([
            "selector": selector, "fields": ["item", "rate", "comment", "user.name"], "limit": 50000
        ])
        let grouped = Dictionary(grouping: docs) { $0["item"] as? String ?? "" }
        return grouped.mapValues { ratings in
            let rates = ratings.map { ($0["rate"] as? NSNumber)?.doubleValue ?? 0 }
            let own = ratings.first { ($0["user"] as? [String: Any])?["name"] as? String == username }
            return ResourceRating(
                average: rates.reduce(0, +) / Double(max(rates.count, 1)), count: rates.count,
                ownRate: (own?["rate"] as? NSNumber)?.intValue ?? 0, ownComment: own?["comment"] as? String ?? ""
            )
        }
    }

    func rate(itemId: String, title: String, type: RatingType, rate: Int, comment: String) async throws {
        let user = try await userDocument()
        try await retryingConflict {
            let selector: [String: Any] = ["type": type.rawValue, "item": itemId, "user.name": username]
            var document = try await find(["selector": selector, "limit": 1]).first ?? [:]
            let now = PlanetDocumentWriter.now
            if document["createdTime"] == nil { document["createdTime"] = now }
            document["type"] = type.rawValue
            document["item"] = itemId
            document["title"] = title
            document["rate"] = rate
            document["comment"] = comment
            document["time"] = now
            document["user"] = user
            document["createdOn"] = planetCode
            document["parentCode"] = parentCode
            document[PlanetAppIdentity.fieldName] = PlanetAppIdentity.appId
            try await writer.send(try url("db/ratings"), method: "POST", body: document)
        }
    }

    private func userDocument() async throws -> [String: Any] {
        var document = try await writer.send(try url("db/_users/\(segment(userId))"), method: "GET", body: nil)
        for field in Self.privateUserFields { document.removeValue(forKey: field) }
        return document
    }

    private func shelfDocument() async throws -> [String: Any] {
        do {
            return try await writer.send(try url("db/shelf/\(segment(userId))"), method: "GET", body: nil)
        } catch PlanetWriteError.status(404) {
            return ["_id": userId]
        }
    }

    private func find(_ query: [String: Any]) async throws -> [[String: Any]] {
        let response = try await writer.send(try url("db/ratings/_find"), method: "POST", body: query)
        return response["docs"] as? [[String: Any]] ?? []
    }

    private func retryingConflict<T>(_ operation: () async throws -> T) async throws -> T {
        do {
            return try await operation()
        } catch PlanetWriteError.status(409) {
            return try await operation()
        }
    }

    private func url(_ path: String) throws -> URL {
        guard let url = writer.url(path) else { throw URLError(.badURL) }
        return url
    }

    private func segment(_ value: String) -> String {
        var allowed = CharacterSet.urlPathAllowed
        allowed.remove(charactersIn: "/?#")
        return value.addingPercentEncoding(withAllowedCharacters: allowed) ?? value
    }

    private static func resourceIds(_ document: [String: Any]) -> Set<String> {
        Set((document["resourceIds"] as? [Any] ?? []).compactMap { $0 as? String }.filter { !$0.isEmpty })
    }
}
