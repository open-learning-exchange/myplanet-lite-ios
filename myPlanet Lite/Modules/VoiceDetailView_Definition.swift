import SwiftUI
import UIKit
import PhotosUI
import Network
import Combine

struct VoiceDetailView: View {

    let post: VoicePost
    let serverHost: String
    let username: String
    let authSessionCookie: String
    let onShare: (VoicePost) -> Void
    let onDelete: (VoicePost) -> Void
    @Environment(\.dismiss) var dismiss
    @State var comments: [VoicePost] = []
    @State var isLoading = false
    @State var localImagePaths: [String: URL] = [:]
    @State var imageViewerContext: ImageViewerContext?
    @State var commentDraft = ""
    @State var commentSelectedRange = NSRange(location: 0, length: 0)
    @State var isSubmittingComment = false
    @AppStorage("planet_parent_code") var planetParentCode = ""
    struct ImageViewerContext: Identifiable {
        let id = UUID()
        let imagePaths: [String]
        let selectedIndex: Int
    }
}
