import SwiftUI

enum ResourcesSource: String, CaseIterable, Identifiable {
    case community, team
    var id: String { rawValue }
    var titleKey: String { self == .community ? "resources_tab_resources" : "resources_tab_team_resources" }
}

struct ResourcesDashboardView: View {
    let serverHost: String
    let username: String
    let password: String
    let sessionCookie: String
    let planetCode: String
    let parentCode: String
    let selectedTeamId: String
    let selectedTeamName: String
    let isOffline: Bool
    var fixedSource: ResourcesSource? = nil
    @StateObject private var model = ResourcesDashboardViewModel()
    @State private var source: ResourcesSource = .community
    @State private var searchInput = ""
    @State private var searchText = ""
    @State private var typeFilter: ResourceTypeFilter = .all
    @State private var sort: ResourceSort = .name
    @State private var descending = false
    @State private var subject: String?
    @State private var level: String?
    @State private var isShelfOnly = false
    @State private var viewing: ResourceViewerItem?
    @State private var rating: ResourceDocument?
    @State private var uploadKind: ResourceUploadKind?
    @State private var messageKey: String?

    private var client: ResourcesAPIClient {
        ResourcesAPIClient(baseURL: serverHost, username: username, password: password, sessionCookie: sessionCookie)
    }

    private var library: ResourceLibraryClient {
        ResourceLibraryClient(
            writer: PlanetDocumentWriter(
                baseURL: serverHost, username: username, password: password, sessionCookie: sessionCookie
            ),
            planetCode: planetCode, parentCode: parentCode
        )
    }

    private var query: ResourceQuery {
        ResourceQuery(
            source: source, teamId: selectedTeamId, text: searchText, type: typeFilter, sort: sort,
            descending: descending, isOffline: isOffline, subject: subject, level: level, isShelfOnly: isShelfOnly
        )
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
                    TextField(LocalizedStringKey("resources_filter_name_hint"), text: $searchInput)
                        .textInputAutocapitalization(.never)
                        .submitLabel(.search)
                        .onSubmit(submitSearch)
                    if !searchInput.isEmpty {
                        Button {
                            searchInput = ""
                            submitSearch()
                        } label: {
                            Image(systemName: "xmark.circle.fill").foregroundColor(.gray)
                        }
                        .buttonStyle(.borderless)
                        .accessibilityLabel(Text(LocalizedStringKey("close")))
                    }
                }
                .padding(10).background(Color.gray.opacity(0.1)).clipShape(RoundedRectangle(cornerRadius: 10))
                filterMenu
                addMenu
            }

            ResourceFilterBar(isShelfOnly: $isShelfOnly, subject: $subject, level: $level)

            if model.isReloading {
                IndeterminateProgressBar()
            }

            content
        }
        .padding(.horizontal, 24)
        .task(id: query) {
            if let fixedSource, source != fixedSource {
                source = fixedSource
                return
            }
            reload()
        }
        .sheet(item: $viewing) { item in
            NavigationStack {
                viewer(for: item)
                    .navigationTitle(item.title)
                    .navigationBarTitleDisplayMode(.inline)
                    .toolbar {
                        ToolbarItem(placement: .cancellationAction) {
                            Button { viewing = nil } label: { Image("ic_close_24").resizable().frame(width: 22, height: 22) }
                                .accessibilityLabel(Text(LocalizedStringKey("close")))
                        }
                    }
            }
        }
        .sheet(item: $rating) { resource in
            ResourceRatingView(
                titleKey: "resources_rate_title", itemTitle: resource.title, current: model.ratings[resource.id]
            ) { rate, comment in
                await model.rate(resource, rate: rate, comment: comment, library: library)
            }
        }
        .sheet(item: $uploadKind) { kind in
            ResourceUploadView(
                kind: kind, client: client, addedBy: username, planetCode: planetCode,
                teamId: source == .team ? selectedTeamId : nil
            ) {
                messageKey = "resources_upload_success"
                reload()
            }
        }
        .alert(Text(LocalizedStringKey(messageKey ?? "")), isPresented: Binding(
            get: { messageKey != nil }, set: { if !$0 { messageKey = nil } }
        )) {
            Button(LocalizedStringKey("close"), role: .cancel) { messageKey = nil }
        }
    }

    @ViewBuilder private func viewer(for item: ResourceViewerItem) -> some View {
        if item.format.isDocument {
            ResourceDocumentView(item: item, client: client)
        } else if item.format.isMedia {
            ResourceMediaPlayerView(item: item)
        } else {
            QuickLookPreview(url: item.url)
        }
    }

    @ViewBuilder private var content: some View {
        if source == .team && selectedTeamId.isEmpty {
            state("resources_select_team_hint", image: "person.3")
        } else if isShelfOnly && model.items.isEmpty && !model.isLoading && model.errorKey == nil {
            state(model.shelf.isEmpty ? "resources_my_library_empty" : "resources_empty", image: "bookmark")
        } else if isOffline && model.items.isEmpty && !model.isLoading {
            state("resources_offline_empty", image: "wifi.slash")
        } else if model.isReloading && model.items.isEmpty {
            Spacer()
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
                            Task { await model.loadMore(client: client, library: library, query: query) }
                        }
                }
                if model.isLoading && !model.isReloading { ProgressView().frame(maxWidth: .infinity) }
            }
            .listStyle(.plain)
            .refreshable { reload() }
        }
    }

    private func row(_ resource: ResourceDocument) -> some View {
        let isBusy = model.progress[resource.id] != nil
        return VStack(alignment: .leading, spacing: 6) {
            HStack(spacing: 12) {
                Image(icon(for: resource.format)).resizable().renderingMode(.template)
                    .frame(width: 26, height: 26).foregroundColor(Color("button_primary"))
                VStack(alignment: .leading, spacing: 2) {
                    Text(resource.title.isEmpty ? (resource.fileName ?? "") : resource.title)
                        .font(.headline).lineLimit(2)
                    if let date = resource.createdDate {
                        Text(Date(timeIntervalSince1970: TimeInterval(date) / 1000), style: .date)
                            .font(.caption).foregroundColor(.secondary)
                    }
                    libraryActions(resource)
                }
                Spacer()
                actionIcon("Icon_Image_View", labelKey: "resources_action_view") {
                    Task { await open(resource) }
                }
                .disabled(isBusy || (isOffline && !model.downloadedIds.contains(resource.id)))
                if model.downloadedIds.contains(resource.id) {
                    actionIcon("ic_dashboard_delete_24", labelKey: "resources_action_delete") {
                        model.removeDownload(resource)
                    }
                    .disabled(isBusy)
                    .opacity(isBusy ? 0.4 : 1)
                } else if resource.isDownloadable && !isOffline {
                    actionIcon("ic_survey_download_24", labelKey: "resources_download") {
                        Task { await model.download(resource, client: client) }
                    }
                    .disabled(isBusy)
                    .opacity(isBusy ? 0.4 : 1)
                }
            }
            if let value = model.progress[resource.id] {
                HStack(spacing: 8) {
                    if value >= 0 {
                        ProgressView(value: value).tint(Color("button_primary"))
                        Text(value, format: .percent.precision(.fractionLength(0)))
                            .font(.caption.monospacedDigit()).foregroundColor(.secondary)
                    } else {
                        IndeterminateProgressBar()
                    }
                }
                .padding(.leading, 38)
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
                .disabled(isBusy)
            }
        }
    }

    private func libraryActions(_ resource: ResourceDocument) -> some View {
        let isInShelf = model.shelf.contains(resource.id)
        let current = model.ratings[resource.id]
        return HStack(spacing: 16) {
            Button { startRating(resource) } label: {
                HStack(spacing: 4) {
                    Image(systemName: (current?.ownRate ?? 0) > 0 ? "star.fill" : "star")
                    if let current, current.count > 0 {
                        Text(verbatim: "\(current.average.formatted(.number.precision(.fractionLength(1)))) (\(current.count))")
                            .font(.caption.monospacedDigit())
                    }
                }
                .frame(minHeight: 32)
            }
            .accessibilityLabel(Text(LocalizedStringKey("resources_rate")))
            .accessibilityValue(Text(verbatim: current.map { $0.average.formatted(.number.precision(.fractionLength(1))) } ?? ""))
            Button { toggleShelf(resource) } label: {
                Image(systemName: isInShelf ? "bookmark.fill" : "bookmark").frame(minWidth: 32, minHeight: 32)
            }
            .disabled(model.updatingShelfIds.contains(resource.id))
            .accessibilityLabel(Text(LocalizedStringKey(isInShelf ? "resources_shelf_remove" : "resources_shelf_add")))
        }
        .buttonStyle(.borderless)
        .foregroundColor(Color("button_primary"))
    }

    private func startRating(_ resource: ResourceDocument) {
        if isOffline {
            messageKey = "resources_requires_connection"
        } else if model.shelf.contains(resource.id) {
            rating = resource
        } else {
            messageKey = "resources_rate_requires_library"
        }
    }

    private func toggleShelf(_ resource: ResourceDocument) {
        guard !isOffline else {
            messageKey = "resources_requires_connection"
            return
        }
        Task {
            let isSaved = await model.toggleShelf(resource, library: library, isShelfOnly: isShelfOnly)
            if !isSaved { messageKey = "resources_shelf_error" }
        }
    }

    private func actionIcon(_ name: String, labelKey: String, action: @escaping () -> Void) -> some View {
        Button(action: action) {
            Image(name).resizable().renderingMode(.template).scaledToFit()
                .frame(width: 24, height: 24)
                .padding(6)
                .foregroundColor(Color(uiColor: UIColor { $0.userInterfaceStyle == .dark ? .white : UIColor(red: 0x1F / 255, green: 0x1F / 255, blue: 0x1F / 255, alpha: 1) }))
        }
        .buttonStyle(.borderless)
        .accessibilityLabel(Text(LocalizedStringKey(labelKey)))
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

    private func icon(for format: ResourceFormat) -> String {
        switch format {
        case .video: return "ic_course_step_video_24"
        case .audio: return "ic_course_step_audio_24"
        case .image: return "ic_course_step_image_24"
        case .pdf: return "ic_course_step_pdf_24"
        case .epub: return "ic_resource_epub_24"
        case .html: return "ic_resource_html_24"
        case .markdown: return "ic_resource_markdown_24"
        case .csv: return "ic_resource_csv_24"
        case .text, .other: return "ic_resource_document_24"
        }
    }

    private func submitSearch() {
        let query = searchInput.trimmingCharacters(in: .whitespacesAndNewlines)
        if query == searchText {
            reload()
        } else {
            searchText = query
        }
    }

    private func reload() {
        model.reload(client: client, library: library, query: query)
    }

    private func open(_ resource: ResourceDocument) async {
        guard !isOffline || ResourceDownloadsStore.localURL(for: resource) != nil else { return }
        if let url = await model.previewURL(for: resource, client: client) {
            viewing = ResourceViewerItem(resource: resource, url: url, account: library.account)
        }
    }
}

struct ResourceViewerItem: Identifiable {
    let resource: ResourceDocument
    let url: URL
    let account: String
    var id: String { url.path }
    var title: String { resource.title }
    var format: ResourceFormat { resource.format }
    var progressKey: String { "\(account)|\(resource.id)" }
}

struct IndeterminateProgressBar: View {
    var tint = Color("button_primary")
    @State private var phase: CGFloat = -0.35

    var body: some View {
        GeometryReader { geometry in
            Capsule()
                .fill(tint.opacity(0.2))
                .overlay(alignment: .leading) {
                    Capsule()
                        .fill(tint)
                        .frame(width: geometry.size.width * 0.35)
                        .offset(x: geometry.size.width * phase)
                }
                .clipShape(Capsule())
        }
        .frame(height: 4)
        .onAppear {
            withAnimation(.linear(duration: 1.1).repeatForever(autoreverses: false)) { phase = 1 }
        }
        .accessibilityElement()
        .accessibilityAddTraits(.updatesFrequently)
    }
}
