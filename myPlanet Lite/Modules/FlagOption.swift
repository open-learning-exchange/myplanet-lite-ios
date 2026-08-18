import SwiftUI
import UIKit
import PhotosUI
import Network
import Combine

struct FlagOption: Identifiable {
    let code: String
    let name: String
    let emoji: String

    var id: String { code }
}
