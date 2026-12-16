import SwiftUI
import UIKit
import PhotosUI
import Network
import Combine

extension SurveyResponseIntroView {
    var totalSteps: Int {
        max(displayedSurvey.questions.count + 1 + (includeAdditionalDetails ? 4 : 0), 1)
    }
    var additionalDetailsSteps: Int {
        includeAdditionalDetails ? 4 : 0
    }
    var firstQuestionStep: Int {
        2 + additionalDetailsSteps
    }
    var localizedStepText: String {
        String(
            format: localizedText("survey_response_step_format"),
            locale: Locale(identifier: appLanguage),
            currentStep,
            totalSteps
        )
    }
    var body: some View {
        VStack(spacing: 0) {
            header

            ScrollView {
                VStack(alignment: .leading, spacing: 20) {
                    surveyIntro
                    progressSection
                    currentStepContent
                }
                .frame(maxWidth: .infinity, alignment: .leading)
                .padding(.horizontal, 22)
                .padding(.top, 22)
                .padding(.bottom, 28)
            }

            footer
        }
        .background(Color.white.ignoresSafeArea())
        .interactiveDismissDisabled(allowsProgressDrafts)
        .task {
            restoreOrCreateProgressDraft()
        }
        .onChange(of: includeAdditionalDetails) { _, isEnabled in
            if isEnabled {
                synchronizeBirthDateWithBirthYear()
            }
            if !isEnabled, currentStep > 1 {
                currentStep = 1
            }
        }
        .onChange(of: scenePhase) { _, phase in
            if phase != .active {
                saveProgressDraft()
            }
        }
        .alert(localizedText("survey_response_pending_title"), isPresented: $showDraftSavedAlert) {
            Button(localizedText("ok")) {
                dismiss()
            }
        } message: {
            Text(localizedText(draftSavedMessageKey))
        }
        .confirmationDialog(
            localizedText("survey_draft_exit_title"),
            isPresented: $showExitDraftConfirmation,
            titleVisibility: .visible
        ) {
            Button(localizedText("survey_draft_save_exit")) {
                saveProgressDraft()
                dismiss()
            }
            Button(localizedText("survey_draft_discard"), role: .destructive) {
                discardProgressDraft()
                dismiss()
            }
            Button(localizedText("cancel"), role: .cancel) {}
        } message: {
            Text(localizedText("survey_draft_exit_message"))
        }
    }
    var header: some View {
        HStack {
            Button {
                requestSurveyExit()
            } label: {
                Image(systemName: "arrow.left")
                    .font(.system(size: 22, weight: .semibold))
                    .foregroundColor(.black)
                    .frame(width: 44, height: 44)
            }
            .buttonStyle(.plain)

            Spacer()
        }
        .padding(.horizontal, 10)
        .padding(.top, 8)
        .padding(.bottom, 6)
        .background(Color(white: 0.96))
    }
    /// Only changes what is shown; the answers are saved against the original survey.
    var surveyLanguagePicker: some View {
        HStack {
            Text(localizedText("survey_language_label"))
                .font(.system(size: 17, weight: .semibold))
                .foregroundColor(.black)
            Spacer()
            Picker(localizedText("survey_language_label"), selection: Binding(
                get: { selectedSurveyLanguageID ?? currentSurveyLanguageID },
                set: { selectedSurveyLanguageID = $0 }
            )) {
                ForEach(languageOptions) { option in
                    Text(option.label).tag(option.id)
                }
            }
            .pickerStyle(.menu)
            .tint(Color("button_primary"))
        }
        .padding(.vertical, 4)
    }

    /// The option matching the survey as it was opened.
    var currentSurveyLanguageID: String {
        guard survey.wasTranslatedWithAI, let code = survey.languageCode,
              languageOptions.contains(where: { $0.id == code }) else { return "original" }
        return code
    }

    var surveyIntro: some View {
        VStack(alignment: .leading, spacing: 10) {
            Text(displayedSurvey.name.isEmpty ? localizedText("survey_response_untitled") : displayedSurvey.name)
                .font(.system(size: 28, weight: .bold))
                .foregroundColor(.black)
                .fixedSize(horizontal: false, vertical: true)

            if currentStep == 1,
               let description = displayedSurvey.description?.trimmingCharacters(in: .whitespacesAndNewlines),
               !description.isEmpty {
                MarkdownPreservingLineBreaksText(
                    text: description,
                    font: .system(size: 19),
                    color: .black
                )
            }

            if currentStep == 1, languageOptions.count > 1 {
                surveyLanguagePicker
            }

            if displayedSurvey.wasTranslatedWithAI {
                Text(localizedText("survey_response_translated_notice"))
                    .font(.system(size: 16))
                    .foregroundColor(.black)
                    .fixedSize(horizontal: false, vertical: true)
            }
        }
    }
    var progressSection: some View {
        VStack(alignment: .leading, spacing: 12) {
            Text(localizedStepText)
                .font(.system(size: 16, weight: .bold))
                .foregroundColor(.black)

            ProgressView(value: Double(currentStep), total: Double(totalSteps))
                .tint(Color("button_primary"))
        }
    }
    @ViewBuilder
    var currentStepContent: some View {
        if let question = questionForCurrentStep {
            surveyQuestionSection(question)
        } else if includeAdditionalDetails {
            switch currentStep {
            case 2:
                respondentNameSection
            case 3:
                respondentBirthDateSection
            case 4:
                respondentContactSection
            case 5:
                respondentLanguageLevelSection
            default:
                respondentSection
            }
        } else {
            if let question = questionForCurrentStep {
                surveyQuestionSection(question)
            } else {
                respondentSection
            }
        }
    }
    var respondentSection: some View {
        VStack(alignment: .leading, spacing: 22) {
            Text(localizedText("survey_response_basic_data_title"))
                .font(.system(size: 23, weight: .bold))
                .foregroundColor(.black)

            VStack(alignment: .leading, spacing: 12) {
                Text(localizedText("survey_response_gender_prompt"))
                    .font(.system(size: 19))
                    .foregroundColor(.black.opacity(0.78))

                VStack(alignment: .leading, spacing: 16) {
                    ForEach(RespondentGender.allCases) { gender in
                        genderOption(gender)
                    }
                }
            }

            VStack(alignment: .leading, spacing: 6) {
                TextField(localizedText("survey_response_birth_year"), text: $birthYear)
                    .font(.system(size: 24))
                    .foregroundColor(.black)
                    .keyboardType(.numberPad)
                    .onChange(of: birthYear) { _, newValue in
                        birthYear = String(newValue.prefix(4).filter(\.isNumber))
                    }

                Rectangle()
                    .fill(Color.black.opacity(0.65))
                    .frame(height: 1)
            }

            Button {
                includeAdditionalDetails.toggle()
            } label: {
                HStack(spacing: 10) {
                    Image(systemName: includeAdditionalDetails ? "checkmark.square.fill" : "square")
                        .font(.system(size: 25))
                        .foregroundColor(includeAdditionalDetails ? Color("button_primary") : Color.black.opacity(0.75))

                    Text(localizedText("survey_response_additional_details"))
                        .font(.system(size: 19))
                        .foregroundColor(.black)
                }
            }
            .buttonStyle(.plain)
        }
    }
    var respondentNameSection: some View {
        VStack(alignment: .leading, spacing: 32) {
            Text(localizedText("survey_response_name_title"))
                .font(.system(size: 23, weight: .bold))
                .foregroundColor(.black)

            VStack(alignment: .leading, spacing: 26) {
                underlinedTextField("survey_response_first_name", text: $firstName)
                underlinedTextField("survey_response_middle_name", text: $middleName)
                underlinedTextField("survey_response_last_name", text: $lastName)
            }
        }
    }
    var respondentBirthDateSection: some View {
        VStack(alignment: .leading, spacing: 32) {
            Text(localizedText("survey_response_birth_date_title"))
                .font(.system(size: 23, weight: .bold))
                .foregroundColor(.black)

            DatePicker(
                localizedText("survey_response_birth_date"),
                selection: $respondentBirthDate,
                displayedComponents: .date
            )
            .datePickerStyle(.compact)
            .font(.system(size: 24))
            .tint(Color("button_primary"))
            .onChange(of: respondentBirthDate) { _, _ in
                hasRespondentBirthDate = true
            }
        }
    }
    var respondentContactSection: some View {
        VStack(alignment: .leading, spacing: 32) {
            Text(localizedText("survey_response_contact_title"))
                .font(.system(size: 23, weight: .bold))
                .foregroundColor(.black)

            VStack(alignment: .leading, spacing: 26) {
                VStack(alignment: .leading, spacing: 8) {
                    underlinedTextField("survey_response_email", text: $respondentEmail)
                        .keyboardType(.emailAddress)
                        .textInputAutocapitalization(.never)
                        .autocorrectionDisabled()
                        .onChange(of: respondentEmail) { _, _ in
                            showEmailValidationError = false
                        }

                    if showEmailValidationError {
                        Text(localizedText("survey_response_email_invalid"))
                            .font(.system(size: 14, weight: .medium))
                            .foregroundColor(.red)
                    }
                }

                VStack(alignment: .leading, spacing: 8) {
                    underlinedTextField("survey_response_phone_number", text: $respondentPhoneNumber)
                        .keyboardType(.numberPad)
                        .textContentType(.telephoneNumber)
                        .onChange(of: respondentPhoneNumber) { _, _ in
                            showPhoneValidationError = false
                        }

                    if showPhoneValidationError {
                        Text(localizedText("survey_response_phone_invalid"))
                            .font(.system(size: 14, weight: .medium))
                            .foregroundColor(.red)
                    }
                }
            }
        }
    }
    var respondentLanguageLevelSection: some View {
        VStack(alignment: .leading, spacing: 28) {
            Text(localizedText("survey_response_language_level_title"))
                .font(.system(size: 23, weight: .bold))
                .foregroundColor(.black)

            VStack(alignment: .leading, spacing: 26) {
                dropdownField(
                    placeholderKey: "survey_response_language_optional",
                    selectedText: selectedLanguageDisplayName,
                    options: availableLanguages
                ) { option in
                    selectedRespondentLanguage = option.value
                    selectedRespondentLevel = ""
                }

                dropdownField(
                    placeholderKey: "survey_response_level_optional",
                    selectedText: selectedLevelDisplayName,
                    options: availableLevels
                ) { option in
                    selectedRespondentLevel = option.value
                }
            }
        }
    }
    func dropdownField(
        placeholderKey: String,
        selectedText: String?,
        options: [(displayName: String, value: String)],
        onSelect: @escaping ((displayName: String, value: String)) -> Void
    ) -> some View {
        Menu {
            ForEach(options, id: \.value) { option in
                Button(option.displayName) {
                    onSelect(option)
                }
            }
        } label: {
            VStack(alignment: .leading, spacing: 6) {
                Text(selectedText?.isEmpty == false ? selectedText ?? "" : localizedText(placeholderKey))
                    .font(.system(size: selectedText?.isEmpty == false ? 24 : 18))
                    .foregroundColor(selectedText?.isEmpty == false ? .black : Color("button_primary"))
                    .frame(maxWidth: .infinity, alignment: .leading)

                Rectangle()
                    .fill(Color.black.opacity(0.65))
                    .frame(height: 1)
            }
        }
    }
    func surveyQuestionSection(_ question: SurveyQuestion) -> some View {
        VStack(alignment: .leading, spacing: 24) {
            // Questions, like the description, are written in Markdown.
            MarkdownPreservingLineBreaksText(
                text: displayBody(for: question),
                font: .system(size: 23, weight: .bold),
                color: .black
            )

            questionInput(for: question)
        }
    }
    func displayBody(for question: SurveyQuestion) -> String {
        guard question.normalizedType == "ratingscale" else {
            return question.body
        }

        let maximumRating = surveyScaleMaximum(question.scaleMax)
        let escapedMaximum = NSRegularExpression.escapedPattern(for: "\(maximumRating)")
        let patterns = [
            #"(?<!\d)0\s*[-–—]\s*\#(escapedMaximum)(?!\d)"#,
            #"(?<!\d)0\s+(?:to|a)\s+\#(escapedMaximum)(?!\d)"#
        ]

        return patterns.reduce(question.body) { text, pattern in
            text.replacingOccurrences(
                of: pattern,
                with: "1–\(maximumRating)",
                options: [.regularExpression, .caseInsensitive]
            )
        }
    }
    @ViewBuilder
    func questionInput(for question: SurveyQuestion) -> some View {
        let key = answerKey(for: question)
        switch question.normalizedType {
        case "textarea":
            TextEditor(text: binding(for: key, in: $textAnswers))
                .font(.system(size: 20))
                .foregroundColor(.black)
                .frame(minHeight: 150)
                .padding(8)
                .overlay(
                    RoundedRectangle(cornerRadius: 8)
                        .stroke(Color.black.opacity(0.35), lineWidth: 1)
                )
        case "select":
            singleChoiceInput(question, key: key)
        case "selectmultiple":
            multipleChoiceInput(question, key: key)
        case "ratingscale":
            ratingScaleInput(question, key: key)
        default:
            underlinedRawTextField(
                localizedText("survey_response_text_answer"),
                text: binding(for: key, in: $textAnswers)
            )
        }
    }
    func singleChoiceInput(_ question: SurveyQuestion, key: String) -> some View {
        VStack(alignment: .leading, spacing: 18) {
            ForEach(question.allChoices) { choice in
                Button {
                    selectedSingleChoices[key] = choice
                    questionValidationErrors[key] = nil
                } label: {
                    HStack(spacing: 10) {
                        Image(systemName: selectedSingleChoices[key]?.id == choice.id ? "largecircle.fill.circle" : "circle")
                            .font(.system(size: 25))
                            .foregroundColor(selectedSingleChoices[key]?.id == choice.id ? Color("button_primary") : Color.black.opacity(0.72))

                        Text(choice.isOther ? localizedText("survey_response_other_option") : choice.text)
                            .font(.system(size: 19))
                            .foregroundColor(.black)
                    }
                }
                .buttonStyle(.plain)
            }

            if selectedSingleChoices[key]?.isOther == true {
                underlinedRawTextField(
                    localizedText("survey_response_other_answer"),
                    text: binding(for: key, in: $otherChoiceTexts)
                )
            }

            questionValidationMessage(for: key)
        }
    }
    func multipleChoiceInput(_ question: SurveyQuestion, key: String) -> some View {
        VStack(alignment: .leading, spacing: 18) {
            ForEach(question.allChoices) { choice in
                Button {
                    var selectedIDs = selectedMultipleChoiceIDs[key, default: []]
                    if selectedIDs.contains(choice.id) {
                        selectedIDs.remove(choice.id)
                    } else {
                        selectedIDs.insert(choice.id)
                    }
                    selectedMultipleChoiceIDs[key] = selectedIDs
                    questionValidationErrors[key] = nil
                } label: {
                    HStack(spacing: 10) {
                        Image(systemName: selectedMultipleChoiceIDs[key, default: []].contains(choice.id) ? "checkmark.square.fill" : "square")
                            .font(.system(size: 25))
                            .foregroundColor(selectedMultipleChoiceIDs[key, default: []].contains(choice.id) ? Color("button_primary") : Color.black.opacity(0.72))

                        Text(choice.isOther ? localizedText("survey_response_other_option") : choice.text)
                            .font(.system(size: 19))
                            .foregroundColor(.black)
                    }
                }
                .buttonStyle(.plain)
            }

            if selectedMultipleContainsOther(question, key: key) {
                underlinedRawTextField(
                    localizedText("survey_response_other_answer"),
                    text: binding(for: key, in: $otherChoiceTexts)
                )
            }

            questionValidationMessage(for: key)
        }
    }
}
