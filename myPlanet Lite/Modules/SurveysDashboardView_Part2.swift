import SwiftUI
import UIKit
import PhotosUI
import Network
import Combine

extension SurveysDashboardView {
    func fetchCompletionCount(for surveyId: String) async -> Int {
        let baseHost = serverHost.hasSuffix("/") ? serverHost : "\(serverHost)/"
        guard let url = URL(string: "\(baseHost)db/submissions/_find") else {
            return 0
        }

        let payload: [String: Any] = [
            "selector": [
                "type": "survey",
                "status": "complete",
                "team._id": selectedTeamId,
                "$or": [
                    ["parentId": surveyId],
                    ["parentId": ["$regex": "^\(surveyId)@"]]
                ]
            ],
            "limit": 50000,
            "fields": ["_id", "parentId"]
        ]

        do {
            let bodyData = try JSONSerialization.data(withJSONObject: payload)
            var request = URLRequest(url: url)
            request.httpMethod = "POST"
            request.setValue("application/json", forHTTPHeaderField: "Content-Type")
            if !authSessionCookie.isEmpty {
                request.setValue("AuthSession=\(authSessionCookie)", forHTTPHeaderField: "Cookie")
            }
            if !rememberedUsername.isEmpty, !rememberedPassword.isEmpty {
                let credentials = "\(rememberedUsername):\(rememberedPassword)"
                if let encoded = credentials.data(using: .utf8)?.base64EncodedString() {
                    request.setValue("Basic \(encoded)", forHTTPHeaderField: "Authorization")
                }
            }
            request.httpBody = bodyData

            let (data, response) = try await URLSession.shared.data(for: request)
            guard let httpResponse = response as? HTTPURLResponse,
                  (200...299).contains(httpResponse.statusCode) else {
                return 0
            }

            do {
                return try JSONDecoder().decode(SurveySubmissionsFindResponse.self, from: data).docs.count
            } catch { return 0 }
        } catch {
            return 0
        }
    }
    func surveyItem(
        from survey: SurveyDocument,
        submissionSurvey: SurveyDocument,
        isDownloaded: Bool,
        sourceServerHost: String,
        completedCount: Int
    ) -> SurveyItem {
        let sourceSurveyId = survey.sourceSurveyId?.trimmingCharacters(in: .whitespacesAndNewlines) ?? ""
        let tab: SurveyTab = sourceSurveyId.isEmpty ? .team : .imported
        let questionKey = survey.questions.count == 1 ? "survey_question_count_singular" : "survey_question_count_plural"
        let completedKey = completedCount == 1 ? "survey_completed_count_singular" : "survey_completed_count_plural"
        let questionText = String(format: localizedSurveyText(questionKey), survey.questions.count)
        let completedText = String(format: localizedSurveyText(completedKey), completedCount)
        let description = survey.description?.trimmingCharacters(in: .whitespacesAndNewlines)
        let downloadedText = isDownloaded ? " · \(localizedSurveyText("survey_downloaded_badge"))" : ""

        return SurveyItem(
            id: survey.id,
            tab: tab,
            survey: survey,
            submissionSurvey: submissionSurvey,
            isDownloaded: isDownloaded,
            sourceServerHost: sourceServerHost,
            title: survey.name.isEmpty ? "Sin titulo" : survey.name,
            description: description?.isEmpty == true ? nil : description,
            metadata: "\(questionText) · \(completedText)\(downloadedText)",
            status: dashboardStatus(for: survey.id)
        )
    }
    func dashboardStatus(for surveyId: String) -> SurveyStatus {
        switch SurveyLocalStatusStore.status(username: rememberedUsername, surveyId: surveyId) {
        case .new: return .new
        case .viewed: return .open
        case .completed: return .finish
        }
    }
    func localizedSurveyText(_ key: String) -> String {
        guard let path = Bundle.main.path(forResource: appLanguage, ofType: "lproj"),
              let bundle = Bundle(path: path) else {
            return NSLocalizedString(key, comment: "")
        }
        return bundle.localizedString(forKey: key, value: key, table: nil)
    }
    static let surveyLanguageCodes = ["en", "es", "fr", "pt", "ar", "so", "ne", "hi"]

    /// The original survey plus every language it was translated to on this device (and the one
    /// just opened), for the language picker on the survey's first screen.
    func surveyLanguageOptions(opened: SurveyDocument, original: SurveyDocument) -> [SurveyLanguageOption] {
        let names = Locale(identifier: appLanguage)
        func label(_ code: String) -> String {
            (names.localizedString(forLanguageCode: code) ?? code).capitalized(with: names)
        }
        var originalLabel = localizedSurveyText("survey_language_original")
        if let code = original.languageCode, !code.isEmpty {
            originalLabel += " (\(label(code)))"
        }
        var options = [SurveyLanguageOption(id: "original", label: originalLabel, survey: original)]
        for code in Self.surveyLanguageCodes where code != original.languageCode?.lowercased() {
            if opened.wasTranslatedWithAI && opened.languageCode == code {
                options.append(SurveyLanguageOption(id: code, label: label(code), survey: opened))
            } else if let cached = cachedTranslation(for: original, language: code) {
                options.append(SurveyLanguageOption(id: code, label: label(code), survey: cached.mergingSurveyStructure(from: original)))
            }
        }
        return options
    }

    var canTranslateSurveys: Bool {
        surveyTranslationsEnabled && aiConsentAccepted && !(openAIKey ?? "").isEmpty
    }

    /// The list never calls the AI: it only shows translations already made when a survey was opened.
    func cachedTranslationsIfAvailable(_ surveys: [SurveyDocument]) -> [SurveyDocument] {
        guard canTranslateSurveys else { return surveys }
        return surveys.map { survey in
            guard survey.languageCode?.lowercased() != appLanguage.lowercased(),
                  let cachedSurvey = cachedTranslation(for: survey) else { return survey }
            return cachedSurvey.mergingSurveyStructure(from: survey)
        }
    }

    /// Translates one survey when the user opens it, if the option is on; the result is cached.
    func translatedSurveyForOpening(_ displaySurvey: SurveyDocument, original: SurveyDocument) async -> SurveyDocument {
        guard canTranslateSurveys, let openAIKey,
              !displaySurvey.wasTranslatedWithAI,
              original.languageCode?.lowercased() != appLanguage.lowercased() else {
            return displaySurvey
        }
        if let cachedSurvey = cachedTranslation(for: original) {
            return cachedSurvey.mergingSurveyStructure(from: original)
        }
        guard let translated = await translateSurvey(original, apiKey: openAIKey)?.mergingSurveyStructure(from: original) else {
            surveyTranslationFailed = true
            return displaySurvey
        }
        saveCachedTranslation(translated, for: original)
        return translated
    }
    /// The survey in the app language, or nil if any text could not be translated (no key,
    /// network or API error). A failed translation is never shown as translated nor cached.
    func translateSurvey(_ survey: SurveyDocument, apiKey: String) async -> SurveyDocument? {
        async let name = translateText(survey.name, apiKey: apiKey)
        async let description = translateOptionalText(survey.description, apiKey: apiKey)
        guard let translatedQuestions = await translateQuestions(survey.questions, apiKey: apiKey),
              let translatedName = await name,
              let translatedDescription = await description else {
            return nil
        }

        return SurveyDocument(
            id: survey.id,
            rev: survey.rev,
            name: translatedName,
            description: translatedDescription.text,
            teamId: survey.teamId,
            sourceSurveyId: survey.sourceSurveyId,
            courseId: survey.courseId,
            passingPercentage: survey.passingPercentage,
            teamShareAllowed: survey.teamShareAllowed,
            createdDate: survey.createdDate,
            languageCode: appLanguage,
            questions: translatedQuestions,
            wasTranslatedWithAI: true
        )
    }
    func translateQuestions(_ questions: [SurveyQuestion], apiKey: String) async -> [SurveyQuestion]? {
        var translated: [SurveyQuestion] = []
        for question in questions {
            guard let body = await translateText(question.body, apiKey: apiKey) else { return nil }
            var choices: [SurveyQuestionChoice] = []
            for choice in question.choices {
                guard let text = await translateText(choice.text, apiKey: apiKey) else { return nil }
                choices.append(SurveyQuestionChoice(id: choice.id, text: text, isOther: choice.isOther))
            }
            translated.append(SurveyQuestion(
                id: question.id,
                body: body,
                type: question.type,
                choices: choices,
                correctChoice: question.correctChoice,
                hasOtherOption: question.hasOtherOption,
                scaleMax: question.scaleMax,
                marks: question.marks,
                isExam: question.isExam,
                isOptionalSurveyQuestion: question.isOptionalSurveyQuestion
            ))
        }
        return translated
    }
    /// Wraps the optional description so "no description" and "failed" can be told apart.
    struct OptionalTranslation { let text: String? }

    func translateOptionalText(_ text: String?, apiKey: String) async -> OptionalTranslation? {
        guard let text else { return OptionalTranslation(text: nil) }
        guard let translated = await translateText(text, apiKey: apiKey) else { return nil }
        return OptionalTranslation(text: translated)
    }
    /// The translated text, or nil when the request failed.
    func translateText(_ text: String, apiKey: String) async -> String? {
        let trimmed = text.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !trimmed.isEmpty else { return text }
        guard let url = URL(string: "https://api.openai.com/v1/chat/completions") else { return nil }
        // The language's English name ("Spanish"), clearer for the model than the code ("es").
        let languageName = Locale(identifier: "en").localizedString(forLanguageCode: appLanguage) ?? appLanguage

        let prompt = """
        Translate the following survey text to \(languageName).
        Keep any Markdown formatting exactly as it is.
        Preserve the original meaning, especially for yes/no style answers and negations.
        Respond with only the translated text and nothing else. If the text is already in \(languageName), return it unchanged.
        """
        let payload = OpenAIChatCompletionRequest(
            model: openAIModel,
            messages: [
                OpenAIChatCompletionRequest.Message(role: "system", content: prompt),
                OpenAIChatCompletionRequest.Message(role: "user", content: text)
            ],
            temperature: 0.2
        )

        do {
            var request = URLRequest(url: url)
            request.httpMethod = "POST"
            request.setValue("application/json", forHTTPHeaderField: "Content-Type")
            request.setValue("Bearer \(apiKey)", forHTTPHeaderField: "Authorization")
            request.httpBody = try JSONEncoder().encode(payload)

            let (data, response) = try await URLSession.shared.data(for: request)
            guard let httpResponse = response as? HTTPURLResponse,
                  (200...299).contains(httpResponse.statusCode),
                  let content = try JSONDecoder().decode(OpenAIChatCompletionResponse.self, from: data).choices.first?.message.content,
                  !content.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty else {
                appLog("[Surveys] translation failed: HTTP \((response as? HTTPURLResponse)?.statusCode ?? -1) model=\(openAIModel)")
                return nil
            }
            return content.trimmingCharacters(in: .whitespacesAndNewlines)
        } catch {
            appLog("[Surveys] translation failed: \(error.localizedDescription)")
            return nil
        }
    }
    var openAIKey: String? {
        guard let data = planetKeysData.data(using: .utf8),
              let keys = try? JSONDecoder().decode(StoredPlanetKeys.self, from: data) else {
            return nil
        }
        return keys.openai?.trimmingCharacters(in: .whitespacesAndNewlines)
    }
    var openAIModel: String {
        guard let data = planetAIModelsData.data(using: .utf8),
              let models = try? JSONDecoder().decode(StoredPlanetAIModels.self, from: data),
              let model = models.openai?.trimmingCharacters(in: .whitespacesAndNewlines),
              !model.isEmpty else {
            return "gpt-3.5-turbo"
        }
        return model
    }
    func cachedTranslation(for survey: SurveyDocument, language: String? = nil) -> SurveyDocument? {
        guard let data = UserDefaults.standard.data(forKey: translationCacheKey(for: survey, language: language)) else {
            return nil
        }
        return try? JSONDecoder().decode(SurveyDocument.self, from: data)
    }
    func saveCachedTranslation(_ translatedSurvey: SurveyDocument, for originalSurvey: SurveyDocument) {
        guard let data = try? JSONEncoder().encode(translatedSurvey) else { return }
        UserDefaults.standard.set(data, forKey: translationCacheKey(for: originalSurvey))
    }
    func translationCacheKey(for survey: SurveyDocument, language: String? = nil) -> String {
        let appLanguage = language ?? self.appLanguage
        let revisionKey = survey.rev ?? survey.createdDate ?? "unversioned"
        // v2: earlier builds cached failed translations (the original text marked as translated).
        return "survey_translation.v2.\(appLanguage).\(survey.id).\(revisionKey)"
    }
}
