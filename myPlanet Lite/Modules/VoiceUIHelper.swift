import SwiftUI
import UIKit
import PhotosUI
import Network
import Combine

enum VoiceUIHelper {
    static func localFileURL(for path: String) -> URL? {
        guard let caches = FileManager.default.urls(for: .cachesDirectory, in: .userDomainMask).first else {
            return nil
        }

        let directory = caches.appendingPathComponent("VoicesImageStore", isDirectory: true)
        if !FileManager.default.fileExists(atPath: directory.path) {
            do {
                try FileManager.default.createDirectory(at: directory, withIntermediateDirectories: true)
            } catch {
                return nil
            }
        }

        let safeName = path
            .replacingOccurrences(of: "/", with: "_")
            .replacingOccurrences(of: "\\", with: "_")
            .replacingOccurrences(of: ":", with: "_")
            .replacingOccurrences(of: "?", with: "_")
            .replacingOccurrences(of: "&", with: "_")
            .replacingOccurrences(of: "=", with: "_")
        return directory.appendingPathComponent(safeName)
    }

    static func avatarCircle(for voice: VoicePost, size: CGFloat = 44) -> some View {
        let initials = voice.displayName
            .split(separator: " ")
            .prefix(2)
            .compactMap { $0.first }
            .map { String($0) }
            .joined()
        return ZStack {
            Circle()
                .fill(Color("greenOleLogo").opacity(0.2))
                .frame(width: size, height: size)
            Text(initials.isEmpty ? "?" : initials)
                .font(size > 30 ? .subheadline : .caption)
                .fontWeight(.semibold)
                .foregroundColor(Color("darkOle"))
        }
    }

    nonisolated static func markdownText(from message: String, preservingLineBreaks: Bool = false) -> AttributedString {
        let normalizedMessage = message.replacingOccurrences(of: "\r\n", with: "\n")
            .replacingOccurrences(of: "\r", with: "\n")
        let parsedMessage = preservingLineBreaks
            ? normalizedMessage.replacingOccurrences(of: "\n", with: "  \n")
            : normalizedMessage

        let options = AttributedString.MarkdownParsingOptions(
            interpretedSyntax: .full,
            failurePolicy: .returnPartiallyParsedIfPossible
        )

        if let attributed = try? AttributedString(markdown: parsedMessage, options: options) {
            return attributed
        }
        return AttributedString(parsedMessage)
    }

    static func resourceURL(for path: String, serverHost: String) -> URL? {
        let baseHost = serverHost.hasSuffix("/") ? serverHost : "\(serverHost)/"
        let sanitizedPath = path.hasPrefix("/") ? String(path.dropFirst()) : path
        return URL(string: "\(baseHost)db/\(sanitizedPath)")
    }
}
