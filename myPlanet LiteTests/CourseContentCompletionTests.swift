import Foundation
import XCTest
@testable import myPlanet_Lite

@MainActor
final class CourseContentCompletionTests: XCTestCase {
    private func steps(_ json: String) throws -> [CourseStep] {
        try JSONDecoder().decode([CourseStep].self, from: Data(json.utf8))
    }

    private func document(_ id: String) -> String {
        #"{"_id":"\#(id)","name":"\#(id)","questions":[{"body":"Q","type":"input"}]}"#
    }

    private func courseSteps() throws -> [CourseStep] {
        try steps("""
        [
          {"stepTitle":"One","exam":\(document("e1")),"passingRequired":true},
          {"stepTitle":"Two"},
          {"stepTitle":"Three","survey":\(document("s1")),"exam":\(document("e2"))}
        ]
        """)
    }

    func testSurveyDoesNotCompleteExamInSameStep() throws {
        let steps = try courseSteps()
        var completion = CourseContentCompletion(completed: ["exam:e1", "survey:s1"], isVerified: true)
        XCTAssertTrue(CourseStepGating.isStepPending(at: 2, steps: steps, passedStepNumbers: [1], completion: completion))
        completion.completed.insert("exam:e2")
        XCTAssertNil(CourseStepGating.firstPendingStepIndex(steps: steps, passedStepNumbers: [1], completion: completion))
    }

    func testFindsEarlierPendingStep() throws {
        let steps = try courseSteps()
        let completion = CourseContentCompletion(completed: ["survey:s1", "exam:e2"], isVerified: true)
        XCTAssertEqual(CourseStepGating.firstPendingStepIndex(steps: steps, passedStepNumbers: [], completion: completion), 0)
        XCTAssertEqual(CourseStepGating.firstPendingStepIndex(steps: steps, passedStepNumbers: [1], completion: completion), 0)
    }

    func testStoredPassIsTrustedWhenServerWasNotChecked() throws {
        let steps = try courseSteps()
        let completion = CourseContentCompletion(completed: ["survey:s1", "exam:e2"])
        XCTAssertNil(CourseStepGating.firstPendingStepIndex(steps: steps, passedStepNumbers: [1], completion: completion))
    }

    func testMapsSubmissionsToContent() throws {
        let keys = CourseContentKey.keysByParentId(steps: try courseSteps(), courseId: "c1")
        XCTAssertEqual(keys, ["e1@c1": ["exam:e1"], "s1@c1": ["survey:s1"], "e2@c1": ["exam:e2"]])
    }
}
