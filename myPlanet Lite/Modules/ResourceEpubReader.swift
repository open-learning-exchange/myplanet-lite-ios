import Compression
import Foundation

nonisolated enum ResourceArchiveError: Error { case invalid, unsupported, tooLarge }

nonisolated struct ResourceZipArchive {
    nonisolated struct Entry {
        let name: String
        let flags: Int
        let method: Int
        let compressedSize: Int
        let size: Int
        let offset: Int
    }

    let entries: [Entry]
    private let data: Data
    private static let maxTotalSize = 500 * 1024 * 1024

    init(url: URL) throws {
        let data = try Data(contentsOf: url, options: .mappedIfSafe)
        self.data = data
        entries = try Self.readEntries(data)
    }

    func extract(to folder: URL) throws {
        guard entries.reduce(0, { $0 + $1.size }) <= Self.maxTotalSize else { throw ResourceArchiveError.tooLarge }
        for entry in entries where !entry.name.hasSuffix("/") {
            let parts = entry.name.split(separator: "/").map(String.init)
            guard !parts.isEmpty, !entry.name.hasPrefix("/"), !parts.contains("..") else { continue }
            let target = parts.reduce(folder) { $0.appendingPathComponent($1) }
            try FileManager.default.createDirectory(at: target.deletingLastPathComponent(), withIntermediateDirectories: true)
            try contents(of: entry).write(to: target)
        }
    }

    func contents(of entry: Entry) throws -> Data {
        guard entry.flags & 1 == 0 else { throw ResourceArchiveError.unsupported }
        guard try Self.number(data, at: entry.offset, bytes: 4) == 0x0403_4B50 else { throw ResourceArchiveError.invalid }
        let nameLength = try Self.number(data, at: entry.offset + 26, bytes: 2)
        let extraLength = try Self.number(data, at: entry.offset + 28, bytes: 2)
        let start = entry.offset + 30 + nameLength + extraLength
        guard start + entry.compressedSize <= data.count else { throw ResourceArchiveError.invalid }
        let payload = data.subdata(in: start..<(start + entry.compressedSize))
        switch entry.method {
        case 0: return payload
        case 8: return try Self.inflate(payload, size: entry.size)
        default: throw ResourceArchiveError.unsupported
        }
    }

    private static func inflate(_ payload: Data, size: Int) throws -> Data {
        guard size > 0 else { return Data() }
        var output = Data(count: size)
        let written = output.withUnsafeMutableBytes { (destination: UnsafeMutableRawBufferPointer) -> Int in
            payload.withUnsafeBytes { (source: UnsafeRawBufferPointer) -> Int in
                guard let target = destination.bindMemory(to: UInt8.self).baseAddress,
                      let origin = source.bindMemory(to: UInt8.self).baseAddress else { return 0 }
                return compression_decode_buffer(target, size, origin, payload.count, nil, COMPRESSION_ZLIB)
            }
        }
        guard written == size else { throw ResourceArchiveError.invalid }
        return output
    }

    private static func readEntries(_ data: Data) throws -> [Entry] {
        var position = data.count - 22
        let limit = max(0, data.count - 65_557)
        while position >= limit, try number(data, at: position, bytes: 4) != 0x0605_4B50 { position -= 1 }
        guard position >= limit else { throw ResourceArchiveError.invalid }
        let count = try number(data, at: position + 10, bytes: 2)
        var offset = try number(data, at: position + 16, bytes: 4)
        var entries: [Entry] = []
        for _ in 0..<count {
            guard try number(data, at: offset, bytes: 4) == 0x0201_4B50 else { throw ResourceArchiveError.invalid }
            let nameLength = try number(data, at: offset + 28, bytes: 2)
            let extraLength = try number(data, at: offset + 30, bytes: 2)
            let commentLength = try number(data, at: offset + 32, bytes: 2)
            let nameStart = offset + 46
            guard nameStart + nameLength <= data.count else { throw ResourceArchiveError.invalid }
            let nameData = data.subdata(in: nameStart..<(nameStart + nameLength))
            entries.append(Entry(
                name: String(data: nameData, encoding: .utf8) ?? String(decoding: nameData, as: UTF8.self),
                flags: try number(data, at: offset + 8, bytes: 2),
                method: try number(data, at: offset + 10, bytes: 2),
                compressedSize: try number(data, at: offset + 20, bytes: 4),
                size: try number(data, at: offset + 24, bytes: 4),
                offset: try number(data, at: offset + 42, bytes: 4)
            ))
            offset = nameStart + nameLength + extraLength + commentLength
        }
        return entries
    }

    private static func number(_ data: Data, at offset: Int, bytes: Int) throws -> Int {
        guard offset >= 0, offset + bytes <= data.count else { throw ResourceArchiveError.invalid }
        let start = data.startIndex + offset
        return (0..<bytes).reduce(0) { $0 | Int(data[start + $1]) << (8 * $1) }
    }
}

nonisolated struct EpubBook: Sendable {
    let root: URL
    let chapters: [String]
    let mediaTypes: [String: String]
}

nonisolated enum ResourceEpubReader {
    static func open(_ archive: URL, destination: URL) throws -> EpubBook {
        try ResourceZipArchive(url: archive).extract(to: destination)
        let container = try elements(in: destination.appendingPathComponent("META-INF/container.xml"))
        guard let packagePath = container.first(where: { $0.name == "rootfile" })?.attributes["full-path"],
              !packagePath.isEmpty else { throw ResourceArchiveError.invalid }
        let package = try elements(in: destination.appendingPathComponent(packagePath))
        let folder = (packagePath as NSString).deletingLastPathComponent
        var paths: [String: String] = [:]
        var mediaTypes: [String: String] = [:]
        for item in package where item.name == "item" {
            guard let id = item.attributes["id"], let href = item.attributes["href"], !href.isEmpty else { continue }
            let path = resolvePath(folder: folder, href: href)
            paths[id] = path
            if let type = item.attributes["media-type"], !type.isEmpty { mediaTypes[path] = type }
        }
        var seen = Set<String>()
        let chapters = package.filter { $0.name == "itemref" }
            .compactMap { $0.attributes["idref"].flatMap { paths[$0] } }
            .filter { FileManager.default.fileExists(atPath: destination.appendingPathComponent($0).path) }
            .filter { seen.insert($0).inserted }
        guard !chapters.isEmpty else { throw ResourceArchiveError.invalid }
        return EpubBook(root: destination, chapters: chapters, mediaTypes: mediaTypes)
    }

    static func resolvePath(folder: String, href: String) -> String {
        let file = href.components(separatedBy: "#").first ?? href
        let decoded = file.removingPercentEncoding ?? file
        var segments: [String] = []
        for segment in folder.components(separatedBy: "/") + decoded.components(separatedBy: "/") {
            switch segment {
            case "", ".": continue
            case "..": _ = segments.popLast()
            default: segments.append(segment)
            }
        }
        return segments.joined(separator: "/")
    }

    private static func elements(in file: URL) throws -> [EpubElement] {
        let parser = XMLParser(data: try Data(contentsOf: file))
        let collector = EpubElementCollector()
        parser.delegate = collector
        guard parser.parse() else { throw ResourceArchiveError.invalid }
        return collector.elements
    }
}

nonisolated private struct EpubElement {
    let name: String
    let attributes: [String: String]
}

nonisolated private final class EpubElementCollector: NSObject, XMLParserDelegate {
    var elements: [EpubElement] = []

    func parser(_ parser: XMLParser, didStartElement elementName: String, namespaceURI: String?,
                qualifiedName qName: String?, attributes attributeDict: [String: String] = [:]) {
        let name = elementName.components(separatedBy: ":").last ?? elementName
        elements.append(EpubElement(name: name, attributes: attributeDict))
    }
}
