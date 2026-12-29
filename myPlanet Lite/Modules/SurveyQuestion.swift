import SwiftUI
import UIKit
import PhotosUI
import Network
import Combine

nonisolated struct SurveyQuestion: Codable {
    let id: String?
    let body: String
    let type: String?
    let choices: [SurveyQuestionChoice]
    let correctChoice: String?
    let correctChoices: [String]
    let hasOtherOption: Bool
    let scaleMax: Int?
    let scaleLabels: [String]?
    let marks: Int?
    let isExam: Bool
    let isOptionalSurveyQuestion: Bool

    init(
        id: String? = nil,
        body: String,
        type: String?,
        choices: [SurveyQuestionChoice],
        correctChoice: String? = nil,
        correctChoices: [String]? = nil,
        hasOtherOption: Bool = false,
        scaleMax: Int? = nil,
        scaleLabels: [String]? = nil,
        marks: Int? = nil,
        isExam: Bool = false,
        isOptionalSurveyQuestion: Bool = false
    ) {
        self.id = id
        self.body = body
        self.type = type
        self.choices = choices
        self.correctChoice = correctChoice
        self.correctChoices = correctChoices ?? correctChoice.map { [$0] } ?? []
        self.hasOtherOption = hasOtherOption
        self.scaleMax = scaleMax
        self.scaleLabels = scaleLabels
        self.marks = marks
        self.isExam = isExam
        self.isOptionalSurveyQuestion = isOptionalSurveyQuestion
    }

    private enum CodingKeys: String, CodingKey {
        case id
        case underscoreId = "_id"
        case body
        case type
        case choices
        case correctChoice
        case hasOtherOption
        case scaleMax
        case scaleLabels
        case marks
        case isExam
        case optional
        case isOptional
        case required
        case isRequired
    }

    init(from decoder: Decoder) throws {
        let container = try decoder.container(keyedBy: CodingKeys.self)
        id = (try? container.decodeIfPresent(String.self, forKey: .id))
            ?? (try? container.decodeIfPresent(String.self, forKey: .underscoreId))
        body = (try? container.decode(String.self, forKey: .body)) ?? ""
        type = try? container.decodeIfPresent(String.self, forKey: .type)
        choices = (try? container.decodeIfPresent([SurveyQuestionChoice].self, forKey: .choices)) ?? []
        let normalizedCorrectChoices = Self.decodeCorrectChoices(from: container)
        correctChoices = normalizedCorrectChoices
        correctChoice = normalizedCorrectChoices.first
        hasOtherOption = (try? container.decodeIfPresent(Bool.self, forKey: .hasOtherOption)) ?? false
        scaleMax = container.decodeFlexibleIntIfPresent(forKey: .scaleMax)
        scaleLabels = (try? container.decodeIfPresent([String?].self, forKey: .scaleLabels))?.map { $0 ?? "" }
        marks = container.decodeFlexibleIntIfPresent(forKey: .marks)
        isExam = (try? container.decodeIfPresent(Bool.self, forKey: .isExam)) ?? false
        let optionalFlag = (try? container.decodeIfPresent(Bool.self, forKey: .optional)) ?? false
        let isOptionalFlag = (try? container.decodeIfPresent(Bool.self, forKey: .isOptional)) ?? false
        let requiredFlag = try? container.decodeIfPresent(Bool.self, forKey: .required)
        let isRequiredFlag = try? container.decodeIfPresent(Bool.self, forKey: .isRequired)
        isOptionalSurveyQuestion = optionalFlag || isOptionalFlag || requiredFlag == false || isRequiredFlag == false
    }

    func encode(to encoder: Encoder) throws {
        var container = encoder.container(keyedBy: CodingKeys.self)
        try container.encodeIfPresent(id, forKey: .id)
        try container.encode(body, forKey: .body)
        try container.encodeIfPresent(type, forKey: .type)
        try container.encode(choices, forKey: .choices)
        if correctChoices.count > 1 {
            try container.encode(correctChoices, forKey: .correctChoice)
        } else {
            try container.encodeIfPresent(correctChoice, forKey: .correctChoice)
        }
        try container.encode(hasOtherOption, forKey: .hasOtherOption)
        try container.encodeIfPresent(scaleMax, forKey: .scaleMax)
        try container.encodeIfPresent(scaleLabels, forKey: .scaleLabels)
        try container.encodeIfPresent(marks, forKey: .marks)
        try container.encode(isExam, forKey: .isExam)
        try container.encode(isOptionalSurveyQuestion, forKey: .isOptional)
    }

    var normalizedType: String {
        type?.trimmingCharacters(in: .whitespacesAndNewlines).lowercased() ?? "input"
    }

    var storageKey: String {
        let normalizedID = id?.trimmingCharacters(in: .whitespacesAndNewlines) ?? ""
        return normalizedID.isEmpty ? "body:\(body)" : "id:\(normalizedID)|body:\(body)"
    }

    var structureKey: String {
        id ?? body
    }

    var allChoices: [SurveyQuestionChoice] {
        if hasOtherOption, !choices.contains(where: \.isOther) {
            return choices + [.other]
        }
        return choices
    }

    private struct CorrectChoiceObject: Decodable {
        let id: String?
        let underscoreId: String?
        let text: String?
        enum CodingKeys: String, CodingKey { case id, underscoreId = "_id", text }
        var value: String? { id ?? underscoreId ?? text }
    }

    private static func decodeCorrectChoices(
        from container: KeyedDecodingContainer<CodingKeys>
    ) -> [String] {
        if let values = try? container.decode([String].self, forKey: .correctChoice) {
            return values.filter { !$0.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty }
        }
        if let objects = try? container.decode([CorrectChoiceObject].self, forKey: .correctChoice) {
            return objects.compactMap(\.value).filter { !$0.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty }
        }
        return container.decodeFlexibleStringIfPresent(forKey: .correctChoice).map { [$0] } ?? []
    }
}
