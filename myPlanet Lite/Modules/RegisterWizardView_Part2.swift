import SwiftUI
import UIKit
import PhotosUI
import Network
import Combine

extension RegisterWizardView {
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
    var isNextDisabled: Bool {
        if step == 1 {
            return !isValidUsername || isCheckingUsername
        }
        if step == 2 {
            return firstName.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty
                || lastName.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty
        }
        if step == 3 {
            return !hasBirthDate
        }
        if step == 4 {
            return selectedGender.isEmpty
        }
        if step == 5 {
            return !isValidEmail || phoneNumber.isEmpty
        }
        if step == 6 {
            return !isValidPassword || password != confirmPassword
        }
        return selectedLanguage.isEmpty || selectedLevel.isEmpty
    }
    func handleNext() {
        if step == 1 {
            Task {
                await validateUsername()
            }
        } else if step == 2 {
            step = 3
        } else if step == 3 {
            step = 4
        } else if step == 4 {
            step = 5
        } else if step == 5 {
            step = 6
        } else if step == 6 {
            step = 7
        } else if step == 7 {
            step = 8
        } else {
            // Placeholder for next step submission.
        }
    }
    func validateUsername() async {
        let trimmedUsername = normalizedUsername
        guard isValidUsername else { return }
        guard let url = URL(string: "\(baseUrl)db/_users/org.couchdb.user:\(trimmedUsername)") else { return }
        isCheckingUsername = true
        defer { isCheckingUsername = false }
        do {
            let (_, response) = try await URLSession.shared.data(from: url)
            if let httpResponse = response as? HTTPURLResponse {
                if httpResponse.statusCode == 404 {
                    step = 2
                } else {
                    showUsernameTakenInline = true
                }
            }
        } catch {
        }
    }
    var normalizedUsername: String {
        username.trimmingCharacters(in: .whitespacesAndNewlines)
            .replacingOccurrences(of: " ", with: "")
    }
    var isValidUsername: Bool {
        let candidate = normalizedUsername
        guard !candidate.isEmpty else { return false }
        let pattern = "^[A-Za-z][A-Za-z0-9]*$"
        return candidate.range(of: pattern, options: .regularExpression) != nil
    }
    var isValidEmail: Bool {
        let candidate = email.trimmingCharacters(in: .whitespacesAndNewlines)
            .replacingOccurrences(of: " ", with: "")
        guard !candidate.isEmpty else { return false }
        let pattern = "^[A-Z0-9a-z._%+-]+@[A-Za-z0-9.-]+\\.[A-Za-z]{2,}$"
        return candidate.range(of: pattern, options: .regularExpression) != nil
    }
    var isValidPassword: Bool {
        let trimmed = password.trimmingCharacters(in: .whitespacesAndNewlines)
        guard trimmed.count >= 6 else { return false }
        let pattern = "^[A-Za-z0-9]+$"
        return trimmed.range(of: pattern, options: .regularExpression) != nil
    }
    var formattedBirthDate: String {
        let formatter = DateFormatter()
        formatter.dateFormat = "yyyy-MM-dd"
        return formatter.string(from: birthDate)
    }
    var selectedLanguageDisplayName: String {
        availableLanguages.first(where: { $0.value == selectedLanguage })?.displayName ?? selectedLanguage
    }
    func registerUser() async {
        let trimmedUsername = normalizedUsername
        guard isValidUsername,
              !selectedGender.isEmpty,
              !selectedLevel.isEmpty,
              isValidEmail,
              !phoneNumber.isEmpty,
              isValidPassword,
              password == confirmPassword,
              let url = URL(string: "\(baseUrl)db/_users/org.couchdb.user:\(trimmedUsername)") else {
            showRegistrationError = true
            return
        }

        let deviceId = UIDevice.current.identifierForVendor?.uuidString ?? UUID().uuidString
        let androidId = String(deviceId.replacingOccurrences(of: "-", with: "").prefix(16))

        let payload = RegistrationPayload(
            name: trimmedUsername,
            firstName: firstName.trimmingCharacters(in: .whitespacesAndNewlines),
            lastName: lastName.trimmingCharacters(in: .whitespacesAndNewlines),
            middleName: middleName.trimmingCharacters(in: .whitespacesAndNewlines),
            password: password,
            isUserAdmin: false,
            joinDate: Int64(Date().timeIntervalSince1970 * 1000),
            email: email.trimmingCharacters(in: .whitespacesAndNewlines)
                .replacingOccurrences(of: " ", with: ""),
            planetCode: planetCode,
            parentCode: planetParentCode,
            language: selectedLanguage,
            level: selectedLevel,
            phoneNumber: phoneNumber,
            birthDate: formattedBirthDate,
            gender: selectedGender,
            type: "user",
            betaEnabled: false,
            androidId: androidId,
            uniqueAndroidId: deviceId,
            customDeviceName: UIDevice.current.name,
            roles: ["learner"],
            app: PlanetAppIdentity.appId
        )

        var request = URLRequest(url: url)
        request.httpMethod = "PUT"
        request.setValue("application/json", forHTTPHeaderField: "Content-Type")
        request.httpBody = try? JSONEncoder().encode(payload)

        do {
            let (_, response) = try await URLSession.shared.data(for: request)
            if let httpResponse = response as? HTTPURLResponse,
               (200...299).contains(httpResponse.statusCode) {
                if useLoginAutofill {
                    rememberMeEnabled = true
                    rememberedUsername = trimmedUsername
                    rememberedPassword = password
                }
                dismiss()
            } else {
                showRegistrationError = true
            }
        } catch {
            showRegistrationError = true
        }
    }
}
