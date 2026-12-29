import SwiftUI

struct MarkdownPreservingLineBreaksText: View {
    private let content: MarkdownContent
    private let font: Font
    private let color: Color
    private let isLazy: Bool

    init(text: String, font: Font, color: Color) {
        self.init(content: MarkdownContent(text: text), font: font, color: color)
    }

    init(content: MarkdownContent, font: Font, color: Color, isLazy: Bool = false) {
        self.content = content
        self.font = font
        self.color = color
        self.isLazy = isLazy
    }

    var body: some View {
        if isLazy {
            LazyVStack(alignment: .leading, spacing: 4) { blockViews }
        } else {
            VStack(alignment: .leading, spacing: 4) { blockViews }
                .fixedSize(horizontal: false, vertical: true)
        }
    }

    private var blockViews: some View {
        ForEach(content.blocks.indices, id: \.self) { index in
            blockView(content.blocks[index])
        }
    }

    @ViewBuilder
    private func blockView(_ block: MarkdownContent.Block) -> some View {
        switch block {
        case .blank:
            Spacer().frame(height: 6)
        case .heading(let level, let text):
            Text(text)
                .font(level == 1 ? .headline : font.weight(.semibold))
                .foregroundColor(color)
                .padding(.top, level == 1 ? 4 : 2)
        case .bullet(let text):
            HStack(alignment: .firstTextBaseline, spacing: 7) {
                Text("•")
                Text(text)
            }
            .font(font)
            .foregroundColor(color)
            .padding(.leading, 4)
        case .numbered(let marker, let text):
            HStack(alignment: .firstTextBaseline, spacing: 7) {
                Text(marker)
                    .fontWeight(.semibold)
                Text(text)
            }
            .font(font)
            .foregroundColor(color)
            .padding(.leading, 4)
        case .quote(let text):
            HStack(alignment: .top, spacing: 8) {
                Rectangle()
                    .fill(color.opacity(0.35))
                    .frame(width: 3)
                Text(text)
                    .italic()
            }
            .font(font)
            .foregroundColor(color)
            .padding(.vertical, 2)
            .fixedSize(horizontal: false, vertical: true)
        case .paragraph(let text):
            Text(text)
                .font(font)
                .foregroundColor(color)
        case .table(let rows):
            markdownTable(rows)
        }
    }

    private func markdownTable(_ rows: [[AttributedString]]) -> some View {
        ScrollView(.horizontal, showsIndicators: true) {
            VStack(spacing: 0) {
                ForEach(Array(rows.enumerated()), id: \.offset) { rowIndex, row in
                    HStack(spacing: 0) {
                        ForEach(Array(row.enumerated()), id: \.offset) { _, cell in
                            Text(cell)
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
}
