import SwiftUI
import UIKit
import PhotosUI
import Network
import Combine

nonisolated struct SurveyQuestionChoice: Codable, Identifiable, Hashable {
    let id: String
    let text: String
    let isOther: Bool

    static let other = SurveyQuestionChoice(id: "other", text: "Other", isOther: true)

    init(id: String, text: String, isOther: Bool = false) {
        self.id = id
        self.text = text
        self.isOther = isOther
    }

    init(from decoder: Decoder) throws {
        if let container = try? decoder.singleValueContainer() {
            if let string = try? container.decode(String.self) {
                id = string
                text = string
                isOther = false
                return
            }
            if let int = try? container.decode(Int.self) {
                id = "\(int)"
                text = "\(int)"
                isOther = false
                return
            }
        }

        let container = try decoder.container(keyedBy: CodingKeys.self)
        let decodedText = (try? container.decode(String.self, forKey: .text))
            ?? (try? container.decode(String.self, forKey: .value))
            ?? (try? container.decode(String.self, forKey: .label))
            ?? ""
        id = (try? container.decode(String.self, forKey: .id)) ?? decodedText
        text = decodedText
        let decodedIsOther = (try? container.decodeIfPresent(Bool.self, forKey: .isOther)) ?? false
        isOther = decodedIsOther || id.lowercased() == "other" || id.uppercased() == "GENDER_OTHER"
    }

    func encode(to encoder: Encoder) throws {
        var container = encoder.container(keyedBy: CodingKeys.self)
        try container.encode(id, forKey: .id)
        try container.encode(text, forKey: .text)
        try container.encode(isOther, forKey: .isOther)
    }

    private enum CodingKeys: String, CodingKey {
        case id
        case text
        case value
        case label
        case isOther
    }
}
