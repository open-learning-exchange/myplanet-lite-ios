import SwiftUI
import UIKit
import PhotosUI
import Network
import Combine

struct SurveyChoice: Decodable {
    let text: String

    init(from decoder: Decoder) throws {
        if let container = try? decoder.singleValueContainer() {
            if let string = try? container.decode(String.self) {
                text = string
                return
            }
            if let int = try? container.decode(Int.self) {
                text = "\(int)"
                return
            }
        }

        let container = try decoder.container(keyedBy: CodingKeys.self)
        text = (try? container.decode(String.self, forKey: .text))
            ?? (try? container.decode(String.self, forKey: .value))
            ?? (try? container.decode(String.self, forKey: .label))
            ?? ""
    }

    private enum CodingKeys: String, CodingKey {
        case text
        case value
        case label
    }
}
