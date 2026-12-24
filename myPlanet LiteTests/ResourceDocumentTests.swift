import Foundation
import XCTest
@testable import myPlanet_Lite

@MainActor
final class ResourceDocumentTests: XCTestCase {
    func testDetectsDocumentFormats() {
        XCTAssertEqual(ResourceFormat.detect(mediaType: "application/octet-stream", fileName: "book.EPUB"), .epub)
        XCTAssertEqual(ResourceFormat.detect(mediaType: "text/plain", fileName: "notes.md"), .markdown)
        XCTAssertEqual(ResourceFormat.detect(mediaType: "text/csv", fileName: nil), .csv)
        XCTAssertEqual(ResourceFormat.detect(mediaType: "HTML", fileName: "index.html"), .html)
        XCTAssertEqual(ResourceFormat.detect(mediaType: "pdf", fileName: "guide.pdf"), .pdf)
        XCTAssertEqual(ResourceFormat.detect(mediaType: nil, fileName: "report.docx"), .other)
    }

    func testParsesQuotedCSVWithWindowsLineEndings() {
        let result = ResourceDocumentContent.parseCSV("name;note\r\n\"Ana\";\"a \"\"b\"\"\r\nc;d\"\r\n")
        XCTAssertEqual(result.rows, [["name", "note"], ["Ana", "a \"b\"\r\nc;d"]])
        XCTAssertFalse(result.isTruncated)
    }

    func testLimitsCSVRows() {
        let result = ResourceDocumentContent.parseCSV("a\nb\nc\n", maxRows: 2)
        XCTAssertEqual(result.rows, [["a"], ["b"]])
        XCTAssertTrue(result.isTruncated)
    }

    func testRendersMarkdown() {
        let html = ResourceMarkdown.html(from: "# Title\n\nSome **bold** and [link](https://planet.example)\n\n- one\n- two\n  - nested\n")
        XCTAssertEqual(
            html,
            "<h1>Title</h1><p>Some <strong>bold</strong> and <a href=\"https://planet.example\">link</a></p>"
                + "<ul><li>one</li><li>two<ul><li>nested</li></ul></li></ul>"
        )
    }

    func testEscapesMarkdownHTML() {
        XCTAssertEqual(ResourceMarkdown.html(from: "<script>"), "<p>&lt;script&gt;</p>")
    }

    func testResolvesEpubPaths() {
        XCTAssertEqual(ResourceEpubReader.resolvePath(folder: "OEBPS/text", href: "../my%20page.xhtml#a"), "OEBPS/my page.xhtml")
    }

    func testSkipsResumeNearTheEdges() {
        XCTAssertEqual(ResourceProgressStore.resumablePosition(3, duration: 100), 0)
        XCTAssertEqual(ResourceProgressStore.resumablePosition(40, duration: 100), 40)
        XCTAssertEqual(ResourceProgressStore.resumablePosition(97, duration: 100), 0)
    }

    func testDecodesSubjectsLevelsAndEntryFile() throws {
        let json = """
        {"_id":"r1","title":"Site","subject":["Science"],"level":"Graduate","openWhichFile":"site/start.html",\
        "_attachments":{"site/a.css":{},"site/start.html":{}}}
        """
        let resource = try JSONDecoder().decode(ResourceDocument.self, from: Data(json.utf8))
        XCTAssertEqual(resource.subjects, ["Science"])
        XCTAssertEqual(resource.levels, ["Graduate"])
        XCTAssertEqual(resource.fileName, "site/start.html")
        XCTAssertEqual(resource.format, .html)
    }
}
