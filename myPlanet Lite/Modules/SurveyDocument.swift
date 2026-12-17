import SwiftUI
import UIKit
import PhotosUI
import Network
import Combine

nonisolated struct SurveyDocument: Codable, Identifiable {
    let id: String
    let rev: String?
    let name: String
    let description: String?
    let teamId: String?
    let sourceSurveyId: String?
    let courseId: String?
    let passingPercentage: Int?
    let teamShareAllowed: Bool?
    let createdDate: String?
    let languageCode: String?
    let questions: [SurveyQuestion]
    let wasTranslatedWithAI: Bool

    init(
        id: String,
        rev: String?,
        name: String,
        description: String?,
        teamId: String?,
        sourceSurveyId: String?,
        courseId: String? = nil,
        passingPercentage: Int? = nil,
        teamShareAllowed: Bool? = nil,
        createdDate: String?,
        languageCode: String?,
        questions: [SurveyQuestion],
        wasTranslatedWithAI: Bool = false
    ) {
        self.id = id
        self.rev = rev
        self.name = name
        self.description = description
        self.teamId = teamId
        self.sourceSurveyId = sourceSurveyId
        self.courseId = courseId
        self.passingPercentage = passingPercentage
        self.teamShareAllowed = teamShareAllowed
        self.createdDate = createdDate
        self.languageCode = languageCode
        self.questions = questions
        self.wasTranslatedWithAI = wasTranslatedWithAI
    }

    private enum CodingKeys: String, CodingKey {
        case id = "_id"
        case rev = "_rev"
        case name
        case description
        case teamId
        case sourceSurveyId
        case courseId
        case course
        case passingPercentage
        case teamShareAllowed
        case createdDate
        case language
        case languageCode
        case questions
        case wasTranslatedWithAI
    }

    init(from decoder: Decoder) throws {
        let container = try decoder.container(keyedBy: CodingKeys.self)
        id = try container.decode(String.self, forKey: .id)
        rev = try container.decodeIfPresent(String.self, forKey: .rev)
        name = (try? container.decode(String.self, forKey: .name)) ?? ""
        description = try? container.decodeIfPresent(String.self, forKey: .description)
        teamId = try? container.decodeIfPresent(String.self, forKey: .teamId)
        sourceSurveyId = try? container.decodeIfPresent(String.self, forKey: .sourceSurveyId)
        courseId = container.decodeFlexibleStringIfPresent(forKey: .courseId)
            ?? container.decodeFlexibleStringIfPresent(forKey: .course)
        passingPercentage = container.decodeFlexibleIntIfPresent(forKey: .passingPercentage)
        teamShareAllowed = (try? container.decodeIfPresent(Bool.self, forKey: .teamShareAllowed)) ?? false
        createdDate = container.decodeFlexibleStringIfPresent(forKey: .createdDate)
        languageCode = (try? container.decodeIfPresent(String.self, forKey: .languageCode))
            ?? (try? container.decodeIfPresent(String.self, forKey: .language))
        questions = (try? container.decodeIfPresent([SurveyQuestion].self, forKey: .questions)) ?? []
        wasTranslatedWithAI = (try? container.decodeIfPresent(Bool.self, forKey: .wasTranslatedWithAI)) ?? false
    }

    func encode(to encoder: Encoder) throws {
        var container = encoder.container(keyedBy: CodingKeys.self)
        try container.encode(id, forKey: .id)
        try container.encodeIfPresent(rev, forKey: .rev)
        try container.encode(name, forKey: .name)
        try container.encodeIfPresent(description, forKey: .description)
        try container.encodeIfPresent(teamId, forKey: .teamId)
        try container.encodeIfPresent(sourceSurveyId, forKey: .sourceSurveyId)
        try container.encodeIfPresent(courseId, forKey: .courseId)
        try container.encodeIfPresent(passingPercentage, forKey: .passingPercentage)
        try container.encodeIfPresent(teamShareAllowed, forKey: .teamShareAllowed)
        try container.encodeIfPresent(createdDate, forKey: .createdDate)
        try container.encodeIfPresent(languageCode, forKey: .languageCode)
        try container.encode(questions, forKey: .questions)
        try container.encode(wasTranslatedWithAI, forKey: .wasTranslatedWithAI)
    }
}
