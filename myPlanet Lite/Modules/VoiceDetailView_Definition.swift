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
    let onEdited: (VoicePost) -> Void
    let onCommentCountChanged: (String, Int) -> Void
    @Environment(\.dismiss) var dismiss
    @State var comments: [VoicePost] = []
    @State var isLoading = false
    @State var localImagePaths: [String: URL] = [:]
    @State var imageViewerContext: ImageViewerContext?
    @State var voiceToEdit: VoicePost?
    @State var showDeleteConfirmation = false
    @State var isDeletingVoice = false
    @State var deletionErrorMessage: String?
    @State var commentDraft = ""
    @State var commentSelectedRange = NSRange(location: 0, length: 0)
    @State var isSubmittingComment = false
    @State var isGeneratingAIText = false
    @State var aiGenerationError: String?
    @AppStorage("app_language") var appLanguage = "en"
    @AppStorage("planet_keys") var planetKeysData = ""
    @AppStorage("planet_ai_models") var planetAIModelsData = ""
    @AppStorage("planet_parent_code") var planetParentCode = ""
    @AppStorage("profile_username") var storedProfileUsername = ""
    struct ImageViewerContext: Identifiable {
        let id = UUID()
        let imagePaths: [String]
        let selectedIndex: Int
    }
}
