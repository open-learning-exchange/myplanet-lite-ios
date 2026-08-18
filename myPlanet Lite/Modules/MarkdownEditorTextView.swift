import SwiftUI
import UIKit
import PhotosUI
import Network
import Combine

struct MarkdownEditorTextView: UIViewRepresentable {
    @Binding var text: String
    @Binding var selectedRange: NSRange
    var onAutoListInsertion: (String, Int) -> Void
    var onAutoListExit: (NSRange) -> Void

    func makeUIView(context: Context) -> UITextView {
        let textView = UITextView()
        textView.delegate = context.coordinator
        textView.font = UIFont.preferredFont(forTextStyle: .body)
        textView.backgroundColor = .clear
        textView.autocapitalizationType = .sentences
        textView.autocorrectionType = .yes
        return textView
    }

    func updateUIView(_ uiView: UITextView, context: Context) {
        if uiView.text != text {
            uiView.text = text
        }

        let safeLocation = min(max(selectedRange.location, 0), uiView.text.count)
        let safeLength = min(max(selectedRange.length, 0), uiView.text.count - safeLocation)
        let safeRange = NSRange(location: safeLocation, length: safeLength)

        if uiView.selectedRange != safeRange {
            uiView.selectedRange = safeRange
        }
    }

    func makeCoordinator() -> Coordinator {
        Coordinator(self)
    }

    final class Coordinator: NSObject, UITextViewDelegate {
        private let parent: MarkdownEditorTextView

        init(_ parent: MarkdownEditorTextView) {
            self.parent = parent
        }

        func textView(_ textView: UITextView, shouldChangeTextIn range: NSRange, replacementText replacement: String) -> Bool {
            guard replacement == "\n" else {
                return true
            }

            let nsText = textView.text as NSString
            let safeLocation = min(max(range.location, 0), nsText.length)
            let lineRange = nsText.lineRange(for: NSRange(location: safeLocation, length: 0))
            let lineText = nsText.substring(with: lineRange).trimmingCharacters(in: .whitespacesAndNewlines)

            if lineText == "-" || lineText == "*" || lineText.range(of: #"^\d+\.$"#, options: .regularExpression) != nil {
                parent.onAutoListExit(lineRange)
                return false
            }

            if lineText.hasPrefix("- ") || lineText.hasPrefix("* ") {
                let marker = lineText.hasPrefix("* ") ? "* " : "- "
                parent.onAutoListInsertion(marker, safeLocation)
                return false
            }

            if let match = lineText.range(of: #"^(\d+)\.\s"#, options: .regularExpression) {
                let prefix = String(lineText[match]).replacingOccurrences(of: ".", with: "").trimmingCharacters(in: .whitespaces)
                if let currentNumber = Int(prefix) {
                    parent.onAutoListInsertion("\(currentNumber + 1). ", safeLocation)
                    return false
                }
            }

            return true
        }


        func textViewDidChange(_ textView: UITextView) {
            parent.text = textView.text
        }

        func textViewDidChangeSelection(_ textView: UITextView) {
            parent.selectedRange = textView.selectedRange
        }
    }
}
