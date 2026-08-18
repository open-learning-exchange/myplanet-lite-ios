import SwiftUI
import UIKit
import PhotosUI
import Network
import Combine

struct AddVoiceView: View {

    let onVoicePublished: () -> Void
    struct SelectedPostImage: Identifiable {
        let id = UUID()
        let image: UIImage
    }
    @Environment(\.dismiss) var dismiss
    @AppStorage("server_host") var selectedServerHost = ""
    @AppStorage("auth_session") var authSessionCookie = ""
    @AppStorage("profile_username") var profileUsername = ""
    @AppStorage("profile_display_name") var profileDisplayName = ""
    @AppStorage("planet_code") var planetCode = ""
    @AppStorage("planet_parent_code") var planetParentCode = ""
    @AppStorage("selected_team_name") var selectedTeamName = ""
    @AppStorage("voices_source") var voicesSourceRawValue = VoicesSource.community.rawValue
    @State var messageText = ""
    @State var selectedRange = NSRange(location: 0, length: 0)
    @State var isShowingLinkSheet = false
    @State var linkTitleInput = ""
    @State var linkURLInput = ""
    @State var selectedPhotoItems: [PhotosPickerItem] = []
    @State var selectedPostImages: [SelectedPostImage] = []
    @State var previewingPostImage: SelectedPostImage?
    @State var isPublishing = false
    @State var publishErrorMessage: String?
    struct UploadedImageInfo {
        let resourceId: String
        let filename: String
        let markdown: String
    }
    enum PreviewLineKind {
        case empty
        case h1(String)
        case h2(String)
        case h3(String)
        case bullet(String)
        case numbered(number: String, content: String)
        case quote(String)
        case plain(String)
    }
}
