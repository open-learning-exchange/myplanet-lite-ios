import SwiftUI
import UIKit
import PhotosUI
import Network
import Combine

extension SurveyAnswerPayload {
    static func survey(value: SurveyAnswerValue, question: SurveyQuestion, isCorrect: Bool? = nil) -> SurveyAnswerPayload {
        if question.isExam {
            let passed = isCorrect ?? false
            return SurveyAnswerPayload(
                value: value,
                mistakes: passed ? 0 : 1,
                passed: passed,
                grade: passed ? (question.marks ?? 1) : 0
            )
        }

        return SurveyAnswerPayload(value: value, mistakes: 0, passed: true, grade: 0)
    }
}
