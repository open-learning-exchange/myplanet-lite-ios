import SwiftUI
import UIKit
import PhotosUI
import Network
import Combine

struct ServerConfigurationResponse: Decodable {
    let rows: [Row]

    struct Row: Decodable {
        let doc: Doc?
    }

    struct Doc: Decodable {
        let parentCode: String?
        let code: String?
        let keys: Keys?
        let models: Models?
    }

    struct Keys: Codable {
        let openai: String?
        let perplexity: String?
        let deepseek: String?
        let gemini: String?
    }

    struct Models: Codable {
        let openai: String?
    }
}
