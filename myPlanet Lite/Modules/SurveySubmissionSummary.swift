import SwiftUI
import UIKit
import PhotosUI
import Network
import Combine

struct SurveySubmissionSummary: Decodable {
    let id: String?
    let rev: String?
    let parentId: String?
    let app: String?

    private enum CodingKeys: String, CodingKey {
        case id = "_id"
        case rev = "_rev"
        case parentId
        case app
    }
}
