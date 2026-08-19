import Foundation

enum SurveyLocalStatus: String, Codable {
    case new
    case viewed
    case completed
}

enum SurveyLocalStatusStore {
    private static let storageKey = "survey_local_statuses"

    static func status(username: String, surveyId: String) -> SurveyLocalStatus {
        load()[key(username: username, surveyId: surveyId)] ?? .new
    }

    static func set(_ status: SurveyLocalStatus, username: String, surveyId: String) {
        var values = load()
        values[key(username: username, surveyId: surveyId)] = status
        guard let data = try? JSONEncoder().encode(values) else { return }
        UserDefaults.standard.set(data, forKey: storageKey)
    }

    private static func key(username: String, surveyId: String) -> String {
        "\(username.trimmingCharacters(in: .whitespacesAndNewlines).lowercased()):\(surveyId)"
    }

    private static func load() -> [String: SurveyLocalStatus] {
        guard let data = UserDefaults.standard.data(forKey: storageKey),
              let values = try? JSONDecoder().decode([String: SurveyLocalStatus].self, from: data) else {
            return [:]
        }
        return values
    }
}
