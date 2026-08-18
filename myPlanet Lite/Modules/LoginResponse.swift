import SwiftUI
import UIKit
import PhotosUI
import Network
import Combine

struct LoginResponse: Decodable {
    let ok: Bool
    let name: String?
    let roles: [String]?
}
