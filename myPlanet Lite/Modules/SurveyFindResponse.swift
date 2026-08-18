import SwiftUI
import UIKit
import PhotosUI
import Network
import Combine

struct SurveyFindResponse: Decodable {
    let docs: [SurveyDocument]
}
