import SwiftUI
import UIKit
import PhotosUI
import Network
import Combine

struct VoiceAvatarCircle: View {
    let voice: VoicePost
    let size: CGFloat
    let serverHost: String
    let authSessionCookie: String

    @State private var avatarImageData: Data?

    var body: some View {
        Group {
            if let avatarImageData,
               let uiImage = UIImage(data: avatarImageData) {
                Image(uiImage: uiImage)
                    .resizable()
                    .scaledToFill()
            } else {
                VoiceUIHelper.avatarCircle(for: voice, size: size)
            }
        }
        .frame(width: size, height: size)
        .clipShape(Circle())
        .task(id: "\(serverHost)|\(voice.username)") {
            avatarImageData = await AvatarCacheStore.avatarData(
                host: serverHost,
                username: voice.username,
                authSessionCookie: authSessionCookie
            )
        }
    }
}
