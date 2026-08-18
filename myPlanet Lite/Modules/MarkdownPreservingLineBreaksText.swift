import SwiftUI
import UIKit
import PhotosUI
import Network
import Combine

struct MarkdownPreservingLineBreaksText: View {
    let text: String
    let font: Font
    let color: Color

    private var lines: [String] {
        text.replacingOccurrences(of: "\r\n", with: "\n")
            .replacingOccurrences(of: "\r", with: "\n")
            .split(separator: "\n", omittingEmptySubsequences: false)
            .map(String.init)
    }

    var body: some View {
        VStack(alignment: .leading, spacing: 4) {
            ForEach(Array(lines.enumerated()), id: \.offset) { _, line in
                if line.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty {
                    Spacer()
                        .frame(height: 6)
                } else {
                    markdownLine(line)
                }
            }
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
}
