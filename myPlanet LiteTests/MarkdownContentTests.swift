import Foundation
import XCTest
@testable import myPlanet_Lite

@MainActor
final class MarkdownContentTests: XCTestCase {
    private func summary(_ text: String) -> [String] {
        MarkdownContent(text: text).blocks.map { block in
            switch block {
            case .blank: return "blank"
            case .heading(let level, let text): return "h\(level):\(String(text.characters))"
            case .bullet(let text): return "bullet:\(String(text.characters))"
            case .numbered(let marker, let text): return "\(marker)\(String(text.characters))"
            case .quote(let text): return "quote:\(String(text.characters))"
            case .paragraph(let text): return "text:\(String(text.characters))"
            case .table(let rows): return "table:\(rows.count)x\(rows.first?.count ?? 0)"
            }
        }
    }

    func testParsesBlocks() {
        XCTAssertEqual(
            summary("# Title\r\n\r\nHello\n- one\n2. two\n> note\n| a | b |\n|---|---|\n| 1 |  2 |\nEnd"),
            ["h1:Title", "blank", "text:Hello", "bullet:one", "2.two", "quote:note", "table:2x2", "text:End"]
        )
    }

    func testParsesLongTextQuickly() {
        let text = Array(repeating: "A line of course content with some words", count: 5000).joined(separator: "\n")
        let start = Date()
        XCTAssertEqual(MarkdownContent(text: text).blocks.count, 5000)
        XCTAssertLessThan(Date().timeIntervalSince(start), 5)
    }
}
