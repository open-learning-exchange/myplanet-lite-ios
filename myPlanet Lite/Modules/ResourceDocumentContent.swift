import Foundation

nonisolated struct ResourceContent: Sendable {
    let data: Data
    let mimeType: String
    let encoding: String?
}

nonisolated struct ResourcePage: Sendable {
    let content: ResourceContent
    let isTruncated: Bool
}

nonisolated enum ResourceDocumentContent {
    static let maxTextBytes = 5 * 1024 * 1024
    static let maxCSVRows = 5000

    private static let pageStyle = """
    body{font-family:-apple-system,sans-serif;line-height:1.55;color:#1f1f1f;background:#fff;margin:0;padding:16px;\
    overflow-wrap:break-word}img{max-width:100%;height:auto}pre{white-space:pre-wrap}\
    pre.text{font-family:inherit;margin:0}code{background:#f2f2f2;border-radius:4px;padding:1px 4px}\
    pre code{display:block;padding:12px}blockquote{border-inline-start:4px solid #d4d4d4;margin:0;\
    padding-inline-start:12px;color:#555}table{border-collapse:collapse}\
    th,td{border:1px solid #d4d4d4;padding:6px 10px;text-align:start;vertical-align:top}\
    th{background:#f2f2f2}.csv{overflow-wrap:normal}.csv td,.csv th{max-width:280px}
    """
    private static let chapterStyle = """
    <meta name="viewport" content="width=device-width, initial-scale=1"/>\
    <style type="text/css">body{padding:0 16px 24px !important;margin:0 !important;overflow-wrap:break-word}\
    img,svg,video{max-width:100% !important;height:auto}</style>
    """

    static func load(_ url: URL, format: ResourceFormat) throws -> ResourcePage {
        let data = try Data(contentsOf: url)
        if format == .html {
            return ResourcePage(
                content: ResourceContent(data: data, mimeType: "text/html", encoding: htmlEncoding(data)), isTruncated: false
            )
        }
        var isTruncated = data.count > maxTextBytes
        let text = decode(isTruncated ? completeUTF8Prefix(data, count: maxTextBytes) : data)
        let html: String
        switch format {
        case .csv:
            let preview = parseCSV(text)
            isTruncated = isTruncated || preview.isTruncated
            html = csvPage(preview.rows)
        case .markdown: html = page(ResourceMarkdown.html(from: text))
        default: html = page("<pre class=\"text\" dir=\"auto\">\(escape(text))</pre>")
        }
        return ResourcePage(
            content: ResourceContent(data: Data(html.utf8), mimeType: "text/html", encoding: "utf-8"), isTruncated: isTruncated
        )
    }

    static func decode(_ data: Data) -> String {
        let prefix = [UInt8](data.prefix(2))
        if prefix == [0xFF, 0xFE] || prefix == [0xFE, 0xFF] {
            return String(data: data, encoding: .utf16) ?? ""
        }
        guard var text = String(data: data, encoding: .utf8) else {
            return String(data: data, encoding: .windowsCP1252) ?? String(data: data, encoding: .isoLatin1) ?? ""
        }
        if text.unicodeScalars.first?.value == 0xFEFF { text.unicodeScalars.removeFirst() }
        return text
    }

    static func htmlEncoding(_ data: Data) -> String? {
        let head = String(data: data.prefix(1024), encoding: .isoLatin1) ?? ""
        if head.lowercased().contains("charset") { return nil }
        return String(data: data, encoding: .utf8) == nil ? nil : "utf-8"
    }

    static func parseCSV(_ text: String, maxRows: Int = maxCSVRows) -> (rows: [[String]], isTruncated: Bool) {
        let scalars = Array(text.unicodeScalars)
        let delimiter = detectDelimiter(scalars)
        var rows: [[String]] = []
        var row: [String] = []
        var cell = String.UnicodeScalarView()
        var isQuoted = false
        var index = 0

        func endCell() {
            row.append(String(cell))
            cell = String.UnicodeScalarView()
        }
        func endRow() {
            endCell()
            if row.contains(where: { !$0.isEmpty }) { rows.append(row) }
            row = []
        }

        while index < scalars.count {
            let scalar = scalars[index]
            let next = index + 1 < scalars.count ? scalars[index + 1] : nil
            if isQuoted {
                if scalar == "\"", next == "\"" {
                    cell.append(scalar)
                    index += 1
                } else if scalar == "\"" {
                    isQuoted = false
                } else {
                    cell.append(scalar)
                }
            } else if scalar == "\"", cell.isEmpty {
                isQuoted = true
            } else if scalar == delimiter {
                endCell()
            } else if scalar == "\n" || scalar == "\r" {
                if scalar == "\r", next == "\n" { index += 1 }
                endRow()
                if rows.count >= maxRows, index + 1 < scalars.count { return (rows, true) }
            } else {
                cell.append(scalar)
            }
            index += 1
        }
        if !cell.isEmpty || !row.isEmpty { endRow() }
        return (rows, false)
    }

    static func csvPage(_ rows: [[String]]) -> String {
        let columns = rows.map(\.count).max() ?? 0
        var body = "<table class=\"csv\">"
        for (index, row) in rows.enumerated() {
            let tag = index == 0 ? "th" : "td"
            body += "<tr>"
            for column in 0..<columns {
                body += "<\(tag) dir=\"auto\">\(column < row.count ? escape(row[column]) : "")</\(tag)>"
            }
            body += "</tr>"
        }
        return page(body + "</table>")
    }

    static func styledChapter(_ data: Data) -> Data {
        var html = decode(data)
        guard let range = html.range(of: "</head", options: .caseInsensitive) else { return data }
        html.insert(contentsOf: chapterStyle, at: range.lowerBound)
        return Data(html.utf8)
    }

    static func escape(_ value: String) -> String {
        value.replacingOccurrences(of: "&", with: "&amp;")
            .replacingOccurrences(of: "<", with: "&lt;")
            .replacingOccurrences(of: ">", with: "&gt;")
            .replacingOccurrences(of: "\"", with: "&quot;")
    }

    private static func page(_ body: String) -> String {
        "<!DOCTYPE html><html><head><meta charset=\"utf-8\">"
            + "<meta name=\"viewport\" content=\"width=device-width, initial-scale=1\">"
            + "<style>\(pageStyle)</style></head><body dir=\"auto\">\(body)</body></html>"
    }

    private static func detectDelimiter(_ scalars: [Unicode.Scalar]) -> Unicode.Scalar {
        let candidates: [Unicode.Scalar] = [",", ";", "\t", "|"]
        var counts = [0, 0, 0, 0]
        var isQuoted = false
        for scalar in scalars {
            if scalar == "\"" { isQuoted.toggle() }
            if isQuoted { continue }
            if scalar == "\n" || scalar == "\r" { break }
            if let index = candidates.firstIndex(of: scalar) { counts[index] += 1 }
        }
        let best = counts.max() ?? 0
        return candidates[counts.firstIndex(of: best) ?? 0]
    }

    private static func completeUTF8Prefix(_ data: Data, count: Int) -> Data {
        let bytes = [UInt8](data.prefix(count))
        var end = bytes.count
        while end > 0, bytes.count - end < 3, bytes[end - 1] & 0xC0 == 0x80 { end -= 1 }
        if end > 0, bytes[end - 1] & 0xC0 == 0xC0 { return Data(bytes[..<(end - 1)]) }
        return Data(bytes)
    }
}
