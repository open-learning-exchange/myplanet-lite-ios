import SwiftUI
import UIKit
import PhotosUI
import Network
import Combine

struct TeamDetails: Decodable {
    let id: String
    let name: String

    enum CodingKeys: String, CodingKey {
        case id = "_id"
        case name
    }
}
