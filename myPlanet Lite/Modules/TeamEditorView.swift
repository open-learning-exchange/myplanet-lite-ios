import SwiftUI
import PhotosUI
import UIKit

/// The team fields a leader can change, as in Planet's team details form.
struct TeamEditTarget: Identifiable {
    let id: String
    let name: String
    let description: String
    let isPublic: Bool
    let coverFileName: String?
    var services = ""
    var rules = ""
}

/// Creates a team (target nil) or edits one: name, description, public flag and cover image.
struct TeamEditorView: View {
    let target: TeamEditTarget?
    let client: TeamsManageClient
    let planetCode: String
    let parentCode: String
    /// Android's enterprise form: mission instead of description, plus services and rules.
    var enterprise = false
    let onSaved: (_ teamId: String, _ name: String) -> Void
    @Environment(\.dismiss) private var dismiss
    @State private var name = ""
    @State private var description = ""
    @State private var services = ""
    @State private var rules = ""
    @State private var isPublic = false
    @State private var photoItem: PhotosPickerItem?
    @State private var cover: TeamCoverImage?
    @State private var coverPreview: UIImage?
    @State private var isSaving = false
    @State private var errorKey: String?

    var body: some View {
        NavigationStack {
            Form {
                Section {
                    TextField(LocalizedStringKey("teams_name_label"), text: $name)
                    TextField(LocalizedStringKey(enterprise ? "create_enterprise_mission_label" : "teams_description_label"), text: $description, axis: .vertical)
                        .lineLimit(3...8)
                    if enterprise {
                        TextField(LocalizedStringKey("create_enterprise_services_label"), text: $services, axis: .vertical)
                            .lineLimit(2...6)
                        TextField(LocalizedStringKey("create_enterprise_rules_label"), text: $rules, axis: .vertical)
                            .lineLimit(2...6)
                    }
                    Toggle(LocalizedStringKey("teams_public_label"), isOn: $isPublic)
                }
                Section {
                    PhotosPicker(selection: $photoItem, matching: .images) {
                        HStack(spacing: 12) {
                            coverThumbnail
                            Text(LocalizedStringKey(hasCover ? "teams_cover_change" : "teams_cover_add"))
                        }
                    }
                }
                if let errorKey {
                    Section { Text(LocalizedStringKey(errorKey)).foregroundColor(.red) }
                }
            }
            .navigationTitle(LocalizedStringKey(enterprise
                ? (target == nil ? "create_enterprise_title" : "edit_enterprise_title")
                : (target == nil ? "teams_create_title" : "teams_edit_title")))
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .cancellationAction) {
                    Button(LocalizedStringKey("cancel")) { dismiss() }
                }
                ToolbarItem(placement: .confirmationAction) {
                    if isSaving {
                        ProgressView()
                    } else {
                        Button(LocalizedStringKey(target == nil ? "teams_create_action" : "teams_edit_action")) {
                            Task { await save() }
                        }
                        .disabled(name.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty)
                    }
                }
            }
            .interactiveDismissDisabled(isSaving)
        }
        .onAppear {
            guard let target, name.isEmpty else { return }
            name = target.name
            description = target.description
            isPublic = target.isPublic
            services = target.services
            rules = target.rules
        }
        .onChange(of: photoItem) { _, item in
            guard let item else { return }
            Task { await loadCover(item) }
        }
    }

    private var hasCover: Bool { cover != nil || !(target?.coverFileName ?? "").isEmpty }

    @ViewBuilder private var coverThumbnail: some View {
        if let coverPreview {
            Image(uiImage: coverPreview).resizable().scaledToFill()
                .frame(width: 44, height: 44).background(Color.white).clipShape(Circle())
        } else if let target, let file = target.coverFileName, !file.isEmpty {
            TeamCoverAvatar(teamId: target.id, name: target.name, coverFileName: file, client: client)
        } else {
            Image(systemName: "photo").frame(width: 44, height: 44)
        }
    }

    private func loadCover(_ item: PhotosPickerItem) async {
        guard let data = try? await item.loadTransferable(type: Data.self),
              let image = UIImage(data: data),
              let jpeg = Self.resized(image, maxSide: 1024).jpegData(compressionQuality: 0.85) else {
            errorKey = "teams_cover_error"
            return
        }
        let stamp = Int64(Date().timeIntervalSince1970 * 1000)
        cover = TeamCoverImage(fileName: "cover-\(stamp).jpg", data: jpeg)
        coverPreview = UIImage(data: jpeg)
        errorKey = nil
    }

    private static func resized(_ image: UIImage, maxSide: CGFloat) -> UIImage {
        let longest = max(image.size.width, image.size.height)
        guard longest > maxSide else { return image }
        let scale = maxSide / longest
        let size = CGSize(width: image.size.width * scale, height: image.size.height * scale)
        return UIGraphicsImageRenderer(size: size).image { _ in image.draw(in: CGRect(origin: .zero, size: size)) }
    }

    @MainActor
    private func save() async {
        guard !isSaving else { return }
        isSaving = true
        errorKey = nil
        defer { isSaving = false }
        do {
            if let target {
                try await client.updateTeam(
                    id: target.id, name: name, description: description, isPublic: isPublic, cover: cover,
                    services: enterprise ? services : nil, rules: enterprise ? rules : nil
                )
                if cover != nil { TeamCoverCache.shared.remove(teamId: target.id) }
                onSaved(target.id, name.trimmingCharacters(in: .whitespacesAndNewlines))
            } else {
                let id = try await client.createTeam(
                    name: name, description: description, isPublic: isPublic,
                    planetCode: planetCode, parentCode: parentCode, cover: cover,
                    type: enterprise ? "enterprise" : "team", teamType: enterprise ? "sync" : "local",
                    services: enterprise ? services : "", rules: enterprise ? rules : ""
                )
                onSaved(id, name.trimmingCharacters(in: .whitespacesAndNewlines))
            }
            dismiss()
        } catch let error as TeamsManageError {
            switch error {
            case .duplicateName where enterprise: errorKey = "create_enterprise_duplicate_name"
            case .duplicateName, .missingName: errorKey = error.errorDescription
            default: errorKey = target == nil ? (enterprise ? "create_enterprise_error" : "teams_create_error") : "teams_error_generic"
            }
        } catch {
            errorKey = target == nil ? "teams_create_error" : "teams_error_generic"
        }
    }
}

@MainActor
final class TeamCoverCache {
    static let shared = TeamCoverCache()
    private let cache = NSCache<NSString, UIImage>()

    func image(teamId: String, fileName: String, client: TeamsManageClient) async -> UIImage? {
        let key = "\(teamId)|\(fileName)" as NSString
        if let cached = cache.object(forKey: key) { return cached }
        guard let data = try? await client.coverData(teamId: teamId, fileName: fileName),
              let image = UIImage(data: data) else { return nil }
        cache.setObject(image, forKey: key)
        return image
    }

    func remove(teamId: String) { cache.removeAllObjects() }
}

/// The team's cover on a white circle when it has one; the purple initials badge otherwise, and
/// while the image loads or if it fails.
struct TeamCoverAvatar: View {
    let teamId: String
    let name: String
    let coverFileName: String?
    let client: TeamsManageClient
    var size: CGFloat = 44
    @State private var image: UIImage?

    var body: some View {
        ZStack {
            if let image {
                Circle().fill(Color.white)
                Image(uiImage: image).resizable().scaledToFill()
            } else {
                Circle().fill(Color("button_primary"))
                Text(initials.isEmpty ? "?" : initials)
                    .font(.subheadline).fontWeight(.semibold).foregroundColor(.white)
            }
        }
        .frame(width: size, height: size)
        .clipShape(Circle())
        .task(id: "\(teamId)|\(coverFileName ?? "")") {
            image = nil
            guard let file = coverFileName, !file.isEmpty else { return }
            let loaded = await TeamCoverCache.shared.image(teamId: teamId, fileName: file, client: client)
            guard !Task.isCancelled else { return }
            image = loaded
        }
    }

    private var initials: String {
        name.split(separator: " ").prefix(2).compactMap(\.first).map { String($0).uppercased() }.joined()
    }
}
