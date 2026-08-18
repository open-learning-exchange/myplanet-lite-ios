import SwiftUI
import UIKit
import PhotosUI
import Network
import Combine

struct RegisterWizardView: View {

    @Environment(\.dismiss) var dismiss
    let baseUrl: String
    @State var step = 1
    @State var username = ""
    @State var firstName = ""
    @State var middleName = ""
    @State var lastName = ""
    @State var birthDate = Date()
    @State var hasBirthDate = false
    @State var selectedGender = ""
    @State var email = ""
    @State var phoneNumber = ""
    @State var password = ""
    @State var confirmPassword = ""
    @State var selectedLanguage = ""
    @State var selectedLevel = ""
    @State var useLoginAutofill = false
    @State var isPasswordVisible = false
    @State var isConfirmPasswordVisible = false
    @State var isCheckingUsername = false
    @State var showUsernameTakenInline = false
    @State var showRegistrationError = false
    @AppStorage("remember_me_enabled") var rememberMeEnabled = false
    @AppStorage("remembered_username") var rememberedUsername = ""
    @AppStorage("remembered_password") var rememberedPassword = ""
    @AppStorage("planet_code") var planetCode = ""
    @AppStorage("planet_parent_code") var planetParentCode = ""
}
