import SwiftUI
import UIKit
import PhotosUI
import Network
import Combine

struct TeamMembersCountDoc: Decodable {
    let id: String

    enum CodingKeys: String, CodingKey {
        case id = "_id"
    }
}
