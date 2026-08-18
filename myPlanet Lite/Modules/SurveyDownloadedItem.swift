import SwiftUI
import UIKit
import PhotosUI
import Network
import Combine

struct SurveyDownloadedItem: Codable, Identifiable {
    let id: String
    let survey: SurveyDocument
    let submissionSurvey: SurveyDocument
    let teamId: String
    let teamName: String
    let serverHost: String
    let savedAt: Date

    init(
        survey: SurveyDocument,
        submissionSurvey: SurveyDocument,
        teamId: String,
        teamName: String,
        serverHost: String,
        savedAt: Date = Date()
    ) {
        self.id = survey.id
        self.survey = survey
        self.submissionSurvey = submissionSurvey
        self.teamId = teamId
        self.teamName = teamName
        self.serverHost = serverHost
        self.savedAt = savedAt
    }

    private enum CodingKeys: String, CodingKey {
        case id, survey, submissionSurvey, teamId, teamName, serverHost, savedAt
    }

    init(from decoder: Decoder) throws {
        let container = try decoder.container(keyedBy: CodingKeys.self)
        id = try container.decode(String.self, forKey: .id)
        survey = try container.decode(SurveyDocument.self, forKey: .survey)
        submissionSurvey = (try? container.decode(SurveyDocument.self, forKey: .submissionSurvey)) ?? survey
        teamId = try container.decode(String.self, forKey: .teamId)
        teamName = try container.decode(String.self, forKey: .teamName)
        serverHost = (try? container.decode(String.self, forKey: .serverHost)) ?? ""
        savedAt = try container.decode(Date.self, forKey: .savedAt)
    }
}
