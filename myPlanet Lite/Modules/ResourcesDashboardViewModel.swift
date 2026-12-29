import Combine
import Foundation

@MainActor
final class ResourcesDashboardViewModel: ObservableObject {
    @Published var items: [ResourceDocument] = []
    @Published var isLoading = false
    @Published var isReloading = false
    @Published var hasMore = true
    @Published var errorKey: String?
    @Published var progress: [String: Double] = [:]
    @Published var downloadedIds = Set<String>()
    @Published private(set) var shelf = Set<String>()
    @Published private(set) var updatingShelfIds = Set<String>()
    @Published private(set) var ratings: [String: ResourceRating] = [:]
    private var shelfAccount: String?
    private var isShelfLoaded = false
    private var shelfRevision = 0
    private var generation = 0
    private var loadTask: Task<Void, Never>?
    private static let pageSize = 50

    func reload(client: ResourcesAPIClient, library: ResourceLibraryClient, query: ResourceQuery) {
        generation += 1
        let current = generation
        loadTask?.cancel()
        isLoading = true
        isReloading = true
        errorKey = nil
        loadTask = Task {
            defer {
                if current == generation { isLoading = false; isReloading = false }
            }
            do {
                try await prepareShelf(library: library, query: query)
                guard current == generation else { return }
                let docs: [ResourceDocument]
                if query.isOffline {
                    docs = ResourceDownloadsStore.savedResources().filter { query.matches($0, shelf: shelf) }
                } else if query.source == .community {
                    docs = try await client.communityResources(query, shelf: shelf, skip: 0, limit: Self.pageSize)
                } else {
                    docs = try await client.teamResources(query, shelf: shelf)
                }
                guard current == generation else { return }
                hasMore = !query.isOffline && query.source == .community && docs.count == Self.pageSize
                items = Self.sorted(docs, sort: query.sort, descending: query.descending)
                refreshDownloaded()
                if !query.isOffline { loadRatings(for: docs, library: library) }
            } catch {
                guard current == generation else { return }
                items = []
                errorKey = (error as? ResourcesAPIError)?.errorDescription ?? "resources_error_generic"
            }
        }
    }

    func loadMore(client: ResourcesAPIClient, library: ResourceLibraryClient, query: ResourceQuery) async {
        guard hasMore, !isLoading else { return }
        let current = generation
        isLoading = true
        defer {
            if current == generation { isLoading = false }
        }
        guard let page = try? await client.communityResources(
            query, shelf: shelf, skip: items.count, limit: Self.pageSize
        ), current == generation else { return }
        hasMore = page.count == Self.pageSize
        let existing = Set(items.map(\.id))
        items = Self.sorted(items + page.filter { !existing.contains($0.id) }, sort: query.sort, descending: query.descending)
        refreshDownloaded()
        loadRatings(for: page, library: library)
    }

    func toggleShelf(_ resource: ResourceDocument, library: ResourceLibraryClient, isShelfOnly: Bool) async -> Bool {
        guard updatingShelfIds.insert(resource.id).inserted else { return true }
        defer { updatingShelfIds.remove(resource.id) }
        do {
            let isAdding = !shelf.contains(resource.id)
            let ids = try await library.setInShelf(resource.id, inShelf: isAdding)
            shelfRevision += 1
            storeShelf(ids, account: library.account)
            if isShelfOnly, !isAdding { items.removeAll { $0.id == resource.id } }
            return true
        } catch {
            return false
        }
    }

    func rate(_ resource: ResourceDocument, rate: Int, comment: String, library: ResourceLibraryClient) async -> Bool {
        do {
            try await library.rate(
                itemId: resource.id, title: resource.title, type: .resource, rate: rate, comment: comment
            )
        } catch {
            return false
        }
        if let updated = try? await library.ratings(for: [resource.id]) { ratings.merge(updated) { $1 } }
        return true
    }

    private func prepareShelf(library: ResourceLibraryClient, query: ResourceQuery) async throws {
        if shelfAccount != library.account {
            shelfAccount = library.account
            isShelfLoaded = false
            shelf = ResourceProgressStore.cachedShelf(account: library.account)
        }
        guard !query.isOffline else { return }
        if query.isShelfOnly {
            do {
                try await refreshShelf(library)
            } catch {
                if shelf.isEmpty { throw error }
            }
        } else if !isShelfLoaded {
            Task { try? await refreshShelf(library) }
        }
    }

    private func refreshShelf(_ library: ResourceLibraryClient) async throws {
        let revision = shelfRevision
        let ids = try await library.shelf()
        guard revision == shelfRevision, shelfAccount == library.account else { return }
        isShelfLoaded = true
        storeShelf(ids, account: library.account)
    }

    private func storeShelf(_ ids: Set<String>, account: String) {
        shelf = ids
        ResourceProgressStore.cacheShelf(ids, account: account)
    }

    private func loadRatings(for docs: [ResourceDocument], library: ResourceLibraryClient) {
        Task {
            guard let loaded = try? await library.ratings(for: docs.map(\.id)) else { return }
            ratings.merge(loaded) { $1 }
        }
    }

    func download(_ resource: ResourceDocument, client: ResourcesAPIClient) async {
        guard let file = await fetch(resource, client: client) else { return }
        do {
            try ResourceDownloadsStore.save(fileAt: file, for: resource)
            downloadedIds.insert(resource.id)
        } catch { errorKey = "resources_error_generic" }
    }

    func previewURL(for resource: ResourceDocument, client: ResourcesAPIClient) async -> URL? {
        if let url = ResourceDownloadsStore.localURL(for: resource) { return url }
        guard let name = resource.fileName, let file = await fetch(resource, client: client) else { return nil }
        do {
            let folder = FileManager.default.temporaryDirectory.appendingPathComponent("resource-preview", isDirectory: true)
            try FileManager.default.createDirectory(at: folder, withIntermediateDirectories: true)
            let url = folder.appendingPathComponent("\(resource.id)-\(name.replacingOccurrences(of: "/", with: "-"))")
            try? FileManager.default.removeItem(at: url)
            try FileManager.default.moveItem(at: file, to: url)
            return url
        } catch {
            errorKey = "resources_error_generic"
            return nil
        }
    }

    private func fetch(_ resource: ResourceDocument, client: ResourcesAPIClient) async -> URL? {
        guard let name = resource.fileName, progress[resource.id] == nil else { return nil }
        progress[resource.id] = -1
        defer { progress[resource.id] = nil }
        do {
            return try await client.downloadFile(resourceId: resource.id, fileName: name) { [weak self] value in
                guard let self, self.progress[resource.id] != nil else { return }
                self.progress[resource.id] = value ?? -1
            }
        } catch {
            if !(error is CancellationError) { errorKey = "resources_error_generic" }
            return nil
        }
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
