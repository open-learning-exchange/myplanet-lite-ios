import SwiftUI
import UIKit
import PhotosUI
import Network
import Combine

enum SurveyAnswerValue: Codable {
    case text(String)
    case choice(SurveyQuestionChoice)
    case choices([SurveyQuestionChoice])

    init(from decoder: Decoder) throws {
        let container = try decoder.singleValueContainer()
        if let choices = try? container.decode([SurveyQuestionChoice].self) {
            self = .choices(choices)
        } else if let choice = try? container.decode(SurveyQuestionChoice.self) {
            self = .choice(choice)
        } else {
            self = .text((try? container.decode(String.self)) ?? "")
        }
    }

    func encode(to encoder: Encoder) throws {
        var container = encoder.singleValueContainer()
        switch self {
        case .text(let value):
            try container.encode(value)
        case .choice(let value):
            try container.encode(value)
        case .choices(let values):
            try container.encode(values)
        }
    }
}
