import SwiftUI
import Combine
import PhotosUI
import UniformTypeIdentifiers

enum ResourcesSource: String, CaseIterable, Identifiable {
    case community, team
    var id: String { rawValue }
    var titleKey: String { self == .community ? "resources_tab_resources" : "resources_tab_team_resources" }
}

@MainActor
final class ResourcesDashboardViewModel: ObservableObject {
    @Published var items: [ResourceDocument] = []
    @Published var isLoading = false
    @Published var hasMore = true
    @Published var errorKey: String?
    @Published var downloadingIds = Set<String>()
    @Published var downloadedIds = Set<String>()
    private var loadTask: Task<Void, Never>?
    private static let pageSize = 50

    func reload(client: ResourcesAPIClient, source: ResourcesSource, teamId: String, query: String,
                type: ResourceTypeFilter, sort: ResourceSort, descending: Bool, isOffline: Bool) {
        loadTask?.cancel()
        loadTask = Task {
            isLoading = true; errorKey = nil
            defer { isLoading = false }
            do {
                let docs: [ResourceDocument]
                if isOffline {
                    let trimmed = query.trimmingCharacters(in: .whitespacesAndNewlines)
                    docs = ResourceDownloadsStore.savedResources().filter {
                        (trimmed.isEmpty || $0.title.localizedCaseInsensitiveContains(trimmed))
                            && (type == .all || $0.normalizedType == type.rawValue)
                    }
                    hasMore = false
                } else if source == .community {
                    docs = try await client.communityResources(query: query, type: type, descending: descending, skip: 0, limit: Self.pageSize)
                    hasMore = docs.count == Self.pageSize
                } else {
                    docs = try await client.teamResources(teamId: teamId, query: query, type: type, descending: descending)
                    hasMore = false
                }
                guard !Task.isCancelled else { return }
                items = Self.sorted(docs, sort: sort, descending: descending)
                refreshDownloaded()
            } catch {
                guard !Task.isCancelled else { return }
                items = []
                errorKey = (error as? ResourcesAPIError)?.errorDescription ?? "resources_error_generic"
            }
        }
    }

    func loadMore(client: ResourcesAPIClient, query: String, type: ResourceTypeFilter, sort: ResourceSort, descending: Bool) async {
        guard hasMore, !isLoading else { return }
        isLoading = true
        defer { isLoading = false }
        guard let page = try? await client.communityResources(
            query: query, type: type, descending: descending, skip: items.count, limit: Self.pageSize
        ) else { return }
        hasMore = page.count == Self.pageSize
        let existing = Set(items.map(\.id))
        items = Self.sorted(items + page.filter { !existing.contains($0.id) }, sort: sort, descending: descending)
        refreshDownloaded()
    }

    func download(_ resource: ResourceDocument, client: ResourcesAPIClient) async {
        guard let name = resource.fileName, !downloadingIds.contains(resource.id) else { return }
        downloadingIds.insert(resource.id)
        defer { downloadingIds.remove(resource.id) }
        do {
            let data = try await client.fileData(resourceId: resource.id, fileName: name)
            try ResourceDownloadsStore.save(data, for: resource)
            downloadedIds.insert(resource.id)
        } catch { errorKey = "resources_error_generic" }
    }

    func removeDownload(_ resource: ResourceDocument) {
        ResourceDownloadsStore.remove(resource)
        downloadedIds.remove(resource.id)
    }

    private func refreshDownloaded() {
        downloadedIds = Set(items.filter { ResourceDownloadsStore.localURL(for: $0) != nil }.map(\.id))
    }

    private static func sorted(_ docs: [ResourceDocument], sort: ResourceSort, descending: Bool) -> [ResourceDocument] {
        docs.sorted { lhs, rhs in
            let ascending: Bool
            switch sort {
            case .name: ascending = lhs.title.localizedCaseInsensitiveCompare(rhs.title) == .orderedAscending
            case .date: ascending = (lhs.createdDate ?? 0) < (rhs.createdDate ?? 0)
            }
            return descending ? !ascending : ascending
        }
    }
}

struct ResourcesDashboardView: View {
    let serverHost: String
    let username: String
    let password: String
    let sessionCookie: String
    let planetCode: String
    let selectedTeamId: String
    let selectedTeamName: String
    let isOffline: Bool
    /// The learning dashboard shows only community resources and the teams dashboard only the
    /// team's, as on Android; nil keeps the community/team picker.
    var fixedSource: ResourcesSource? = nil
    @StateObject private var model = ResourcesDashboardViewModel()
    @State private var source: ResourcesSource = .community
    @State private var searchText = ""
    @State private var typeFilter: ResourceTypeFilter = .all
    @State private var sort: ResourceSort = .name
    @State private var descending = false
    @State private var viewing: ResourceViewerItem?
    @State private var uploadKind: ResourceUploadKind?
    @State private var uploadMessageKey: String?

    private var client: ResourcesAPIClient {
        ResourcesAPIClient(baseURL: serverHost, username: username, password: password, sessionCookie: sessionCookie)
    }

    private var reloadKey: String {
        "\(source.rawValue)|\(selectedTeamId)|\(searchText)|\(typeFilter.rawValue)|\(sort.rawValue)|\(descending)|\(isOffline)"
    }

    var body: some View {
        VStack(alignment: .leading, spacing: 12) {
            if fixedSource == nil {
                Picker("", selection: $source) {
                    ForEach(ResourcesSource.allCases) { Text(LocalizedStringKey($0.titleKey)).tag($0) }
                }
                .pickerStyle(.segmented)
            }

            HStack(spacing: 10) {
                HStack {
                    Image(systemName: "magnifyingglass").foregroundColor(.gray)
                    TextField(LocalizedStringKey("resources_filter_name_hint"), text: $searchText)
                        .textInputAutocapitalization(.never)
                }
                .padding(10).background(Color.gray.opacity(0.1)).clipShape(RoundedRectangle(cornerRadius: 10))
                filterMenu
                addMenu
            }

            content
        }
        .padding(.horizontal, 24)
        .task(id: reloadKey) {
            if let fixedSource, source != fixedSource {
                source = fixedSource
                return
            }
            try? await Task.sleep(for: .milliseconds(searchText.isEmpty ? 0 : 350))
            guard !Task.isCancelled else { return }
            reload()
        }
        .sheet(item: $viewing) { item in
            NavigationStack {
                QuickLookPreview(url: item.url)
                    .navigationTitle(item.title)
                    .navigationBarTitleDisplayMode(.inline)
                    .toolbar {
                        ToolbarItem(placement: .cancellationAction) {
                            Button { viewing = nil } label: { Image("ic_close_24").resizable().frame(width: 22, height: 22) }
                        }
                    }
            }
        }
        .sheet(item: $uploadKind) { kind in
            ResourceUploadView(
                kind: kind, client: client, addedBy: username, planetCode: planetCode,
                teamId: source == .team ? selectedTeamId : nil
            ) {
                uploadMessageKey = "resources_upload_success"
                reload()
            }
        }
        .alert(Text(LocalizedStringKey(uploadMessageKey ?? "")), isPresented: Binding(
            get: { uploadMessageKey != nil }, set: { if !$0 { uploadMessageKey = nil } }
        )) {
            Button(LocalizedStringKey("close"), role: .cancel) { uploadMessageKey = nil }
        }
    }

    @ViewBuilder private var content: some View {
        if source == .team && selectedTeamId.isEmpty {
            state("resources_select_team_hint", image: "person.3")
        } else if isOffline && model.items.isEmpty && !model.isLoading {
            state("resources_offline_empty", image: "wifi.slash")
        } else if model.isLoading && model.items.isEmpty {
            Spacer(); ProgressView().frame(maxWidth: .infinity); Spacer()
        } else if let error = model.errorKey, model.items.isEmpty {
            state(error, image: "exclamationmark.triangle")
        } else if model.items.isEmpty {
            state("resources_empty", image: "books.vertical")
        } else {
            List {
                ForEach(model.items) { resource in
                    row(resource)
                        .onAppear {
                            guard source == .community, resource.id == model.items.last?.id else { return }
                            Task { await model.loadMore(client: client, query: searchText, type: typeFilter, sort: sort, descending: descending) }
                        }
                }
                if model.isLoading { ProgressView().frame(maxWidth: .infinity) }
            }
            .listStyle(.plain)
            .refreshable { reload() }
        }
    }

    private func row(_ resource: ResourceDocument) -> some View {
        HStack(spacing: 12) {
            Image(icon(for: resource.normalizedType)).resizable().renderingMode(.template)
                .frame(width: 26, height: 26).foregroundColor(Color("button_primary"))
            VStack(alignment: .leading, spacing: 2) {
                Text(resource.title.isEmpty ? (resource.fileName ?? "") : resource.title)
                    .font(.headline).lineLimit(2)
                if let date = resource.createdDate {
                    Text(Date(timeIntervalSince1970: TimeInterval(date) / 1000), style: .date)
                        .font(.caption).foregroundColor(.secondary)
                }
            }
            Spacer()
            if model.downloadingIds.contains(resource.id) {
                ProgressView()
            } else if model.downloadedIds.contains(resource.id) {
                Image(systemName: "checkmark.circle.fill").foregroundColor(.green)
            }
        }
        .contentShape(Rectangle())
        .onTapGesture { Task { await open(resource) } }
        .contextMenu {
            Button { Task { await open(resource) } } label: { Label(LocalizedStringKey("resources_action_view"), systemImage: "eye") }
            if model.downloadedIds.contains(resource.id) {
                Button(role: .destructive) { model.removeDownload(resource) } label: {
                    Label(LocalizedStringKey("resources_action_delete"), systemImage: "trash")
                }
            } else if resource.isDownloadable && !isOffline {
                Button { Task { await model.download(resource, client: client) } } label: {
                    Label(LocalizedStringKey("resources_download"), systemImage: "arrow.down.circle")
                }
            }
        }
    }

    private var filterMenu: some View {
        Menu {
            Picker(LocalizedStringKey("resources_filter_type_label"), selection: $typeFilter) {
                ForEach(ResourceTypeFilter.allCases) { Text(LocalizedStringKey($0.titleKey)).tag($0) }
            }
            Picker(LocalizedStringKey("resources_sort_by_label"), selection: $sort) {
                ForEach(ResourceSort.allCases) { Text(LocalizedStringKey($0.titleKey)).tag($0) }
            }
            Picker(LocalizedStringKey("resources_sort_order_label"), selection: $descending) {
                Text(LocalizedStringKey("resources_sort_order_asc")).tag(false)
                Text(LocalizedStringKey("resources_sort_order_desc")).tag(true)
            }
        } label: {
            Image(systemName: "line.3.horizontal.decrease.circle").font(.title2).foregroundColor(.black)
        }
    }

    private var addMenu: some View {
        Menu {
            Section {
                ForEach(ResourceUploadKind.fileKinds) { kind in
                    Button { uploadKind = kind } label: {
                        Label { Text(LocalizedStringKey(kind.titleKey)) } icon: { Image(kind.iconName) }
                    }
                }
            }
            Section {
                ForEach(ResourceUploadKind.captureKinds) { kind in
                    Button { uploadKind = kind } label: {
                        Label { Text(LocalizedStringKey(kind.titleKey)) } icon: { Image(kind.iconName) }
                    }
                }
            }
        } label: {
            Image("ic_add_24").resizable().renderingMode(.template)
                .frame(width: 26, height: 26).foregroundColor(.black)
        }
        .disabled(isOffline || (source == .team && selectedTeamId.isEmpty))
        .accessibilityLabel(Text(LocalizedStringKey("resources_add_content_description")))
    }

    private func state(_ key: String, image: String) -> some View {
        VStack(spacing: 12) {
            Spacer()
            Image(systemName: image).font(.largeTitle).foregroundColor(.gray)
            Text(LocalizedStringKey(key)).foregroundColor(.secondary).multilineTextAlignment(.center)
            Spacer()
        }
        .frame(maxWidth: .infinity)
    }

    private func icon(for type: String) -> String {
        switch type {
        case "video": return "ic_course_step_video_24"
        case "audio": return "ic_course_step_audio_24"
        case "image": return "ic_course_step_image_24"
        default: return "ic_course_step_pdf_24"
        }
    }

    private func reload() {
        model.reload(
            client: client, source: source, teamId: selectedTeamId, query: searchText,
            type: typeFilter, sort: sort, descending: descending, isOffline: isOffline
        )
    }

    private func open(_ resource: ResourceDocument) async {
        if let url = ResourceDownloadsStore.localURL(for: resource) {
            viewing = ResourceViewerItem(title: resource.title, url: url)
            return
        }
        guard !isOffline, let name = resource.fileName else { return }
        do {
            let data = try await client.fileData(resourceId: resource.id, fileName: name)
            let folder = FileManager.default.temporaryDirectory.appendingPathComponent("resource-preview", isDirectory: true)
            try FileManager.default.createDirectory(at: folder, withIntermediateDirectories: true)
            let url = folder.appendingPathComponent("\(resource.id)-\(name)")
            try data.write(to: url, options: .atomic)
            viewing = ResourceViewerItem(title: resource.title, url: url)
        } catch {
            model.errorKey = "resources_error_generic"
        }
    }
}

private struct ResourceViewerItem: Identifiable {
    let title: String
    let url: URL
    var id: String { url.path }
}
