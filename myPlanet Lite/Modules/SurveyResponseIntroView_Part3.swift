import SwiftUI
import UIKit
import PhotosUI
import Network
import Combine

extension SurveyResponseIntroView {
    func fetchExistingSubmissionIfNeeded() async -> SurveySubmissionSummary? {
        guard let courseId = submissionSurvey.courseId?.trimmingCharacters(in: .whitespacesAndNewlines),
              !courseId.isEmpty else {
            return nil
        }

        let parentId = "\(submissionSurvey.id)@\(courseId)"
        let submissionType = submissionSurvey.isExam ? "exam" : "survey"
        let selector: [String: Any]
        if submissionSurvey.isExam {
            selector = [
                "type": submissionType,
                "parentId": parentId,
                "user._id": NSNull(),
                "user.name": submissionUsername,
                "parent._rev": submissionSurvey.rev ?? NSNull()
            ]
        } else {
            selector = [
                "type": submissionType,
                "parentId": parentId,
                "user._id": couchUserId,
                "user.name": NSNull(),
                "parent._rev": NSNull()
            ]
        }
        let payload: [String: Any] = [
            "selector": selector,
            "limit": 1
        ]

        guard let bodyData = try? JSONSerialization.data(withJSONObject: payload, options: []) else { return nil }
        let baseHost = serverHost.hasSuffix("/") ? serverHost : "\(serverHost)/"
        guard let url = URL(string: "\(baseHost)db/submissions/_find") else { return nil }

        var request = URLRequest(url: url)
        request.httpMethod = "POST"
        request.setValue("application/json", forHTTPHeaderField: "Content-Type")
        addAuthenticationHeaders(to: &request)
        request.httpBody = bodyData

        do {
            let (data, response) = try await URLSession.shared.data(for: request)
            guard let httpResponse = response as? HTTPURLResponse,
                  (200...299).contains(httpResponse.statusCode) else {
                return nil
            }
            return try? JSONDecoder().decode(SurveySubmissionsFindResponse.self, from: data).docs.first
        } catch {
            return nil
        }
    }
    func authenticatedSubmissionPayload(
        answers: [SurveyAnswerPayload],
        existingSubmission: SurveySubmissionSummary?,
        questionTypes: [String]
    ) throws -> [String: Any] {
        let now = Int64(Date().timeIntervalSince1970 * 1000)
        let parentId = submissionSurvey.courseId?.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty == false
            ? "\(submissionSurvey.id)@\(submissionSurvey.courseId ?? "")"
            : submissionSurvey.id
        let submissionType = submissionSurvey.isExam ? "exam" : "survey"

        var fields: [String: Any] = [
            "type": submissionType,
            "parentId": parentId,
            "parent": surveyParentPayload(),
            "user": surveyUserPayload(),
            "team": [
                "_id": submissionSurvey.teamId ?? selectedTeamId,
                "name": selectedTeamName,
                "type": "local"
            ],
            "grade": answers.reduce(0) { $0 + $1.grade },
            "status": submissionStatus,
            "startTime": now,
            "lastUpdateTime": now,
            "source": planetCode,
            "parentCode": planetParentCode,
            "deviceName": UIDevice.current.model,
            "customDeviceName": UIDevice.current.name,
            // An edited submission keeps the app that created it, as myPlanet Lite on Android does.
            PlanetAppIdentity.fieldName: existingSubmission?.app ?? PlanetAppIdentity.appId
        ]
        if let id = existingSubmission?.id, !id.isEmpty {
            fields["_id"] = id
        }
        if let rev = existingSubmission?.rev, !rev.isEmpty {
            fields["_rev"] = rev
        }
        return try SurveySubmissionEncoding.authenticatedBody(
            fields: fields,
            answers: answers,
            questionTypes: questionTypes
        )
    }
    func surveyParentPayload() -> [String: Any] {
        [
            "_id": submissionSurvey.id,
            "_rev": submissionSurvey.rev ?? NSNull(),
            "name": submissionSurvey.name,
            "type": submissionSurvey.isExam ? "courses" : "surveys",
            "passingPercentage": submissionSurvey.passingPercentage ?? NSNull(),
            "teamShareAllowed": submissionSurvey.teamShareAllowed ?? false,
            "questions": submissionSurvey.questions.map { questionPayload($0) },
            "description": submissionSurvey.description ?? NSNull()
        ]
    }
    func questionPayload(_ question: SurveyQuestion) -> [String: Any] {
        [
            "body": question.body,
            "type": question.type ?? "input",
            "correctChoice": correctChoicePayload(question),
            "marks": question.marks ?? NSNull(),
            "choices": question.choices.map { choicePayload($0) },
            "hasOtherOption": question.hasOtherOption,
            "scaleMax": question.scaleMax ?? NSNull()
        ]
    }
    func choicePayload(_ choice: SurveyQuestionChoice) -> [String: Any] {
        [
            "id": choice.id,
            "text": choice.text,
            "isOther": choice.isOther
        ]
    }
    func correctChoicePayload(_ question: SurveyQuestion) -> Any {
        if question.correctChoices.count > 1 { return question.correctChoices }
        return question.correctChoice ?? NSNull()
    }
    func surveyUserPayload() -> [String: Any] {
        var payload: [String: Any] = [
            "_id": couchUserId,
            "name": submissionDisplayName,
            "planetCode": planetCode,
            "parentCode": planetParentCode,
            "betaEnabled": false
        ]

        addIfNotEmpty("firstName", firstName, to: &payload)
        addIfNotEmpty("middleName", middleName, to: &payload)
        addIfNotEmpty("lastName", lastName, to: &payload)
        addIfNotEmpty("email", respondentEmail, to: &payload)
        addIfNotEmpty("language", selectedRespondentLanguage, to: &payload)
        addIfNotEmpty("phoneNumber", respondentPhoneNumber, to: &payload)
        addIfNotEmpty("gender", selectedGender?.rawValue ?? "", to: &payload)
        addIfNotEmpty("level", selectedRespondentLevel, to: &payload)
        if hasRespondentBirthDate {
            payload["birthDate"] = formattedDate(respondentBirthDate)
            payload["age"] = calculatedAge(from: respondentBirthDate)
        } else if let year = Int(birthYear), year > 0 {
            payload["age"] = max(Calendar.current.component(.year, from: Date()) - year, 0)
        }
        return payload
    }
    func savePendingDraft(answers: [SurveyAnswerPayload], canReachServer: Bool) {
        let draft = SurveyResponseDraft(
            survey: survey,
            submissionSurvey: submissionSurvey,
            answersJSON: encodedAnswersJSON(from: answers),
            respondent: respondentDraft(),
            teamId: selectedTeamId,
            teamName: selectedTeamName,
            serverHost: serverHost,
            canReachServerWhenSaved: canReachServer
        )
        SurveyResponseDraftStore.save(draft)
        discardProgressDraft()
        onDraftSaved()
    }
    func respondentDraft() -> SurveyRespondentDraft {
        SurveyRespondentDraft(
            gender: selectedGender?.rawValue,
            birthYear: birthYear.trimmingCharacters(in: .whitespacesAndNewlines),
            firstName: firstName.trimmingCharacters(in: .whitespacesAndNewlines),
            middleName: middleName.trimmingCharacters(in: .whitespacesAndNewlines),
            lastName: lastName.trimmingCharacters(in: .whitespacesAndNewlines),
            birthDate: hasRespondentBirthDate ? respondentBirthDate : nil,
            email: respondentEmail.trimmingCharacters(in: .whitespacesAndNewlines),
            phoneNumber: respondentPhoneNumber.trimmingCharacters(in: .whitespacesAndNewlines),
            language: selectedRespondentLanguage,
            level: selectedRespondentLevel
        )
    }
    var submissionUsername: String {
        let remembered = rememberedUsername.trimmingCharacters(in: .whitespacesAndNewlines)
        return remembered.isEmpty ? "anonymous" : remembered
    }
    var couchUserId: String {
        "org.couchdb.user:\(submissionUsername)"
    }
    var submissionDisplayName: String {
        let trimmedDisplayName = profileDisplayName.trimmingCharacters(in: .whitespacesAndNewlines)
        return trimmedDisplayName.isEmpty ? submissionUsername : trimmedDisplayName
    }
    func addAuthenticationHeaders(to request: inout URLRequest) {
        if !authSessionCookie.isEmpty {
            request.setValue("AuthSession=\(authSessionCookie)", forHTTPHeaderField: "Cookie")
        }

        let username = rememberedUsername.trimmingCharacters(in: .whitespacesAndNewlines)
        if !username.isEmpty,
           !rememberedPassword.isEmpty,
           let encoded = "\(username):\(rememberedPassword)".data(using: .utf8)?.base64EncodedString() {
            request.setValue("Basic \(encoded)", forHTTPHeaderField: "Authorization")
        }
    }
    func addIfNotEmpty(_ key: String, _ value: String, to payload: inout [String: Any]) {
        let trimmed = value.trimmingCharacters(in: .whitespacesAndNewlines)
        if !trimmed.isEmpty {
            payload[key] = trimmed
        }
    }
    func formattedDate(_ date: Date) -> String {
        let formatter = DateFormatter()
        formatter.dateFormat = "yyyy-MM-dd"
        return formatter.string(from: date)
    }
    func calculatedAge(from birthDate: Date) -> Int {
        let components = Calendar.current.dateComponents([.year], from: birthDate, to: Date())
        return max(components.year ?? 0, 0)
    }
    func jsonObject<T: Encodable>(from value: T) -> Any? {
        guard let data = try? JSONEncoder().encode(value) else { return nil }
        return try? JSONSerialization.jsonObject(with: data, options: [.fragmentsAllowed])
    }
    func canReachConfiguredServer() async -> Bool {
        let baseHost = serverHost.hasSuffix("/") ? serverHost : "\(serverHost)/"
        let endpoint = hasAuthenticatedSubmissionContext ? "\(baseHost)db/submissions" : baseHost
        guard let url = URL(string: endpoint) else { return false }
        var request = URLRequest(url: url)
        request.httpMethod = "GET"
        request.timeoutInterval = 8
        if !authSessionCookie.isEmpty {
            request.setValue("AuthSession=\(authSessionCookie)", forHTTPHeaderField: "Cookie")
        }

        do {
            let (_, response) = try await URLSession.shared.data(for: request)
            guard let httpResponse = response as? HTTPURLResponse else { return false }
            return (200...499).contains(httpResponse.statusCode)
        } catch {
            return false
        }
    }
    func encodedAnswersJSON(from answers: [SurveyAnswerPayload]) -> String {
        guard let data = try? JSONEncoder().encode(answers),
              let text = String(data: data, encoding: .utf8) else {
            return "[]"
        }
        return text
    }
    func surveyAnswerPayload(for question: SurveyQuestion, submissionQuestion: SurveyQuestion?, index: Int? = nil) -> SurveyAnswerPayload {
        let questionForScoring = submissionQuestion ?? question
        let value = surveyAnswerValue(for: question, submissionQuestion: submissionQuestion, index: index)
        return SurveyAnswerPayload.survey(
            value: value,
            question: questionForScoring,
            isCorrect: questionForScoring.isExam ? ExamGradingService.isCorrect(value, for: questionForScoring) : nil
        )
    }

    func isCurrentExamAnswerCorrect(_ question: SurveyQuestion, index: Int?) -> Bool {
        let resolvedIndex = index ?? max(currentStep - firstQuestionStep, 0)
        let scoringQuestion = submissionQuestion(at: resolvedIndex) ?? question
        let value = surveyAnswerValue(for: question, submissionQuestion: scoringQuestion, index: resolvedIndex)
        return ExamGradingService.isCorrect(value, for: scoringQuestion)
    }

    func showFirstIncorrectExamAnswer(_ answers: [SurveyAnswerPayload]) {
        guard let index = answers.firstIndex(where: { !$0.passed }), displayedSurvey.questions.indices.contains(index) else {
            return
        }
        currentStep = firstQuestionStep + index
        questionValidationErrors[answerKey(for: displayedSurvey.questions[index], index: index)] = "course_exam_incorrect"
    }

    var submissionStatus: String {
        if submissionSurvey.isExam,
           submissionSurvey.questions.contains(where: { ["input", "textarea"].contains($0.normalizedType) }) {
            return "requires grading"
        }
        return "complete"
    }
    func surveyAnswerValue(for question: SurveyQuestion, submissionQuestion: SurveyQuestion?, index: Int? = nil) -> SurveyAnswerValue {
        let key = answerKey(for: question, index: index)
        // Las opciones se guardan siempre en el idioma original de la encuesta, aunque se muestren traducidas.
        let originalQuestion = submissionQuestion ?? originalSubmissionQuestion(for: question, index: index)
        switch question.normalizedType {
        case "select":
            guard let selectedChoice = selectedSingleChoices[key] else {
                return .choice(SurveyQuestionChoice(id: "", text: "", isOther: false))
            }
            if selectedChoice.isOther {
                return .choice(otherChoice(for: key))
            }
            return .choice(submissionChoice(matching: selectedChoice, displayedIn: question, in: originalQuestion) ?? selectedChoice)
        case "selectmultiple":
            return .choices(selectedMultipleChoices(for: question, submissionQuestion: originalQuestion, index: index))
        case "ratingscale":
            return .text("\(ratingAnswers[key, default: 0])")
        case "input", "textarea":
            return .text(SurveySubmissionEncoding.trimmedText(textAnswers[key, default: ""]))
        default:
            return .text(SurveySubmissionEncoding.trimmedText(textAnswers[key, default: ""]))
        }
    }
    func selectedMultipleChoices(for question: SurveyQuestion) -> [SurveyQuestionChoice] {
        selectedMultipleChoices(for: question, submissionQuestion: nil, index: nil)
    }
    func selectedMultipleChoices(for question: SurveyQuestion, submissionQuestion: SurveyQuestion? = nil, index: Int? = nil) -> [SurveyQuestionChoice] {
        let key = answerKey(for: question, index: index)
        let selectedIDs = selectedMultipleChoiceIDs[key, default: []]
        return question.allChoices.compactMap { choice in
            guard selectedIDs.contains(choice.id) else { return nil }
            return choice.isOther ? otherChoice(for: key) : (submissionChoice(matching: choice, displayedIn: question, in: submissionQuestion) ?? choice)
        }
    }
    func answerKey(for question: SurveyQuestion, index: Int? = nil) -> String {
        if let index {
            return "question:\(index)"
        }
        let currentIndex = currentStep - firstQuestionStep
        if displayedSurvey.questions.indices.contains(currentIndex) {
            return "question:\(currentIndex)"
        }
        if let locatedIndex = displayedSurvey.questions.firstIndex(where: {
            $0.id == question.id && $0.body == question.body && $0.normalizedType == question.normalizedType
        }) {
            return "question:\(locatedIndex)"
        }
        return question.storageKey
    }
    func submissionQuestion(at index: Int) -> SurveyQuestion? {
        submissionSurvey.questions.indices.contains(index) ? submissionSurvey.questions[index] : nil
    }
    func originalSubmissionQuestion(for question: SurveyQuestion, index: Int?) -> SurveyQuestion? {
        if let index {
            return submissionQuestion(at: index)
        }
        guard let locatedIndex = displayedSurvey.questions.firstIndex(where: { $0.storageKey == question.storageKey }) else {
            return nil
        }
        return submissionQuestion(at: locatedIndex)
    }
    /// Devuelve la opción en el idioma original (la de `submissionSurvey`) que corresponde a la opción
    /// mostrada, que puede estar traducida. Primero busca por id; si no coincide, usa la misma posición.
    func submissionChoice(
        matching choice: SurveyQuestionChoice,
        displayedIn displayQuestion: SurveyQuestion? = nil,
        in question: SurveyQuestion?
    ) -> SurveyQuestionChoice? {
        guard let question else { return nil }
        if let originalChoice = question.choices.first(where: { $0.id == choice.id }) {
            return originalChoice
        }
        if let displayQuestion,
           let position = displayQuestion.choices.firstIndex(where: { $0.id == choice.id && $0.text == choice.text }),
           question.choices.indices.contains(position) {
            return question.choices[position]
        }
        return question.choices.first { $0.text == choice.text }
    }
    func otherChoice(for key: String) -> SurveyQuestionChoice {
        SurveyQuestionChoice(
            id: SurveyQuestionChoice.other.id,
            text: otherChoiceText(for: key),
            isOther: true
        )
    }
    func otherChoiceText(for key: String) -> String {
        SurveySubmissionEncoding.trimmedText(otherChoiceTexts[key, default: ""])
    }
    var isEmailValidIfPresent: Bool {
        let trimmedEmail = respondentEmail.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !trimmedEmail.isEmpty else { return true }
        let pattern = #"^[A-Z0-9._%+-]+@[A-Z0-9.-]+\.[A-Z]{2,}$"#
        return trimmedEmail.range(of: pattern, options: [.regularExpression, .caseInsensitive]) != nil
    }
    var isPhoneValidIfPresent: Bool {
        guard !respondentPhoneNumber.isEmpty else { return true }
        return respondentPhoneNumber.unicodeScalars.allSatisfy {
            CharacterSet.decimalDigits.contains($0) && $0.isASCII
        }
    }
    var selectedLanguageDisplayName: String? {
        availableLanguages.first { $0.value == selectedRespondentLanguage }?.displayName
    }
    var selectedLevelDisplayName: String? {
        availableLevels.first { $0.value == selectedRespondentLevel }?.displayName
    }
    var availableLanguages: [(displayName: String, value: String)] {
        [
            ("English", "English"),
            ("Español", "Spanish"),
            ("Français", "French"),
            ("Português", "Portuguese"),
            ("العربية", "Arabic"),
            ("Soomaali", "Somali"),
            ("नेपाली", "Nepali"),
            ("हिन्दी", "Hindi")
        ]
    }
    var availableLevels: [(displayName: String, value: String)] {
        let language = selectedRespondentLanguage.isEmpty ? languageValue(for: appLanguage) : selectedRespondentLanguage
        return levelOptionsByLanguage[language, default: levelOptionsByLanguage["English", default: []]]
    }
    func languageValue(for code: String) -> String {
        switch code.lowercased() {
        case "es": return "Spanish"
        case "fr": return "French"
        case "hi": return "Hindi"
        case "ne": return "Nepali"
        case "pt": return "Portuguese"
        case "ar": return "Arabic"
        case "so": return "Somali"
        default: return "English"
        }
    }
    var levelOptionsByLanguage: [String: [(displayName: String, value: String)]] {
        [
            "Spanish": [
                ("Principiante", "Beginner"),
                ("Intermedio", "Intermediate"),
                ("Avanzado", "Advanced"),
                ("Experto", "Expert")
            ],
            "English": [
                ("Beginner", "Beginner"),
                ("Intermediate", "Intermediate"),
                ("Advanced", "Advanced"),
                ("Expert", "Expert")
            ],
            "French": [
                ("Débutant", "Beginner"),
                ("Intermédiaire", "Intermediate"),
                ("Avancé", "Advanced"),
                ("Expert", "Expert")
            ],
            "Hindi": [
                ("शुरुआती", "Beginner"),
                ("मध्यम", "Intermediate"),
                ("उन्नत", "Advanced"),
                ("विशेषज्ञ", "Expert")
            ],
            "Nepali": [
                ("सुरुआती", "Beginner"),
                ("मध्यम", "Intermediate"),
                ("उन्नत", "Advanced"),
                ("विशेषज्ञ", "Expert")
            ],
            "Portuguese": [
                ("Iniciante", "Beginner"),
                ("Intermediário", "Intermediate"),
                ("Avançado", "Advanced"),
                ("Especialista", "Expert")
            ],
            "Arabic": [
                ("مبتدئ", "Beginner"),
                ("متوسط", "Intermediate"),
                ("متقدم", "Advanced"),
                ("خبير", "Expert")
            ],
            "Somali": [
                ("Bilow", "Beginner"),
                ("Dhexe", "Intermediate"),
                ("Sare", "Advanced"),
                ("Khabiir", "Expert")
            ]
        ]
    }
    func localizedText(_ key: String) -> String {
        if let path = Bundle.main.path(forResource: appLanguage, ofType: "lproj"),
           let bundle = Bundle(path: path) {
            let localized = bundle.localizedString(forKey: key, value: key, table: nil)
            if localized != key {
                return localized
            }
        }
        if let path = Bundle.main.path(forResource: "en", ofType: "lproj"),
           let bundle = Bundle(path: path) {
            return bundle.localizedString(forKey: key, value: key, table: nil)
        }
        return NSLocalizedString(key, comment: "")
    }
}
