import SwiftUI
import UIKit
import PhotosUI
import Network
import Combine

struct MarkdownPreservingLineBreaksText: View {
    let text: String
    let font: Font
    let color: Color

    private enum Block {
        case line(String)
        case table([[String]])
    }

    private var lines: [String] {
        text.replacingOccurrences(of: "\r\n", with: "\n")
            .replacingOccurrences(of: "\r", with: "\n")
            .split(separator: "\n", omittingEmptySubsequences: false)
            .map(String.init)
    }

    private var blocks: [Block] {
        var result: [Block] = []
        var index = 0
        while index < lines.count {
            if index + 1 < lines.count,
               let header = tableCells(from: lines[index]),
               isTableSeparator(lines[index + 1], columnCount: header.count) {
                var rows = [header]
                index += 2
                while index < lines.count, let row = tableCells(from: lines[index]) {
                    rows.append(normalized(row, count: header.count))
                    index += 1
                }
                result.append(.table(rows))
            } else {
                result.append(.line(lines[index]))
                index += 1
            }
        }
        return result
    }

    var body: some View {
        VStack(alignment: .leading, spacing: 4) {
            ForEach(Array(blocks.enumerated()), id: \.offset) { _, block in
                switch block {
                case .line(let line):
                    if line.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty {
                        Spacer().frame(height: 6)
                    } else {
                        markdownLine(line)
                    }
                case .table(let rows):
                    markdownTable(rows)
                }
            }
        }
        .fixedSize(horizontal: false, vertical: true)
    }

    private func markdownTable(_ rows: [[String]]) -> some View {
        ScrollView(.horizontal, showsIndicators: true) {
            VStack(spacing: 0) {
                ForEach(Array(rows.enumerated()), id: \.offset) { rowIndex, row in
                    HStack(spacing: 0) {
                        ForEach(Array(row.enumerated()), id: \.offset) { _, cell in
                            Text(VoiceUIHelper.markdownText(from: cell))
                                .font(rowIndex == 0 ? font.weight(.semibold) : font)
                                .foregroundColor(color)
                                .frame(minWidth: 120, maxWidth: 220, alignment: .leading)
                                .padding(.horizontal, 10)
                                .padding(.vertical, 8)
                                .overlay(Rectangle().stroke(color.opacity(0.22), lineWidth: 0.5))
                        }
                    }
                    .background(rowIndex == 0 ? color.opacity(0.09) : Color.clear)
                }
            }
            .padding(.vertical, 4)
        }
        .fixedSize(horizontal: false, vertical: true)
    }

    @ViewBuilder
    private func markdownLine(_ line: String) -> some View {
        let trimmed = line.trimmingCharacters(in: .whitespaces)

        if let heading = headingContent(from: trimmed) {
            Text(VoiceUIHelper.markdownText(from: heading.text))
                .font(heading.level == 1 ? .headline : font.weight(.semibold))
                .foregroundColor(color)
                .padding(.top, heading.level == 1 ? 4 : 2)
        } else if let item = unorderedListContent(from: trimmed) {
            HStack(alignment: .firstTextBaseline, spacing: 7) {
                Text("•")
                Text(VoiceUIHelper.markdownText(from: item))
            }
            .font(font)
            .foregroundColor(color)
            .padding(.leading, 4)
        } else if let item = orderedListContent(from: trimmed) {
            HStack(alignment: .firstTextBaseline, spacing: 7) {
                Text(item.marker)
                    .fontWeight(.semibold)
                Text(VoiceUIHelper.markdownText(from: item.text))
            }
            .font(font)
            .foregroundColor(color)
            .padding(.leading, 4)
        } else if trimmed.hasPrefix(">") {
            HStack(alignment: .top, spacing: 8) {
                Rectangle()
                    .fill(color.opacity(0.35))
                    .frame(width: 3)
                Text(VoiceUIHelper.markdownText(from: String(trimmed.dropFirst()).trimmingCharacters(in: .whitespaces)))
                    .italic()
            }
            .font(font)
            .foregroundColor(color)
            .padding(.vertical, 2)
        } else {
            Text(VoiceUIHelper.markdownText(from: line))
                .font(font)
                .foregroundColor(color)
        }
    }

    private func headingContent(from line: String) -> (level: Int, text: String)? {
        let markerCount = line.prefix(while: { $0 == "#" }).count
        guard (1...6).contains(markerCount),
              line.dropFirst(markerCount).first == " " else {
            return nil
        }
        return (markerCount, String(line.dropFirst(markerCount + 1)))
    }

    private func unorderedListContent(from line: String) -> String? {
        for marker in ["- ", "* ", "+ "] where line.hasPrefix(marker) {
            return String(line.dropFirst(marker.count))
        }
        return nil
    }

    private func orderedListContent(from line: String) -> (marker: String, text: String)? {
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

    private func tableCells(from line: String) -> [String]? {
        let trimmed = line.trimmingCharacters(in: .whitespaces)
        guard trimmed.contains("|") else { return nil }
        let content = trimmed.trimmingCharacters(in: CharacterSet(charactersIn: "|"))
        let cells = content.split(separator: "|", omittingEmptySubsequences: false)
            .map { $0.trimmingCharacters(in: .whitespaces) }
        return cells.count >= 2 ? cells : nil
    }

    private func isTableSeparator(_ line: String, columnCount: Int) -> Bool {
        guard let cells = tableCells(from: line), cells.count == columnCount else { return false }
        return cells.allSatisfy { cell in
            cell.range(of: #"^:?-{3,}:?$"#, options: .regularExpression) != nil
        }
    }

    private func normalized(_ cells: [String], count: Int) -> [String] {
        if cells.count == count { return cells }
        if cells.count > count { return Array(cells.prefix(count)) }
        return cells + Array(repeating: "", count: count - cells.count)
    }
}
