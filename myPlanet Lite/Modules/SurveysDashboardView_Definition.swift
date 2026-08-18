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

        var id: String { rawValue }

        var title: String {
            switch self {
            case .team: return "Equipo"
            case .imported: return "Importadas"
            case .pending: return "Pendientes"
            }
        }
    }
    enum SurveyStatus {
        case new
        case open
        case finish

        var iconName: String {
            switch self {
            case .new: return "Icon_Survey_New"
            case .open: return "Icon_Survey_Open"
            case .finish: return "Icon_Survey_Finish"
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

        init(displaySurvey: SurveyDocument, submissionSurvey: SurveyDocument, isDownloaded: Bool, sourceServerHost: String) {
            self.id = displaySurvey.id
            self.displaySurvey = displaySurvey
            self.submissionSurvey = submissionSurvey
            self.isDownloaded = isDownloaded
            self.sourceServerHost = sourceServerHost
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
    @State var downloadedSurveys: [SurveyDownloadedItem] = []
    @State var selectedSurveyForResponse: SurveyResponseSelection?
    @State var selectedPendingDraft: PendingDraftSelection?
    @State var isLoading = false
    @State var errorMessage: String?
}
