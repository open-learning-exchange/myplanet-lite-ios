import SwiftUI

struct VoiceMarkdownPreview: View {
    let markdown: String

    var body: some View {
        VStack(alignment: .leading, spacing: 6) {
            ForEach(Array(markdown.components(separatedBy: "\n").enumerated()), id: \.offset) { _, line in
                lineView(line)
            }
        }
        .frame(maxWidth: .infinity, alignment: .leading)
    }

    @ViewBuilder
    private func lineView(_ rawLine: String) -> some View {
        let line = rawLine.trimmingCharacters(in: .whitespaces)
        if line.isEmpty {
            Color.clear.frame(height: 5)
        } else if line.hasPrefix("### ") {
            markdownText(String(line.dropFirst(4))).font(.subheadline).fontWeight(.semibold)
        } else if line.hasPrefix("## ") {
            markdownText(String(line.dropFirst(3))).font(.headline)
        } else if line.hasPrefix("# ") {
            markdownText(String(line.dropFirst(2))).font(.title3).fontWeight(.bold)
        } else if line.hasPrefix("- ") || line.hasPrefix("* ") {
            HStack(alignment: .top, spacing: 8) {
                Text("•")
                markdownText(String(line.dropFirst(2)))
            }
        } else if let match = line.range(of: #"^(\d+)\.\s"#, options: .regularExpression) {
            let prefix = String(line[match])
            let number = prefix.replacingOccurrences(of: ".", with: "")
                .trimmingCharacters(in: .whitespaces)
            HStack(alignment: .top, spacing: 8) {
                Text("\(number).")
                markdownText(String(line[match.upperBound...]))
            }
        } else if line.hasPrefix("> ") {
            HStack(alignment: .top, spacing: 10) {
                Rectangle().fill(Color.gray.opacity(0.5)).frame(width: 3)
                markdownText(String(line.dropFirst(2))).italic()
            }
        } else {
            markdownText(line)
        }
    }

    private func markdownText(_ text: String) -> some View {
        Text(VoiceUIHelper.markdownText(from: text))
            .frame(maxWidth: .infinity, alignment: .leading)
    }
}
