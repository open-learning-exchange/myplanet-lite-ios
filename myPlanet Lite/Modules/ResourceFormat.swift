import Foundation

nonisolated enum ResourceFormat: String {
    case image, video, audio, pdf, epub, html, markdown, csv, text, other

    var isDocument: Bool {
        switch self {
        case .epub, .html, .markdown, .csv, .text: return true
        default: return false
        }
    }

    var isMedia: Bool { self == .video || self == .audio }

    static func detect(mediaType: String?, fileName: String?) -> ResourceFormat {
        let type = (mediaType ?? "").trimmingCharacters(in: .whitespacesAndNewlines).lowercased()
        if type.contains("image") { return .image }
        if type.contains("video") { return .video }
        if type.contains("audio") { return .audio }
        switch ((fileName ?? "") as NSString).pathExtension.lowercased() {
        case "epub": return .epub
        case "html", "htm", "xhtml": return .html
        case "md", "markdown": return .markdown
        case "csv", "tsv": return .csv
        case "txt", "text", "log", "json", "xml": return .text
        case "pdf": return .pdf
        case "mp4", "mov", "m4v", "webm", "mkv": return .video
        case "mp3", "m4a", "aac", "wav", "ogg": return .audio
        case "jpg", "jpeg", "png", "gif", "heic", "webp": return .image
        case "doc", "docx", "odt", "rtf", "xls", "xlsx", "ods", "ppt", "pptx", "odp", "zip", "rar", "7z": return .other
        default: break
        }
        if type.contains("pdf") { return .pdf }
        if type.contains("epub") { return .epub }
        if type.contains("csv") || type.contains("comma-separated") || type.contains("tab-separated") { return .csv }
        if type.contains("markdown") { return .markdown }
        if type.contains("html") { return .html }
        if type.hasPrefix("text") || type.hasSuffix("json") || type.hasSuffix("xml") { return .text }
        return .other
    }

    static func mimeType(forPath path: String) -> String {
        switch (path as NSString).pathExtension.lowercased() {
        case "html", "htm": return "text/html"
        case "xhtml": return "application/xhtml+xml"
        case "css": return "text/css"
        case "js", "mjs": return "text/javascript"
        case "json": return "application/json"
        case "xml": return "application/xml"
        case "txt": return "text/plain"
        case "svg": return "image/svg+xml"
        case "png": return "image/png"
        case "jpg", "jpeg": return "image/jpeg"
        case "gif": return "image/gif"
        case "webp": return "image/webp"
        case "woff": return "font/woff"
        case "woff2": return "font/woff2"
        case "ttf": return "font/ttf"
        case "otf": return "font/otf"
        case "mp3": return "audio/mpeg"
        case "m4a": return "audio/mp4"
        case "mp4": return "video/mp4"
        default: return "application/octet-stream"
        }
    }
}

nonisolated enum ResourceCatalog {
    static let subjects = [
        "Agriculture", "Arts", "Business and Finance", "Environment", "Food and Nutrition", "Geography",
        "Health and Medicine", "History", "Human Development", "Languages", "Law", "Learning", "Literature",
        "Math", "Music", "Politics and Government", "Reference", "Religion", "Science", "Social Sciences",
        "Sports", "Technology"
    ]
    static let levels = [
        "Early Education", "Lower Primary", "Upper Primary", "Lower Secondary", "Upper Secondary",
        "Undergraduate", "Graduate", "Professional"
    ]

    static func subjectKey(_ value: String) -> String { "resources_subject_\(slug(value))" }
    static func levelKey(_ value: String) -> String { "resources_level_\(slug(value))" }

    private static func slug(_ value: String) -> String {
        value.lowercased().replacingOccurrences(of: " ", with: "_")
    }
}

enum ResourceProgressStore {
    private static let speedKey = "resource_playback_speed"
    private static let edge = 5.0

    static var playbackSpeed: Float {
        get {
            let value = UserDefaults.standard.float(forKey: speedKey)
            return value > 0 ? value : 1
        }
        set { UserDefaults.standard.set(newValue, forKey: speedKey) }
    }

    static func resumablePosition(_ position: Double, duration: Double) -> Double {
        position < edge || position > duration - edge ? 0 : position
    }

    static func playbackPosition(for key: String) -> Double {
        UserDefaults.standard.double(forKey: "resource_playback|\(key)")
    }

    static func savePlaybackPosition(_ position: Double, duration: Double, for key: String) {
        guard position.isFinite, duration.isFinite, duration > 0 else { return }
        let value = resumablePosition(position, duration: duration)
        if value > 0 {
            UserDefaults.standard.set(value, forKey: "resource_playback|\(key)")
        } else {
            UserDefaults.standard.removeObject(forKey: "resource_playback|\(key)")
        }
    }

    static func documentPosition(for key: String) -> (chapter: Int, fraction: Double) {
        let defaults = UserDefaults.standard
        return (defaults.integer(forKey: "resource_chapter|\(key)"), defaults.double(forKey: "resource_fraction|\(key)"))
    }

    static func saveDocumentPosition(chapter: Int, fraction: Double, for key: String) {
        UserDefaults.standard.set(chapter, forKey: "resource_chapter|\(key)")
        UserDefaults.standard.set(min(max(fraction, 0), 1), forKey: "resource_fraction|\(key)")
    }

    static func cachedShelf(account: String) -> Set<String> {
        Set(UserDefaults.standard.stringArray(forKey: "resource_shelf|\(account)") ?? [])
    }

    static func cacheShelf(_ ids: Set<String>, account: String) {
        UserDefaults.standard.set(Array(ids), forKey: "resource_shelf|\(account)")
    }
}
