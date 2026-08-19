import SwiftUI

struct TeamMemberInviteView: View {
    let client: TeamMembersClient
    let context: TeamMembersContext
    let teamPlanetCode: String
    let serverPlanetCode: String
    let serverParentCode: String
    let excludedUserIDs: Set<String>
    let onAdded: () -> Void
    @Environment(\.dismiss) private var dismiss
    @State private var query = ""
    @State private var candidates: [TeamUserDocument] = []
    @State private var isLoading = false
    @State private var addingIDs: Set<String> = []
    @State private var addedIDs: Set<String> = []
    @State private var hasMore = true
    @State private var errorKey: String?
    private let pageSize = 25

    var body: some View {
        NavigationStack {
            VStack(spacing: 12) {
                TextField("team_members_search", text: $query)
                    .textFieldStyle(.roundedBorder)
                    .padding(.horizontal)
                if let errorKey { Text(LocalizedStringKey(errorKey)).foregroundColor(.red).font(.caption) }
                List(candidates) { candidate in
                    HStack {
                        TeamMemberAvatarView(username: candidate.username, hasAvatar: candidate.hasAvatar, client: client)
                        VStack(alignment: .leading) {
                            Text(candidate.fullName).fontWeight(.semibold)
                            Text("@\(candidate.username)").font(.caption).foregroundColor(.secondary)
                        }
                        Spacer()
                        if addingIDs.contains(candidate.id) { ProgressView() }
                        else {
                            Button(addedIDs.contains(candidate.id) ? "team_members_added" : "team_members_add") {
                                Task { await add(candidate) }
                            }
                            .disabled(addedIDs.contains(candidate.id))
                        }
                    }
                    .onAppear {
                        if candidate.id == candidates.last?.id, hasMore, !isLoading {
                            Task { await load(reset: false) }
                        }
                    }
                }
                .listStyle(.plain)
                if isLoading { ProgressView().padding() }
            }
            .navigationTitle("team_members_invite")
            .toolbar { ToolbarItem(placement: .cancellationAction) { Button("cancel") { dismiss() } } }
            .task(id: query) {
                try? await Task.sleep(for: .milliseconds(300))
                guard !Task.isCancelled else { return }
                await load(reset: true)
            }
        }
    }

    @MainActor
    private func load(reset: Bool) async {
        guard !isLoading else { return }
        if reset { candidates = []; hasMore = true }
        guard hasMore else { return }
        isLoading = true; errorKey = nil
        do {
            let excluded = Array(excludedUserIDs.union(addedIDs))
            let page = try await client.searchCandidates(
                planetCode: serverPlanetCode, parentCode: serverParentCode,
                excludedIds: excluded, query: query,
                skip: candidates.count, limit: pageSize
            )
            let valid = page.filter {
                ($0.planetCode == nil || $0.planetCode == serverPlanetCode)
                    && ($0.parentCode == nil || $0.parentCode == serverParentCode)
            }
            candidates.append(contentsOf: valid.filter { candidate in
                !candidates.contains { $0.id == candidate.id }
            })
            hasMore = page.count == pageSize
        } catch { errorKey = (error as? TeamMembersClientError)?.errorDescription ?? "team_members_error_server" }
        isLoading = false
    }

    @MainActor
    private func add(_ candidate: TeamUserDocument) async {
        guard !addingIDs.contains(candidate.id), !addedIDs.contains(candidate.id) else { return }
        addingIDs.insert(candidate.id); defer { addingIDs.remove(candidate.id) }
        do {
            try await client.addMembership(
                teamId: context.teamId,
                teamPlanetCode: teamPlanetCode,
                teamType: context.teamType,
                userId: candidate.id,
                userPlanetCode: candidate.planetCode ?? serverPlanetCode
            )
            addedIDs.insert(candidate.id)
            onAdded()
        } catch { errorKey = (error as? TeamMembersClientError)?.errorDescription ?? "team_members_error_server" }
    }
}
