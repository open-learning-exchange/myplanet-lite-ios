import SwiftUI
import UIKit

extension SurveyResponseIntroView {
    @ViewBuilder
    func questionValidationMessage(for key: String) -> some View {
        if let messageKey = questionValidationErrors[key] {
            Text(localizedText(messageKey))
                .font(.system(size: 13, weight: .medium))
                .foregroundColor(.red)
        }
    }
    func ratingScaleInput(_ question: SurveyQuestion, key: String) -> some View {
        let maximumRating = surveyScaleMaximum(question.scaleMax)
        let columnCount: Int
        switch maximumRating {
        case 8:
            columnCount = 4
        case 5:
            columnCount = 5
        default:
            columnCount = 3
        }
        let columns = Array(
            repeating: GridItem(.flexible(), spacing: 12),
            count: columnCount
        )

        return VStack(alignment: .leading, spacing: 14) {
            LazyVGrid(columns: columns, spacing: 12) {
                ForEach(1...(maximumRating == 7 ? 6 : maximumRating), id: \.self) { rating in
                    ratingScaleButton(rating, maximumRating: maximumRating, key: key)
                }
            }

            if maximumRating == 7 {
                LazyVGrid(columns: columns, spacing: 12) {
                    Color.clear
                        .frame(height: 68)
                    ratingScaleButton(7, maximumRating: maximumRating, key: key)
                    Color.clear
                        .frame(height: 68)
                }
                .accessibilityElement(children: .contain)
            }

            questionValidationMessage(for: key)
        }
    }
    func ratingScaleButton(_ rating: Int, maximumRating: Int, key: String) -> some View {
        let isSelected = ratingAnswers[key] == rating

        return Button {
            ratingAnswers[key] = rating
            questionValidationErrors[key] = nil
        } label: {
            Text("\(rating)")
                .font(.system(size: 16, weight: isSelected ? .semibold : .regular))
                .foregroundColor(.black)
                .frame(maxWidth: .infinity)
                .frame(height: 68)
                .background(ratingScaleColor(for: rating, maximumRating: maximumRating))
                .clipShape(RoundedRectangle(cornerRadius: 12))
                .overlay {
                    RoundedRectangle(cornerRadius: 12)
                        .stroke(
                            isSelected ? Color("button_primary") : Color.clear,
                            lineWidth: 3
                        )
                }
        }
        .buttonStyle(.plain)
        .accessibilityLabel("\(rating)")
        .accessibilityAddTraits(isSelected ? .isSelected : [])
    }
    func ratingScaleColor(for rating: Int, maximumRating: Int) -> Color {
        let colors: [Color] = [
            Color(red: 0.94, green: 0.72, blue: 0.87),
            Color(red: 0.95, green: 0.77, blue: 0.85),
            Color(red: 0.96, green: 0.81, blue: 0.82),
            Color(red: 0.97, green: 0.84, blue: 0.79),
            Color(red: 0.98, green: 0.89, blue: 0.78),
            Color(red: 0.99, green: 0.94, blue: 0.78),
            Color(red: 0.94, green: 0.93, blue: 0.76),
            Color(red: 0.87, green: 0.91, blue: 0.79),
            Color(red: 0.80, green: 0.90, blue: 0.83)
        ]
        guard maximumRating > 1 else { return colors[0] }
        let normalizedPosition = Double(rating - 1) / Double(maximumRating - 1)
        let colorIndex = Int((normalizedPosition * Double(colors.count - 1)).rounded())
        return colors[min(max(colorIndex, 0), colors.count - 1)]
    }
    func selectedMultipleContainsOther(_ question: SurveyQuestion, key: String) -> Bool {
        let selectedIDs = selectedMultipleChoiceIDs[key, default: []]
        return question.allChoices.contains { choice in
            selectedIDs.contains(choice.id) && choice.isOther
        }
    }
    func underlinedRawTextField(_ placeholder: String, text: Binding<String>) -> some View {
        VStack(alignment: .leading, spacing: 6) {
            TextField(placeholder, text: text)
                .font(.system(size: 16))
                .foregroundColor(.black)

            Rectangle()
                .fill(Color.black.opacity(0.65))
                .frame(height: 1)
        }
    }
    func underlinedTextField(_ key: String, text: Binding<String>) -> some View {
        VStack(alignment: .leading, spacing: 6) {
            TextField(localizedText(key), text: text)
                .font(.system(size: 16))
                .foregroundColor(.black)
                .textInputAutocapitalization(.words)

            Rectangle()
                .fill(Color.black.opacity(0.65))
                .frame(height: 1)
        }
    }
    func genderOption(_ gender: RespondentGender) -> some View {
        Button {
            selectedGender = selectedGender == gender ? nil : gender
        } label: {
            HStack(spacing: 10) {
                Image(systemName: selectedGender == gender ? "largecircle.fill.circle" : "circle")
                    .font(.system(size: 20))
                    .foregroundColor(selectedGender == gender ? Color("button_primary") : Color.black.opacity(0.72))

                Text(localizedText(gender.title))
                    .font(.system(size: 15))
                    .foregroundColor(.black)
            }
        }
        .buttonStyle(.plain)
    }
    var footer: some View {
        HStack(spacing: 12) {
            Button {
                moveToPreviousStep()
            } label: {
                Text(localizedText("survey_response_previous"))
                    .font(.system(size: 16, weight: .medium))
                    .foregroundColor(currentStep == 1 ? .gray : .white)
                    .frame(maxWidth: .infinity)
                    .frame(height: 56)
                    .background(currentStep == 1 ? Color.gray.opacity(0.22) : Color("button_primary"))
                    .clipShape(Capsule())
            }
            .disabled(currentStep == 1)

            Button {
                if isLastStep {
                    Task { await submitOrSaveDraft() }
                } else {
                    moveToNextStep()
                }
            } label: {
                Group {
                    if isSubmitting {
                        ProgressView()
                            .tint(.white)
                    } else {
                        Text(localizedText(isLastStep ? "survey_response_submit" : "survey_response_next"))
                            .font(.system(size: 16, weight: .semibold))
                    }
                }
                .foregroundColor(.white)
                .frame(maxWidth: .infinity)
                .frame(height: 56)
                .background(Color("button_primary"))
                .clipShape(Capsule())
            }
            .disabled(isSubmitting)
        }
        .padding(.horizontal, 22)
        .padding(.top, 14)
        .padding(.bottom, 28)
        .background(Color.white)
    }
    var isLastStep: Bool {
        currentStep >= totalSteps
    }
    func moveToPreviousStep() {
        guard currentStep > 1 else { return }
        currentStep -= 1
        saveProgressDraft()
    }
    func moveToNextStep() {
        if currentStep == 1, includeAdditionalDetails {
            synchronizeBirthDateWithBirthYear()
            currentStep = 2
            saveProgressDraft()
            return
        }

        if currentStep == 4 {
            showEmailValidationError = !isEmailValidIfPresent
            showPhoneValidationError = !isPhoneValidIfPresent
            if showEmailValidationError || showPhoneValidationError {
                return
            }
        }

        if let question = questionForCurrentStep, !validateQuestionAnswer(question) {
            return
        }

        if currentStep < totalSteps {
            currentStep += 1
            saveProgressDraft()
        }
    }
    func synchronizeBirthDateWithBirthYear() {
        let calendar = Calendar.current
        let currentYear = calendar.component(.year, from: Date())
        guard let year = Int(birthYear),
              (1900...currentYear).contains(year) else {
            return
        }

        let existingComponents = calendar.dateComponents([.month, .day], from: respondentBirthDate)
        let month = existingComponents.month ?? 1
        var components = DateComponents(year: year, month: month, day: 1)
        guard let firstDayOfMonth = calendar.date(from: components),
              let validDays = calendar.range(of: .day, in: .month, for: firstDayOfMonth) else {
            return
        }

        components.day = min(existingComponents.day ?? 1, validDays.count)
        guard let synchronizedDate = calendar.date(from: components) else {
            return
        }

        respondentBirthDate = synchronizedDate
    }
    var questionForCurrentStep: SurveyQuestion? {
        let index = currentStep - firstQuestionStep
        guard displayedSurvey.questions.indices.contains(index) else { return nil }
        return displayedSurvey.questions[index]
    }
    func binding(for key: String, in dictionary: Binding<[String: String]>) -> Binding<String> {
        Binding(
            get: { dictionary.wrappedValue[key, default: ""] },
            set: {
                dictionary.wrappedValue[key] = $0
                questionValidationErrors[key] = nil
            }
        )
    }
    func validateQuestionAnswer(_ question: SurveyQuestion, index: Int? = nil) -> Bool {
        let key = answerKey(for: question, index: index)
        questionValidationErrors[key] = nil

        switch question.normalizedType {
        case "textarea", "input":
            if SurveySubmissionEncoding.trimmedText(textAnswers[key, default: ""]).isEmpty {
                questionValidationErrors[key] = "survey_response_answer_required"
                return false
            }
        case "select":
            guard let selectedChoice = selectedSingleChoices[key] else {
                if question.isOptionalSurveyQuestion {
                    return true
                }
                questionValidationErrors[key] = "survey_response_select_required"
                return false
            }
            if selectedChoice.isOther, otherChoiceTexts[key, default: ""].trimmingCharacters(in: .whitespacesAndNewlines).isEmpty {
                questionValidationErrors[key] = "survey_response_other_required"
                return false
            }
            if question.isExam && !isCurrentExamAnswerCorrect(question, index: index) {
                questionValidationErrors[key] = "course_exam_incorrect"
                return false
            }
        case "selectmultiple":
            let answerChoices = selectedMultipleChoices(for: question, index: index)
            guard !answerChoices.isEmpty else {
                if question.isOptionalSurveyQuestion {
                    return true
                }
                questionValidationErrors[key] = "survey_response_select_required"
                return false
            }
            if selectedMultipleContainsOther(question, key: key),
               otherChoiceTexts[key, default: ""].trimmingCharacters(in: .whitespacesAndNewlines).isEmpty {
                questionValidationErrors[key] = "survey_response_other_required"
                return false
            }
            if question.isExam && !isCurrentExamAnswerCorrect(question, index: index) {
                questionValidationErrors[key] = "course_exam_incorrect"
                return false
            }
        case "ratingscale":
            let rating = ratingAnswers[key, default: 0]
            if !(1...surveyScaleMaximum(question.scaleMax)).contains(rating) {
                questionValidationErrors[key] = "survey_response_answer_required"
                return false
            }
        default:
            if !question.isOptionalSurveyQuestion,
               textAnswers[key, default: ""].trimmingCharacters(in: .whitespacesAndNewlines).isEmpty {
                questionValidationErrors[key] = "survey_response_answer_required"
                return false
            }
        }

        _ = surveyAnswerPayload(for: question, submissionQuestion: nil, index: index)
        return true
    }
    func validateAllRequiredQuestions() -> Bool {
        for (index, question) in displayedSurvey.questions.enumerated() {
            if !validateQuestionAnswer(question, index: index) {
                currentStep = firstQuestionStep + index
                return false
            }
        }
        return true
    }
    func step(for question: SurveyQuestion) -> Int {
        guard let index = displayedSurvey.questions.firstIndex(where: { $0.storageKey == question.storageKey }) else {
            return currentStep
        }
        return firstQuestionStep + index
    }
    @MainActor
    func submitOrSaveDraft() async {
        saveProgressDraft()
        if let question = questionForCurrentStep, !validateQuestionAnswer(question) {
            return
        }
        guard validateAllRequiredQuestions() else { return }

        isSubmitting = true
        let answerPayloads = displayedSurvey.questions.enumerated().map { index, question in
            surveyAnswerPayload(for: question, submissionQuestion: submissionQuestion(at: index), index: index)
        }
        if submissionSurvey.isExam {
            let requiredPercentage = submissionSurvey.passingPercentage ?? 100
            let percentage = ExamGradingService.percentage(
                answers: answerPayloads,
                questions: submissionSurvey.questions
            )
            guard percentage >= requiredPercentage else {
                isSubmitting = false
                showFirstIncorrectExamAnswer(answerPayloads)
                return
            }
        }
        let canReachServer = await canReachConfiguredServer()
        if shouldSavePendingOnly && !canReachServer {
            savePendingDraft(answers: answerPayloads, canReachServer: false)
            onSubmissionCompleted()
            isSubmitting = false
            draftSavedMessageKey = "survey_response_saved_pending"
            showDraftSavedAlert = true
            return
        }
        submissionReachedServer = false
        let normalizedAnswers = normalizedAnswersForDirectSubmission(answerPayloads)
        let didSubmit = await submitSurvey(answers: normalizedAnswers)
        isSubmitting = false

        if didSubmit {
            SurveyResponseDraftStore.remove(surveyId: displayedSurvey.id, teamId: selectedTeamId)
            discardProgressDraft()
            SurveyLocalStatusStore.set(.completed, username: submissionUsername, surveyId: displayedSurvey.id)
            onDraftSaved()
            onSubmissionCompleted()
            draftSavedMessageKey = "survey_response_submitted"
            showDraftSavedAlert = true
        } else {
            savePendingDraft(answers: normalizedAnswers, canReachServer: canReachServer)
            draftSavedMessageKey = submissionReachedServer
                ? "survey_response_saved_server_error"
                : "survey_response_saved_offline"
            showDraftSavedAlert = true
        }
    }
    func submitSurvey(answers: [SurveyAnswerPayload]) async -> Bool {
        if hasAuthenticatedSubmissionContext {
            return await submitAuthenticatedSurvey(answers: answers)
        }
        return await submitPublicSurvey(answers: answers)
    }
    var hasAuthenticatedSubmissionContext: Bool {
        !rememberedUsername.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty
            || !authSessionCookie.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty
    }
    func submitAuthenticatedSurvey(answers: [SurveyAnswerPayload]) async -> Bool {
        let existingSubmission = await fetchExistingSubmissionIfNeeded()
        let baseHost = serverHost.hasSuffix("/") ? serverHost : "\(serverHost)/"
        guard let url = URL(string: "\(baseHost)db/submissions") else { return false }
        let questionTypes = submissionSurvey.questions.map(\.normalizedType)
        let payload: [String: Any]
        let bodyData: Data
        do {
            payload = try authenticatedSubmissionPayload(
                answers: answers,
                existingSubmission: existingSubmission,
                questionTypes: questionTypes
            )
            bodyData = try SurveySubmissionEncoding.encodeAndValidate(
                body: payload,
                questionTypes: questionTypes,
                authenticated: true
            )
        } catch {
            return false
        }

        var request = URLRequest(url: url)
        request.httpMethod = "POST"
        request.setValue("application/json; charset=utf-8", forHTTPHeaderField: "Content-Type")
        addAuthenticationHeaders(to: &request)
        request.httpBody = bodyData

        do {
            let (data, response) = try await URLSession.shared.data(for: request)
            guard let httpResponse = response as? HTTPURLResponse else { return false }
            submissionReachedServer = true
            if !(200...299).contains(httpResponse.statusCode) {
                appLog("[Survey] Submission HTTP \(httpResponse.statusCode): \(String(data: data, encoding: .utf8) ?? "")")
            }
            return (200...299).contains(httpResponse.statusCode)
        } catch {
            return false
        }
    }
    func normalizedAnswersForDirectSubmission(_ answers: [SurveyAnswerPayload]) -> [SurveyAnswerPayload] {
        answers.enumerated().map { index, answer in
            guard submissionSurvey.questions.indices.contains(index) else { return answer }
            let question = submissionSurvey.questions[index]
            let value: SurveyAnswerValue
            switch question.normalizedType {
            case "input", "textarea", "ratingscale":
                switch answer.value {
                case .text(let text): value = .text(SurveySubmissionEncoding.trimmedText(text))
                case .choice(let choice): value = .text(SurveySubmissionEncoding.trimmedText(choice.text))
                case .choices(let choices): value = .text(SurveySubmissionEncoding.trimmedText(choices.map(\.text).joined(separator: ", ")))
                }
            case "select":
                switch answer.value {
                case .choice(let choice): value = .choice(question.originalChoice(for: choice))
                case .choices(let choices): value = .choice(choices.first.map(question.originalChoice(for:)) ?? SurveyQuestionChoice(id: "", text: ""))
                case .text(let text):
                    value = .choice(question.choices.first { $0.id == text || $0.text == text }
                        ?? SurveyQuestionChoice(id: text, text: text))
                }
            case "selectmultiple":
                switch answer.value {
                case .choices(let choices): value = .choices(choices.map(question.originalChoice(for:)))
                case .choice(let choice): value = .choices([question.originalChoice(for: choice)])
                case .text(let text): value = .choices([SurveyQuestionChoice(id: text, text: text)])
                }
            default:
                value = answer.value
            }
            return SurveyAnswerPayload(value: value, mistakes: answer.mistakes, passed: answer.passed, grade: answer.grade)
        }
    }
    func submitPublicSurvey(answers: [SurveyAnswerPayload]) async -> Bool {
        let baseHost = serverHost.hasSuffix("/") ? serverHost : "\(serverHost)/"
        guard let url = URL(string: "\(baseHost)api/public/surveys/\(selectedTeamId)/\(displayedSurvey.id)/submissions") else { return false }
        let questionTypes = submissionSurvey.questions.map(\.normalizedType)
        let payload: [String: Any]
        let bodyData: Data
        do {
            payload = try SurveySubmissionEncoding.publicBody(
                answers: answers,
                questionTypes: questionTypes
            )
            bodyData = try SurveySubmissionEncoding.encodeAndValidate(
                body: payload,
                questionTypes: questionTypes,
                authenticated: false
            )
        } catch {
            return false
        }

        var request = URLRequest(url: url)
        request.httpMethod = "POST"
        request.setValue("application/json", forHTTPHeaderField: "Content-Type")
        request.httpBody = bodyData

        do {
            let (_, response) = try await URLSession.shared.data(for: request)
            guard let httpResponse = response as? HTTPURLResponse else { return false }
            return (200...299).contains(httpResponse.statusCode)
        } catch {
            return false
        }
    }
}
