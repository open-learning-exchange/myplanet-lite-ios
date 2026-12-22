import SwiftUI
import UIKit
import PhotosUI
import Network
import Combine

struct VoicesDashboardView: View {

    let serverHost: String
    let username: String
    let planetCode: String
    let parentCode: String
    let authSessionCookie: String
    let source: VoicesSource
    let selectedTeamName: String
    /// The enterprise whose voices are shown when `source` is `.enterprise`.
    var enterpriseId = ""
    @State var voices: [VoicePost] = []
    @State var isLoading = false
    @State var canLoadMore = true
    @State var skip = 0
    @State var refreshCounter = 0
    /// Identifies the current load, so a load replaced by a refresh can't add its stale voices.
    @State var loadGeneration = 0
    /// Last known reply count of each voice, kept across refreshes in case the count request fails.
    @State var knownCommentCounts: [String: Int] = [:]
    @State var voiceToDelete: VoicePost?
    @State var deletingVoiceID: String?
    @State var deletionStatusMessage: String?
    @State var deletedVoiceIDs: Set<String> = []
    @State var selectedVoiceForDetail: VoicePost?
    @State var voiceToEdit: VoicePost?
    @State var imageViewerContext: ImageViewerContext?
    @State var localImagePaths: [String: URL] = [:]
    @State var lastLoadTriggerVoiceID: String?
    @State var fabPosition: CGSize = .zero
    @State var fabDragOffset: CGSize = .zero
    @State var showAddVoice = false
    @AppStorage("profile_username") var storedProfileUsername = ""
    struct ImageViewerContext: Identifiable {
        let id = UUID()
        let imagePaths: [String]
        let selectedIndex: Int
    }
}
