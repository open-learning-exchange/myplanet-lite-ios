import SwiftUI
import UIKit
import PhotosUI
import Network
import Combine

enum SurveySubmissionEncoding {
    static func trimmedText(_ text: String) -> String {
        text.trimmingCharacters(in: .whitespacesAndNewlines)
    }

    static func authenticatedAnswers(
        _ answers: [SurveyAnswerPayload],
        questionTypes: [String]? = nil
    ) throws -> [Any] {
        try answers.enumerated().map { index, answer in
            guard let object = jsonObject(answer) else {
                throw SurveySubmissionEncodingError.answerEncodingFailed(
                    index: index,
                    questionType: questionType(at: index, in: questionTypes)
                )
            }
            return object
        }
    }

    static func publicBody(
        answers: [SurveyAnswerPayload],
        questionTypes: [String]? = nil
    ) throws -> [String: Any] {
        let values = try answers.enumerated().map { index, answer in
            guard let object = jsonObject(answer.value) else {
                throw SurveySubmissionEncodingError.answerEncodingFailed(
                    index: index,
                    questionType: questionType(at: index, in: questionTypes)
                )
            }
            return object
        }
        return ["answers": values]
    }

    static func authenticatedBody(
        fields: [String: Any],
        answers: [SurveyAnswerPayload],
        questionTypes: [String]? = nil
    ) throws -> [String: Any] {
        var body = fields
        body["answers"] = try authenticatedAnswers(answers, questionTypes: questionTypes)
        return body
    }

    static func encodeAndValidate(
        body: [String: Any],
        questionTypes: [String],
        authenticated: Bool
    ) throws -> Data {
        guard let answers = body["answers"] as? [Any] else {
            throw SurveySubmissionEncodingError.invalidJSONObject("answers no es un array")
        }
        guard answers.count == questionTypes.count else {
            throw SurveySubmissionEncodingError.answerCountMismatch(
                expected: questionTypes.count,
                actual: answers.count
            )
        }

        for (index, answer) in answers.enumerated() {
            let type = questionType(at: index, in: questionTypes)
            if answer is NSNull {
                throw SurveySubmissionEncodingError.nullAnswer(index: index, questionType: type)
            }
            let value: Any
            if authenticated {
                guard let wrapper = answer as? [String: Any], wrapper["value"] != nil else {
                    throw SurveySubmissionEncodingError.missingAuthenticatedValue(index: index, questionType: type)
                }
                guard let wrappedValue = wrapper["value"], !(wrappedValue is NSNull) else {
                    throw SurveySubmissionEncodingError.nullAnswer(index: index, questionType: type)
                }
                value = wrappedValue
            } else {
                value = answer
            }
            try validate(value: value, questionType: type, index: index)
        }

        let jsonValue = try SurveyJSONValue(any: body)
        let encoder = JSONEncoder()
        encoder.outputFormatting = [.sortedKeys]
        return try encoder.encode(jsonValue)
    }

    private static func questionType(at index: Int, in questionTypes: [String]?) -> String {
        guard let questionTypes, questionTypes.indices.contains(index) else { return "unknown" }
        return questionTypes[index]
    }

    private static func validate(value: Any, questionType: String, index: Int) throws {
        switch questionType.lowercased() {
        case "input", "textarea", "ratingscale":
            guard value is String else {
                throw SurveySubmissionEncodingError.invalidJSONObject(
                    "respuesta \(index) (\(questionType)) debe ser String"
                )
            }
        case "select":
            guard let option = value as? [String: Any] else {
                throw SurveySubmissionEncodingError.invalidJSONObject(
                    "respuesta \(index) (select) debe ser un objeto"
                )
            }
            try validateOption(option, index: index)
        case "selectmultiple":
            guard let options = value as? [[String: Any]] else {
                throw SurveySubmissionEncodingError.invalidJSONObject(
                    "respuesta \(index) (selectMultiple) debe ser un array de objetos"
                )
            }
            for option in options {
                try validateOption(option, index: index)
            }
        default:
            throw SurveySubmissionEncodingError.invalidJSONObject(
                "question.type no soportado en respuesta \(index): \(questionType)"
            )
        }
    }

    private static func validateOption(_ option: [String: Any], index: Int) throws {
        guard option["id"] is String,
              option["text"] is String,
              option["isOther"] is Bool else {
            throw SurveySubmissionEncodingError.invalidJSONObject(
                "opción inválida en respuesta \(index); requiere id, text e isOther"
            )
        }
    }

    private static func jsonObject<T: Encodable>(_ value: T) -> Any? {
        guard let data = try? JSONEncoder().encode(value) else { return nil }
        return try? JSONSerialization.jsonObject(with: data, options: [.fragmentsAllowed])
    }
}
