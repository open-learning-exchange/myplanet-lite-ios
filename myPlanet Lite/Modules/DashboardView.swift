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
    @AppStorage("selected_team_type") private var selectedTeamType = ""
    @AppStorage("selected_team_planet_code") private var selectedTeamPlanetCode = ""
    @AppStorage("dashboard_mode") private var mode: DashboardMode = .learning
    @AppStorage("selected_enterprise_id") private var selectedEnterpriseId = ""
    @AppStorage("selected_enterprise_name") private var selectedEnterpriseName = ""
    @AppStorage("selected_enterprise_type") private var selectedEnterpriseType = ""
    @AppStorage("selected_enterprise_planet_code") private var selectedEnterprisePlanetCode = ""
    @AppStorage("voice_page_size") private var voicePageSize = 20
    @AppStorage("survey_translations_enabled") private var surveyTranslationsEnabled = true
    @AppStorage("ai_consent_accepted") private var aiConsentAccepted = false
    @State private var showVoiceBatchSize = false
    @State private var showTranslationConsent = false
    @State private var showCurrency = false
    @State private var currencyVersion = 0
    @State private var selectedNavItem: DashboardNavItem = .home
    @State private var showLeftMenu = false
    @State private var showRightMenu = false
    @State private var showPrivacyPolicy = false
    @State private var showProfile = false
    @State private var showLanguagePicker = false
    @State private var showFeedback = false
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
                        Image("ic_settings_24")
                            .resizable()
                            .renderingMode(.template)
                            .scaledToFit()
                            .frame(width: 28, height: 28)
                            .foregroundColor(.black)
                    }
                }
                .padding(.horizontal, 24)
                .padding(.top, 16)

                contentArea
                    .id(mode)

                Spacer(minLength: 0)

                HStack {
                    ForEach(mode.navItems) { item in
                        Button {
                            selectedNavItem = item
                        } label: {
                            Image(item.iconName)
                                .resizable()
                                .renderingMode(.template)
                                .scaledToFit()
                                .frame(width: 24, height: 24)
                                .foregroundColor(.black)
                                .opacity(selectedNavItem == item ? 1 : 0.5)
                                .frame(maxWidth: .infinity)
                        }
                    }
                }
                .padding(.horizontal, 16)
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
        .sheet(isPresented: $showFeedback) {
            FeedbackView(
                writer: PlanetDocumentWriter(
                    baseURL: serverHost, username: username,
                    password: sessionPassword, sessionCookie: authSessionCookie
                ),
                screen: selectedNavItem.feedbackScreen,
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
        .onAppear {
            if !mode.navItems.contains(selectedNavItem) { selectedNavItem = mode.navItems[0] }
        }
        .confirmationDialog(LocalizedStringKey("dashboard_settings_voice_batch_size_title"), isPresented: $showVoiceBatchSize, titleVisibility: .visible) {
            ForEach([10, 20, 40], id: \.self) { size in
                Button(String(format: String(localized: "dashboard_settings_voice_batch_size_option"), size) + (size == voicePageSize ? " ✓" : "")) {
                    voicePageSize = size
                }
            }
            Button(LocalizedStringKey("cancel"), role: .cancel) {}
        }
        .alert("ai_translation_title", isPresented: $showTranslationConsent) {
            Button("accept") {
                aiConsentAccepted = true
                surveyTranslationsEnabled = true
            }
            Button("cancel", role: .cancel) {}
        } message: {
            Text("ai_translation_message")
        }
        .sheet(isPresented: $showCurrency, onDismiss: { currencyVersion += 1 }) {
            CurrencySettingsView()
        }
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

            VStack(spacing: 18) {
                Button { switchMode(.learning) } label: {
                    menuRow(icon: "ic_learning_24", title: "dashboard_profile_menu_learning", selected: mode == .learning)
                }
                Button {
                    showProfile = true
                    closeLeftMenu()
                } label: {
                    menuRow(icon: "ic_profile_24", title: "menu_profile")
                }
                Button { switchMode(.teams) } label: {
                    menuRow(icon: "ic_groups_24", title: "teams_title", selected: mode == .teams)
                }
                Button { switchMode(.enterprises) } label: {
                    menuRow(icon: "ic_enterprises_24", title: "enterprises_title", selected: mode == .enterprises)
                }
                Button {
                    showFeedback = true
                    closeLeftMenu()
                } label: {
                    menuRow(icon: "ic_comment_24", title: "feedback_dialog_title")
                }
                Button {
                    showPrivacyPolicy = true
                    closeLeftMenu()
                } label: {
                    menuRow(icon: "ic_privacy_policy_24", title: "menu_privacy")
                }
                Button {
                    onLogout()
                    closeLeftMenu()
                } label: {
                    menuRow(icon: "ic_logout_24", title: "logout")
                }
            }
            .padding(.horizontal, 16)

            Spacer()
        }
        .padding(.top, 40)
        .padding(.horizontal, 16)
    }

    private func menuRow(icon: String, title: String, selected: Bool = false) -> some View {
        HStack(spacing: 12) {
            Image(icon)
                .resizable()
                .renderingMode(.template)
                .scaledToFit()
                .frame(width: 22, height: 22)
                .foregroundColor(selected ? Color("button_primary") : .black)
            Text(LocalizedStringKey(title))
                .foregroundColor(selected ? Color("button_primary") : .black)
                .font(selected ? .body.weight(.semibold) : .body)
            Spacer()
        }
        .contentShape(Rectangle())
    }

    private func closeRightMenu() {
        withAnimation(.easeInOut(duration: 0.2)) { showRightMenu = false }
    }

    private func closeLeftMenu() {
        withAnimation(.easeInOut(duration: 0.2)) { showLeftMenu = false }
    }

    /// Opens another dashboard from the profile drawer, as Android's drawer does.
    private func switchMode(_ newMode: DashboardMode) {
        if mode != newMode {
            mode = newMode
            selectedNavItem = newMode.navItems[0]
        }
        closeLeftMenu()
    }

    private var rightMenuContent: some View {
        VStack(spacing: 16) {
            Spacer().frame(height: 25)

            VStack(spacing: 18) {
                Button {
                    showLanguagePicker = true
                    closeRightMenu()
                } label: {
                    menuRow(icon: "translate_24", title: "language_label")
                }
                Button {
                    showVoiceBatchSize = true
                    closeRightMenu()
                } label: {
                    menuRow(icon: "ic_format_list_bulleted_24", title: "dashboard_settings_menu_voice_batch_size")
                }
                Toggle(isOn: Binding(
                    get: { surveyTranslationsEnabled && aiConsentAccepted },
                    set: { enabled in
                        if enabled { showTranslationConsent = true } else { surveyTranslationsEnabled = false }
                    }
                )) {
                    menuRow(icon: "ic_translation_refresh", title: "dashboard_settings_menu_survey_translation")
                }
                .tint(Color("button_primary"))
                Button {
                    showCurrency = true
                    closeRightMenu()
                } label: {
                    menuRow(icon: "ic_enterprise_finance_24", title: "dashboard_settings_menu_currency")
                }
            }
            .padding(.horizontal, 16)

            Spacer()
        }
        .padding(.top, 40)
    }

    private var calendarClient: TeamCalendarClient {
        TeamCalendarClient(
            baseURL: serverHost, username: username,
            password: sessionPassword, sessionCookie: authSessionCookie
        )
    }

    private func coursesSession(teamId: String) -> CoursesSession {
        CoursesSession(
            baseURL: serverHost,
            username: username,
            password: sessionPassword,
            sessionCookie: authSessionCookie,
            parentCode: parentCode,
            serverCode: planetCode,
            teamId: teamId
        )
    }

    /// Shows one section and keeps the others alive, so switching tabs keeps their state.
    private func section(_ item: DashboardNavItem, @ViewBuilder content: () -> some View) -> some View {
        content()
            .opacity(selectedNavItem == item ? 1 : 0)
            .disabled(selectedNavItem != item)
    }

    private func selectTeamHint() -> some View {
        VStack(spacing: 12) {
            Spacer()
            Image("ic_groups_24")
                .resizable()
                .renderingMode(.template)
                .scaledToFit()
                .frame(width: 40, height: 40)
                .foregroundColor(.gray)
            Text(LocalizedStringKey("dashboard_teams_select_team_hint"))
                .multilineTextAlignment(.center)
                .foregroundColor(.gray)
            Spacer()
        }
        .frame(maxWidth: .infinity)
        .padding(.horizontal, 24)
    }

    @ViewBuilder
    private var contentArea: some View {
        switch mode {
        case .learning: learningContent
        case .teams: teamsContent
        case .enterprises: enterprisesContent
        }
    }

    /// Android's learning dashboard: community voices, community calendar, courses and resources.
    private var learningContent: some View {
        ZStack {
            section(.home) {
                VoicesDashboardView(
                    serverHost: serverHost,
                    username: username,
                    planetCode: planetCode,
                    parentCode: parentCode,
                    authSessionCookie: authSessionCookie,
                    source: .community,
                    selectedTeamName: ""
                )
            }
            section(.calendar) {
                TeamCalendarView(
                    client: calendarClient,
                    teamId: planetCode.isEmpty || parentCode.isEmpty ? "" : "\(planetCode)@\(parentCode)",
                    planetCode: planetCode,
                    isOffline: networkMonitor.isOffline
                )
            }
            section(.courses) {
                CoursesDashboardView(
                    session: coursesSession(teamId: selectedTeamId),
                    isOffline: networkMonitor.isOffline,
                    tabs: [.mine, .all]
                )
            }
            section(.resources) {
                ResourcesDashboardView(
                    serverHost: serverHost,
                    username: username,
                    password: sessionPassword,
                    sessionCookie: authSessionCookie,
                    planetCode: planetCode,
                    selectedTeamId: selectedTeamId,
                    selectedTeamName: selectedTeamName,
                    isOffline: networkMonitor.isOffline,
                    fixedSource: .community
                )
            }
        }
    }

    private var enterprisesClient: EnterprisesClient {
        EnterprisesClient(
            baseURL: serverHost, username: username, password: sessionPassword,
            sessionCookie: authSessionCookie, userPlanetCode: planetCode
        )
    }

    private var manageClient: TeamsManageClient {
        TeamsManageClient(baseURL: serverHost, username: username, password: sessionPassword, sessionCookie: authSessionCookie)
    }

    private func selectEnterpriseHint(_ key: String) -> some View {
        VStack(spacing: 12) {
            Spacer()
            Image("ic_enterprises_24")
                .resizable()
                .renderingMode(.template)
                .scaledToFit()
                .frame(width: 40, height: 40)
                .foregroundColor(.gray)
            Text(LocalizedStringKey(key))
                .multilineTextAlignment(.center)
                .foregroundColor(.gray)
            Spacer()
        }
        .frame(maxWidth: .infinity)
        .padding(.horizontal, 24)
    }

    /// Android's enterprises dashboard: the enterprises, then the selected enterprise's voices,
    /// members, tasks and finance.
    private var enterprisesContent: some View {
        ZStack {
            section(.enterprises) {
                EnterprisesListView(
                    client: enterprisesClient,
                    manage: manageClient,
                    planetCode: planetCode,
                    parentCode: parentCode,
                    isOffline: networkMonitor.isOffline
                )
            }
            if selectedEnterpriseId.isEmpty {
                section(.home) { selectEnterpriseHint("dashboard_enterprises_select_hint") }
                section(.members) { selectEnterpriseHint("dashboard_enterprise_members_select_hint") }
                section(.tasks) { selectEnterpriseHint("dashboard_enterprise_tasks_select_hint") }
                section(.finance) { selectEnterpriseHint("dashboard_enterprise_finance_select_enterprise") }
            } else {
                Group {
                    section(.home) {
                        VoicesDashboardView(
                            serverHost: serverHost,
                            username: username,
                            planetCode: planetCode,
                            parentCode: parentCode,
                            authSessionCookie: authSessionCookie,
                            source: .enterprise,
                            selectedTeamName: selectedEnterpriseName,
                            enterpriseId: selectedEnterpriseId
                        )
                    }
                    section(.members) {
                        TeamMembersDashboardView(
                            context: TeamMembersContext(
                                teamId: selectedEnterpriseId,
                                teamName: selectedEnterpriseName,
                                teamPlanetCode: selectedEnterprisePlanetCode.isEmpty ? nil : selectedEnterprisePlanetCode,
                                teamType: selectedEnterpriseType.isEmpty ? "sync" : selectedEnterpriseType
                            ),
                            serverHost: serverHost,
                            sessionCookie: authSessionCookie,
                            sessionPassword: sessionPassword,
                            serverPlanetCode: planetCode,
                            serverParentCode: parentCode,
                            isOffline: networkMonitor.isOffline
                        )
                    }
                    section(.tasks) {
                        EnterpriseTasksView(
                            client: enterprisesClient,
                            enterpriseId: selectedEnterpriseId,
                            isOffline: networkMonitor.isOffline
                        )
                    }
                    section(.finance) {
                        EnterpriseFinanceView(
                            client: enterprisesClient,
                            enterpriseId: selectedEnterpriseId,
                            isOffline: networkMonitor.isOffline,
                            currencyVersion: currencyVersion
                        )
                    }
                }
                .id(selectedEnterpriseId)
            }
        }
    }

    /// Android's teams dashboard: my teams, then the selected team's voices, calendar, surveys,
    /// members, courses and resources.
    private var teamsContent: some View {
        ZStack {
            section(.myTeams) {
                TeamsDashboardView(
                    serverHost: serverHost,
                    username: username,
                    userPlanetCode: planetCode,
                    authSessionCookie: authSessionCookie,
                    sessionPassword: sessionPassword,
                    embedded: true
                ) {}
            }
            if selectedTeamId.isEmpty {
                ForEach(DashboardMode.teams.navItems.filter { $0 != .myTeams }) { item in
                    section(item) { selectTeamHint() }
                }
            } else {
                Group {
                    section(.home) {
                        VoicesDashboardView(
                            serverHost: serverHost,
                            username: username,
                            planetCode: planetCode,
                            parentCode: parentCode,
                            authSessionCookie: authSessionCookie,
                            source: .team,
                            selectedTeamName: selectedTeamName
                        )
                    }
                    section(.calendar) {
                        TeamCalendarView(
                            client: calendarClient,
                            teamId: selectedTeamId,
                            planetCode: planetCode,
                            isOffline: networkMonitor.isOffline
                        )
                    }
                    section(.surveys) {
                        SurveysDashboardView(
                            serverHost: serverHost,
                            authSessionCookie: authSessionCookie,
                            selectedTeamId: selectedTeamId,
                            selectedTeamName: selectedTeamName,
                            isOffline: networkMonitor.isOffline
                        )
                    }
                    section(.members) {
                        TeamMembersDashboardView(
                            context: TeamMembersContext(
                                teamId: selectedTeamId,
                                teamName: selectedTeamName,
                                teamPlanetCode: selectedTeamPlanetCode.isEmpty ? nil : selectedTeamPlanetCode,
                                teamType: selectedTeamType.isEmpty ? "local" : selectedTeamType
                            ),
                            serverHost: serverHost,
                            sessionCookie: authSessionCookie,
                            sessionPassword: sessionPassword,
                            serverPlanetCode: planetCode,
                            serverParentCode: parentCode,
                            isOffline: networkMonitor.isOffline
                        )
                    }
                    section(.courses) {
                        CoursesDashboardView(
                            session: coursesSession(teamId: selectedTeamId),
                            isOffline: networkMonitor.isOffline,
                            tabs: [.mine, .team]
                        )
                    }
                    section(.resources) {
                        ResourcesDashboardView(
                            serverHost: serverHost,
                            username: username,
                            password: sessionPassword,
                            sessionCookie: authSessionCookie,
                            planetCode: planetCode,
                            selectedTeamId: selectedTeamId,
                            selectedTeamName: selectedTeamName,
                            isOffline: networkMonitor.isOffline,
                            fixedSource: .team
                        )
                    }
                }
                .id(selectedTeamId)
            }
        }
    }
}
