import SwiftUI

extension SurveyResponseIntroView {
    var allowsProgressDrafts: Bool {
        hasAuthenticatedSubmissionContext
            && (submissionSurvey.courseId?.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty ?? true)
            && !submissionSurvey.questions.contains(where: { $0.isExam })
    }

    func saveProgressDraft() {
        guard allowsProgressDrafts else { return }
        let draftKey = activeProgressDraftKey ?? UUID().uuidString
        activeProgressDraftKey = draftKey
        SurveyProgressDraftStore.save(SurveyProgressDraft(
            key: draftKey,
            survey: survey,
            submissionSurvey: submissionSurvey,
            teamId: selectedTeamId,
            teamName: selectedTeamName,
            owner: submissionUsername,
            serverHost: serverHost,
            currentIndex: currentStep,
            includeAdditionalDetails: includeAdditionalDetails,
            respondent: respondentDraft(),
            textAnswers: textAnswers,
            selectedSingleChoices: selectedSingleChoices,
            selectedMultipleChoiceIDs: selectedMultipleChoiceIDs,
            otherChoiceTexts: otherChoiceTexts,
            ratingAnswers: ratingAnswers,
            birthDateSelection: respondentBirthDate,
            updatedAt: Date()
        ))
        onDraftSaved()
    }

    @MainActor
    func restoreOrCreateProgressDraft() {
        guard allowsProgressDrafts, !didRestoreProgressDraft else { return }
        didRestoreProgressDraft = true
        guard let progressDraftKey,
              let draft = SurveyProgressDraftStore.draft(key: progressDraftKey),
              draft.teamId == selectedTeamId,
              draft.owner.caseInsensitiveCompare(submissionUsername) == .orderedSame else {
            saveProgressDraft()
            return
        }
        activeProgressDraftKey = draft.key

        includeAdditionalDetails = draft.includeAdditionalDetails
        selectedGender = draft.respondent.gender.flatMap(RespondentGender.init(rawValue:))
        birthYear = draft.respondent.birthYear
        firstName = draft.respondent.firstName
        middleName = draft.respondent.middleName
        lastName = draft.respondent.lastName
        respondentBirthDate = draft.birthDateSelection
        hasRespondentBirthDate = draft.respondent.birthDate != nil
        respondentEmail = draft.respondent.email
        respondentPhoneNumber = draft.respondent.phoneNumber
        selectedRespondentLanguage = draft.respondent.language
        selectedRespondentLevel = draft.respondent.level
        textAnswers = draft.textAnswers
        selectedSingleChoices = draft.selectedSingleChoices
        selectedMultipleChoiceIDs = draft.selectedMultipleChoiceIDs
        otherChoiceTexts = draft.otherChoiceTexts
        ratingAnswers = draft.ratingAnswers
        currentStep = min(max(draft.currentIndex, 1), totalSteps)
    }

    func discardProgressDraft() {
        guard let activeProgressDraftKey else { return }
        SurveyProgressDraftStore.remove(key: activeProgressDraftKey)
        onDraftSaved()
    }

    func requestSurveyExit() {
        if allowsProgressDrafts {
            showExitDraftConfirmation = true
        } else {
            dismiss()
        }
    }
}
