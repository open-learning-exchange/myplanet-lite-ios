import SwiftUI
import UIKit
import PhotosUI
import Network
import Combine

struct TeamLeaveRequest: Encodable {
    let id: String
    let rev: String
    let deleted: Bool

    enum CodingKeys: String, CodingKey {
        case id = "_id"
        case rev = "_rev"
        case deleted = "_deleted"
    }
}
