import SwiftUI
import UIKit
import PhotosUI
import Network
import Combine

struct VoiceMessageSegment: Identifiable {
    let id: String
    let text: String?
    let imagePath: String?
}
