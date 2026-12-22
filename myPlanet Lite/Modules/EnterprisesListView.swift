import SwiftUI

struct EnterprisesListView: View {
    let client: EnterprisesClient
    let manage: TeamsManageClient
    let planetCode: String
    let parentCode: String
    let isOffline: Bool
    @AppStorage("selected_enterprise_id") private var selectedId = ""
    @AppStorage("selected_enterprise_name") private var selectedName = ""
    @AppStorage("selected_enterprise_type") private var selectedType = ""
    @AppStorage("selected_enterprise_planet_code") private var selectedPlanetCode = ""
    @State private var snapshot: EnterprisesSnapshot?
    @State private var isLoading = false
    @State private var errorKey: String?
    @State private var searchText = ""
    @State private var isAdmin = false
    @State private var showCreate = false
    @State private var editing: TeamEditTarget?
    @State private var pendingDelete: EnterpriseSummary?
    @State private var pendingLeave: EnterpriseSummary?
    @State private var busyIds: Set<String> = []

    private var query: String { searchText.trimmingCharacters(in: .whitespacesAndNewlines) }

    private func matches(_ enterprise: EnterpriseSummary) -> Bool {
        query.isEmpty || enterprise.name.localizedCaseInsensitiveContains(query)
    }

    private var mine: [EnterpriseSummary] {
        guard let snapshot else { return [] }
        return snapshot.enterprises.filter { snapshot.memberships[$0.id] != nil && matches($0) }
            .sorted { $0.name.localizedCaseInsensitiveCompare($1.name) == .orderedAscending }
    }

    private var others: [EnterpriseSummary] {
        guard let snapshot else { return [] }
        return snapshot.enterprises.filter { snapshot.memberships[$0.id] == nil && matches($0) }
            .sorted { $0.name.localizedCaseInsensitiveCompare($1.name) == .orderedAscending }
    }

    var body: some View {
        ZStack(alignment: .bottomTrailing) {
            VStack(alignment: .leading, spacing: 12) {
                Text(LocalizedStringKey("enterprises_title")).font(.title2.weight(.semibold))
                HStack {
                    Image("ic_search_24").resizable().renderingMode(.template).frame(width: 20, height: 20).foregroundColor(.gray)
                    TextField(LocalizedStringKey("dashboard_enterprises_search_hint"), text: $searchText)
                        .textInputAutocapitalization(.never)
                }
                .padding(10)
                .overlay(RoundedRectangle(cornerRadius: 8).stroke(Color.gray.opacity(0.5)))

                if isOffline {
                    message("dashboard_enterprises_error_loading")
                } else if isLoading && snapshot == nil {
                    Spacer(); ProgressView().frame(maxWidth: .infinity); Spacer()
                } else if let errorKey, snapshot == nil {
                    message(errorKey)
                } else if snapshot?.enterprises.isEmpty == true {
                    message("dashboard_enterprises_join_prompt")
                } else if !query.isEmpty && mine.isEmpty && others.isEmpty {
                    message("dashboard_enterprises_search_empty")
                } else {
                    ScrollView {
                        LazyVStack(alignment: .leading, spacing: 14) {
                            header("dashboard_enterprises_my_title", "dashboard_enterprises_my_description")
                            if selectedId.isEmpty {
                                Text(LocalizedStringKey("dashboard_enterprises_select_hint"))
                                    .font(.footnote).foregroundColor(.gray)
                            }
                            ForEach(mine) { row($0, isMember: true) }
                            header("dashboard_enterprises_explore_title", "dashboard_enterprises_explore_description")
                                .padding(.top, 8)
                            ForEach(others) { row($0, isMember: false) }
                        }
                        .padding(.bottom, 80)
                    }
                    .refreshable { await load() }
                }
            }
            .padding(.horizontal, 24)

            Button { showCreate = true } label: {
                Image("ic_create_enterprise_24").resizable().renderingMode(.template)
                    .frame(width: 24, height: 24).foregroundColor(.white)
                    .frame(width: 56, height: 56).background(Circle().fill(Color("button_primary")))
                    .shadow(radius: 3)
            }
            .padding(24)
            .disabled(isOffline)
            .accessibilityLabel(Text(LocalizedStringKey("create_enterprise_title")))
        }
        .task(id: isOffline) {
            guard !isOffline else { return }
            await load()
            isAdmin = await manage.hasAdminRights()
        }
        .sheet(isPresented: $showCreate) {
            TeamEditorView(target: nil, client: manage, planetCode: planetCode, parentCode: parentCode, enterprise: true) { id, name in
                select(id: id, name: name, type: "sync", planetCode: planetCode)
                Task { await load() }
            }
        }
        .sheet(item: $editing) { target in
            TeamEditorView(target: target, client: manage, planetCode: planetCode, parentCode: parentCode, enterprise: true) { id, name in
                if selectedId == id { selectedName = name }
                Task { await load() }
            }
        }
        .alert(LocalizedStringKey("enterprise_delete_title"), isPresented: Binding(
            get: { pendingDelete != nil }, set: { if !$0 { pendingDelete = nil } }
        )) {
            Button(LocalizedStringKey("cancel"), role: .cancel) {}
            Button(LocalizedStringKey("teams_manage_delete"), role: .destructive) {
                if let target = pendingDelete { Task { await delete(target) } }
            }
        } message: {
            Text(String(format: String(localized: "teams_delete_message"), pendingDelete?.name ?? ""))
        }
        .alert(LocalizedStringKey("enterprise_leave_confirm_title"), isPresented: Binding(
            get: { pendingLeave != nil }, set: { if !$0 { pendingLeave = nil } }
        )) {
            Button(LocalizedStringKey("cancel"), role: .cancel) {}
            Button(LocalizedStringKey("teams_leave_confirm_action"), role: .destructive) {
                if let target = pendingLeave { Task { await leave(target) } }
            }
        } message: {
            Text(String(format: String(localized: "teams_leave_confirm_message"), pendingLeave?.name ?? ""))
        }
    }

    private func header(_ title: String, _ description: String) -> some View {
        VStack(alignment: .leading, spacing: 3) {
            Text(LocalizedStringKey(title)).font(.headline)
            Text(LocalizedStringKey(description)).font(.subheadline).foregroundColor(.gray)
        }
    }

    private func message(_ key: String) -> some View {
        VStack { Spacer(); Text(LocalizedStringKey(key)).foregroundColor(.gray).multilineTextAlignment(.center); Spacer() }
            .frame(maxWidth: .infinity)
    }

    private func row(_ enterprise: EnterpriseSummary, isMember: Bool) -> some View {
        let membership = snapshot?.memberships[enterprise.id]
        let isLeader = membership?.isLeader == true || (membership != nil && enterprise.createdBy == client.userId)
        let isPending = snapshot?.requests[enterprise.id] != nil
        return HStack(spacing: 14) {
            TeamCoverAvatar(teamId: enterprise.id, name: enterprise.name, coverFileName: enterprise.coverFileName, client: manage)
            VStack(alignment: .leading, spacing: 3) {
                Text(enterprise.name).font(.headline).foregroundColor(.black)
                HStack(spacing: 4) {
                    Text("\(enterprise.memberCount)")
                    Text(LocalizedStringKey("teams_members_label"))
                }
                .font(.subheadline).foregroundColor(.gray)
            }
            Spacer()
            if isMember {
                if isLeader || isAdmin { manageMenu(enterprise, canEdit: isLeader) }
                if isLeader {
                    icon("ic_crown_24")
                        .accessibilityLabel(Text(LocalizedStringKey("enterprise_leader_badge")))
                } else {
                    Button { pendingLeave = enterprise } label: { icon("ic_group_leave_24") }
                        .buttonStyle(.plain).disabled(busyIds.contains(enterprise.id))
                        .accessibilityLabel(Text(LocalizedStringKey("enterprise_leave_action")))
                }
                if selectedId == enterprise.id {
                    Image(systemName: "checkmark.circle.fill").foregroundColor(Color("button_primary"))
                }
            } else {
                if isAdmin { manageMenu(enterprise, canEdit: false) }
                if isPending || busyIds.contains(enterprise.id) {
                    icon("ic_wait_response_24")
                        .accessibilityLabel(Text(LocalizedStringKey("enterprise_join_pending")))
                } else {
                    Button { Task { await join(enterprise) } } label: { icon("ic_group_join_24") }
                        .buttonStyle(.plain)
                        .accessibilityLabel(Text(LocalizedStringKey("enterprise_join_action")))
                }
            }
        }
        .contentShape(Rectangle())
        .onTapGesture {
            guard isMember else { return }
            select(id: enterprise.id, name: enterprise.name, type: enterprise.teamType, planetCode: enterprise.teamPlanetCode)
        }
    }

    private func icon(_ name: String) -> some View {
        Image(name).resizable().renderingMode(.template).scaledToFit()
            .frame(width: 24, height: 24).foregroundColor(.black)
    }

    private func manageMenu(_ enterprise: EnterpriseSummary, canEdit: Bool) -> some View {
        Menu {
            if canEdit {
                Button {
                    editing = TeamEditTarget(
                        id: enterprise.id, name: enterprise.name, description: enterprise.description,
                        isPublic: enterprise.isPublic, coverFileName: enterprise.coverFileName,
                        services: enterprise.services, rules: enterprise.rules
                    )
                } label: {
                    Label { Text(LocalizedStringKey("teams_manage_edit")) } icon: { Image("ic_dashboard_edit_24") }
                }
            }
            Button(role: .destructive) { pendingDelete = enterprise } label: {
                Label { Text(LocalizedStringKey("teams_manage_delete")) } icon: { Image("ic_dashboard_delete_24") }
            }
        } label: {
            Image("ic_more_vert_24").resizable().renderingMode(.template)
                .frame(width: 24, height: 24).foregroundColor(.gray)
        }
        .accessibilityLabel(Text(LocalizedStringKey("enterprise_manage_actions")))
    }

    private func select(id: String, name: String, type: String, planetCode code: String) {
        let isNew = selectedId != id
        selectedId = id
        selectedName = name
        selectedType = type
        selectedPlanetCode = code
        guard isNew else { return }
        Task {
            await TeamActivityLogger.recordVisit(
                writer: PlanetDocumentWriter(
                    baseURL: client.baseURL, username: client.username,
                    password: client.password, sessionCookie: client.sessionCookie
                ),
                teamId: id, teamName: name, teamType: type, teamPlanetCode: code,
                planetCode: planetCode, parentCode: parentCode
            )
        }
    }

    private func load() async {
        isLoading = true
        defer { isLoading = false }
        do {
            let result = try await client.snapshot()
            snapshot = result
            errorKey = nil
            if !selectedId.isEmpty, result.memberships[selectedId] == nil {
                clearSelection()
            }
        } catch {
            errorKey = "dashboard_enterprises_error_loading"
        }
    }

    private func clearSelection() {
        selectedId = ""; selectedName = ""; selectedType = ""; selectedPlanetCode = ""
    }

    private func join(_ enterprise: EnterpriseSummary) async {
        busyIds.insert(enterprise.id)
        defer { busyIds.remove(enterprise.id) }
        try? await client.requestToJoin(enterprise, manage: manage)
        await load()
    }

    private func leave(_ enterprise: EnterpriseSummary) async {
        guard let membership = snapshot?.memberships[enterprise.id] else { return }
        busyIds.insert(enterprise.id)
        defer { busyIds.remove(enterprise.id) }
        do {
            try await client.leave(membership)
            if selectedId == enterprise.id { clearSelection() }
        } catch {
            errorKey = "dashboard_enterprises_error_loading"
        }
        await load()
    }

    private func delete(_ enterprise: EnterpriseSummary) async {
        busyIds.insert(enterprise.id)
        defer { busyIds.remove(enterprise.id) }
        let community = planetCode.isEmpty || parentCode.isEmpty ? nil : "\(planetCode)@\(parentCode)"
        do {
            try await manage.archiveTeam(id: enterprise.id, communityId: community)
            if selectedId == enterprise.id { clearSelection() }
        } catch {
            errorKey = "enterprise_delete_error"
        }
        await load()
    }
}
