import SwiftUI
import UIKit
import PhotosUI
import Network
import Combine

struct AddVoiceView: View {

    let activeServerHost: String
    let onVoicePublished: () -> Void

    init(activeServerHost: String, onVoicePublished: @escaping () -> Void) {
        self.activeServerHost = activeServerHost
        self.onVoicePublished = onVoicePublished
    }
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
    @AppStorage("selected_team_id") var selectedTeamId = ""
    @AppStorage("selected_enterprise_id") var selectedEnterpriseId = ""
    @AppStorage("selected_enterprise_name") var selectedEnterpriseName = ""
    @AppStorage("selected_enterprise_type") var selectedEnterpriseType = ""
    @AppStorage("selected_enterprise_planet_code") var selectedEnterprisePlanetCode = ""
    @AppStorage("voices_source") var voicesSourceRawValue = VoicesSource.community.rawValue
    @AppStorage("app_language") var appLanguage = "en"
    @AppStorage("planet_keys") var planetKeysData = ""
    @AppStorage("planet_ai_models") var planetAIModelsData = ""
    @State var messageText = ""
    @State var selectedRange = NSRange(location: 0, length: 0)
    @State var isShowingLinkSheet = false
    @State var linkTitleInput = ""
    @State var linkURLInput = ""
    @State var selectedPhotoItems: [PhotosPickerItem] = []
    @State var selectedPostImages: [SelectedPostImage] = []
    @State var previewingPostImage: SelectedPostImage?
    @State var isPublishing = false
    @State var isGeneratingAIText = false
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
