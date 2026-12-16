import SwiftUI
import UIKit

/// A Markdown text editor with the same formatting buttons as the Voices composer: bold, italic,
/// heading, bulleted and numbered lists, quote and link. Lists continue on Enter as in Voices.
struct MarkdownFormattingEditor: View {
    @Binding var text: String
    var minHeight: CGFloat = 120
    @State private var selectedRange = NSRange(location: 0, length: 0)
    @State private var isShowingLinkSheet = false
    @State private var linkTitleInput = ""
    @State private var linkURLInput = ""

    var body: some View {
        VStack(alignment: .leading, spacing: 8) {
            MarkdownEditorTextView(
                text: $text,
                selectedRange: $selectedRange,
                onAutoListInsertion: insertListMarker,
                onAutoListExit: exitList
            )
            .frame(minHeight: minHeight)
            .padding(8)
            .overlay(RoundedRectangle(cornerRadius: 8).stroke(Color.gray.opacity(0.2), lineWidth: 1))

            HStack(spacing: 15) {
                formatButton("ic_format_bold_24") { wrapSelection(prefix: "**", suffix: "**") }
                formatButton("ic_format_italic_24") { wrapSelection(prefix: "*", suffix: "*") }
                formatButton("ic_format_heading_24") { cycleHeading() }
                formatButton("ic_format_list_bulleted_24") { prefixLines { _, line in "- " + Self.stripListPrefix(line) } }
                formatButton("ic_format_list_numbered_24") { numberLines() }
                formatButton("ic_format_quote_24") { prefixLines { _, line in "> " + Self.stripQuotePrefix(line) } }
                formatButton("ic_insert_link_24") { presentLinkSheet() }
                Spacer()
            }
            .frame(height: 40)
        }
        .sheet(isPresented: $isShowingLinkSheet) { linkSheet }
    }

    private func formatButton(_ icon: String, action: @escaping () -> Void) -> some View {
        Button(action: action) {
            Image(icon)
                .resizable()
                .renderingMode(.template)
                .scaledToFit()
                .frame(width: 24, height: 24)
                .foregroundColor(.primary)
        }
        // Several buttons share a Form row; borderless keeps each tap on its own button.
        .buttonStyle(.borderless)
    }

    private var linkSheet: some View {
        NavigationStack {
            Form {
                Section {
                    TextField("Texto del enlace", text: $linkTitleInput)
                    TextField("https://ejemplo.com", text: $linkURLInput)
                        .keyboardType(.URL)
                        .textInputAutocapitalization(.never)
                        .autocorrectionDisabled(true)
                } header: {
                    Text("Insertar enlace")
                }
            }
            .navigationTitle("Agregar URL")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .cancellationAction) {
                    Button("Cancelar") { isShowingLinkSheet = false }
                }
                ToolbarItem(placement: .confirmationAction) {
                    Button("Agregar") { applyLink() }
                        .disabled(linkURLInput.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty)
                }
            }
        }
    }

    // MARK: Formatting (same behavior as the Voices composer)

    private func safeSelection(in nsText: NSString) -> NSRange {
        let location = min(max(selectedRange.location, 0), nsText.length)
        let length = min(max(selectedRange.length, 0), nsText.length - location)
        return NSRange(location: location, length: length)
    }

    private func wrapSelection(prefix: String, suffix: String) {
        let nsText = text as NSString
        let range = safeSelection(in: nsText)
        if range.length > 0 {
            let replacement = prefix + nsText.substring(with: range) + suffix
            text = nsText.replacingCharacters(in: range, with: replacement)
            selectedRange = NSRange(location: range.location + (replacement as NSString).length, length: 0)
        } else {
            text = nsText.replacingCharacters(in: range, with: prefix + suffix)
            selectedRange = NSRange(location: range.location + (prefix as NSString).length, length: 0)
        }
    }

    private func cycleHeading() {
        let nsText = text as NSString
        let location = safeSelection(in: nsText).location
        let lineRange = nsText.lineRange(for: NSRange(location: location, length: 0))
        let line = nsText.substring(with: lineRange)
        let current = ["### ", "## ", "# "].first { line.hasPrefix($0) } ?? ""
        let next: String
        switch current {
        case "": next = "# "
        case "# ": next = "## "
        default: next = "### "
        }
        text = nsText.replacingCharacters(in: lineRange, with: next + String(line.dropFirst(current.count)))
        let newLocation = min(max(0, location + next.count - current.count), (text as NSString).length)
        selectedRange = NSRange(location: newLocation, length: 0)
    }

    /// The whole lines touched by the selection.
    private func selectedLines(in nsText: NSString) -> NSRange {
        let range = safeSelection(in: nsText)
        let start = nsText.lineRange(for: NSRange(location: range.location, length: 0))
        let endReference = range.length > 0 ? range.location + range.length - 1 : range.location
        let end = nsText.lineRange(for: NSRange(location: min(endReference, nsText.length), length: 0))
        return NSRange(location: start.location, length: end.location + end.length - start.location)
    }

    private func prefixLines(_ transform: (Int, String) -> String) {
        let nsText = text as NSString
        let linesRange = selectedLines(in: nsText)
        let block = nsText.substring(with: linesRange)
        let trailingNewline = block.hasSuffix("\n")
        var lines = block.components(separatedBy: "\n")
        if trailingNewline, lines.last == "" { lines.removeLast() }
        let joined = lines.enumerated().map { transform($0.offset, $0.element) }.joined(separator: "\n")
        text = nsText.replacingCharacters(in: linesRange, with: joined + (trailingNewline ? "\n" : ""))
        selectedRange = NSRange(location: linesRange.location + (joined as NSString).length, length: 0)
    }

    private func numberLines() {
        let nsText = text as NSString
        let linesRange = selectedLines(in: nsText)
        var start = 1
        if linesRange.location > 0 {
            let previous = nsText.substring(with: nsText.lineRange(for: NSRange(location: linesRange.location - 1, length: 0)))
                .trimmingCharacters(in: .whitespacesAndNewlines)
            if let match = previous.range(of: #"^\d+(?=\.\s)"#, options: .regularExpression), let number = Int(previous[match]) {
                start = number + 1
            }
        }
        prefixLines { index, line in "\(start + index). " + Self.stripListPrefix(line) }
    }

    private static func stripListPrefix(_ line: String) -> String {
        if line.hasPrefix("- ") || line.hasPrefix("* ") { return String(line.dropFirst(2)) }
        if let match = line.range(of: #"^\d+\.\s"#, options: .regularExpression) { return String(line[match.upperBound...]) }
        return line
    }

    private static func stripQuotePrefix(_ line: String) -> String {
        if line.hasPrefix("> ") { return String(line.dropFirst(2)) }
        if line.hasPrefix(">") { return String(line.dropFirst()) }
        return line
    }

    private func presentLinkSheet() {
        let nsText = text as NSString
        let range = safeSelection(in: nsText)
        linkTitleInput = range.length > 0 ? nsText.substring(with: range) : ""
        linkURLInput = ""
        isShowingLinkSheet = true
    }

    private func applyLink() {
        let url = linkURLInput.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !url.isEmpty else { return }
        let nsText = text as NSString
        let range = safeSelection(in: nsText)
        let selected = range.length > 0 ? nsText.substring(with: range) : ""
        let title = linkTitleInput.trimmingCharacters(in: .whitespacesAndNewlines)
        let replacement = "[\(title.isEmpty ? (selected.isEmpty ? url : selected) : title)](\(url))"
        text = nsText.replacingCharacters(in: range, with: replacement)
        selectedRange = NSRange(location: range.location + (replacement as NSString).length, length: 0)
        isShowingLinkSheet = false
    }

    // MARK: Lists continue on Enter

    private func insertListMarker(_ prefix: String, at location: Int) {
        let nsText = text as NSString
        let safe = min(max(location, 0), nsText.length)
        let insertion = "\n\(prefix)"
        text = nsText.replacingCharacters(in: NSRange(location: safe, length: 0), with: insertion)
        selectedRange = NSRange(location: safe + (insertion as NSString).length, length: 0)
    }

    private func exitList(_ lineRange: NSRange) {
        let nsText = text as NSString
        let location = min(max(lineRange.location, 0), nsText.length)
        let range = NSRange(location: location, length: min(max(lineRange.length, 0), nsText.length - location))
        let line = nsText.substring(with: range).replacingOccurrences(of: "\n", with: "")
        let trimmed = line.trimmingCharacters(in: .whitespaces)
        guard trimmed == "-" || trimmed == "*" || trimmed.range(of: #"^\d+\.$"#, options: .regularExpression) != nil,
              let marker = line.range(of: trimmed) else { return }
        var markerRange = NSRange(marker, in: line)
        if markerRange.location + markerRange.length < (line as NSString).length { markerRange.length += 1 }
        let absolute = NSRange(location: range.location + markerRange.location, length: markerRange.length)
        text = nsText.replacingCharacters(in: absolute, with: "")
        selectedRange = NSRange(location: absolute.location, length: 0)
    }
}
