import SwiftUI
import UIKit
import PhotosUI
import Network
import Combine

struct VoiceRelativeTimeText: View {
    let timestamp: Date?

    var body: some View {
        TimelineView(.everyMinute) { context in
            Text(Self.text(for: timestamp, now: max(context.date, Date())))
        }
    }

    static func text(for timestamp: Date?, now: Date) -> String {
        guard let timestamp else { return "" }
        let formatter = RelativeDateTimeFormatter()
        formatter.unitsStyle = .full
        return formatter.localizedString(for: timestamp, relativeTo: now)
    }
}

struct VoicePost: Identifiable {
    let id: String
    var rev: String?
    let message: String
    let displayName: String
    let username: String
    let timestamp: Date?
    var commentCount: Int
    let docType: String?
    let createdOn: String?
    var originalDocument: VoiceDocument
    private let parsedSegments: [VoiceMessageSegment]
    private let parsedImagePaths: [String]

    init(
        id: String,
        rev: String?,
        message: String,
        displayName: String,
        username: String,
        timestamp: Date?,
        commentCount: Int,
        docType: String?,
        createdOn: String?,
        originalDocument: VoiceDocument
    ) {
        self.id = id
        self.rev = rev
        self.message = message
        self.displayName = displayName
        self.username = username
        self.timestamp = timestamp
        self.commentCount = commentCount
        self.docType = docType
        self.createdOn = createdOn
        self.originalDocument = originalDocument

        let parsedContent = VoicePost.parseMessageContent(from: message)
        self.parsedSegments = parsedContent.segments
        self.parsedImagePaths = parsedContent.imagePaths
    }

    var segments: [VoiceMessageSegment] {
        parsedSegments
    }

    private static func parseMessageContent(from message: String) -> (segments: [VoiceMessageSegment], imagePaths: [String]) {
        if !message.contains("![](") {
            return (
                segments: [VoiceMessageSegment(id: "text-0-\(message.hashValue)", text: message, imagePath: nil)],
                imagePaths: []
            )
        }

        let pattern = "!\\[]\\(([^\\)]+)\\)"
        guard let regex = try? NSRegularExpression(pattern: pattern) else {
            return (
                segments: [VoiceMessageSegment(id: "text-0-\(message.hashValue)", text: message, imagePath: nil)],
                imagePaths: []
            )
        }
        let nsMessage = message as NSString
        let matches = regex.matches(in: message, range: NSRange(location: 0, length: nsMessage.length))
        guard !matches.isEmpty else {
            return (
                segments: [VoiceMessageSegment(id: "text-0-\(message.hashValue)", text: message, imagePath: nil)],
                imagePaths: []
            )
        }
        var segments: [VoiceMessageSegment] = []
        var imagePaths: [String] = []
        var lastIndex = 0
        var segmentIndex = 0
        for match in matches {
            let matchRange = match.range(at: 0)
            if matchRange.location > lastIndex {
                let textRange = NSRange(location: lastIndex, length: matchRange.location - lastIndex)
                let text = nsMessage.substring(with: textRange).trimmingCharacters(in: .whitespacesAndNewlines)
                if !text.isEmpty {
                    segments.append(VoiceMessageSegment(id: "text-\(segmentIndex)-\(text.hashValue)", text: text, imagePath: nil))
                    segmentIndex += 1
                }
            }
            if let pathRange = Range(match.range(at: 1), in: message) {
                let path = String(message[pathRange])
                segments.append(VoiceMessageSegment(id: "image-\(segmentIndex)-\(path)", text: nil, imagePath: path))
                imagePaths.append(path)
                segmentIndex += 1
            }
            lastIndex = matchRange.location + matchRange.length
        }
        if lastIndex < nsMessage.length {
            let textRange = NSRange(location: lastIndex, length: nsMessage.length - lastIndex)
            let text = nsMessage.substring(with: textRange).trimmingCharacters(in: .whitespacesAndNewlines)
            if !text.isEmpty {
                segments.append(VoiceMessageSegment(id: "text-\(segmentIndex)-\(text.hashValue)", text: text, imagePath: nil))
            }
        }
        return (segments, imagePaths)
    }

    func imagePaths() -> [String] {
        parsedImagePaths
    }

    func isAuthored(by currentUsername: String) -> Bool {
        Self.normalizedUsername(username) == Self.normalizedUsername(currentUsername)
    }

    private static func normalizedUsername(_ value: String) -> String {
        value
            .trimmingCharacters(in: .whitespacesAndNewlines)
            .replacingOccurrences(of: "org.couchdb.user:", with: "", options: [.caseInsensitive, .anchored])
            .lowercased()
    }
}
