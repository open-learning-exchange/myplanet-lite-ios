import SwiftUI
import UIKit
import PhotosUI
import Network
import Combine

struct ImageViewer: View {
    let imagePaths: [String]
    let serverHost: String
    let authSessionCookie: String
    @State private var selectedIndex: Int
    @Environment(\.dismiss) private var dismiss

    init(imagePaths: [String], initialIndex: Int, serverHost: String, authSessionCookie: String) {
        self.imagePaths = imagePaths
        self.serverHost = serverHost
        self.authSessionCookie = authSessionCookie
        _selectedIndex = State(initialValue: initialIndex)
    }

    var body: some View {
        NavigationStack {
            TabView(selection: $selectedIndex) {
                ForEach(Array(imagePaths.enumerated()), id: \.offset) { index, path in
                    ZoomableImageView(
                        url: resourceURL(for: path),
                        localFileURL: localFileURL(for: path),
                        authSessionCookie: authSessionCookie
                    )
                        .tag(index)
                }
            }
            .tabViewStyle(.page(indexDisplayMode: .automatic))
            .background(Color.black.opacity(0.9))
            .toolbar {
                ToolbarItem(placement: .cancellationAction) {
                    Button("close") {
                        dismiss()
                    }
                    .foregroundColor(.white)
                }
            }
        }
    }

    private func resourceURL(for path: String) -> URL? {
        let baseHost = serverHost.hasSuffix("/") ? serverHost : "\(serverHost)/"
        let sanitizedPath = path.hasPrefix("/") ? String(path.dropFirst()) : path
        return URL(string: "\(baseHost)db/\(sanitizedPath)")
    }

    private func localFileURL(for path: String) -> URL? {
        guard let caches = FileManager.default.urls(for: .cachesDirectory, in: .userDomainMask).first else {
            return nil
        }

        let directory = caches.appendingPathComponent("VoicesImageStore", isDirectory: true)
        let safeName = path
            .replacingOccurrences(of: "/", with: "_")
            .replacingOccurrences(of: "\\", with: "_")
            .replacingOccurrences(of: ":", with: "_")
            .replacingOccurrences(of: "?", with: "_")
            .replacingOccurrences(of: "&", with: "_")
            .replacingOccurrences(of: "=", with: "_")
        let localURL = directory.appendingPathComponent(safeName)
        return FileManager.default.fileExists(atPath: localURL.path) ? localURL : nil
    }
}
