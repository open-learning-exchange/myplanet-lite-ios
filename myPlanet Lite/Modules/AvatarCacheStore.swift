import SwiftUI
import UIKit
import PhotosUI
import Network
import Combine

enum AvatarCacheStore {
    private static let metadataKey = "avatar_cache_metadata"

    private struct CachedAvatar: Codable {
        let username: String
        let attachmentName: String
        let version: String
        let filename: String
    }

    static func avatarData(
        host: String,
        username: String,
        authSessionCookie: String,
        preferredAttachment: UserProfile.AvatarAttachment? = nil
    ) async -> Data? {
        let trimmedUsername = username.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !trimmedUsername.isEmpty else { return nil }

        let attachment: UserProfile.AvatarAttachment
        if let preferredAttachment {
            attachment = preferredAttachment
        } else {
            guard let profile = await fetchUserProfile(host: host, username: trimmedUsername, authSessionCookie: authSessionCookie),
                  let profileAttachment = profile.preferredAvatarAttachment else {
                remove(username: trimmedUsername)
                return nil
            }
            attachment = profileAttachment
        }

        var metadata = loadMetadata()
        if let cached = metadata[trimmedUsername],
           cached.version == attachment.cacheVersion,
           let data = read(filename: cached.filename) {
            return data
        }

        if let cached = metadata[trimmedUsername] {
            delete(filename: cached.filename)
        }

        guard let data = await fetchAvatarImage(
            host: host,
            username: trimmedUsername,
            attachmentName: attachment.name,
            authSessionCookie: authSessionCookie
        ) else {
            return nil
        }

        let filename = safeFilename(for: trimmedUsername, attachmentName: attachment.name)
        guard write(data: data, filename: filename) else { return data }
        metadata[trimmedUsername] = CachedAvatar(
            username: trimmedUsername,
            attachmentName: attachment.name,
            version: attachment.cacheVersion,
            filename: filename
        )
        saveMetadata(metadata)
        return data
    }

    static func remove(username: String) {
        let trimmedUsername = username.trimmingCharacters(in: .whitespacesAndNewlines)
        var metadata = loadMetadata()
        if let cached = metadata.removeValue(forKey: trimmedUsername) {
            delete(filename: cached.filename)
            saveMetadata(metadata)
        }
    }

    private static func fetchUserProfile(host: String, username: String, authSessionCookie: String) async -> UserProfile? {
        guard let url = userProfileURL(host: host, username: username) else { return nil }
        do {
            var request = URLRequest(url: url)
            if !authSessionCookie.isEmpty {
                request.setValue("AuthSession=\(authSessionCookie)", forHTTPHeaderField: "Cookie")
            }
            let (data, response) = try await URLSession.shared.data(for: request)
            guard let httpResponse = response as? HTTPURLResponse,
                  (200...299).contains(httpResponse.statusCode) else {
                return nil
            }
            return try JSONDecoder().decode(UserProfile.self, from: data)
        } catch {
            return nil
        }
    }

    private static func fetchAvatarImage(host: String, username: String, attachmentName: String, authSessionCookie: String) async -> Data? {
        guard let url = avatarURL(host: host, username: username, attachmentName: attachmentName) else { return nil }
        do {
            var request = URLRequest(url: url)
            if !authSessionCookie.isEmpty {
                request.setValue("AuthSession=\(authSessionCookie)", forHTTPHeaderField: "Cookie")
            }
            let (data, response) = try await URLSession.shared.data(for: request)
            guard let httpResponse = response as? HTTPURLResponse,
                  (200...299).contains(httpResponse.statusCode) else {
                return nil
            }
            return data
        } catch {
            return nil
        }
    }

    private static func userProfileURL(host: String, username: String) -> URL? {
        let userId = "org.couchdb.user:\(username)"
        return couchDBURL(host: host, pathComponents: ["db", "_users", userId])
    }

    private static func avatarURL(host: String, username: String, attachmentName: String) -> URL? {
        let userId = "org.couchdb.user:\(username)"
        return couchDBURL(host: host, pathComponents: ["db", "_users", userId, attachmentName])
    }

    private static func couchDBURL(host: String, pathComponents: [String]) -> URL? {
        let baseHost = host.hasSuffix("/") ? host : "\(host)/"
        let encodedPath = pathComponents
            .map { $0.addingPercentEncoding(withAllowedCharacters: .urlPathAllowed) ?? $0 }
            .joined(separator: "/")
        return URL(string: "\(baseHost)\(encodedPath)")
    }

    private static func loadMetadata() -> [String: CachedAvatar] {
        guard let data = UserDefaults.standard.data(forKey: metadataKey),
              let decoded = try? JSONDecoder().decode([String: CachedAvatar].self, from: data) else {
            return [:]
        }
        return decoded
    }

    private static func saveMetadata(_ metadata: [String: CachedAvatar]) {
        guard let data = try? JSONEncoder().encode(metadata) else { return }
        UserDefaults.standard.set(data, forKey: metadataKey)
    }

    private static func avatarDirectory() -> URL? {
        guard let caches = FileManager.default.urls(for: .cachesDirectory, in: .userDomainMask).first else {
            return nil
        }
        let directory = caches.appendingPathComponent("AvatarStore", isDirectory: true)
        if !FileManager.default.fileExists(atPath: directory.path) {
            try? FileManager.default.createDirectory(at: directory, withIntermediateDirectories: true)
        }
        return directory
    }

    private static func read(filename: String) -> Data? {
        guard let url = avatarDirectory()?.appendingPathComponent(filename) else { return nil }
        return try? Data(contentsOf: url)
    }

    private static func write(data: Data, filename: String) -> Bool {
        guard let url = avatarDirectory()?.appendingPathComponent(filename) else { return false }
        do {
            try data.write(to: url, options: [.atomic])
            return true
        } catch {
            return false
        }
    }

    private static func delete(filename: String) {
        guard let url = avatarDirectory()?.appendingPathComponent(filename) else { return }
        try? FileManager.default.removeItem(at: url)
    }

    private static func safeFilename(for username: String, attachmentName: String) -> String {
        let rawName = "\(username)_\(attachmentName)"
        let safeName = rawName
            .replacingOccurrences(of: "/", with: "_")
            .replacingOccurrences(of: "\\", with: "_")
            .replacingOccurrences(of: ":", with: "_")
            .replacingOccurrences(of: "?", with: "_")
            .replacingOccurrences(of: "&", with: "_")
            .replacingOccurrences(of: "=", with: "_")
        return "\(safeName).avatar"
    }
}
