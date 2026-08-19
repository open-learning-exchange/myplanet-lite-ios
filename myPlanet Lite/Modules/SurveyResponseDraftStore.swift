import SwiftUI
import UIKit
import PhotosUI
import Network
import Combine

enum SurveyResponseDraftStore {
    private static let key = "survey_response_pending_drafts"

    static func load() -> [SurveyResponseDraft] {
        guard let data = UserDefaults.standard.data(forKey: key),
              let drafts = try? JSONDecoder().decode([SurveyResponseDraft].self, from: data) else {
            return []
        }
        return drafts.sorted { $0.savedAt > $1.savedAt }
    }

    static func save(_ draft: SurveyResponseDraft) {
        var drafts = load()
        drafts.removeAll { $0.survey.id == draft.survey.id && $0.teamId == draft.teamId }
        drafts.insert(draft, at: 0)
        guard let data = try? JSONEncoder().encode(drafts) else { return }
        UserDefaults.standard.set(data, forKey: key)
    }

    static func remove(id: String) {
        let drafts = load().filter { $0.id != id }
        guard let data = try? JSONEncoder().encode(drafts) else { return }
        UserDefaults.standard.set(data, forKey: key)
    }

    static func remove(surveyId: String, teamId: String) {
        let drafts = load().filter { $0.survey.id != surveyId || $0.teamId != teamId }
        guard let data = try? JSONEncoder().encode(drafts) else { return }
        UserDefaults.standard.set(data, forKey: key)
    }
}
