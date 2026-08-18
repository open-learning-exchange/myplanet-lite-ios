import SwiftUI
import UIKit
import PhotosUI
import Network
import Combine

struct SurveyAnswerPayload: Codable {
    let value: SurveyAnswerValue
    let mistakes: Int
    let passed: Bool
    let grade: Int
}
