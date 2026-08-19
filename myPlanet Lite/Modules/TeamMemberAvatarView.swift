import SwiftUI
import Combine

@MainActor
final class TeamAvatarLoader: ObservableObject {
    static let shared = TeamAvatarLoader()
    private let cache = NSCache<NSString, UIImage>()
    private var tasks: [String: Task<UIImage?, Never>] = [:]

    func image(username: String, client: TeamMembersClient) async -> UIImage? {
        let key = username.lowercased()
        if let cached = cache.object(forKey: key as NSString) { return cached }
        if let task = tasks[key] { return await task.value }
        let task = Task<UIImage?, Never> {
            guard let data = try? await client.fetchAvatar(username: username),
                  let image = UIImage(data: data) else { return nil }
            cache.setObject(image, forKey: key as NSString)
            return image
        }
        tasks[key] = task
        let image = await task.value
        tasks[key] = nil
        return image
    }
}

struct TeamMemberAvatarView: View {
    let username: String
    let hasAvatar: Bool
    let client: TeamMembersClient
    @State private var image: UIImage?

    var body: some View {
        Group {
            if let image {
                Image(uiImage: image).resizable().scaledToFill()
            } else {
                ZStack {
                    Circle().fill(Color("button_primary").opacity(0.16))
                    Text(String(username.prefix(1)).uppercased())
                        .font(.headline).foregroundColor(Color("button_primary"))
                }
            }
        }
        .frame(width: 48, height: 48)
        .clipShape(Circle())
        .task(id: username) {
            image = nil
            guard hasAvatar else { return }
            let loaded = await TeamAvatarLoader.shared.image(username: username, client: client)
            guard !Task.isCancelled else { return }
            image = loaded
        }
    }
}
