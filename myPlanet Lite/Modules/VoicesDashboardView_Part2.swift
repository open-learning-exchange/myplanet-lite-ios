import SwiftUI
import UIKit
import PhotosUI
import Network
import Combine

extension VoicesDashboardView {
    @MainActor
    func fetchVoices(skip: Int, limit: Int) async -> ([VoicePost], Int) {
        let baseHost = serverHost.hasSuffix("/") ? serverHost : "\(serverHost)/"
        guard let url = URL(string: "\(baseHost)db/news/_find") else { return ([], 0) }

        var selector: [String: Any] = [:]

        switch source {
        case .community:
            if !planetCode.isEmpty {
                selector["createdOn"] = planetCode
            }
            selector["viewIn"] = [
                "$elemMatch": [
                    "section": "community",
                    "_id": "\(planetCode)@\(parentCode)"
                ]
            ]
        case .enterprise:
            break
        case .team:
            if !planetCode.isEmpty {
                selector["createdOn"] = planetCode
            }
            selector["viewIn"] = [
                "$elemMatch": [
                    "section": "teams",
                    "mode": "team",
                    "name": selectedTeamName
                ]
            ]
        }

        // Replies never belong to the main feed. Filtering them on the server keeps
        // pagination aligned with the number of visible voices.
        let notReplies: [[String: Any]] = [
            ["replyTo": ["$exists": false]],
            ["replyTo": ""],
            // Older iOS builds saved new voices with "replyTo": null, which the two
            // checks above don't match, so those voices vanished after a refresh.
            ["replyTo": ["$type": "null"]]
        ]
        if source == .enterprise {
            // Android's enterprise feed: voices shared with the enterprise, old or new style.
            selector["$and"] = [
                ["$or": [
                    ["viewableBy": "teams", "viewableId": enterpriseId],
                    ["viewIn": ["$elemMatch": ["_id": enterpriseId, "section": "teams"]]]
                ]],
                ["$or": notReplies]
            ]
        } else {
            selector["$or"] = notReplies
        }

        let requestBody: [String: Any] = [
            "selector": selector,
            "skip": skip,
            "limit": limit,
            "sort": [["time": "desc"]]
        ]

        guard let bodyData = try? JSONSerialization.data(withJSONObject: requestBody) else { return ([], 0) }

        var request = URLRequest(url: url)
        request.httpMethod = "POST"
        request.setValue("application/json", forHTTPHeaderField: "Content-Type")
        request.timeoutInterval = 30
        if !authSessionCookie.isEmpty {
            request.setValue("AuthSession=\(authSessionCookie)", forHTTPHeaderField: "Cookie")
        }
        request.httpBody = bodyData

        do {
            appLog("[Voices] POST news/_find skip=\(skip) limit=\(limit)")
            let (data, response) = try await URLSession.shared.data(for: request)

            guard let httpResponse = response as? HTTPURLResponse,
                  (200...299).contains(httpResponse.statusCode) else {
                appLog("[Voices] news/_find invalid HTTP response")
                return ([], 0)
            }

            let decoded: VoiceQueryResponse
            do {
                decoded = try JSONDecoder().decode(VoiceQueryResponse.self, from: data)
            } catch is DecodingError {
                appLog("[Voices] news/_find decoding failed")
                return ([], 0)
            } catch {
                return ([], 0)
            }


            let serverCount = decoded.docs.count
            let postIds = decoded.docs.map { $0.id }

            if !postIds.isEmpty, let replyCounts = await fetchCommentCounts(for: postIds) {
                for id in postIds {
                    knownCommentCounts[id] = replyCounts[id, default: 0]
                }
            }

            let posts: [VoicePost] = decoded.docs.compactMap { doc in
                guard !doc.isDeleted, !deletedVoiceIDs.contains(doc.id) else { return nil }
                // Exclude replies from the main dashboard feeds
                if let replyTo = doc.replyToID, !replyTo.isEmpty {
                    return nil
                }

                let fullName = [doc.firstName, doc.lastName]
                    .compactMap { $0?.trimmingCharacters(in: .whitespacesAndNewlines) }
                    .filter { !$0.isEmpty }
                    .joined(separator: " ")

                let fallbackName = doc.userDisplayName ?? doc.username ?? ""
                let displayName = fullName.isEmpty ? (fallbackName.isEmpty ? "Unknown" : fallbackName) : fullName
                let username = doc.username ?? (fallbackName.isEmpty ? "unknown" : fallbackName)

                let timestamp = doc.time.map { Date(timeIntervalSince1970: Double($0) / 1000) }

                return VoicePost(
                    id: doc.id,
                    rev: doc.rev,
                    message: doc.message,
                    displayName: displayName,
                    username: username,
                    timestamp: timestamp,
                    commentCount: knownCommentCounts[doc.id, default: 0],
                    docType: doc.docType,
                    createdOn: doc.createdOn,
                    originalDocument: doc
                )
            }


            return (posts, serverCount)
        } catch {
            appLog("[Voices] news/_find request failed: \(error.localizedDescription)")
            return ([], 0)
        }
    }
    /// Returns nil when the counts could not be read, which is not the same as having no replies.
    @MainActor
    func fetchCommentCounts(for postIds: [String]) async -> [String: Int]? {
        let baseHost = serverHost.hasSuffix("/") ? serverHost : "\(serverHost)/"
        guard let url = URL(string: "\(baseHost)db/news/_find") else { return nil }

        let requestBody: [String: Any] = [
            "selector": ["replyTo": ["$in": postIds]],
            "fields": ["_id", "replyTo"],
            "limit": 1000
        ]

        guard let bodyData = try? JSONSerialization.data(withJSONObject: requestBody) else { return nil }

        var request = URLRequest(url: url)
        request.httpMethod = "POST"
        request.setValue("application/json", forHTTPHeaderField: "Content-Type")
        if !authSessionCookie.isEmpty {
            request.setValue("AuthSession=\(authSessionCookie)", forHTTPHeaderField: "Cookie")
        }
        request.httpBody = bodyData
        request.timeoutInterval = 12

        do {
            let (data, _) = try await URLSession.shared.data(for: request)
            let decoded = try JSONDecoder().decode(VoiceQueryResponse.self, from: data)


            return decoded.docs.reduce(into: [String: Int]()) { result, doc in
                if let replyTo = doc.replyToID {
                    result[replyTo, default: 0] += 1
                }
            }
        } catch {
            appLog("[Voices] reply counts request failed: \(error.localizedDescription)")
            return nil
        }
    }
    func messageView(for voice: VoicePost) -> some View {
        VStack(alignment: .leading, spacing: 8) {
            ForEach(voice.segments) { segment in
                if let text = segment.text {
                    MarkdownPreservingLineBreaksText(
                        text: text,
                        font: .body,
                        color: .black
                    )
                } else if let imagePath = segment.imagePath,
                          let url = resourceURL(for: imagePath) {
                    Group {
                        if let localImage = localImage(for: imagePath) {
                            Image(uiImage: localImage)
                                .resizable()
                                .scaledToFit()
                                .frame(maxWidth: .infinity)
                                .clipShape(RoundedRectangle(cornerRadius: 12))
                        } else {
                            AsyncImage(url: url) { phase in
                                switch phase {
                                case .empty:
                                    ProgressView()
                                        .frame(maxWidth: .infinity, minHeight: 160)
                                case .success(let image):
                                    image
                                        .resizable()
                                        .scaledToFit()
                                        .frame(maxWidth: .infinity)
                                        .clipShape(RoundedRectangle(cornerRadius: 12))
                                case .failure:
                                    RoundedRectangle(cornerRadius: 12)
                                        .fill(Color.gray.opacity(0.2))
                                        .frame(maxWidth: .infinity, minHeight: 160)
                                @unknown default:
                                    EmptyView()
                                }
                            }
                        }
                    }
                    .task {
                        await preloadImageIfNeeded(path: imagePath)
                    }
                    .onTapGesture {
                        let paths = voice.imagePaths()
                        if let index = paths.firstIndex(of: imagePath) {
                            Task {
                                // Ensure the tapped image is cached before presenting for a deterministic first open.
                                await preloadImageIfNeeded(path: imagePath)

                                _ = await MainActor.run {
                                    imageViewerContext = ImageViewerContext(
                                        imagePaths: paths,
                                        selectedIndex: index
                                    )
                                }

                                // Warm the rest in background to reduce subsequent requests.
                                let remainingPaths = paths.filter { $0 != imagePath }
                                Task {
                                    await preloadImagesIfNeeded(remainingPaths)
                                }
                            }
                        }
                    }
                }
            }
        }
    }
    func resourceURL(for path: String) -> URL? {
        VoiceUIHelper.resourceURL(for: path, serverHost: serverHost)
    }
    func preloadImagesIfNeeded(_ paths: [String]) async {
        for path in paths {
            await preloadImageIfNeeded(path: path)
        }
    }
    func preloadImageIfNeeded(path: String) async {
        await downloadVoiceImageIfNeeded(path: path)
    }
    func cacheImagesForVoices(_ voices: [VoicePost]) async {
        let allPaths = Set(voices.flatMap { $0.imagePaths() })
        guard !allPaths.isEmpty else { return }

        await withTaskGroup(of: (String, URL?).self) { group in
            for path in allPaths {
                group.addTask {
                    let url = await self.downloadVoiceImageIfNeeded(path: path)
                    return (path, url)
                }
            }

            var newMappings: [String: URL] = [:]
            for await (path, url) in group {
                if let url = url {
                    newMappings[path] = url
                }
            }

            if !newMappings.isEmpty {
                await MainActor.run {
                    self.localImagePaths.merge(newMappings) { (_, new) in new }
                }
            }
        }
    }
    @discardableResult
    func downloadVoiceImageIfNeeded(path: String) async -> URL? {
        guard let localURL = localFileURL(for: path) else { return nil }

        if FileManager.default.fileExists(atPath: localURL.path),
           let data = try? Data(contentsOf: localURL),
           let image = UIImage(data: data) {
            VoiceImageMemoryCache.store(image, for: path)
            return localURL
        }

        guard let remoteURL = resourceURL(for: path) else { return nil }
        var request = URLRequest(url: remoteURL, cachePolicy: .reloadIgnoringLocalCacheData, timeoutInterval: 30)
        if !authSessionCookie.isEmpty {
            request.setValue("AuthSession=\(authSessionCookie)", forHTTPHeaderField: "Cookie")
        }

        do {
            let (data, response) = try await URLSession.shared.data(for: request)
            guard let httpResponse = response as? HTTPURLResponse,
                  (200...299).contains(httpResponse.statusCode),
                  let image = UIImage(data: data) else {
                return nil
            }

            VoiceImageMemoryCache.store(image, for: path)
            try data.write(to: localURL, options: .atomic)

            let cacheRequest = URLRequest(url: remoteURL, cachePolicy: .returnCacheDataElseLoad, timeoutInterval: 30)
            let cached = CachedURLResponse(response: httpResponse, data: data)
            URLCache.shared.storeCachedResponse(cached, for: cacheRequest)

            return localURL
        } catch {
            return nil
        }
    }
    func localFileURL(for path: String) -> URL? {
        guard let caches = FileManager.default.urls(for: .cachesDirectory, in: .userDomainMask).first else {
            return nil
        }

        let directory = caches.appendingPathComponent("VoicesImageStore", isDirectory: true)
        if !FileManager.default.fileExists(atPath: directory.path) {
            do {
                try FileManager.default.createDirectory(at: directory, withIntermediateDirectories: true)
            } catch {
                return nil
            }
        }

        let safeName = path
            .replacingOccurrences(of: "/", with: "_")
            .replacingOccurrences(of: "\\", with: "_")
            .replacingOccurrences(of: ":", with: "_")
            .replacingOccurrences(of: "?", with: "_")
            .replacingOccurrences(of: "&", with: "_")
            .replacingOccurrences(of: "=", with: "_")
        return directory.appendingPathComponent(safeName)
    }
    func localImage(for path: String) -> UIImage? {
        VoiceImageMemoryCache.image(for: path)
    }
    func markdownText(from message: String) -> AttributedString {
        VoiceUIHelper.markdownText(from: message)
    }
    func relativeTime(from date: Date?) -> String {
        guard let date else { return "" }
        let formatter = RelativeDateTimeFormatter()
        formatter.unitsStyle = .full
        return formatter.localizedString(for: date, relativeTo: Date())
    }
    func voiceActionBar(for voice: VoicePost) -> some View {
        HStack(spacing: 12) {
            actionButton(icon: "ic_comment_24", count: voice.commentCount) {
                selectedVoiceForDetail = voice
            }
            if canEdit(voice) {
                barDivider
                actionButton(icon: "ic_dashboard_edit_24") {
                    voiceToEdit = voice
                }
            }
            if canDelete(voice) {
                barDivider
                if deletingVoiceID == voice.id {
                    ProgressView().controlSize(.small).frame(maxWidth: .infinity)
                } else {
                    actionButton(icon: "ic_dashboard_delete_24") {
                        voiceToDelete = voice
                    }
                }
            }
            barDivider
            actionButton(icon: "ic_dashboard_share_24") {
                shareVoice(post: voice)
            }
        }
        .frame(maxWidth: .infinity)
    }
    func actionButton(
        icon: String,
        count: Int? = nil,
        isDisabled: Bool = false,
        action: @escaping () -> Void = {}
    ) -> some View {
        Button {
            action()
        } label: {
            HStack(spacing: 6) {
                Image(icon)
                    .resizable()
                    .renderingMode(.template)
                    .scaledToFit()
                    .frame(width: 20, height: 20)
                    .foregroundColor(isDisabled ? .gray.opacity(0.3) : .gray)
                if let count {
                    Text("\(count)")
                        .font(.subheadline)
                        .foregroundColor(.gray)
                }
            }
            .frame(maxWidth: .infinity)
        }
        .disabled(isDisabled)
    }
    func canEdit(_ voice: VoicePost) -> Bool {
        let currentUsername = username.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty
            ? storedProfileUsername
            : username
        return !authSessionCookie.isEmpty &&
            !currentUsername.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty &&
            voice.isAuthored(by: currentUsername)
    }
    func canDelete(_ voice: VoicePost) -> Bool {
        canEdit(voice) && !voice.id.isEmpty && !(voice.rev?.isEmpty ?? true)
    }
    var barDivider: some View {
        Rectangle()
            .fill(Color.gray.opacity(0.3))
            .frame(width: 1, height: 20)
    }
}
