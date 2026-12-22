import SwiftUI
import UIKit
import PhotosUI
import Network
import Combine

extension VoicesDashboardView {
    var body: some View {
        ZStack(alignment: .bottomTrailing) {
            Group {
                if (source == .team && selectedTeamName.isEmpty) || (source == .enterprise && enterpriseId.isEmpty) {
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
        .task(id: "\(source.rawValue)|\(selectedTeamName)|\(enterpriseId)|\(refreshCounter)|\(planetCode)|\(parentCode)") {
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
        .alert("voice_delete_result_title", isPresented: Binding(
            get: { deletionStatusMessage != nil },
            set: { if !$0 { deletionStatusMessage = nil } }
        )) {
            Button("OK", role: .cancel) { deletionStatusMessage = nil }
        } message: {
            Text(deletionStatusMessage ?? "")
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
                    deletedVoiceIDs.insert(post.id)
                    voices.removeAll { $0.id == post.id }
                    selectedVoiceForDetail = nil
                    deletionStatusMessage = NSLocalizedString("voice_delete_success", comment: "")
                    Task { await refreshVoices() }
                },
                onEdited: { updated in
                    applyEditedVoice(updated)
                },
                onCommentCountChanged: { voiceID, count in
                    applyCommentCount(count, to: voiceID)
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
    func applyCommentCount(_ count: Int, to voiceID: String) {
        knownCommentCounts[voiceID] = count
        if let index = voices.firstIndex(where: { $0.id == voiceID }) {
            voices[index].commentCount = count
        }
    }
    func applyEditedVoice(_ edited: VoicePost) {
        var updated = edited
        // The editor returns the count the voice had when it was opened.
        updated.commentCount = knownCommentCounts[edited.id] ?? edited.commentCount
        if let index = voices.firstIndex(where: { $0.id == updated.id }) {
            voices[index] = updated
        }
        if selectedVoiceForDetail?.id == updated.id {
            selectedVoiceForDetail = updated
        }
    }
    var draggableFAB: some View {
        Button {
            // The composer reads the feed it posts to from this setting.
            UserDefaults.standard.set(source.rawValue, forKey: "voices_source")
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
        loadGeneration += 1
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
        guard deletingVoiceID == nil, canDelete(post) else { return }
        deletingVoiceID = post.id
        defer { deletingVoiceID = nil }
        do {
            _ = try await VoiceDeletionCoordinator.shared.delete(
                document: post.originalDocument,
                baseURL: serverHost,
                sessionCookie: authSessionCookie,
                client: VoiceDeletionClient()
            )
            deletedVoiceIDs.insert(post.id)
            voices.removeAll { $0.id == post.id }
            selectedVoiceForDetail = nil
            deletionStatusMessage = NSLocalizedString("voice_delete_success", comment: "")
            await refreshVoices()
        } catch {
            deletionStatusMessage = error.localizedDescription
        }
    }
    @MainActor
    func loadMoreVoices() async {
        let isCommunity = source == .community
        let hasRequirements = !planetCode.isEmpty && !parentCode.isEmpty
        guard !isLoading, canLoadMore else { return }
        if isCommunity && !hasRequirements { return }

        let generation = loadGeneration
        isLoading = true
        defer {
            if generation == loadGeneration { isLoading = false }
        }

        // Android's settings drawer lets the user choose 10, 20 or 40 voices per page.
        let stored = UserDefaults.standard.integer(forKey: "voice_page_size")
        let pageSize = [10, 20, 40].contains(stored) ? stored : 20
        let requestedSkip = skip
        let startedAt = Date()
        appLog("[Voices] load start source=\(source.rawValue) team=\(selectedTeamName) skip=\(requestedSkip)")
        let (fetchedVoices, serverCount) = await fetchVoices(skip: requestedSkip, limit: pageSize)
        appLog("[Voices] fetch end skip=\(requestedSkip) server=\(serverCount) visible=\(fetchedVoices.count) elapsed=\(String(format: "%.2f", Date().timeIntervalSince(startedAt)))s")

        // A refresh started while this load was running: its result is the valid one.
        guard generation == loadGeneration, !Task.isCancelled else { return }

        guard serverCount > 0 else {
            canLoadMore = false
            lastLoadTriggerVoiceID = voices.last?.id
            appLog("[Voices] pagination finished: empty page")
            return
        }

        skip = requestedSkip + serverCount
        let existingIDs = Set(voices.map(\.id))
        var pageIDs = Set<String>()
        let newVoices = fetchedVoices.filter {
            !existingIDs.contains($0.id) && pageIDs.insert($0.id).inserted
        }

        if !newVoices.isEmpty {
            voices.append(contentsOf: newVoices)
            // Image downloads must never keep the feed spinner active. Cells display
            // placeholders and update independently when their authenticated images arrive.
            Task { await cacheImagesForVoices(newVoices) }
        }

        // A short page is the definitive end. A full page containing only IDs that
        // were already shown indicates a non-advancing/unstable server result, so it
        // must also stop instead of retriggering forever from the last visible row.
        canLoadMore = serverCount == pageSize && !newVoices.isEmpty
        lastLoadTriggerVoiceID = canLoadMore ? nil : voices.last?.id
        appLog("[Voices] load finish added=\(newVoices.count) total=\(voices.count) canLoadMore=\(canLoadMore)")
    }
}
