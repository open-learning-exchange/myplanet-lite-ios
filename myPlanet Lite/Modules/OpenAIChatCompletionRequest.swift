import SwiftUI
import UIKit
import PhotosUI
import Network
import Combine

struct OpenAIChatCompletionRequest: Encodable {
    let model: String
    let messages: [Message]
    let temperature: Double

    struct Message: Encodable {
        let role: String
        let content: String
    }
}
