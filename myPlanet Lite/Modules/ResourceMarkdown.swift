import Foundation

nonisolated enum ResourceMarkdown {
    static func html(from text: String) -> String {
        let normalized = text.replacingOccurrences(of: "\r\n", with: "\n").replacingOccurrences(of: "\r", with: "\n")
        return render(normalized.components(separatedBy: "\n"))
    }

    private static func render(_ lines: [String]) -> String {
        var output = ""
        var index = 0
        while index < lines.count {
            let trimmed = lines[index].trimmingCharacters(in: .whitespaces)
            if trimmed.isEmpty {
                index += 1
            } else if let fence = fenceMarker(trimmed) {
                index += 1
                var code: [String] = []
                while index < lines.count, !lines[index].trimmingCharacters(in: .whitespaces).hasPrefix(fence) {
                    code.append(lines[index])
                    index += 1
                }
                index += 1
                output += "<pre><code>\(ResourceDocumentContent.escape(code.joined(separator: "\n")))</code></pre>"
            } else if let level = headingLevel(trimmed) {
                let title = String(trimmed.dropFirst(level)).trimmingCharacters(in: CharacterSet(charactersIn: " #"))
                output += "<h\(level)>\(inline(title))</h\(level)>"
                index += 1
            } else if isRule(trimmed) {
                output += "<hr>"
                index += 1
            } else if trimmed.hasPrefix(">") {
                var quote: [String] = []
                while index < lines.count {
                    let line = lines[index].trimmingCharacters(in: .whitespaces)
                    guard line.hasPrefix(">") else { break }
                    let content = String(line.dropFirst())
                    quote.append(content.hasPrefix(" ") ? String(content.dropFirst()) : content)
                    index += 1
                }
                output += "<blockquote>\(render(quote))</blockquote>"
            } else if listMarker(lines[index]) != nil {
                output += renderList(lines, from: &index)
            } else if index + 1 < lines.count, trimmed.contains("|"), isTableDivider(lines[index + 1]) {
                output += renderTable(lines, from: &index)
            } else {
                output += "<p>\(renderParagraph(lines, from: &index))</p>"
            }
        }
        return output
    }

    private static func renderParagraph(_ lines: [String], from index: inout Int) -> String {
        var paragraph = [lines[index]]
        index += 1
        while index < lines.count, !startsBlock(lines[index]) {
            paragraph.append(lines[index])
            index += 1
        }
        let last = paragraph.count - 1
        return paragraph.enumerated().map { position, line in
            let hasBreak = position < last && (line.hasSuffix("  ") || line.hasSuffix("\\"))
            let content = hasBreak && line.hasSuffix("\\") ? String(line.dropLast()) : line
            return inline(content.trimmingCharacters(in: .whitespaces)) + (hasBreak ? "<br>" : "")
        }.joined(separator: "\n")
    }

    private static func renderList(_ lines: [String], from index: inout Int) -> String {
        guard let first = listMarker(lines[index]) else { return "" }
        var items: [[String]] = []
        while index < lines.count {
            let line = lines[index]
            if let marker = listMarker(line), marker.indent <= first.indent + 1 {
                guard marker.isOrdered == first.isOrdered else { break }
                items.append([marker.content])
            } else if line.trimmingCharacters(in: .whitespaces).isEmpty {
                guard index + 1 < lines.count, indent(of: lines[index + 1]) > first.indent || listMarker(lines[index + 1]) != nil else { break }
                items[items.count - 1].append("")
            } else if indent(of: line) > first.indent {
                let removed = min(indent(of: line), first.width)
                items[items.count - 1].append(String(line.dropFirst(removed)))
            } else if startsBlock(line) || items[items.count - 1].last == "" {
                break
            } else {
                items[items.count - 1].append(line)
            }
            index += 1
        }
        let tag = first.isOrdered ? "ol" : "ul"
        let start = first.isOrdered && first.number != 1 ? " start=\"\(first.number)\"" : ""
        return "<\(tag)\(start)>" + items.map { "<li>\(tight(render($0)))</li>" }.joined() + "</\(tag)>"
    }

    private static func renderTable(_ lines: [String], from index: inout Int) -> String {
        let header = cells(lines[index])
        var output = "<table><tr>" + header.map { "<th>\(inline($0))</th>" }.joined() + "</tr>"
        index += 2
        while index < lines.count, lines[index].contains("|") {
            let row = cells(lines[index])
            output += "<tr>" + header.indices.map { "<td>\($0 < row.count ? inline(row[$0]) : "")</td>" }.joined() + "</tr>"
            index += 1
        }
        return output + "</table>"
    }

    private static func tight(_ html: String) -> String {
        guard html.hasPrefix("<p>"), let end = html.range(of: "</p>") else { return html }
        return String(html[html.index(html.startIndex, offsetBy: 3)..<end.lowerBound]) + String(html[end.upperBound...])
    }

    private static func startsBlock(_ line: String) -> Bool {
        let trimmed = line.trimmingCharacters(in: .whitespaces)
        return trimmed.isEmpty || trimmed.hasPrefix(">") || fenceMarker(trimmed) != nil || headingLevel(trimmed) != nil
            || isRule(trimmed) || listMarker(line) != nil
    }

    private static func fenceMarker(_ line: String) -> String? {
        ["```", "~~~"].first { line.hasPrefix($0) }
    }

    private static func headingLevel(_ line: String) -> Int? {
        let count = line.prefix { $0 == "#" }.count
        guard (1...6).contains(count) else { return nil }
        let rest = line.dropFirst(count)
        return rest.isEmpty || rest.hasPrefix(" ") ? count : nil
    }

    private static func isRule(_ line: String) -> Bool {
        line.range(of: #"^([-*_])(\s*\1){2,}$"#, options: .regularExpression) != nil
    }

    private static func isTableDivider(_ line: String) -> Bool {
        line.contains("-") && line.contains("|")
            && line.range(of: #"^\s*\|?\s*:?-+:?\s*(\|\s*:?-+:?\s*)*\|?\s*$"#, options: .regularExpression) != nil
    }

    private static func cells(_ line: String) -> [String] {
        var content = line.trimmingCharacters(in: .whitespaces)
        if content.hasPrefix("|") { content.removeFirst() }
        if content.hasSuffix("|") { content.removeLast() }
        return content.components(separatedBy: "|").map { $0.trimmingCharacters(in: .whitespaces) }
    }

    private static func indent(of line: String) -> Int {
        line.prefix { $0 == " " || $0 == "\t" }.count
    }

    private static func listMarker(_ line: String) -> (indent: Int, width: Int, isOrdered: Bool, number: Int, content: String)? {
        guard let range = line.range(of: #"^\s*([-*+]|\d{1,9}[.)])\s+"#, options: .regularExpression),
              !isRule(line.trimmingCharacters(in: .whitespaces)) else { return nil }
        let marker = line[range].trimmingCharacters(in: .whitespaces)
        let number = Int(marker.dropLast())
        return (indent(of: line), line[range].count, number != nil, number ?? 0, String(line[range.upperBound...]))
    }

    private static func inline(_ text: String) -> String {
        var result = ResourceDocumentContent.escape(text)
        var protected: [String] = []
        protect(#"`([^`]+)`"#, in: &result, storage: &protected) { "<code>\($0[1])</code>" }
        protect(#"!\[([^\]]*)\]\(([^)\s]+)(?:\s+[^)]*)?\)"#, in: &result, storage: &protected) {
            "<img alt=\"\($0[1])\" src=\"\($0[2])\">"
        }
        protect(#"\[([^\]]+)\]\(([^)\s]+)(?:\s+[^)]*)?\)"#, in: &result, storage: &protected) {
            "<a href=\"\($0[2])\">\(emphasis($0[1]))</a>"
        }
        protect(#"&lt;(https?://[^\s&]+)&gt;"#, in: &result, storage: &protected) { "<a href=\"\($0[1])\">\($0[1])</a>" }
        result = emphasis(result)
        for index in protected.indices.reversed() {
            result = result.replacingOccurrences(of: placeholder(index), with: protected[index])
        }
        return result
    }

    private static func emphasis(_ text: String) -> String {
        let rules = [
            (#"\*\*(.+?)\*\*"#, "<strong>$1</strong>"),
            (#"(?<!\w)__(.+?)__(?!\w)"#, "<strong>$1</strong>"),
            (#"\*(\S(?:.*?\S)?)\*"#, "<em>$1</em>"),
            (#"(?<!\w)_(\S(?:.*?\S)?)_(?!\w)"#, "<em>$1</em>"),
            (#"~~(.+?)~~"#, "<del>$1</del>")
        ]
        return rules.reduce(text) { value, rule in
            value.replacingOccurrences(of: rule.0, with: rule.1, options: .regularExpression)
        }
    }

    private static func placeholder(_ index: Int) -> String { "\u{E000}\(index)\u{E001}" }

    private static func protect(_ pattern: String, in text: inout String, storage: inout [String],
                                render: ([String]) -> String) {
        guard let expression = try? NSRegularExpression(pattern: pattern) else { return }
        let source = text as NSString
        let matches = expression.matches(in: text, range: NSRange(location: 0, length: source.length))
        let updated = NSMutableString(string: text)
        for match in matches.reversed() {
            let groups = (0..<match.numberOfRanges).map { group -> String in
                let range = match.range(at: group)
                return range.location == NSNotFound ? "" : source.substring(with: range)
            }
            updated.replaceCharacters(in: match.range, with: placeholder(storage.count))
            storage.append(render(groups))
        }
        text = updated as String
    }
}
