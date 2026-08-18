import SwiftUI
import UIKit
import PhotosUI
import Network
import Combine

struct ZoomableImageView: View {
    let url: URL?
    let localFileURL: URL?
    let authSessionCookie: String
    @State private var scale: CGFloat = 1
    @State private var lastScale: CGFloat = 1
    @State private var loadedImage: UIImage?
    @State private var isLoading = true

    var body: some View {
        GeometryReader { proxy in
            ZStack {
                Color.black.opacity(0.9)
                    .ignoresSafeArea()
                if isLoading {
                    ProgressView()
                } else if let loadedImage {
                    Image(uiImage: loadedImage)
                        .resizable()
                        .scaledToFit()
                        .frame(width: proxy.size.width, height: proxy.size.height)
                        .scaleEffect(scale)
                        .gesture(
                            MagnificationGesture()
                                .onChanged { value in
                                    scale = max(1, lastScale * value)
                                }
                                .onEnded { _ in
                                    lastScale = scale
                                }
                        )
                } else {
                    Image(systemName: "photo")
                        .font(.largeTitle)
                        .foregroundColor(.white.opacity(0.7))
                }
            }
            .task(id: "\(url?.absoluteString ?? "")|\(localFileURL?.path ?? "")") {
                await loadImage()
            }
        }
    }

    private func loadImage() async {
        _ = await MainActor.run {
            isLoading = true
            loadedImage = nil
            scale = 1
            lastScale = 1
        }

        if let localFileURL,
           let data = try? Data(contentsOf: localFileURL),
           let image = UIImage(data: data) {
            _ = await MainActor.run {
                loadedImage = image
                isLoading = false
            }
            return
        }

        guard let url else {
            _ = await MainActor.run { isLoading = false }
            return
        }

        let cacheRequest = URLRequest(url: url, cachePolicy: .returnCacheDataElseLoad, timeoutInterval: 30)
        if let cached = URLCache.shared.cachedResponse(for: cacheRequest),
           let image = UIImage(data: cached.data) {
            _ = await MainActor.run {
                loadedImage = image
                isLoading = false
            }
            return
        } else if URLCache.shared.cachedResponse(for: cacheRequest) != nil {
            URLCache.shared.removeCachedResponse(for: cacheRequest)
        }

        var request = URLRequest(url: url, cachePolicy: .reloadIgnoringLocalCacheData, timeoutInterval: 30)
        if !authSessionCookie.isEmpty {
            request.setValue("AuthSession=\(authSessionCookie)", forHTTPHeaderField: "Cookie")
        }

        for attempt in 0..<2 {
            do {
                let (data, response) = try await URLSession.shared.data(for: request)
                guard let httpResponse = response as? HTTPURLResponse,
                      (200...299).contains(httpResponse.statusCode),
                      let image = UIImage(data: data) else {
                    if attempt == 0 {
                        try? await Task.sleep(nanoseconds: 250_000_000)
                        continue
                    }
                    _ = await MainActor.run { isLoading = false }
                    return
                }

                let cached = CachedURLResponse(response: httpResponse, data: data)
                URLCache.shared.storeCachedResponse(cached, for: cacheRequest)

                _ = await MainActor.run {
                    loadedImage = image
                    isLoading = false
                }
                return
            } catch {
                if attempt == 0 {
                    try? await Task.sleep(nanoseconds: 250_000_000)
                    continue
                }
                _ = await MainActor.run { isLoading = false }
                return
            }
        }
    }
}
