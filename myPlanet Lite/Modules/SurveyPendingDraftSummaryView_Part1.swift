import SwiftUI
import UIKit
import PhotosUI
import Network
import Combine

extension SurveyPendingDraftSummaryView {
    var answers: [SurveyAnswerPayload] {
        guard let data = draft.answersJSON.data(using: .utf8),
              let answers = try? JSONDecoder().decode([SurveyAnswerPayload].self, from: data) else {
            return []
        }
        return answers
    }
    var body: some View {
        VStack(spacing: 0) {
            HStack {
                Button {
                    dismiss()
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

            ScrollView {
                VStack(alignment: .leading, spacing: 18) {
                    Text(draft.survey.name.isEmpty ? NSLocalizedString("survey_pending_untitled", comment: "") : draft.survey.name)
                        .font(.system(size: 28, weight: .bold))
                        .foregroundColor(.black)
                        .fixedSize(horizontal: false, vertical: true)

                    if let description = draft.survey.description?.trimmingCharacters(in: .whitespacesAndNewlines),
                       !description.isEmpty {
                        MarkdownPreservingLineBreaksText(text: description, font: .system(size: 17), color: .gray)
                    }

                    Text(LocalizedStringKey("survey_pending_summary"))
                        .font(.title3.weight(.semibold))
                        .foregroundColor(.black)

                    ForEach(Array(draft.survey.questions.enumerated()), id: \.offset) { index, question in
                        VStack(alignment: .leading, spacing: 8) {
                            Text(question.body)
                                .font(.headline)
                                .foregroundColor(.black)
                            Text(answerSummary(for: answers.indices.contains(index) ? answers[index].value : .text("")))
                                .font(.subheadline)
                                .foregroundColor(.gray)
                                .fixedSize(horizontal: false, vertical: true)
                        }
                        .padding()
                        .frame(maxWidth: .infinity, alignment: .leading)
                        .background(Color(white: 0.97))
                        .cornerRadius(8)
                    }

                    if let statusMessage {
                        Text(statusMessage)
                            .font(.subheadline.weight(.semibold))
                            .foregroundColor(canReachServer ? Color("greenOleLogo") : .red)
                    }

                    if let submissionErrorMessage {
                        Text(submissionErrorMessage)
                            .font(.subheadline.weight(.semibold))
                            .foregroundColor(.red)
                            .fixedSize(horizontal: false, vertical: true)
                    }
                }
                .padding(22)
            }

            VStack(spacing: 10) {
                Button {
                    Task { await sendPendingDraft() }
                } label: {
                    Group {
                        if isSubmitting {
                            ProgressView()
                                .tint(.white)
                        } else {
                            Text(LocalizedStringKey("survey_response_submit"))
                                .font(.system(size: 18, weight: .semibold))
                        }
                    }
                    .foregroundColor(.white)
                    .frame(maxWidth: .infinity)
                    .frame(height: 56)
                    .background((canReachServer && !isCheckingServer && !isSubmitting) ? Color("button_primary") : Color.gray.opacity(0.45))
                    .clipShape(Capsule())
                }
                .disabled(!canReachServer || isCheckingServer || isSubmitting)

                Button {
                    showDeleteConfirmation = true
                } label: {
                    Text(LocalizedStringKey("delete"))
                        .font(.system(size: 17, weight: .semibold))
                        .foregroundColor(.red)
                        .frame(maxWidth: .infinity)
                        .frame(height: 48)
                        .overlay(Capsule().stroke(Color.red, lineWidth: 1))
                }
                .disabled(isSubmitting)
            }
            .padding(.horizontal, 22)
            .padding(.vertical, 14)
            .background(Color.white)
        }
        .background(Color.white.ignoresSafeArea())
        .task {
            while !Task.isCancelled {
                await refreshServerReachability()
                try? await Task.sleep(nanoseconds: 3_000_000_000)
            }
        }
        .alert(LocalizedStringKey("survey_pending_delete_title"), isPresented: $showDeleteConfirmation) {
            Button(LocalizedStringKey("cancel"), role: .cancel) {}
            Button(LocalizedStringKey("delete"), role: .destructive) {
                deletePendingDraft()
            }
        } message: {
            Text(LocalizedStringKey("survey_pending_delete_message"))
        }
    }
    func deletePendingDraft() {
        SurveyResponseDraftStore.remove(id: draft.id)
        onSent()
        dismiss()
    }
    func answerSummary(for value: SurveyAnswerValue) -> String {
        switch value {
        case .text(let text):
            return text.isEmpty ? NSLocalizedString("survey_pending_no_answer", comment: "") : text
        case .choice(let choice):
            return choice.text.isEmpty ? NSLocalizedString("survey_pending_no_answer", comment: "") : choice.text
        case .choices(let choices):
            let text = choices.map(\.text).filter { !$0.isEmpty }.joined(separator: ", ")
            return text.isEmpty ? NSLocalizedString("survey_pending_no_answer", comment: "") : text
        }
    }
    @MainActor
    func refreshServerReachability() async {
        let isInitialCheck = statusMessage == nil
        if isInitialCheck {
            isCheckingServer = true
        }
        canReachServer = await canReachConfiguredServer()
        statusMessage = canReachServer
            ? NSLocalizedString("survey_pending_server_available", comment: "")
            : NSLocalizedString("survey_pending_server_unavailable", comment: "")
        if isInitialCheck {
            isCheckingServer = false
        }
    }
    @MainActor
    func sendPendingDraft() async {
        submissionErrorMessage = nil
        canReachServer = await canReachConfiguredServer()
        guard canReachServer else {
            statusMessage = NSLocalizedString("survey_pending_server_unavailable", comment: "")
            return
        }
        isSubmitting = true
        let didSubmit = await submitSurvey()
        isSubmitting = false
        if didSubmit {
            SurveyResponseDraftStore.remove(id: draft.id)
            onSent()
            dismiss()
        } else {
            statusMessage = NSLocalizedString("survey_pending_submit_failed", comment: "")
        }
    }
    func submitSurvey() async -> Bool {
        if hasAuthenticatedSubmissionContext {
            return await submitAuthenticatedSurvey()
        }
        return await submitPublicSurvey()
    }
    var hasAuthenticatedSubmissionContext: Bool {
        !rememberedUsername.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty
            || !authSessionCookie.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty
    }
    func submitAuthenticatedSurvey() async -> Bool {
        let existingSubmission = await fetchExistingSubmissionIfNeeded()
        let baseHost = serverHost.hasSuffix("/") ? serverHost : "\(serverHost)/"
        guard let url = URL(string: "\(baseHost)db/submissions") else { return false }
        let questionTypes = draft.submissionSurvey.questions.map(\.normalizedType)
        let submissionAnswers = normalizedAnswersForSubmission()
        let payload: [String: Any]
        let bodyData: Data
        do {
            payload = try SurveySubmissionEncoding.authenticatedBody(
                fields: authenticatedSubmissionPayload(existingSubmission: existingSubmission),
                answers: submissionAnswers,
                questionTypes: questionTypes
            )
            bodyData = try SurveySubmissionEncoding.encodeAndValidate(
                body: payload,
                questionTypes: questionTypes,
                authenticated: true
            )
        } catch {
            appLog("[Pending Survey] Authenticated encoding failed: \(error.localizedDescription)")
            submissionErrorMessage = error.localizedDescription
            return false
        }

        var request = URLRequest(url: url)
        request.httpMethod = "POST"
        request.setValue("application/json; charset=utf-8", forHTTPHeaderField: "Content-Type")
        addAuthenticationHeaders(to: &request)
        request.httpBody = bodyData
        logPendingSurveyRequest(url: url, bodyData: bodyData, mode: "authenticated")

        do {
            let (data, response) = try await URLSession.shared.data(for: request)
            guard let httpResponse = response as? HTTPURLResponse else {
                appLog("[Pending Survey] Authenticated response is not HTTP")
                submissionErrorMessage = NSLocalizedString("survey_pending_submit_failed", comment: "")
                return false
            }
            logPendingSurveyResponse(data: data, statusCode: httpResponse.statusCode, mode: "authenticated")
            guard (200...299).contains(httpResponse.statusCode) else {
                submissionErrorMessage = serverErrorDescription(data: data, statusCode: httpResponse.statusCode)
                return false
            }
            return true
        } catch {
            appLog("[Pending Survey] Authenticated request failed: \(error.localizedDescription)")
            submissionErrorMessage = error.localizedDescription
            return false
        }
    }
    func submitPublicSurvey() async -> Bool {
        let baseHost = serverHost.hasSuffix("/") ? serverHost : "\(serverHost)/"
        guard let url = URL(string: "\(baseHost)api/public/surveys/\(draft.teamId)/\(draft.submissionSurvey.id)/submissions") else { return false }
        let questionTypes = draft.submissionSurvey.questions.map(\.normalizedType)
        let submissionAnswers = normalizedAnswersForSubmission()
        let payload: [String: Any]
        let bodyData: Data
        do {
            payload = try SurveySubmissionEncoding.publicBody(
                answers: submissionAnswers,
                questionTypes: questionTypes
            )
            bodyData = try SurveySubmissionEncoding.encodeAndValidate(
                body: payload,
                questionTypes: questionTypes,
                authenticated: false
            )
        } catch {
            appLog("[Pending Survey] Public encoding failed: \(error.localizedDescription)")
            submissionErrorMessage = error.localizedDescription
            return false
        }

        var request = URLRequest(url: url)
        request.httpMethod = "POST"
        request.setValue("application/json", forHTTPHeaderField: "Content-Type")
        request.httpBody = bodyData
        logPendingSurveyRequest(url: url, bodyData: bodyData, mode: "public")

        do {
            let (data, response) = try await URLSession.shared.data(for: request)
            guard let httpResponse = response as? HTTPURLResponse else {
                appLog("[Pending Survey] Public response is not HTTP")
                submissionErrorMessage = NSLocalizedString("survey_pending_submit_failed", comment: "")
                return false
            }
            logPendingSurveyResponse(data: data, statusCode: httpResponse.statusCode, mode: "public")
            guard (200...299).contains(httpResponse.statusCode) else {
                submissionErrorMessage = serverErrorDescription(data: data, statusCode: httpResponse.statusCode)
                return false
            }
            return true
        } catch {
            appLog("[Pending Survey] Public request failed: \(error.localizedDescription)")
            submissionErrorMessage = error.localizedDescription
            return false
        }
    }
    func logPendingSurveyRequest(url: URL, bodyData: Data, mode: String) {
        let body = String(data: bodyData, encoding: .utf8) ?? "<non-utf8-body>"
        appLog("[Pending Survey] Mode: \(mode)")
        appLog("[Pending Survey] POST \(url.absoluteString)")
        appLog("[Pending Survey] Request body:\n\(body)")
    }
    func normalizedAnswersForSubmission() -> [SurveyAnswerPayload] {
        answers.enumerated().map { index, answer in
            guard draft.submissionSurvey.questions.indices.contains(index) else { return answer }
            let question = draft.submissionSurvey.questions[index]
            let normalizedValue: SurveyAnswerValue

            switch question.normalizedType {
            case "input", "textarea", "ratingscale":
                normalizedValue = .text(textValue(from: answer.value))
            case "select":
                normalizedValue = .choice(singleChoiceValue(from: answer.value, question: question))
            case "selectmultiple":
                normalizedValue = .choices(multipleChoiceValue(from: answer.value, question: question))
            default:
                normalizedValue = answer.value
            }

            if String(describing: normalizedValue) != String(describing: answer.value) {
                appLog("[Pending Survey] Normalized answer \(index) to questionType=\(question.normalizedType)")
            }
            return SurveyAnswerPayload(
                value: normalizedValue,
                mistakes: answer.mistakes,
                passed: answer.passed,
                grade: answer.grade
            )
        }
    }
    func textValue(from value: SurveyAnswerValue) -> String {
        switch value {
        case .text(let text):
            return SurveySubmissionEncoding.trimmedText(text)
        case .choice(let choice):
            return SurveySubmissionEncoding.trimmedText(choice.text)
        case .choices(let choices):
            return SurveySubmissionEncoding.trimmedText(choices.map(\.text).joined(separator: ", "))
        }
    }
    func singleChoiceValue(from value: SurveyAnswerValue, question: SurveyQuestion) -> SurveyQuestionChoice {
        switch value {
        case .choice(let choice):
            return question.originalChoice(for: choice)
        case .choices(let choices):
            return choices.first.map(question.originalChoice(for:)) ?? SurveyQuestionChoice(id: "", text: "")
        case .text(let text):
            let trimmed = SurveySubmissionEncoding.trimmedText(text)
            return question.choices.first { $0.id == trimmed || $0.text == trimmed }
                ?? SurveyQuestionChoice(id: trimmed, text: trimmed)
        }
    }
    func multipleChoiceValue(from value: SurveyAnswerValue, question: SurveyQuestion) -> [SurveyQuestionChoice] {
        switch value {
        case .choices(let choices):
            return choices.map(question.originalChoice(for:))
        case .choice(let choice):
            return [question.originalChoice(for: choice)]
        case .text(let text):
            let trimmed = SurveySubmissionEncoding.trimmedText(text)
            guard !trimmed.isEmpty else { return [] }
            return [question.choices.first { $0.id == trimmed || $0.text == trimmed }
                ?? SurveyQuestionChoice(id: trimmed, text: trimmed)]
        }
    }
    func logPendingSurveyResponse(data: Data, statusCode: Int, mode: String) {
        let body = String(data: data, encoding: .utf8) ?? "<non-utf8-body>"
        appLog("[Pending Survey] \(mode) response HTTP \(statusCode)")
        appLog("[Pending Survey] Response body:\n\(body)")
    }
    func serverErrorDescription(data: Data, statusCode: Int) -> String {
        let responseText = String(data: data, encoding: .utf8)?
            .trimmingCharacters(in: .whitespacesAndNewlines) ?? ""
        if responseText.isEmpty {
            return "HTTP \(statusCode)"
        }
        return "HTTP \(statusCode): \(responseText)"
    }
    func authenticatedSubmissionPayload(existingSubmission: SurveySubmissionSummary?) -> [String: Any] {
        let now = Int64(Date().timeIntervalSince1970 * 1000)
        let courseId = draft.submissionSurvey.courseId?.trimmingCharacters(in: .whitespacesAndNewlines) ?? ""
        let parentId = courseId.isEmpty
            ? draft.submissionSurvey.id
            : "\(draft.submissionSurvey.id)@\(courseId)"
        var fields: [String: Any] = [
            "type": draft.submissionSurvey.isExam ? "exam" : "survey",
            "parentId": parentId,
            "parent": surveyParentPayload(),
            "user": surveyUserPayload(),
            "team": [
                "_id": draft.teamId,
                "name": draft.teamName,
                "type": "local"
            ],
            "grade": answers.reduce(0) { $0 + $1.grade },
            "status": "complete",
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
        return fields
    }
}
