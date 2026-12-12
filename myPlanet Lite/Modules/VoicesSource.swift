import SwiftUI
import UIKit
import PhotosUI
import Network
import Combine

enum VoicesSource: String, CaseIterable, Identifiable {
    case community
    case team
    /// An enterprise's voices (Android's enterprise feed).
    case enterprise

    var id: String { rawValue }
}
