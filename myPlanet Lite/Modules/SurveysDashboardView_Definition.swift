import SwiftUI
import UIKit
import PhotosUI
import Network
import Combine

struct SurveysDashboardView: View {

    enum SurveyTab: String, CaseIterable, Identifiable {
        case team
        case imported
        case pending
        case drafts

        var id: String { rawValue }

        var title: String {
            switch self {
            case .team: return "survey_tab_team"
            case .imported: return "survey_tab_adopted"
            case .pending: return "survey_tab_pending"
            case .drafts: return "survey_tab_drafts"
            }
        }
    }
    enum SurveyStatus {
        case new
        case open
        case finish

        var iconName: String {
            switch self {
            case .new: return "ic_survey_new_24"
            case .open: return "ic_survey_viewed_24"
            case .finish: return "ic_survey_completed_24"
            }
        }
    }
    struct SurveyItem: Identifiable {
        let id: String
        let tab: SurveyTab
        let survey: SurveyDocument
        let submissionSurvey: SurveyDocument
        let isDownloaded: Bool
        let sourceServerHost: String
        let title: String
        let description: String?
        let metadata: String
        let status: SurveyStatus
    }
    struct SurveyResponseSelection: Identifiable {
        let id: String
        let displaySurvey: SurveyDocument
        let submissionSurvey: SurveyDocument
        let isDownloaded: Bool
        let sourceServerHost: String
        let progressDraftKey: String?
        var languageOptions: [SurveyLanguageOption] = []

        init(
            displaySurvey: SurveyDocument,
            submissionSurvey: SurveyDocument,
            isDownloaded: Bool,
            sourceServerHost: String,
            progressDraftKey: String? = nil
        ) {
            self.id = displaySurvey.id
            self.displaySurvey = displaySurvey
            self.submissionSurvey = submissionSurvey
            self.isDownloaded = isDownloaded
            self.sourceServerHost = sourceServerHost
            self.progressDraftKey = progressDraftKey
        }
    }
    struct PendingDraftSelection: Identifiable {
        let draft: SurveyResponseDraft
        var id: String { draft.id }
    }
    let serverHost: String
    let authSessionCookie: String
    let selectedTeamId: String
    let selectedTeamName: String
    let isOffline: Bool
    @AppStorage("app_language") var appLanguage = "en"
    @AppStorage("remembered_username") var rememberedUsername = ""
    @AppStorage("remembered_password") var rememberedPassword = ""
    @AppStorage("planet_keys") var planetKeysData = ""
    @AppStorage("planet_ai_models") var planetAIModelsData = ""
    @AppStorage("ai_consent_accepted") var aiConsentAccepted = false
    @AppStorage("survey_translations_enabled") var surveyTranslationsEnabled = true
    @State var selectedTab: SurveyTab = .team
    @State var openedSurveyIDs: Set<String> = []
    @State var allItems: [SurveyItem] = []
    @State var pendingDrafts: [SurveyResponseDraft] = []
    @State var responseDrafts: [SurveyProgressDraft] = []
    @State var downloadedSurveys: [SurveyDownloadedItem] = []
    @State var selectedSurveyForResponse: SurveyResponseSelection?
    @State var selectedPendingDraft: PendingDraftSelection?
    @State var isLoading = false
    /// The survey being translated with AI before it opens.
    @State var translatingSurveyID: String?
    @State var surveyTranslationFailed = false
    /// Opens after the "could not translate" notice is closed.
    @State var surveyOpeningAfterNotice: SurveyResponseSelection?
    @State var errorMessage: String?
}
