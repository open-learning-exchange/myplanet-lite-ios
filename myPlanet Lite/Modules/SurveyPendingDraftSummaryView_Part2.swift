import SwiftUI
import UIKit
import PhotosUI
import Network
import Combine

extension SurveyPendingDraftSummaryView {
    func fetchExistingSubmissionIfNeeded() async -> SurveySubmissionSummary? {
        guard let courseId = draft.submissionSurvey.courseId?.trimmingCharacters(in: .whitespacesAndNewlines),
              !courseId.isEmpty else {
            return nil
        }

        let parentId = "\(draft.submissionSurvey.id)@\(courseId)"
        let submissionType = draft.submissionSurvey.isExam ? "exam" : "survey"
        let selector: [String: Any]
        if draft.submissionSurvey.isExam {
            selector = [
                "type": submissionType,
                "parentId": parentId,
                "user._id": NSNull(),
                "user.name": submissionUsername,
                "parent._rev": draft.submissionSurvey.rev ?? NSNull()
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
        let payload: [String: Any] = ["selector": selector, "limit": 1]
        guard let bodyData = try? JSONSerialization.data(withJSONObject: payload) else { return nil }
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
                  (200...299).contains(httpResponse.statusCode) else { return nil }
            return try? JSONDecoder().decode(SurveySubmissionsFindResponse.self, from: data).docs.first
        } catch {
            return nil
        }
    }
    func surveyParentPayload() -> [String: Any] {
        [
            "_id": draft.submissionSurvey.id,
            "_rev": draft.submissionSurvey.rev ?? NSNull(),
            "name": draft.submissionSurvey.name,
            "type": "surveys",
            "passingPercentage": draft.submissionSurvey.passingPercentage ?? NSNull(),
            "teamShareAllowed": draft.submissionSurvey.teamShareAllowed ?? false,
            "questions": draft.submissionSurvey.questions.map { question in
                var payload: [String: Any] = [
                    "body": question.body,
                    "type": question.type ?? "input",
                    "correctChoice": question.correctChoice ?? NSNull(),
                    "marks": question.marks ?? NSNull(),
                    "choices": question.choices.map {
                        ["id": $0.id, "text": $0.text, "isOther": $0.isOther] as [String: Any]
                    },
                    "hasOtherOption": question.hasOtherOption,
                    "scaleMax": question.scaleMax ?? NSNull()
                ]
                payload["scaleLabels"] = question.scaleLabels
                return payload
            },
            "description": draft.submissionSurvey.description ?? NSNull()
        ]
    }
    func surveyUserPayload() -> [String: Any] {
        var payload: [String: Any] = [
            "_id": couchUserId,
            "name": submissionDisplayName,
            "planetCode": planetCode,
            "parentCode": planetParentCode,
            "betaEnabled": false
        ]
        addIfNotEmpty("firstName", draft.respondent.firstName, to: &payload)
        addIfNotEmpty("middleName", draft.respondent.middleName, to: &payload)
        addIfNotEmpty("lastName", draft.respondent.lastName, to: &payload)
        addIfNotEmpty("email", draft.respondent.email, to: &payload)
        addIfNotEmpty("language", draft.respondent.language, to: &payload)
        addIfNotEmpty("phoneNumber", draft.respondent.phoneNumber, to: &payload)
        addIfNotEmpty("gender", draft.respondent.gender ?? "", to: &payload)
        addIfNotEmpty("level", draft.respondent.level, to: &payload)
        if let birthDate = draft.respondent.birthDate {
            payload["birthDate"] = formattedDate(birthDate)
            payload["age"] = calculatedAge(from: birthDate)
        } else if let year = Int(draft.respondent.birthYear), year > 0 {
            payload["age"] = max(Calendar.current.component(.year, from: Date()) - year, 0)
        }
        return payload
    }
    var submissionUsername: String {
        let remembered = sessionUsername.trimmingCharacters(in: .whitespacesAndNewlines)
        return remembered.isEmpty ? "anonymous" : remembered
    }
    var couchUserId: String {
        "org.couchdb.user:\(submissionUsername)"
    }
    var submissionDisplayName: String {
        let trimmedDisplayName = profileDisplayName.trimmingCharacters(in: .whitespacesAndNewlines)
        return trimmedDisplayName.isEmpty ? submissionUsername : trimmedDisplayName
    }
    func canReachConfiguredServer() async -> Bool {
        let baseHost = serverHost.hasSuffix("/") ? serverHost : "\(serverHost)/"
        let endpoint = hasAuthenticatedSubmissionContext ? "\(baseHost)db/submissions" : baseHost
        guard let url = URL(string: endpoint) else { return false }
        var request = URLRequest(url: url)
        request.httpMethod = "GET"
        request.timeoutInterval = 8
        addAuthenticationHeaders(to: &request)
        do {
            let (_, response) = try await URLSession.shared.data(for: request)
            guard let httpResponse = response as? HTTPURLResponse else { return false }
            return (200...399).contains(httpResponse.statusCode)
        } catch {
            return false
        }
    }
    func addAuthenticationHeaders(to request: inout URLRequest) {
        if !authSessionCookie.isEmpty {
            request.setValue("AuthSession=\(authSessionCookie)", forHTTPHeaderField: "Cookie")
        }
        let username = sessionUsername.trimmingCharacters(in: .whitespacesAndNewlines)
        if !username.isEmpty,
           !storedSessionPassword.isEmpty,
           let encoded = "\(username):\(storedSessionPassword)".data(using: .utf8)?.base64EncodedString() {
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
        return try? JSONSerialization.jsonObject(with: data)
    }
}
