import SwiftUI
import UIKit
import PhotosUI
import Network
import Combine

enum SurveyDownloadedStore {
    private static let key = "survey_downloaded_items"

    static func load() -> [SurveyDownloadedItem] {
        guard let data = UserDefaults.standard.data(forKey: key),
              let items = try? JSONDecoder().decode([SurveyDownloadedItem].self, from: data) else {
            return []
        }
        return items.sorted { $0.savedAt > $1.savedAt }
    }

    static func save(_ item: SurveyDownloadedItem) {
        var items = load()
        items.removeAll { $0.id == item.id && $0.teamId == item.teamId }
        items.insert(item, at: 0)
        guard let data = try? JSONEncoder().encode(items) else { return }
        UserDefaults.standard.set(data, forKey: key)
    }

    static func remove(id: String, teamId: String) {
        var items = load()
        items.removeAll { $0.id == id && $0.teamId == teamId }
        guard let data = try? JSONEncoder().encode(items) else { return }
        UserDefaults.standard.set(data, forKey: key)
    }
}
