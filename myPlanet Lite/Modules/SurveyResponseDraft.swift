import SwiftUI
import UIKit
import PhotosUI
import Network
import Combine

struct SurveyResponseDraft: Codable, Identifiable {
    let id: String
    let survey: SurveyDocument
    let submissionSurvey: SurveyDocument
    let answersJSON: String
    let respondent: SurveyRespondentDraft
    let teamId: String
    let teamName: String
    let serverHost: String
    let savedAt: Date
    let canReachServerWhenSaved: Bool

    init(
        id: String = UUID().uuidString,
        survey: SurveyDocument,
        submissionSurvey: SurveyDocument,
        answersJSON: String,
        respondent: SurveyRespondentDraft,
        teamId: String,
        teamName: String,
        serverHost: String,
        savedAt: Date = Date(),
        canReachServerWhenSaved: Bool
    ) {
        self.id = id
        self.survey = survey
        self.submissionSurvey = submissionSurvey
        self.answersJSON = answersJSON
        self.respondent = respondent
        self.teamId = teamId
        self.teamName = teamName
        self.serverHost = serverHost
        self.savedAt = savedAt
        self.canReachServerWhenSaved = canReachServerWhenSaved
    }

    private enum CodingKeys: String, CodingKey {
        case id
        case survey
        case submissionSurvey
        case answersJSON
        case respondent
        case teamId
        case teamName
        case serverHost
        case savedAt
        case canReachServerWhenSaved
    }

    init(from decoder: Decoder) throws {
        let container = try decoder.container(keyedBy: CodingKeys.self)
        id = try container.decode(String.self, forKey: .id)
        survey = try container.decode(SurveyDocument.self, forKey: .survey)
        submissionSurvey = (try? container.decode(SurveyDocument.self, forKey: .submissionSurvey)) ?? survey
        answersJSON = try container.decode(String.self, forKey: .answersJSON)
        respondent = try container.decode(SurveyRespondentDraft.self, forKey: .respondent)
        teamId = try container.decode(String.self, forKey: .teamId)
        teamName = try container.decode(String.self, forKey: .teamName)
        serverHost = (try? container.decode(String.self, forKey: .serverHost)) ?? ""
        savedAt = try container.decode(Date.self, forKey: .savedAt)
        canReachServerWhenSaved = (try? container.decode(Bool.self, forKey: .canReachServerWhenSaved)) ?? false
    }
}
