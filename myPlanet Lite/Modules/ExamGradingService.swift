import Foundation

enum ExamGradingService {
    static func isCorrect(_ value: SurveyAnswerValue, for question: SurveyQuestion) -> Bool {
        let expected = question.correctChoices
            .map { $0.trimmingCharacters(in: .whitespacesAndNewlines) }
            .filter { !$0.isEmpty }

        switch question.normalizedType {
        case "select":
            guard case .choice(let choice) = value, !choice.isOther else { return false }
            return expected.contains { matches(choice, expected: $0) }
        case "selectmultiple":
            guard case .choices(let choices) = value, !choices.contains(where: \.isOther) else { return false }
            let expectedSet = Set(expected.map { $0.lowercased() })
            let selectedSet = Set(choices.compactMap { choice in
                expected.first { matches(choice, expected: $0) }?.lowercased()
            })
            return choices.count == selectedSet.count && selectedSet == expectedSet
        case "ratingscale", "input", "textarea":
            let answer = text(from: value).trimmingCharacters(in: .whitespacesAndNewlines)
            guard !answer.isEmpty else { return false }
            guard !expected.isEmpty else { return true }
            return expected.contains { answer.caseInsensitiveCompare($0) == .orderedSame }
        default:
            return false
        }
    }

    static func percentage(answers: [SurveyAnswerPayload], questions: [SurveyQuestion]) -> Int {
        let total = questions.reduce(0) { $0 + max($1.marks ?? 1, 0) }
        guard total > 0 else { return 0 }
        let earned = answers.reduce(0) { $0 + max($1.grade, 0) }
        return Int((Double(earned) * 100 / Double(total)).rounded())
    }

    private static func matches(_ choice: SurveyQuestionChoice, expected: String) -> Bool {
        choice.id.caseInsensitiveCompare(expected) == .orderedSame
            || choice.text.caseInsensitiveCompare(expected) == .orderedSame
    }

    private static func text(from value: SurveyAnswerValue) -> String {
        switch value {
        case .text(let text): return text
        case .choice(let choice): return choice.text
        case .choices(let choices): return choices.map(\.text).joined(separator: ", ")
        }
    }
}
