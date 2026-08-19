import SwiftUI
import UIKit
import PhotosUI
import Network
import Combine

struct ContentView: View {

    @State var yOffset: CGFloat = 0
    @State var rotation: Double = -20
    @State var textOffset: CGFloat = 0
    @State var textOpacity: Double = 0
    @State var versionOffset: CGFloat = 0
    @State var versionOpacity: Double = 0
    @State var isServerConnected = false
    @State var showLogin = false
    @State var showLanguagePicker = false
    @State var showAddServer = false
    @State var isLoggedIn = false
    @AppStorage("app_language") var appLanguage = "en"
    @AppStorage("server_host") var selectedServerHost = ServerOption.guatemala.host
    @AppStorage("custom_servers") var customServersData = "[]"
    @AppStorage("planet_parent_code") var planetParentCode = ""
    @AppStorage("planet_code") var planetCode = ""
    @AppStorage("planet_keys") var planetKeysData = ""
    @AppStorage("planet_ai_models") var planetAIModelsData = ""
    @AppStorage("auth_session") var authSessionCookie = ""
    @AppStorage("avatar_user") var avatarUser = ""
    @AppStorage("avatar_digest") var avatarDigest = ""
    @AppStorage("avatar_image_base64") var avatarImageBase64 = ""
    @AppStorage("profile_display_name") var profileDisplayName = ""
    @AppStorage("profile_username") var profileUsername = ""
    @AppStorage("selected_team_id") var selectedTeamId = ""
    @AppStorage("selected_team_name") var selectedTeamName = ""
    @AppStorage("remember_me_enabled") var rememberMeEnabled = false
    @AppStorage("remembered_username") var rememberedUsername = ""
    @AppStorage("remembered_password") var rememberedPassword = ""
    @AppStorage("ai_consent_accepted") var aiConsentAccepted = false
    @State var isAutoLoggingIn = false
    @State var activeSessionUsername = ""
    @State var activeSessionPassword = ""
}
