import SwiftUI
import UIKit
import PhotosUI
import Network
import Combine

struct LoginRequest: Encodable {
    let name: String
    let password: String
}
