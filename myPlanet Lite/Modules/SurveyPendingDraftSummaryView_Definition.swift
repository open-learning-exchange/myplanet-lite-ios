import SwiftUI
import UIKit
import PhotosUI
import Network
import Combine

struct SurveyPendingDraftSummaryView: View {

    let draft: SurveyResponseDraft
    let serverHost: String
    let authSessionCookie: String
    let onSent: () -> Void
    @Environment(\.dismiss) var dismiss
    @AppStorage("remembered_username") var rememberedUsername = ""
    @AppStorage("remembered_password") var rememberedPassword = ""
    @AppStorage("profile_display_name") var profileDisplayName = ""
    @AppStorage("planet_code") var planetCode = ""
    @AppStorage("planet_parent_code") var planetParentCode = ""
    @State var canReachServer = false
    @State var isCheckingServer = true
    @State var isSubmitting = false
    @State var statusMessage: String?
    @State var submissionErrorMessage: String?
    @State var showDeleteConfirmation = false
}
