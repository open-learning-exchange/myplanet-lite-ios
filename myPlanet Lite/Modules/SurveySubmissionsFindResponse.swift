import SwiftUI
import UIKit
import PhotosUI
import Network
import Combine

struct SurveySubmissionsFindResponse: Decodable {
    let docs: [SurveySubmissionSummary]
}
