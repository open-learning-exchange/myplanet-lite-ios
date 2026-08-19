import Foundation

struct SurveyProgressDraft: Codable, Identifiable {
    let key: String
    let survey: SurveyDocument
    let submissionSurvey: SurveyDocument
    let teamId: String
    let teamName: String
    let owner: String
    let serverHost: String
    let currentIndex: Int
    let includeAdditionalDetails: Bool
    let respondent: SurveyRespondentDraft
    let textAnswers: [String: String]
    let selectedSingleChoices: [String: SurveyQuestionChoice]
    let selectedMultipleChoiceIDs: [String: Set<String>]
    let otherChoiceTexts: [String: String]
    let ratingAnswers: [String: Int]
    let birthDateSelection: Date
    let updatedAt: Date

    var id: String { key }
}

enum SurveyProgressDraftStore {
    private static let storageKey = "survey_progress_drafts"

    static func load() -> [SurveyProgressDraft] {
        guard let data = UserDefaults.standard.data(forKey: storageKey),
              let drafts = try? JSONDecoder().decode([SurveyProgressDraft].self, from: data) else {
            return []
        }
        return drafts.sorted { $0.updatedAt > $1.updatedAt }
    }

    static func draft(key: String) -> SurveyProgressDraft? {
        load().first { $0.key == key }
    }

    static func save(_ draft: SurveyProgressDraft) {
        var drafts = load()
        drafts.removeAll { $0.key == draft.key }
        drafts.append(draft)
        persist(drafts)
    }

    static func remove(key: String) {
        persist(load().filter { $0.key != key })
    }

    private static func persist(_ drafts: [SurveyProgressDraft]) {
        guard let data = try? JSONEncoder().encode(drafts) else { return }
        UserDefaults.standard.set(data, forKey: storageKey)
    }
}
