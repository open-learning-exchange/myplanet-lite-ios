import SwiftUI
import UIKit
import PhotosUI
import Network
import Combine

struct LoginView: View {
    @Binding var selectedServerHost: String
    let customServers: [CustomServer]
    let isServerConnected: Bool
    let onLanguageTap: () -> Void
    let onAddServerTap: () -> Void
    let onClearServersTap: () -> Void
    let onLogin: (String, String, @escaping (Bool) -> Void) -> Void
    let onLoginSuccess: (String) -> Void
    let appLanguage: String
    @AppStorage("remember_me_enabled") private var rememberMeEnabled = false
    @AppStorage("remembered_username") private var rememberedUsername = ""
    @AppStorage("remembered_password") private var rememberedPassword = ""
    @AppStorage("ai_consent_accepted") private var aiConsentAccepted = false
    @State private var username = ""
    @State private var password = ""
    @State private var isPasswordVisible = false
    @State private var rememberMe = false
    @State private var showConnectionErrorAlert = false
    @State private var showPrivacyPolicy = false
    @State private var showAiTranslationNotice = false
    @State private var showRegisterWizard = false

    var body: some View {
        ZStack(alignment: .topTrailing) {
            Color.white
                .ignoresSafeArea()

            Button(action: onLanguageTap) {
                Image("translate_24")
                    .resizable()
                    .scaledToFit()
                    .frame(width: 32, height: 32)
                    .padding(.top, 16)
                    .padding(.trailing, 25)
            }

            VStack(spacing: 12) {
                Image("AppLogo")
                    .resizable()
                    .scaledToFit()
                    .frame(width: 80, height: 80)

                HStack(spacing: 8) {
                    Text(AppStrings.appName)
                        .foregroundColor(Color("darkOle"))
                    Text(AppStrings.appVariant)
                        .foregroundColor(Color("greenOleLogo"))
                }
                .font(.system(size: 28, weight: .semibold))

                HStack(spacing: 6) {
                    Text("version_label")
                    Text(AppStrings.appVersion)
                }
                .font(.system(size: 14, weight: .medium))
                .foregroundColor(Color("darkOle").opacity(0.8))

                HStack(spacing: 8) {
                    ServerSelectorView(
                        selectedServerHost: $selectedServerHost,
                        customServers: customServers,
                        onAddServerTap: onAddServerTap,
                        onClearServersTap: onClearServersTap
                    )

                    Image(isServerConnected ? "ic_server_connected" : "ic_server_disconnected")
                        .resizable()
                        .renderingMode(.original)
                        .frame(width: 24, height: 24)
                        .accessibilityHidden(true)
                }

                VStack(spacing: 12) {
                    TextField("username", text: $username)
                        .textFieldStyle(.roundedBorder)
                        .textInputAutocapitalization(.never)
                        .autocorrectionDisabled()

                    ZStack(alignment: .trailing) {
                        Group {
                            if isPasswordVisible {
                                TextField("password", text: $password)
                            } else {
                                SecureField("password", text: $password)
                            }
                        }
                        .textFieldStyle(.roundedBorder)
                        .padding(.trailing, 36)

                        Button {
                            isPasswordVisible.toggle()
                        } label: {
                            Image(systemName: isPasswordVisible ? "eye.slash" : "eye")
                                .foregroundColor(.gray)
                        }
                        .padding(.trailing, 8)
                        .accessibilityLabel(isPasswordVisible ? "Hide Password" : "Show Password")
                    }

                    Button {
                        rememberMe.toggle()
                        if !rememberMe {
                            clearRememberedCredentials()
                        }
                    } label: {
                        HStack(spacing: 8) {
                            Image(systemName: rememberMe ? "checkmark.square" : "square")
                                .foregroundColor(.gray)
                            Text("remember_me")
                                .foregroundColor(.black)
                        }
                    }
                    .frame(maxWidth: .infinity, alignment: .center)

                    Button("login") {
                        if aiConsentAccepted {
                            performLogin()
                        } else {
                            showAiTranslationNotice = true
                        }
                    }
                        .buttonStyle(.borderedProminent)
                        .tint(Color("button_primary"))
                        .foregroundColor(.white)
                        .disabled(!isServerConnected)
                        .frame(maxWidth: .infinity, alignment: .center)

                    VStack(spacing: 8) {
                        Text("no_account")
                            .font(.system(size: 12, weight: .medium))
                            .foregroundColor(Color("app_black"))

                        Button("register") {
                            showRegisterWizard = true
                        }
                            .buttonStyle(.borderedProminent)
                            .tint(Color("button_primary"))
                            .foregroundColor(.white)
                            .frame(maxWidth: .infinity, alignment: .center)
                    }

                    Spacer(minLength: 16)

                    Button("privacy_notice") {
                        showPrivacyPolicy = true
                    }
                    .font(.system(size: 12, weight: .medium))
                    .foregroundColor(Color("app_black"))

                    Link(destination: URL(string: "http://plataformasinformaticas.com")!) {
                        HStack(spacing: 4) {
                            Text("Powered by")
                                .foregroundColor(Color("app_black"))
                            Text("Plataformas Informáticas")
                                .foregroundColor(Color("greenOleLogo"))
                        }
                        .font(.system(size: 12, weight: .medium))
                    }
                }
                .padding(.horizontal, 24)
            }
            .frame(maxWidth: .infinity, alignment: .center)
            .padding(.top, 64)
        }
        .alert("connection_invalid", isPresented: $showConnectionErrorAlert) {
            Button("OK", role: .cancel) {}
        }
        .alert("ai_translation_title", isPresented: $showAiTranslationNotice) {
            Button("accept") {
                aiConsentAccepted = true
                performLogin()
            }
            Button("cancel", role: .cancel) {}
        } message: {
            Text("ai_translation_message")
        }
        .sheet(isPresented: $showPrivacyPolicy) {
            PrivacyPolicyView()
                .environment(\.locale, Locale(identifier: appLanguage))
        }
        .sheet(isPresented: $showRegisterWizard) {
            RegisterWizardView(baseUrl: selectedServerHost)
                .environment(\.locale, Locale(identifier: appLanguage))
        }
        .onAppear {
            rememberMe = rememberMeEnabled
            if rememberMeEnabled {
                username = rememberedUsername
                password = rememberedPassword
            }
        }
    }

    private func clearRememberedCredentials() {
        rememberMeEnabled = false
        rememberedUsername = ""
        rememberedPassword = ""
    }

    private func performLogin() {
        onLogin(username, password) { success in
            if success {
                if rememberMe {
                    rememberMeEnabled = true
                    rememberedUsername = username
                    rememberedPassword = password
                } else {
                    clearRememberedCredentials()
                }
                onLoginSuccess(username)
            } else {
                showConnectionErrorAlert = true
            }
        }
    }
}
