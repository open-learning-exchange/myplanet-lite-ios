import Foundation
import XCTest
@testable import myPlanet_Lite

@MainActor
final class SurveyScaleLabelsTests: XCTestCase {
    private func decode(_ json: String) throws -> SurveyQuestion {
        try JSONDecoder().decode(SurveyQuestion.self, from: Data(json.utf8))
    }

    func testDecodesAndEncodesLabels() throws {
        let question = try decode(#"{"body":"Q","type":"ratingScale","scaleMax":3,"scaleLabels":["Bad","","Great"]}"#)
        XCTAssertEqual(question.scaleLabels, ["Bad", "", "Great"])
        let copy = try JSONDecoder().decode(SurveyQuestion.self, from: JSONEncoder().encode(question))
        XCTAssertEqual(copy.scaleLabels, question.scaleLabels)
        XCTAssertEqual(question.visibleScaleLabels(maximumRating: 3), ["Bad", "", "Great"])
        XCTAssertEqual(question.visibleScaleLabels(maximumRating: 4), ["Bad", "", "Great", ""])
    }

    func testMissingOrBlankLabelsShowOnlyNumbers() throws {
        let missing = try decode(#"{"body":"Q","type":"ratingScale","scaleMax":3}"#)
        XCTAssertNil(missing.scaleLabels)
        XCTAssertTrue(missing.visibleScaleLabels(maximumRating: 3).isEmpty)
        let blank = try decode(#"{"body":"Q","type":"ratingScale","scaleLabels":[""," ",null]}"#)
        XCTAssertTrue(blank.visibleScaleLabels(maximumRating: 3).isEmpty)
    }

    func testMergesTranslatedLabelsWithSource() {
        let source = SurveyQuestion(body: "Q", type: "ratingScale", choices: [], scaleMax: 3, scaleLabels: ["Bad", "", "Great"])
        let translated = SurveyQuestion(body: "P", type: "ratingScale", choices: [], scaleMax: 3, scaleLabels: ["Malo", ""])
        XCTAssertEqual(translated.mergingSurveyStructure(from: source).scaleLabels, ["Malo", "", "Great"])
        let withoutLabels = SurveyQuestion(body: "P", type: "ratingScale", choices: [], scaleMax: 3)
        XCTAssertEqual(withoutLabels.mergingSurveyStructure(from: source).scaleLabels, ["Bad", "", "Great"])
    }
}
