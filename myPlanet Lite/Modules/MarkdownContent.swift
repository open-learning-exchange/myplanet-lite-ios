import Foundation

nonisolated struct MarkdownContent: Sendable {
    nonisolated enum Block: Sendable {
        case blank
        case heading(level: Int, text: AttributedString)
        case bullet(AttributedString)
        case numbered(marker: String, text: AttributedString)
        case quote(AttributedString)
        case paragraph(AttributedString)
        case table([[AttributedString]])
    }

    let blocks: [Block]

    init(text: String) {
        let lines = text.replacingOccurrences(of: "\r\n", with: "\n")
            .replacingOccurrences(of: "\r", with: "\n")
            .split(separator: "\n", omittingEmptySubsequences: false)
            .map(String.init)
        var result: [Block] = []
        var index = 0
        while index < lines.count {
            if index + 1 < lines.count,
               let header = Self.tableCells(from: lines[index]),
               Self.isTableSeparator(lines[index + 1], columnCount: header.count) {
                var rows = [header]
                index += 2
                while index < lines.count, let row = Self.tableCells(from: lines[index]) {
                    rows.append(Self.normalized(row, count: header.count))
                    index += 1
                }
                result.append(.table(rows.map { $0.map { VoiceUIHelper.markdownText(from: $0) } }))
            } else {
                result.append(Self.block(from: lines[index]))
                index += 1
            }
        }
        blocks = result
    }

    private static func block(from line: String) -> Block {
        let trimmed = line.trimmingCharacters(in: .whitespaces)
        if trimmed.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty { return .blank }
        if let heading = headingContent(from: trimmed) {
            return .heading(level: heading.level, text: VoiceUIHelper.markdownText(from: heading.text))
        }
        if let item = unorderedListContent(from: trimmed) {
            return .bullet(VoiceUIHelper.markdownText(from: item))
        }
        if let item = orderedListContent(from: trimmed) {
            return .numbered(marker: item.marker, text: VoiceUIHelper.markdownText(from: item.text))
        }
        if trimmed.hasPrefix(">") {
            let quote = String(trimmed.dropFirst()).trimmingCharacters(in: .whitespaces)
            return .quote(VoiceUIHelper.markdownText(from: quote))
        }
        return .paragraph(VoiceUIHelper.markdownText(from: line))
    }

    private static func headingContent(from line: String) -> (level: Int, text: String)? {
        let markerCount = line.prefix(while: { $0 == "#" }).count
        guard (1...6).contains(markerCount),
              line.dropFirst(markerCount).first == " " else {
            return nil
        }
        return (markerCount, String(line.dropFirst(markerCount + 1)))
    }

    private static func unorderedListContent(from line: String) -> String? {
        for marker in ["- ", "* ", "+ "] where line.hasPrefix(marker) {
            return String(line.dropFirst(marker.count))
        }
        return nil
    }

    private static func orderedListContent(from line: String) -> (marker: String, text: String)? {
        guard let separator = line.firstIndex(of: "."),
              separator != line.startIndex,
              line[..<separator].allSatisfy(\.isNumber) else {
            return nil
        }
        let textStart = line.index(after: separator)
        guard textStart < line.endIndex, line[textStart] == " " else {
            return nil
        }
        return (String(line[...separator]), String(line[line.index(after: textStart)...]))
    }

    private static func tableCells(from line: String) -> [String]? {
        let trimmed = line.trimmingCharacters(in: .whitespaces)
        guard trimmed.contains("|") else { return nil }
        let content = trimmed.trimmingCharacters(in: CharacterSet(charactersIn: "|"))
        let cells = content.split(separator: "|", omittingEmptySubsequences: false)
            .map { $0.trimmingCharacters(in: .whitespaces) }
        return cells.count >= 2 ? cells : nil
    }

    private static func isTableSeparator(_ line: String, columnCount: Int) -> Bool {
        guard let cells = tableCells(from: line), cells.count == columnCount else { return false }
        return cells.allSatisfy { cell in
            cell.range(of: #"^:?-{3,}:?$"#, options: .regularExpression) != nil
        }
    }

    private static func normalized(_ cells: [String], count: Int) -> [String] {
        if cells.count == count { return cells }
        if cells.count > count { return Array(cells.prefix(count)) }
        return cells + Array(repeating: "", count: count - cells.count)
    }
}
