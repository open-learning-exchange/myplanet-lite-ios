import SwiftUI
import UIKit
import PhotosUI
import Network
import Combine

extension VoicesDashboardView {
    var body: some View {
        ZStack(alignment: .bottomTrailing) {
            Group {
                if source == .team && selectedTeamName.isEmpty {
                    VStack(spacing: 16) {
                        Spacer()
                        Image(systemName: "person.3.fill")
                            .font(.system(size: 48))
                            .foregroundColor(.gray)
                        Text("voices_no_team_selected")
                            .font(.headline)
                            .foregroundColor(.gray)
                            .multilineTextAlignment(.center)
                            .padding(.horizontal, 40)
                        Spacer()
                    }
                    .frame(maxWidth: .infinity, maxHeight: .infinity)
                } else {
                    ScrollView {
                        if voices.isEmpty && !isLoading {
                            VStack(spacing: 12) {
                                Spacer().frame(height: 40)
                                Image("Icon_No_Voices")
                                    .resizable()
                                    .renderingMode(.template)
                                    .scaledToFit()
                                    .frame(width: 48, height: 48)
                                    .foregroundColor(.gray.opacity(0.4))
                                Text(LocalizedStringKey("voices_no_voices_found"))
                                    .font(.headline)
                                    .foregroundColor(.gray)
                            }
                            .frame(maxWidth: .infinity)
                        }

                        LazyVStack(alignment: .leading, spacing: 25) {
                            ForEach(voices) { voice in
                                VStack(alignment: .leading, spacing: 8) {
                                    HStack(alignment: .top, spacing: 12) {
                                        VoiceAvatarCircle(
                                            voice: voice,
                                            size: 44,
                                            serverHost: serverHost,
                                            authSessionCookie: authSessionCookie
                                        )

                                        VStack(alignment: .leading, spacing: 4) {
                                            Text(voice.displayName)
                                                .font(.headline)
                                                .foregroundColor(.black)

                                            HStack(spacing: 6) {
                                                Text("@\(voice.username)")
                                                    .font(.subheadline)
                                                    .foregroundColor(.gray)
                                                Text("•")
                                                    .foregroundColor(.gray)
                                                Text(relativeTime(from: voice.timestamp))
                                                    .font(.subheadline)
                                                    .foregroundColor(.gray)
                                            }
                                        }
                                        Spacer()
                                    }

                                    messageView(for: voice)

                                    Divider()

                                    voiceActionBar(for: voice)
                                }
                                .frame(maxWidth: .infinity, alignment: .leading)
                                .padding(.horizontal, 24)
                                .contentShape(Rectangle())
                                .onTapGesture {
                                    selectedVoiceForDetail = voice
                                }
                                .onAppear {
                                    handleVoiceAppearance(voice)
                                }
                            }

                            if isLoading {
                                ProgressView()
                                    .frame(maxWidth: .infinity)
                                    .padding(.vertical, 16)
                            }
                        }
                        .padding(.top, 8)
                    }
                }
            }

            draggableFAB
                .padding(.trailing, 24)
                .padding(.bottom, 24)
        }
        .task(id: "\(source.rawValue)|\(selectedTeamName)|\(refreshCounter)|\(planetCode)|\(parentCode)") {
            await refreshVoicesLogic()
        }
        .refreshable {
            await refreshVoices()
        }
        .alert(
            Text("delete_voice_confirm_title"),
            isPresented: Binding(
                get: { voiceToDelete != nil },
                set: { if !$0 { voiceToDelete = nil } }
            ),
            presenting: voiceToDelete
        ) { voice in
            Button("cancel", role: .cancel) {
                voiceToDelete = nil
            }
            Button("delete", role: .destructive) {
                Task {
                    await deleteVoice(post: voice)
                }
                voiceToDelete = nil
            }
        } message: { _ in
            Text("delete_voice_confirm_message")
        }
        .sheet(item: $imageViewerContext) { context in
            ImageViewer(
                imagePaths: context.imagePaths,
                initialIndex: context.selectedIndex,
                serverHost: serverHost,
                authSessionCookie: authSessionCookie
            )
        }
        .sheet(item: $selectedVoiceForDetail) { voice in
            VoiceDetailView(
                post: voice,
                serverHost: serverHost,
                username: username,
                authSessionCookie: authSessionCookie,
                onShare: { shareVoice(post: $0) },
                onDelete: { post in
                    Task {
                        await deleteVoice(post: post)
                    }
                },
                onEdited: { updated in
                    applyEditedVoice(updated)
                }
            )
        }
        .sheet(item: $voiceToEdit) { voice in
            EditVoiceView(post: voice, baseURL: serverHost, sessionCookie: authSessionCookie) { updated in
                applyEditedVoice(updated)
            }
        }
        .sheet(isPresented: $showAddVoice) {
            AddVoiceView(activeServerHost: serverHost) {
                Task {
                    await refreshVoices()
                }
            }
        }
    }
    @MainActor
    func refreshVoices() async {
        refreshCounter += 1
    }
    func applyEditedVoice(_ updated: VoicePost) {
        if let index = voices.firstIndex(where: { $0.id == updated.id }) {
            voices[index] = updated
        }
        if selectedVoiceForDetail?.id == updated.id {
            selectedVoiceForDetail = updated
        }
    }
    var draggableFAB: some View {
        Button {
            showAddVoice = true
        } label: {
            ZStack {
                Circle()
                    .fill(Color(hex: "6F6F6F"))
                    .frame(width: 60, height: 60)
                    .shadow(color: .black.opacity(0.3), radius: 8, x: 0, y: 4)

                Image(systemName: "plus")
                    .font(.system(size: 24, weight: .bold))
                    .foregroundColor(.white)
            }
        }
        .offset(x: fabPosition.width + fabDragOffset.width,
                y: fabPosition.height + fabDragOffset.height)
        .gesture(
            DragGesture()
                .onChanged { value in
                    fabDragOffset = value.translation
                }
                .onEnded { value in
                    fabPosition.width += value.translation.width
                    fabPosition.height += value.translation.height
                    fabDragOffset = .zero
                }
        )
    }
    @MainActor
    func refreshVoicesLogic() async {
        isLoading = false
        voices = []
        skip = 0
        canLoadMore = true
        lastLoadTriggerVoiceID = nil
        await loadMoreVoices()
    }
    func handleVoiceAppearance(_ voice: VoicePost) {
        guard voice.id == voices.last?.id else { return }
        guard canLoadMore, !isLoading else { return }
        guard lastLoadTriggerVoiceID != voice.id else { return }

        lastLoadTriggerVoiceID = voice.id
        Task {
            await loadMoreVoices()
        }
    }
    func shareVoice(post: VoicePost) {
        let dateString = post.timestamp != nil ? DateFormatter.localizedString(from: post.timestamp!, dateStyle: .medium, timeStyle: .short) : ""
        let authorInfo = "\(post.displayName) (@\(post.username))"
        let header = dateString.isEmpty ? authorInfo : "\(authorInfo) - \(dateString)"

        // Remove markdown image syntax from the message for the shared text
        var cleanMessage = post.message
        let pattern = "!\\[]\\(([^\\)]+)\\)"
        if let regex = try? NSRegularExpression(pattern: pattern) {
            let nsRange = NSRange(cleanMessage.startIndex..<cleanMessage.endIndex, in: cleanMessage)
            cleanMessage = regex.stringByReplacingMatches(in: cleanMessage, options: [], range: nsRange, withTemplate: "")
        }

        let shareText = """
        \(header)

        \(cleanMessage.trimmingCharacters(in: .whitespacesAndNewlines))
        """

        var items: [Any] = [shareText]

        let paths = post.imagePaths()
        for path in paths {
            if let localURL = VoiceUIHelper.localFileURL(for: path), FileManager.default.fileExists(atPath: localURL.path) {
                items.append(localURL)
            }
        }

        let activityVC = UIActivityViewController(activityItems: items, applicationActivities: nil)

        // Find the active window scene and its root view controller to present the share sheet
        if let windowScene = UIApplication.shared.connectedScenes.first(where: { $0.activationState == .foregroundActive }) as? UIWindowScene ?? UIApplication.shared.connectedScenes.first as? UIWindowScene,
           let rootVC = windowScene.windows.first(where: { $0.isKeyWindow })?.rootViewController ?? windowScene.windows.first?.rootViewController {

            // Find the top-most view controller to present the share sheet correctly
            var topVC = rootVC
            while let presentedVC = topVC.presentedViewController {
                topVC = presentedVC
            }

            // iPad support for popovers
            if let popover = activityVC.popoverPresentationController {
                popover.sourceView = topVC.view
                popover.sourceRect = CGRect(x: topVC.view.bounds.width / 2, y: topVC.view.bounds.height / 2, width: 0, height: 0)
                popover.permittedArrowDirections = []
            }

            topVC.present(activityVC, animated: true)
        }
    }
    @MainActor
    func deleteVoice(post: VoicePost) async {
        let baseHost = serverHost.hasSuffix("/") ? serverHost : "\(serverHost)/"
        guard let url = URL(string: "\(baseHost)db/news/") else { return }

        var payload: [String: Any] = [
            "_id": post.id,
            "_deleted": true
        ]
        if let rev = post.rev { payload["_rev"] = rev }
        if let docType = post.docType { payload["docType"] = docType }
        if let createdOn = post.createdOn { payload["createdOn"] = createdOn }
        payload["message"] = post.message
        if let ts = post.timestamp {
            payload["time"] = Int64(ts.timeIntervalSince1970 * 1000)
            payload["updatedDate"] = Int64(Date().timeIntervalSince1970 * 1000)
        }

        guard let bodyData = try? JSONSerialization.data(withJSONObject: payload) else { return }


        var request = URLRequest(url: url)
        request.httpMethod = "POST"
        request.setValue("application/json", forHTTPHeaderField: "Content-Type")
        if !authSessionCookie.isEmpty {
            request.setValue("AuthSession=\(authSessionCookie)", forHTTPHeaderField: "Cookie")
        }
        request.httpBody = bodyData

        do {
            let (_, response) = try await URLSession.shared.data(for: request)


            guard let httpResponse = response as? HTTPURLResponse,
                  (200...299).contains(httpResponse.statusCode) else {
                return
            }

            _ = await MainActor.run {
                voices.removeAll { $0.id == post.id }
            }
        } catch {
        }
    }
    @MainActor
    func loadMoreVoices() async {
        let isCommunity = source == .community
        let hasRequirements = !planetCode.isEmpty && !parentCode.isEmpty
        guard !isLoading, canLoadMore else { return }
        if isCommunity && !hasRequirements { return }

        isLoading = true
        defer { isLoading = false }

        var foundNewVoices = false
        var attempts = 0

        while !foundNewVoices && canLoadMore && attempts < 5 {
            attempts += 1
            let (newVoices, serverCount) = await fetchVoices(skip: skip, limit: 20)

            if serverCount < 20 {
                canLoadMore = false
            }

            skip += serverCount

            if !newVoices.isEmpty {
                await cacheImagesForVoices(newVoices)
                voices.append(contentsOf: newVoices)
                foundNewVoices = true
                lastLoadTriggerVoiceID = nil
            } else if !canLoadMore {
                break
            }
        }

        if !foundNewVoices {
            canLoadMore = false
        }
    }
}
