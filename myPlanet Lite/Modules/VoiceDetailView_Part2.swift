import SwiftUI
import UIKit
import PhotosUI
import Network
import Combine

extension VoiceDetailView {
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
                          let url = VoiceUIHelper.resourceURL(for: imagePath, serverHost: serverHost) {
                    Group {
                        if let localURL = localImagePaths[imagePath],
                           let data = try? Data(contentsOf: localURL),
                           let uiImage = UIImage(data: data) {
                            Image(uiImage: uiImage)
                                .resizable()
                                .scaledToFit()
                                .frame(maxWidth: .infinity)
                                .clipShape(RoundedRectangle(cornerRadius: 12))
                        } else {
                            AsyncImage(url: url) { phase in
                                switch phase {
                                case .empty:
                                    ProgressView()
                                        .frame(maxWidth: .infinity, minHeight: 120)
                                case .success(let image):
                                    image
                                        .resizable()
                                        .scaledToFit()
                                        .frame(maxWidth: .infinity)
                                        .clipShape(RoundedRectangle(cornerRadius: 12))
                                case .failure:
                                    RoundedRectangle(cornerRadius: 12)
                                        .fill(Color.gray.opacity(0.2))
                                        .frame(maxWidth: .infinity, minHeight: 120)
                                @unknown default:
                                    EmptyView()
                                }
                            }
                        }
                    }
                    .onTapGesture {
                        let paths = voice.imagePaths()
                        if let index = paths.firstIndex(of: imagePath) {
                            imageViewerContext = ImageViewerContext(
                                imagePaths: paths,
                                selectedIndex: index
                            )
                        }
                    }
                    .task {
                        await downloadImageIfNeeded(path: imagePath)
                    }
                }
            }
        }
    }
    func actionButton(
        icon: String,
        count: Int? = nil,
        isDisabled: Bool = false,
        action: @escaping () -> Void = {}
    ) -> some View {
        Button(action: action) {
            HStack(spacing: 6) {
                Image(icon)
                    .resizable()
                    .renderingMode(.template)
                    .scaledToFit()
                    .frame(width: 20, height: 20)
                    .foregroundColor(isDisabled ? .gray.opacity(0.3) : .gray)
                if let count = count {
                    Text("\(count)")
                        .font(.subheadline)
                        .foregroundColor(.gray)
                }
            }
            .frame(maxWidth: .infinity)
        }
        .disabled(isDisabled)
    }
    var barDivider: some View {
        Rectangle()
            .fill(Color.gray.opacity(0.3))
            .frame(width: 1, height: 20)
    }
    @MainActor
    func fetchComments() async {
        let baseHost = serverHost.hasSuffix("/") ? serverHost : "\(serverHost)/"
        guard let url = URL(string: "\(baseHost)db/news/_find") else { return }

        let requestBody: [String: Any] = [
            "selector": ["replyTo": post.id],
            "sort": [["time": "asc"]],
            // Without a limit CouchDB returns only the 25 oldest replies.
            "limit": 1000
        ]

        guard let bodyData = try? JSONSerialization.data(withJSONObject: requestBody) else { return }

        isLoading = true
        defer { isLoading = false }

        var request = URLRequest(url: url)
        request.httpMethod = "POST"
        request.setValue("application/json", forHTTPHeaderField: "Content-Type")
        if !authSessionCookie.isEmpty {
            request.setValue("AuthSession=\(authSessionCookie)", forHTTPHeaderField: "Cookie")
        }
        request.httpBody = bodyData

        do {
            let (data, _) = try await URLSession.shared.data(for: request)
            let decoded = try JSONDecoder().decode(VoiceQueryResponse.self, from: data)

            self.comments = decoded.docs.map { doc in
                let fullName = [doc.firstName, doc.lastName]
                    .compactMap { $0?.trimmingCharacters(in: .whitespacesAndNewlines) }
                    .filter { !$0.isEmpty }
                    .joined(separator: " ")

                let fallbackName = doc.userDisplayName ?? doc.username ?? "Unknown"
                let displayName = fullName.isEmpty ? fallbackName : fullName
                let username = doc.username ?? fallbackName
                let timestamp = doc.time.map { Date(timeIntervalSince1970: Double($0) / 1000) }

                return VoicePost(
                    id: doc.id,
                    rev: doc.rev,
                    message: doc.message,
                    displayName: displayName,
                    username: username,
                    timestamp: timestamp,
                    commentCount: 0,
                    docType: doc.docType,
                    createdOn: doc.createdOn,
                    originalDocument: doc
                )
            }
            onCommentCountChanged(post.id, comments.count)
        } catch {
        }
    }
    func downloadImageIfNeeded(path: String) async {
        guard let localURL = VoiceUIHelper.localFileURL(for: path) else { return }

        if FileManager.default.fileExists(atPath: localURL.path) {
            _ = await MainActor.run {
                localImagePaths[path] = localURL
            }
            return
        }

        guard let remoteURL = VoiceUIHelper.resourceURL(for: path, serverHost: serverHost) else { return }
        var request = URLRequest(url: remoteURL)
        if !authSessionCookie.isEmpty {
            request.setValue("AuthSession=\(authSessionCookie)", forHTTPHeaderField: "Cookie")
        }

        do {
            let (data, response) = try await URLSession.shared.data(for: request)
            if let httpResponse = response as? HTTPURLResponse, (200...299).contains(httpResponse.statusCode) {
                try data.write(to: localURL)
                _ = await MainActor.run {
                    localImagePaths[path] = localURL
                }
            }
        } catch {
        }
    }
}
