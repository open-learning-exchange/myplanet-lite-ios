import SwiftUI
import UIKit
import PhotosUI
import Network
import Combine

struct DashboardView: View {
    let avatarImageData: Data?
    let displayName: String
    let username: String
    let serverHost: String
    let planetCode: String
    let parentCode: String
    let authSessionCookie: String
    let sessionPassword: String
    let onLogout: () -> Void
    @AppStorage("selected_team_id") private var selectedTeamId = ""
    @AppStorage("selected_team_name") private var selectedTeamName = ""
    @AppStorage("voices_source") private var voicesSource: VoicesSource = .community
    @State private var selectedNavItem: DashboardNavItem = .voices
    @State private var showLeftMenu = false
    @State private var showRightMenu = false
    @State private var showPrivacyPolicy = false
    @State private var showTeamsWindow = false
    @State private var showProfile = false
    @State private var showLanguagePicker = false
    @State private var showFeedback = false
    @State private var showTeamCalendar = false
    @AppStorage("avatar_image_base64") private var currentAvatarBase64 = ""
    @AppStorage("profile_display_name") private var currentDisplayName = ""
    @AppStorage("app_language") private var appLanguage = "en"
    @StateObject private var networkMonitor = NetworkAvailabilityMonitor()

    var body: some View {
        ZStack {
            VStack(spacing: 24) {
                HStack {
                    Button {
                        withAnimation(.easeInOut(duration: 0.2)) {
                            showLeftMenu = true
                        }
                    } label: {
                        avatarImage
                            .scaledToFill()
                            .frame(width: 32, height: 32)
                            .clipShape(Circle())
                    }

                    Spacer()

                    Image("AppLogo")
                        .resizable()
                        .scaledToFit()
                        .frame(height: 32)

                    Spacer()

                    Button {
                        withAnimation(.easeInOut(duration: 0.2)) {
                            showRightMenu = true
                        }
                    } label: {
                        Image("Icon_Settings")
                            .resizable()
                            .renderingMode(.template)
                            .scaledToFit()
                            .frame(width: 32, height: 32)
                            .foregroundColor(.black)
                    }
                }
                .padding(.horizontal, 24)
                .padding(.top, 16)

                contentArea

                Spacer()

                HStack {
                    ForEach(DashboardNavItem.allCases) { item in
                        Button {
                            selectedNavItem = item
                        } label: {
                            (item.usesSystemImage ? Image(systemName: item.iconName) : Image(item.iconName))
                                .resizable()
                                .renderingMode(.template)
                                .scaledToFit()
                                .frame(width: 24, height: 24)
                                .foregroundColor(selectedNavItem == item ? .black : .gray)
                                .frame(maxWidth: .infinity)
                        }
                    }
                }
                .padding(.horizontal, 24)
                .padding(.bottom, 24)
            }
            .frame(maxWidth: .infinity, maxHeight: .infinity)
            .background(Color.white.ignoresSafeArea())

            if showLeftMenu {
                dashboardMenuOverlay(alignment: .leading) {
                    showLeftMenu = false
                } content: {
                    leftMenuContent
                }
            }

            if showRightMenu {
                dashboardMenuOverlay(alignment: .trailing) {
                    showRightMenu = false
                } content: {
                    rightMenuContent
                }
            }
        }
        .sheet(isPresented: $showPrivacyPolicy) {
            PrivacyPolicyView()
        }
        .sheet(isPresented: $showTeamsWindow) {
            TeamsDashboardView(
                serverHost: serverHost,
                username: username,
                userPlanetCode: planetCode,
                authSessionCookie: authSessionCookie,
                sessionPassword: sessionPassword
            ) {
                showTeamsWindow = false
            }
        }
        .sheet(isPresented: $showFeedback) {
            FeedbackView(
                writer: PlanetDocumentWriter(
                    baseURL: serverHost, username: username,
                    password: sessionPassword, sessionCookie: authSessionCookie
                ),
                screen: selectedNavItem.rawValue,
                planetCode: planetCode,
                parentCode: parentCode
            )
        }
        .sheet(isPresented: $showProfile) {
            ProfileView(baseURL: serverHost, username: username)
        }
        .sheet(isPresented: $showLanguagePicker) {
            LanguagePickerView(selectedLanguage: $appLanguage)
                .environment(\.locale, Locale(identifier: appLanguage))
        }
        .environment(\.locale, Locale(identifier: appLanguage))
        .task {
            while !Task.isCancelled {
                networkMonitor.refresh()
                try? await Task.sleep(nanoseconds: 2_000_000_000)
            }
        }
    }

    @ViewBuilder
    private var avatarImage: some View {
        if let data = Data(base64Encoded: currentAvatarBase64), !currentAvatarBase64.isEmpty,
           let uiImage = UIImage(data: data) {
            Image(uiImage: uiImage).resizable()
        } else if let avatarImageData,
           let uiImage = UIImage(data: avatarImageData) {
            Image(uiImage: uiImage)
                .resizable()
        } else {
            Image("Img_Avatar_Empty")
                .resizable()
                .renderingMode(.template)
                .foregroundColor(.black)
        }
    }

    private func dashboardMenuOverlay(
        alignment: Alignment,
        onDismiss: @escaping () -> Void,
        @ViewBuilder content: () -> some View
    ) -> some View {
        ZStack(alignment: alignment) {
            Color.black.opacity(0.2)
                .ignoresSafeArea()
                .onTapGesture {
                    withAnimation(.easeInOut(duration: 0.2)) {
                        onDismiss()
                    }
                }

            Rectangle()
                .fill(Color.white)
                .frame(width: 240)
                .frame(maxHeight: .infinity)
                .clipShape(RoundedRectangle(cornerRadius: 20, style: .continuous))
                .overlay(content().clipShape(RoundedRectangle(cornerRadius: 20, style: .continuous)))
                .ignoresSafeArea()
                .shadow(color: .black.opacity(0.15), radius: 6, x: alignment == .leading ? 2 : -2, y: 0)
        }
        .transition(.move(edge: alignment == .leading ? .leading : .trailing))
    }

    private var leftMenuContent: some View {
        VStack(spacing: 16) {
            Spacer()
                .frame(height: 25)

            avatarImage
                .scaledToFill()
                .frame(width: 128, height: 128)
                .clipShape(Circle())

            VStack(spacing: 4) {
                Text(currentDisplayName.isEmpty ? (displayName.isEmpty ? username : displayName) : currentDisplayName)
                    .font(.headline)
                    .foregroundColor(.black)
                Text("@\(username)")
                    .font(.subheadline)
                    .foregroundColor(.gray)
            }

            Divider()
                .background(Color.gray.opacity(0.4))

            VStack(spacing: 12) {
                Spacer()
                    .frame(height: 3)
                Button {
                    showProfile = true
                    showLeftMenu = false
                } label: {
                    menuRow(icon: "Icon_Profile", title: "menu_profile")
                }
                Spacer()
                    .frame(height: 5)
                Button {
                    showTeamsWindow = true
                    withAnimation(.easeInOut(duration: 0.2)) {
                        showLeftMenu = false
                    }
                } label: {
                    menuRow(icon: "Icon_TeamsMenu", title: "menu_teams")
                }
                Spacer()
                    .frame(height: 3)
                Button {
                    showPrivacyPolicy = true
                } label: {
                    menuRow(icon: "Icon_Privacy", title: "menu_privacy")
                }
                Spacer()
                    .frame(height: 3)
                Button {
                    showFeedback = true
                    withAnimation(.easeInOut(duration: 0.2)) {
                        showLeftMenu = false
                    }
                } label: {
                    HStack(spacing: 12) {
                        Image(systemName: "bubble.left.and.exclamationmark.bubble.right")
                            .resizable()
                            .scaledToFit()
                            .frame(width: 20, height: 20)
                            .foregroundColor(.black)
                        Text(LocalizedStringKey("feedback_dialog_title"))
                            .foregroundColor(.black)
                            .font(.body)
                        Spacer()
                    }
                }
                Spacer()
                    .frame(height: 3)
                Button {
                    onLogout()
                    withAnimation(.easeInOut(duration: 0.2)) {
                        showLeftMenu = false
                    }
                } label: {
                    menuRow(icon: "Icon_Logout", title: "logout")
                }
            }
            .padding(.horizontal, 16)

            Spacer()
        }
        .padding(.top, 40)
        .padding(.horizontal, 16)
    }

    private func menuRow(icon: String, title: String) -> some View {
        HStack(spacing: 12) {
            Image(icon)
                .resizable()
                .renderingMode(.template)
                .scaledToFit()
                .frame(width: 20, height: 20)
                .foregroundColor(.black)
            Text(LocalizedStringKey(title))
                .foregroundColor(.black)
                .font(.body)
            Spacer()
        }
    }

    private var rightMenuContent: some View {
        VStack(spacing: 16) {
            Spacer().frame(height: 25)

            Button {
                showLanguagePicker = true
                withAnimation(.easeInOut(duration: 0.2)) {
                    showRightMenu = false
                }
            } label: {
                menuRow(icon: "IconLang", title: "language_label")
            }
            .padding(.horizontal, 16)

            Spacer()
        }
        .padding(.top, 40)
    }

    private var contentArea: some View {
        ZStack {
            VStack(spacing: 0) {
                Picker("Voices Source", selection: $voicesSource) {
                    Text("voices_source_community").tag(VoicesSource.community)
                    Text("voices_source_team").tag(VoicesSource.team)
                }
                .pickerStyle(.segmented)
                .padding(.horizontal, 24)
                .padding(.bottom, 8)

                VoicesDashboardView(
                    serverHost: serverHost,
                    username: username,
                    planetCode: planetCode,
                    parentCode: parentCode,
                    authSessionCookie: authSessionCookie,
                    source: voicesSource,
                    selectedTeamName: selectedTeamName
                )
            }
            .opacity(selectedNavItem == .voices ? 1 : 0)
            .disabled(selectedNavItem != .voices)

            SurveysDashboardView(
                serverHost: serverHost,
                authSessionCookie: authSessionCookie,
                selectedTeamId: selectedTeamId,
                selectedTeamName: selectedTeamName,
                isOffline: networkMonitor.isOffline
            )
                .opacity(selectedNavItem == .surveys ? 1 : 0)
                .disabled(selectedNavItem != .surveys)

            VStack(spacing: 0) {
                Picker("Team Section", selection: $showTeamCalendar) {
                    Text("teams_tab_members").tag(false)
                    Text("teams_tab_calendar").tag(true)
                }
                .pickerStyle(.segmented)
                .padding(.horizontal, 24)
                .padding(.bottom, 8)

                if showTeamCalendar {
                    TeamCalendarView(
                        client: TeamCalendarClient(
                            baseURL: serverHost, username: username,
                            password: sessionPassword, sessionCookie: authSessionCookie
                        ),
                        teamId: selectedTeamId,
                        planetCode: planetCode,
                        isOffline: networkMonitor.isOffline
                    )
                } else {
                    TeamMembersDashboardView(
                        context: TeamMembersContext(
                            teamId: selectedTeamId,
                            teamName: selectedTeamName,
                            teamPlanetCode: nil,
                            teamType: "local"
                        ),
                        serverHost: serverHost,
                        sessionCookie: authSessionCookie,
                        sessionPassword: sessionPassword,
                        serverPlanetCode: planetCode,
                        serverParentCode: parentCode,
                        isOffline: networkMonitor.isOffline
                    )
                }
            }
                .opacity(selectedNavItem == .teams ? 1 : 0)
                .disabled(selectedNavItem != .teams)

            CoursesDashboardView(
                session: CoursesSession(
                    baseURL: serverHost,
                    username: username,
                    password: sessionPassword,
                    sessionCookie: authSessionCookie,
                    parentCode: parentCode,
                    serverCode: planetCode,
                    teamId: selectedTeamId
                ),
                isOffline: networkMonitor.isOffline
            )
                .opacity(selectedNavItem == .courses ? 1 : 0)
                .disabled(selectedNavItem != .courses)

            ResourcesDashboardView(
                serverHost: serverHost,
                username: username,
                password: sessionPassword,
                sessionCookie: authSessionCookie,
                planetCode: planetCode,
                selectedTeamId: selectedTeamId,
                selectedTeamName: selectedTeamName,
                isOffline: networkMonitor.isOffline
            )
                .opacity(selectedNavItem == .resources ? 1 : 0)
                .disabled(selectedNavItem != .resources)
        }
    }
}
