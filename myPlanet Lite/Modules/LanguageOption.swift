import SwiftUI
import UIKit
import PhotosUI
import Network
import Combine

struct LanguageOption: Identifiable {
    let code: String
    let displayName: String

    var id: String { code }
}
