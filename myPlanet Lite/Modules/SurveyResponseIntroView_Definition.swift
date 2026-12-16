import SwiftUI
import UIKit
import PhotosUI
import Network
import Combine

struct SurveyResponseIntroView: View {

    enum RespondentGender: String, CaseIterable, Identifiable {
        case male
        case female

        var id: String { rawValue }

        var title: String {
            switch self {
            case .male: return "survey_response_gender_male"
            case .female: return "survey_response_gender_female"
            }
        }
    }
    let survey: SurveyDocument
    /// The languages this survey can be read in: the original plus earlier AI translations.
    /// Switching only changes what is shown; answers are always saved against the original.
    var languageOptions: [SurveyLanguageOption] = []
    let submissionSurvey: SurveyDocument
    let shouldSavePendingOnly: Bool
    let serverHost: String
    let authSessionCookie: String
    let selectedTeamId: String
    let selectedTeamName: String
    let progressDraftKey: String?
    let onDraftSaved: () -> Void
    var onSubmissionCompleted: () -> Void = {}
    @Environment(\.dismiss) var dismiss
    @Environment(\.scenePhase) var scenePhase
    @AppStorage("app_language") var appLanguage = "en"
    @AppStorage("remembered_username") var rememberedUsername = ""
    @AppStorage("remembered_password") var rememberedPassword = ""
    @AppStorage("profile_display_name") var profileDisplayName = ""
    @AppStorage("planet_code") var planetCode = ""
    @AppStorage("planet_parent_code") var planetParentCode = ""
    @State var selectedGender: RespondentGender?
    @State var birthYear = ""
    @State var includeAdditionalDetails = false
    @State var currentStep = 1
    @State var firstName = ""
    @State var middleName = ""
    @State var lastName = ""
    @State var respondentBirthDate = Date()
    @State var hasRespondentBirthDate = false
    @State var respondentEmail = ""
    @State var respondentPhoneNumber = ""
    @State var selectedRespondentLanguage = ""
    @State var selectedRespondentLevel = ""
    @State var showEmailValidationError = false
    @State var showPhoneValidationError = false
    @State var textAnswers: [String: String] = [:]
    @State var selectedSingleChoices: [String: SurveyQuestionChoice] = [:]
    @State var selectedMultipleChoiceIDs: [String: Set<String>] = [:]
    @State var otherChoiceTexts: [String: String] = [:]
    @State var ratingAnswers: [String: Int] = [:]
    @State var questionValidationErrors: [String: String] = [:]
    @State var isSubmitting = false
    @State var showDraftSavedAlert = false
    @State var draftSavedMessageKey = "survey_response_saved_pending"
    @State var submissionReachedServer = false
    @State var showExitDraftConfirmation = false
    @State var didRestoreProgressDraft = false
    @State var activeProgressDraftKey: String? = nil
    @State var selectedSurveyLanguageID: String?

    /// The survey in the language picked on the first screen (the opened one by default).
    var displayedSurvey: SurveyDocument {
        languageOptions.first { $0.id == selectedSurveyLanguageID }?.survey ?? survey
    }
}

struct SurveyLanguageOption: Identifiable {
    /// A language code, or "original".
    let id: String
    let label: String
    let survey: SurveyDocument
}

extension SurveyResponseIntroView {
    func submissionCompletionAction(_ action: @escaping () -> Void) -> Self {
        var copy = self
        copy.onSubmissionCompleted = action
        return copy
    }
}
