import SwiftUI
import UIKit
import PhotosUI
import Network
import Combine

enum VoicesSource: String, CaseIterable, Identifiable {
    case community
    case team

    var id: String { rawValue }
}
