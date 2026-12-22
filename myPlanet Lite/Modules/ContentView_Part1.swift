import SwiftUI
import UIKit
import PhotosUI
import Network
import Combine

extension ContentView {
    var body: some View {
        Group {
            if showLogin {
                if isLoggedIn {
                    DashboardView(
                        avatarImageData: Data(base64Encoded: avatarImageBase64),
                        displayName: profileDisplayName,
                        username: activeSessionUsername.isEmpty ? profileUsername : activeSessionUsername,
                        serverHost: selectedServerHost,
                        planetCode: planetCode,
                        parentCode: planetParentCode,
                        authSessionCookie: authSessionCookie,
                        sessionPassword: activeSessionPassword,
                        onLogout: {
                            logout()
                        }
                    )
                } else {
                    LoginView(
                        selectedServerHost: $selectedServerHost,
                        customServers: customServers,
                        isServerConnected: isServerConnected,
                        onLanguageTap: {
                            showLanguagePicker = true
                        },
                        onAddServerTap: {
                            showAddServer = true
                        },
                        onClearServersTap: {
                            clearCustomServers()
                        },
                        onLogin: { username, password, completion in
                            Task {
                                let success = await login(
                                    host: selectedServerHost,
                                    username: username,
                                    password: password
                                )
                                completion(success)
                            }
                        },
                        onLoginSuccess: { username in
                            activeSessionUsername = username
                            isLoggedIn = true
                            Task {
                                await loadAvatarIfNeeded(host: selectedServerHost, username: username)
                            }
                        },
                        appLanguage: appLanguage
                    )
                }
            } else {
                splashView
            }
        }
        .id(appLanguage)
        .animation(.easeInOut(duration: 0.4), value: showLogin)
        .environment(\.locale, Locale(identifier: appLanguage))
        .sheet(isPresented: $showLanguagePicker) {
            LanguagePickerView(selectedLanguage: $appLanguage)
                .environment(\.locale, Locale(identifier: appLanguage))
        }
        .sheet(isPresented: $showAddServer) {
            AddServerView { newServer in
                addCustomServer(newServer)
                selectedServerHost = newServer.host
            }
            .environment(\.locale, Locale(identifier: appLanguage))
        }
        .task(id: showLogin) {
            guard showLogin else { return }
            clearSessionIfNotRemembered()
            ensureSelectedServerHost()
            isServerConnected = false
            await updateConnectionStatus(for: selectedServerHost)
            await attemptAutoLogin()
        }
        .onChange(of: selectedServerHost) { _, newValue in
            isServerConnected = false
            Task {
                await updateConnectionStatus(for: newValue)
            }
        }
        .onChange(of: appLanguage, initial: true) { _, newLanguage in
            UserDefaults.standard.set([newLanguage], forKey: "AppleLanguages")
        }
    }
    var splashView: some View {
        GeometryReader { proxy in
            ZStack {
                Color.white
                    .ignoresSafeArea()

                VStack(spacing: 12) {
                    Image("AppLogo")
                        .resizable()
                        .scaledToFit()
                        .frame(width: 120, height: 120)
                        .rotationEffect(.degrees(rotation))
                        .offset(y: yOffset)
                        .shadow(color: .black.opacity(0.15), radius: 10, y: 6)

                    VStack(spacing: 6) {
                        HStack(spacing: 8) {
                            Text(AppStrings.appName)
                                .foregroundColor(Color("darkOle"))
                            Text(AppStrings.appVariant)
                                .foregroundColor(Color("greenOleLogo"))
                        }
                        .font(.system(size: 28, weight: .semibold))

                        Text(AppStrings.appVersion)
                            .font(.system(size: 18, weight: .medium))
                            .foregroundColor(Color("darkOle").opacity(0.8))
                            .offset(y: versionOffset)
                            .opacity(versionOpacity)
                    }
                    .offset(x: textOffset)
                    .opacity(textOpacity)
                }
                .position(x: proxy.size.width / 2, y: proxy.size.height / 3)

                VStack {
                    Spacer()

                    Link(destination: URL(string: AppStrings.companyUrl)!) {
                        HStack(spacing: 4) {
                            Text(AppStrings.poweredBy)
                                .foregroundColor(.black)
                            Text(AppStrings.companyName)
                                .foregroundColor(.green)
                        }
                        .font(.system(size: 14, weight: .medium))
                    }
                    .padding(.bottom, 24)
                }
            }
            .onAppear {
                yOffset = -proxy.size.height / 2
                rotation = -20
                textOffset = proxy.size.width / 2
                textOpacity = 0
                versionOffset = proxy.size.height / 6
                versionOpacity = 0

                withAnimation(.interpolatingSpring(stiffness: 160, damping: 12)) {
                    yOffset = 0
                    rotation = 0
                }

                withAnimation(.easeOut(duration: 0.8).delay(0.2)) {
                    textOffset = 0
                    textOpacity = 1
                }

                withAnimation(.easeOut(duration: 0.7).delay(0.35)) {
                    versionOffset = 0
                    versionOpacity = 1
                }

                let animationDuration = AppTiming.animationTotal
                DispatchQueue.main.asyncAfter(deadline: .now() + animationDuration + 1.5) {
                    showLogin = true
                }
            }
        }
    }
    var customServers: [CustomServer] {
        guard let data = customServersData.data(using: .utf8),
              let servers = try? JSONDecoder().decode([CustomServer].self, from: data) else {
            return []
        }
        return servers
    }
    func addCustomServer(_ server: CustomServer) {
        var updated = customServers
        updated.append(server)
        if let data = try? JSONEncoder().encode(updated) {
            customServersData = String(decoding: data, as: UTF8.self)
        }
    }
    func ensureSelectedServerHost() {
        guard selectedServerHost.isEmpty else { return }
        selectedServerHost = ServerOption.defaultServers.first?.host ?? ServerOption.guatemala.host
    }
    func updateConnectionStatus(for host: String) async {
        isServerConnected = await isServerReachable(host: host)
    }
    func isServerReachable(host: String) async -> Bool {
        let baseHost = host.hasSuffix("/") ? host : "\(host)/"
        guard let url = URL(string: "\(baseHost)db/configurations/_all_docs?include_docs=true") else {
            return false
        }

        do {
            let (data, response) = try await URLSession.shared.data(from: url)
            if let httpResponse = response as? HTTPURLResponse {
                guard (200...299).contains(httpResponse.statusCode) else {
                    return false
                }
                storeConfiguration(from: data)
                return true
            }
            return false
        } catch {
            return false
        }
    }
    func storeConfiguration(from data: Data) {
        guard let configuration = try? JSONDecoder().decode(ServerConfigurationResponse.self, from: data) else {
            return
        }
        let docs = configuration.rows.compactMap(\.doc)

        if let parentCode = docs.compactMap(\.parentCode).first {
            planetParentCode = parentCode
        }
        if let code = docs.compactMap(\.code).first {
            planetCode = code
        }
        if let keys = docs.compactMap(\.keys).first,
           let encoded = try? JSONEncoder().encode(keys) {
            planetKeysData = String(decoding: encoded, as: UTF8.self)
        }
        if let models = docs.compactMap(\.models).first,
           let encoded = try? JSONEncoder().encode(models) {
            planetAIModelsData = String(decoding: encoded, as: UTF8.self)
        }
    }
    func loadAvatarIfNeeded(host: String, username: String) async {
        guard let profile = await fetchUserProfile(host: host, username: username) else {
            return
        }

        let attachment = profile.preferredAvatarAttachment
        let avatarVersion = attachment?.cacheVersion ?? ""
        let fullName = [profile.firstName, profile.middleName, profile.lastName]
            .compactMap { $0?.trimmingCharacters(in: .whitespacesAndNewlines) }
            .filter { !$0.isEmpty }
            .joined(separator: " ")
        _ = await MainActor.run {
            profileUsername = profile.name ?? username
            profileDisplayName = fullName.isEmpty ? username : fullName
        }
        guard let attachment else {
            AvatarCacheStore.remove(username: username)
            _ = await MainActor.run {
                avatarUser = username
                avatarDigest = ""
                avatarImageBase64 = ""
            }
            return
        }

        let shouldRefresh = avatarUser != username || avatarDigest != avatarVersion || avatarImageBase64.isEmpty
        guard shouldRefresh else { return }

        if let imageData = await AvatarCacheStore.avatarData(
            host: host,
            username: username,
            authSessionCookie: authSessionCookie,
            preferredAttachment: attachment
        ) {
            let base64 = imageData.base64EncodedString()
            _ = await MainActor.run {
                avatarUser = username
                avatarDigest = avatarVersion
                avatarImageBase64 = base64
            }
        }
    }
    func fetchUserProfile(host: String, username: String) async -> UserProfile? {
        let baseHost = host.hasSuffix("/") ? host : "\(host)/"
        guard let url = URL(string: "\(baseHost)db/_users/org.couchdb.user:\(username)") else {
            return nil
        }

        do {
            let request = requestWithAuthCookie(for: url)
            let (data, response) = try await URLSession.shared.data(for: request)
            guard let httpResponse = response as? HTTPURLResponse,
                  (200...299).contains(httpResponse.statusCode) else {
                return nil
            }
            return try JSONDecoder().decode(UserProfile.self, from: data)
        } catch {
            return nil
        }
    }
    func requestWithAuthCookie(for url: URL) -> URLRequest {
        var request = URLRequest(url: url)
        if !authSessionCookie.isEmpty {
            request.setValue("AuthSession=\(authSessionCookie)", forHTTPHeaderField: "Cookie")
        }
        return request
    }
    func clearCustomServers() {
        let customHosts = Set(customServers.map(\.host))
        if customHosts.contains(selectedServerHost) {
            selectedServerHost = ServerOption.guatemala.host
        }
        customServersData = "[]"
    }
    func attemptAutoLogin() async {
        guard !isAutoLoggingIn,
              !isLoggedIn,
              rememberMeEnabled,
              aiConsentAccepted,
              !rememberedUsername.isEmpty,
              !rememberedPassword.isEmpty else { return }
        isAutoLoggingIn = true
        let success = await login(
            host: selectedServerHost,
            username: rememberedUsername,
            password: rememberedPassword
        )
        isAutoLoggingIn = false
        if success {
            activeSessionUsername = rememberedUsername
            isLoggedIn = true
            await loadAvatarIfNeeded(host: selectedServerHost, username: rememberedUsername)
        }
    }
    func clearSessionIfNotRemembered() {
        guard !isLoggedIn, !rememberMeEnabled else { return }
        clearSessionData()
    }
    func logout() {
        let cookie = authSessionCookie
        Task { await LoginActivitySession.close(sessionCookie: cookie) }
        isLoggedIn = false
        aiConsentAccepted = false
        rememberMeEnabled = false
        rememberedUsername = ""
        rememberedPassword = ""
        clearSessionData()
    }
    func clearSessionData() {
        SessionCredentials.clear()
        SessionCredentials.clearAuthCookies()
        activeSessionUsername = ""
        activeSessionPassword = ""
        authSessionCookie = ""
        avatarUser = ""
        avatarDigest = ""
        avatarImageBase64 = ""
        profileDisplayName = ""
        profileUsername = ""
    }
    func login(host: String, username: String, password: String) async -> Bool {
        let baseHost = host.hasSuffix("/") ? host : "\(host)/"
        guard let url = URL(string: "\(baseHost)db/_session") else { return false }

        var request = URLRequest(url: url)
        request.httpMethod = "POST"
        request.setValue("application/json", forHTTPHeaderField: "Content-Type")

        let body = LoginRequest(name: username, password: password)
        guard let bodyData = try? JSONEncoder().encode(body) else { return false }
        request.httpBody = bodyData

        do {
            let (data, response) = try await URLSession.shared.data(for: request)
            guard let httpResponse = response as? HTTPURLResponse,
                  (200...299).contains(httpResponse.statusCode) else {
                return false
            }

            if let loginResponse = try? JSONDecoder().decode(LoginResponse.self, from: data),
               loginResponse.ok {
                await MainActor.run {
                    activeSessionUsername = username
                    activeSessionPassword = password
                    SessionCredentials.set(username: username, password: password)
                }
                storeAuthCookie(from: httpResponse, url: url)
                await sendLoginActivity(host: host, username: username)
                await validateFavoriteTeamMembership(host: host, username: username, password: password)
                return true
            }
            return false
        } catch {
            return false
        }
    }
    func validateFavoriteTeamMembership(host: String, username: String, password: String) async {
        guard !selectedTeamId.isEmpty else { return }

        let payload = TeamsMembershipsQuery(
            selector: TeamsMembershipsQuery.Selector(
                userId: "org.couchdb.user:\(username)",
                teamType: nil,
                docType: "membership",
                status: TeamsMembershipsQuery.Selector.Status(
                    or: [
                        ["$exists": .bool(false)],
                        ["$ne": .string("archived")]
                    ]
                )
            )
        )

        let response: TeamsMembershipsResponse? = await performTeamValidationRequest(host: host, username: username, password: password, body: payload)
        let memberships = response?.docs ?? []

        let isMember = memberships.contains { $0.teamId == selectedTeamId }

        if !isMember {
            _ = await MainActor.run {
                selectedTeamId = ""
                selectedTeamName = ""
            }
        }
    }
    func performTeamValidationRequest<T: Encodable, U: Decodable>(host: String, username: String, password: String, body: T) async -> U? {
        let baseHost = host.hasSuffix("/") ? host : "\(host)/"
        guard let url = URL(string: "\(baseHost)db/teams/_find") else { return nil }
        guard let bodyData = try? JSONEncoder().encode(body) else { return nil }

        var request = URLRequest(url: url)
        request.httpMethod = "POST"
        request.setValue("application/json", forHTTPHeaderField: "Content-Type")
        if !authSessionCookie.isEmpty {
            request.setValue("AuthSession=\(authSessionCookie)", forHTTPHeaderField: "Cookie")
        }
        let credentials = "\(username):\(password)"
        if let encoded = credentials.data(using: .utf8)?.base64EncodedString() {
            request.setValue("Basic \(encoded)", forHTTPHeaderField: "Authorization")
        }
        request.httpBody = bodyData

        do {
            let (data, response) = try await URLSession.shared.data(for: request)
            guard let httpResponse = response as? HTTPURLResponse,
                  (200...299).contains(httpResponse.statusCode) else {
                return nil
            }
            return try JSONDecoder().decode(U.self, from: data)
        } catch {
            return nil
        }
    }
    func storeAuthCookie(from response: HTTPURLResponse, url: URL) {
        let headers = response.allHeaderFields.reduce(into: [String: String]()) { result, item in
            if let key = item.key as? String, let value = item.value as? String {
                result[key] = value
            }
        }
        let cookies = HTTPCookie.cookies(withResponseHeaderFields: headers, for: url)
        if let authCookie = cookies.first(where: { $0.name == "AuthSession" }) {
            authSessionCookie = authCookie.value
        }
    }
}
