import SwiftUI

struct TeamMembersDashboardView: View {
    let context: TeamMembersContext
    let serverHost: String
    let sessionCookie: String
    let sessionPassword: String
    let serverPlanetCode: String
    let serverParentCode: String
    let isOffline: Bool
    @AppStorage("remembered_username") private var username = ""
    @State private var members: [TeamMemberItem] = []
    @State private var requests: [TeamRequestItem] = []
    @State private var searchText = ""
    @State private var isLoading = false
    @State private var errorKey: String?
    @State private var selectedMember: TeamMemberItem?
    @State private var pendingRemoval: TeamMemberItem?
    @State private var pendingRejection: TeamRequestItem?
    @State private var actionID: String?
    @State private var showInvite = false

    private var client: TeamMembersClient {
        TeamMembersClient(baseURL: serverHost, username: username, password: sessionPassword, sessionCookie: sessionCookie)
    }
    private var currentUsername: String {
        username.replacingOccurrences(of: "org.couchdb.user:", with: "", options: [.caseInsensitive])
    }
    private var isCurrentUserLeader: Bool {
        members.contains { $0.isLeader && $0.username.caseInsensitiveCompare(currentUsername) == .orderedSame }
    }
    private var currentTeamPlanetCode: String {
        members.compactMap(\.membership.teamPlanetCode).first { !$0.isEmpty }
            ?? context.teamPlanetCode ?? serverPlanetCode
    }
    private var currentTeamType: String {
        members.compactMap(\.membership.teamType).first { !$0.isEmpty } ?? context.teamType
    }
    private var filteredMembers: [TeamMemberItem] {
        let query = searchText.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !query.isEmpty else { return members }
        return members.filter {
            $0.fullName.localizedCaseInsensitiveContains(query)
                || $0.username.localizedCaseInsensitiveContains(query)
        }
    }

    var body: some View {
        VStack(alignment: .leading, spacing: 12) {
            HStack {
                VStack(alignment: .leading, spacing: 3) {
                    Text("team_members_title").font(.title2.bold())
                    Text(context.teamName ?? "").foregroundColor(Color("greenOleLogo"))
                }
                Spacer()
                if isCurrentUserLeader && !isOffline {
                    Button { showInvite = true } label: {
                        Image(systemName: "person.badge.plus").font(.title3)
                    }
                    .accessibilityLabel(Text("team_members_invite"))
                }
            }

            if context.teamId.isEmpty {
                stateMessage("team_members_select_team", systemImage: "person.3")
            } else if isOffline {
                stateMessage("team_members_offline", systemImage: "wifi.slash")
            } else if isLoading && members.isEmpty {
                Spacer(); ProgressView().frame(maxWidth: .infinity); Spacer()
            } else if let errorKey, members.isEmpty {
                stateMessage(LocalizedStringKey(errorKey), systemImage: "exclamationmark.triangle")
            } else {
                TextField("team_members_search", text: $searchText)
                    .textFieldStyle(.roundedBorder)
                if let errorKey {
                    Text(LocalizedStringKey(errorKey))
                        .font(.caption).foregroundColor(.red)
                }

                if isCurrentUserLeader && !requests.isEmpty {
                    requestsSection
                }

                if filteredMembers.isEmpty {
                    stateMessage("team_members_empty", systemImage: "person.2")
                } else {
                    List(filteredMembers) { member in
                        memberRow(member)
                            .listRowInsets(EdgeInsets(top: 8, leading: 0, bottom: 8, trailing: 0))
                    }
                    .listStyle(.plain)
                    .refreshable { await load() }
                }
            }
        }
        .padding(.horizontal, 24)
        .padding(.top, 16)
        .task(id: "\(context.teamId)|\(isOffline)") { await load() }
        .sheet(item: $selectedMember) { TeamMemberProfileView(member: $0, client: client) }
        .sheet(isPresented: $showInvite) {
            TeamMemberInviteView(
                client: client,
                context: TeamMembersContext(
                    teamId: context.teamId, teamName: context.teamName,
                    teamPlanetCode: context.teamPlanetCode, teamType: currentTeamType
                ),
                teamPlanetCode: currentTeamPlanetCode,
                serverPlanetCode: serverPlanetCode,
                serverParentCode: serverParentCode,
                excludedUserIDs: Set(members.compactMap(\.membership.userId))
            ) { Task { await load() } }
        }
        .confirmationDialog("team_members_remove_title", isPresented: Binding(
            get: { pendingRemoval != nil }, set: { if !$0 { pendingRemoval = nil } }
        )) {
            Button("remove", role: .destructive) {
                if let member = pendingRemoval { Task { await remove(member) } }
            }
            Button("cancel", role: .cancel) {}
        }
        .confirmationDialog("team_members_reject_title", isPresented: Binding(
            get: { pendingRejection != nil }, set: { if !$0 { pendingRejection = nil } }
        )) {
            Button("team_members_reject", role: .destructive) {
                if let request = pendingRejection { Task { await reject(request) } }
            }
            Button("cancel", role: .cancel) {}
        }
    }

    private var requestsSection: some View {
        VStack(alignment: .leading, spacing: 8) {
            Text("team_members_requests").font(.headline)
            ForEach(requests) { request in
                HStack {
                    TeamMemberAvatarView(username: request.username, hasAvatar: request.profile?.hasAvatar == true, client: client)
                    VStack(alignment: .leading) {
                        Text(request.fullName).fontWeight(.semibold)
                        Text("@\(request.username)").font(.caption).foregroundColor(.secondary)
                    }
                    Spacer()
                    if actionID == request.id { ProgressView() } else {
                        Button { Task { await accept(request) } } label: { Image(systemName: "checkmark.circle.fill") }
                        Button { pendingRejection = request } label: { Image(systemName: "xmark.circle.fill") }.tint(.red)
                    }
                }
            }
        }
        .padding(12)
        .background(Color.gray.opacity(0.08))
        .clipShape(RoundedRectangle(cornerRadius: 12))
    }

    private func memberRow(_ member: TeamMemberItem) -> some View {
        HStack(spacing: 12) {
            TeamMemberAvatarView(username: member.username, hasAvatar: member.profile?.hasAvatar == true, client: client)
            VStack(alignment: .leading, spacing: 3) {
                HStack {
                    Text(member.fullName).fontWeight(.semibold)
                    if member.isLeader {
                        Image(systemName: "crown.fill").foregroundColor(.orange)
                            .accessibilityLabel(Text("team_members_leader"))
                    }
                }
                Text("@\(member.username)").font(.caption).foregroundColor(.secondary)
            }
            .contentShape(Rectangle())
            .onTapGesture { selectedMember = member }
            Spacer(minLength: 8)
            if actionID == member.id {
                ProgressView().frame(width: 44, height: 44)
            } else if isCurrentUserLeader && member.username.caseInsensitiveCompare(currentUsername) != .orderedSame {
                Button(role: .destructive) {
                    pendingRemoval = member
                } label: {
                    Image(systemName: "person.badge.minus")
                        .font(.system(size: 18, weight: .semibold))
                        .frame(width: 44, height: 44)
                }
                .buttonStyle(.plain)
                .contentShape(Rectangle())
                .accessibilityLabel(Text("team_members_remove_title"))
            }
        }
        .padding(.trailing, 12)
    }

    @MainActor
    private func load() async {
        guard !context.teamId.isEmpty, !isOffline else { return }
        isLoading = true; errorKey = nil
        do {
            let documents = try await client.fetchMemberships(teamId: context.teamId)
            let profiles = try await client.fetchUsers(ids: documents.compactMap(\.userId))
            let users = Dictionary(profiles.map { ($0.id.lowercased(), $0) }, uniquingKeysWith: { first, _ in first })
            members = documents.map { TeamMemberItem(membership: $0, profile: $0.userId.flatMap { users[$0.lowercased()] }) }
                .sorted { $0.fullName.localizedCaseInsensitiveCompare($1.fullName) == .orderedAscending }
            if isCurrentUserLeader, !currentTeamPlanetCode.isEmpty {
                let docs = try await client.fetchRequests(teamId: context.teamId, teamPlanetCode: currentTeamPlanetCode)
                let requestProfiles = try await client.fetchUsers(ids: docs.compactMap(\.userId))
                let mapped = Dictionary(requestProfiles.map { ($0.id.lowercased(), $0) }, uniquingKeysWith: { first, _ in first })
                requests = docs.map { TeamRequestItem(request: $0, profile: $0.userId.flatMap { mapped[$0.lowercased()] }) }
                    .sorted { $0.fullName.localizedCaseInsensitiveCompare($1.fullName) == .orderedAscending }
            } else { requests = [] }
        } catch {
            errorKey = (error as? TeamMembersClientError)?.errorDescription ?? "team_members_error_server"
        }
        isLoading = false
    }

    @MainActor
    private func accept(_ item: TeamRequestItem) async {
        guard actionID == nil, !isOffline, let userId = item.request.userId else { return }
        actionID = item.id; defer { actionID = nil }
        do {
            let code = item.request.teamPlanetCode ?? currentTeamPlanetCode
            try await client.addMembership(
                teamId: context.teamId, teamPlanetCode: code,
                teamType: item.request.teamType ?? currentTeamType,
                userId: userId, userPlanetCode: item.request.userPlanetCode ?? serverPlanetCode
            )
            try await client.deleteRequest(item.request)
            await load()
        } catch TeamMembersClientError.conflict {
            do {
                let current = try await client.fetchMemberships(teamId: context.teamId)
                if current.contains(where: { $0.userId?.caseInsensitiveCompare(userId) == .orderedSame }) {
                    try await client.deleteRequest(item.request)
                    await load()
                } else {
                    errorKey = "team_members_error_conflict"
                }
            } catch { errorKey = (error as? TeamMembersClientError)?.errorDescription ?? "team_members_error_server" }
        } catch { errorKey = (error as? TeamMembersClientError)?.errorDescription ?? "team_members_error_server" }
    }

    @MainActor
    private func reject(_ item: TeamRequestItem) async {
        guard actionID == nil, !isOffline else { return }
        actionID = item.id; defer { actionID = nil; pendingRejection = nil }
        do { try await client.deleteRequest(item.request); await load() }
        catch {
            errorKey = (error as? TeamMembersClientError)?.errorDescription ?? "team_members_error_server"
            if case TeamMembersClientError.conflict = error { await load() }
        }
    }

    @MainActor
    private func remove(_ member: TeamMemberItem) async {
        guard actionID == nil, !isOffline else { return }
        actionID = member.id; defer { actionID = nil; pendingRemoval = nil }
        do { try await client.deleteMembership(member.membership); await load() }
        catch {
            errorKey = (error as? TeamMembersClientError)?.errorDescription ?? "team_members_error_server"
            if case TeamMembersClientError.conflict = error { await load() }
        }
    }

    private func stateMessage(_ key: LocalizedStringKey, systemImage: String) -> some View {
        VStack(spacing: 12) {
            Spacer(); Image(systemName: systemImage).font(.largeTitle).foregroundColor(.secondary)
            Text(key).foregroundColor(.secondary).multilineTextAlignment(.center); Spacer()
        }.frame(maxWidth: .infinity)
    }
}
