import SwiftUI
import UIKit
import PhotosUI
import Network
import Combine

extension TeamsDashboardView {
    var body: some View {
        ZStack {
            VStack(alignment: .leading, spacing: 16) {
                    HStack(spacing: 12) {
                        if !embedded {
                            Button {
                                onBack()
                            } label: {
                                Image(systemName: "chevron.left")
                                    .foregroundColor(.black)
                            }
                        }
                        Text(LocalizedStringKey("teams_title"))
                            .font(.title2.weight(.semibold))
                            .foregroundColor(.black)
                        Spacer()
                        Button {
                            showCreateTeam = true
                        } label: {
                            Image(systemName: "plus")
                                .foregroundColor(.black)
                        }
                        .accessibilityLabel(Text(LocalizedStringKey("teams_create_title")))
                    }

                    Text(LocalizedStringKey("teams_subtitle"))
                        .font(.headline)
                        .foregroundColor(.black)

                    Text(LocalizedStringKey("teams_description"))
                        .font(.subheadline)
                        .foregroundColor(.gray)

                    ScrollView {
                        LazyVStack(alignment: .leading, spacing: 16) {
                            ForEach(teams) { team in
                                HStack(spacing: 16) {
                                    teamAvatar(for: team)

                                    VStack(alignment: .leading, spacing: 4) {
                                        Text(team.name)
                                            .font(.headline)
                                            .foregroundColor(.black)
                                        HStack(spacing: 4) {
                                            Text("\(team.memberCount)")
                                            Text(LocalizedStringKey("teams_members_label"))
                                        }
                                        .font(.subheadline)
                                        .foregroundColor(.gray)
                                    }

                                    Spacer()

                                    HStack(spacing: 8) {
                                        manageMenu(for: editTarget(for: team), isLeader: team.isLeader)
                                        Button {
                                            guard !team.isLeader else { return }
                                            pendingLeaveTeam = team
                                        } label: {
                                            Image(team.isLeader ? "ic_crown_24" : "ic_group_leave_24")
                                                .resizable()
                                                .renderingMode(.template)
                                                .scaledToFit()
                                                .frame(width: 20, height: 20)
                                                .foregroundColor(.gray)
                                        }
                                        .buttonStyle(.plain)
                                        Button {
                                            let isNewSelection = selectedTeamId != team.id
                                            selectedTeamId = team.id
                                            selectedTeamName = team.name
                                            selectedTeamType = team.teamType ?? ""
                                            selectedTeamPlanetCode = team.teamPlanetCode ?? ""
                                            if isNewSelection {
                                                Task {
                                                    await TeamActivityLogger.recordVisit(
                                                        writer: PlanetDocumentWriter(
                                                            baseURL: serverHost, username: authUsername,
                                                            password: authPassword, sessionCookie: authSessionCookie
                                                        ),
                                                        teamId: team.id, teamName: team.name, teamType: team.teamType,
                                                        teamPlanetCode: team.teamPlanetCode,
                                                        planetCode: planetCode, parentCode: planetParentCode
                                                    )
                                                }
                                            }
                                        } label: {
                                            Image(selectedTeamId == team.id ? "Icon_Team_Selected" : "Icon_Team_Marker")
                                                .resizable()
                                                .renderingMode(.template)
                                                .scaledToFit()
                                                .frame(width: 20, height: 20)
                                                .foregroundColor(.gray)
                                        }
                                        .buttonStyle(.plain)
                                    }
                                }
                                .padding(.vertical, 4)
                            }

                            if !availableTeams.isEmpty {
                                VStack(alignment: .leading, spacing: 8) {
                                    Text(LocalizedStringKey("teams_explore_title"))
                                        .font(.headline)
                                        .foregroundColor(.black)
                                    Text(LocalizedStringKey("teams_explore_description"))
                                        .font(.subheadline)
                                        .foregroundColor(.gray)
                                }
                                .padding(.top, 8)

                                ForEach(availableTeams) { team in
                                    HStack(spacing: 16) {
                                        teamAvatar(for: team)

                                        Text(team.name)
                                            .font(.headline)
                                            .foregroundColor(.black)

                                        Spacer()

                                        manageMenu(for: editTarget(for: team), isLeader: false)

                                        Button {
                                            guard !isJoinPending(for: team.id) else { return }
                                            Task {
                                                await requestTeamMembership(team: team)
                                            }
                                        } label: {
                                            Image(isJoinPending(for: team.id) ? "ic_wait_response_24" : "ic_group_join_24")
                                                .resizable()
                                                .renderingMode(.template)
                                                .scaledToFit()
                                                .frame(width: 20, height: 20)
                                                .foregroundColor(.gray)
                                        }
                                        .buttonStyle(.plain)
                                    }
                                    .padding(.vertical, 4)
                                }
                            }
                        }
                        .padding(.top, 8)
                    }
            }
            .padding(.horizontal, 24)
            .padding(.top, 16)

            if isLoading {
                Color.black.opacity(0.4)
                    .ignoresSafeArea()
                ProgressView()
                    .progressViewStyle(.circular)
            }
        }
        .onAppear {
            guard !hasStartedLoading else { return }
            hasStartedLoading = true
            isLoading = true
            teams = []
            availableTeams = []
            pendingJoinTeamIds = []
            recentlyLeftTeamIds = []
            Task {
                await loadTeams()
            }
            Task {
                await refreshAdminRights()
            }
        }
        .sheet(isPresented: $showCreateTeam) {
            TeamEditorView(
                target: nil, client: manageClient,
                planetCode: userPlanetCode.isEmpty ? planetCode : userPlanetCode,
                parentCode: planetParentCode,
                onSaved: teamSaved
            )
        }
        .sheet(item: $editingTeam) { target in
            TeamEditorView(
                target: target, client: manageClient,
                planetCode: userPlanetCode.isEmpty ? planetCode : userPlanetCode,
                parentCode: planetParentCode,
                onSaved: teamSaved
            )
        }
        .alert(
            Text(LocalizedStringKey("teams_delete_title")),
            isPresented: Binding(
                get: { pendingDeleteTeam != nil },
                set: { if !$0 { pendingDeleteTeam = nil } }
            ),
            presenting: pendingDeleteTeam
        ) { target in
            Button(LocalizedStringKey("cancel"), role: .cancel) {
                pendingDeleteTeam = nil
            }
            Button(LocalizedStringKey("teams_manage_delete"), role: .destructive) {
                pendingDeleteTeam = nil
                Task { await deleteTeam(target) }
            }
        } message: { target in
            Text(String(format: NSLocalizedString("teams_delete_message", comment: ""), target.name))
        }
        .alert(
            Text(LocalizedStringKey(manageMessageKey ?? "")),
            isPresented: Binding(
                get: { manageMessageKey != nil },
                set: { if !$0 { manageMessageKey = nil } }
            )
        ) {
            Button(LocalizedStringKey("close"), role: .cancel) { manageMessageKey = nil }
        }
        .alert(
            Text(LocalizedStringKey("teams_leave_confirm_title")),
            isPresented: Binding(
                get: { pendingLeaveTeam != nil },
                set: { if !$0 { pendingLeaveTeam = nil } }
            ),
            presenting: pendingLeaveTeam
        ) { team in
            Button(LocalizedStringKey("cancel"), role: .cancel) {
                pendingLeaveTeam = nil
            }
            Button(LocalizedStringKey("teams_leave_confirm_action"), role: .destructive) {
                guard let membership = team.membership else {
                    pendingLeaveTeam = nil
                    return
                }
                pendingLeaveTeam = nil
                Task {
                    await leaveTeam(membership: membership)
                }
            }
        } message: { team in
            Text(String(format: NSLocalizedString("teams_leave_confirm_message", comment: ""), team.name))
        }
    }
    func loadTeams() async {
        _ = await MainActor.run { isLoading = true }
        defer { Task { _ = await MainActor.run { isLoading = false } } }

        let memberships = await fetchMemberships()
        let joinRequests = await fetchJoinRequests()

        let actualJoinedIds = Set(memberships.map(\.teamId))

        let (_, effectiveJoinedTeamIds, _, currentPendingJoin) = await MainActor.run {
            recentlyLeftTeamIds.formIntersection(actualJoinedIds)
            let effective = memberships.filter { !recentlyLeftTeamIds.contains($0.teamId) }
            let joinedIds = effective.map(\.teamId)
            let pending = Set(joinRequests.map(\.teamId)).subtracting(recentlyLeftTeamIds)
            return (effective, joinedIds, recentlyLeftTeamIds, pending)
        }

        let exploreTeamsData = await fetchAvailableTeams(excludedTeamIds: effectiveJoinedTeamIds)

        var summaries: [TeamSummary] = []
        if !effectiveJoinedTeamIds.isEmpty {
            let teamsData = await fetchTeams(teamIds: effectiveJoinedTeamIds)
            summaries = await withTaskGroup(of: TeamSummary?.self) { group in
                for team in teamsData {
                    let membership = memberships.first(where: { $0.teamId == team.id })
                    let isLeader = membership?.isLeader ?? false

                    group.addTask {
                        let memberCount = await self.fetchMemberCount(teamId: team.id)
                        return TeamSummary(
                            id: team.id,
                            name: team.name,
                            memberCount: memberCount,
                            isLeader: isLeader,
                            membership: membership,
                            description: team.description,
                            coverFileName: team.coverFileName,
                            isPublic: team.isPublic,
                            teamType: team.teamType,
                            teamPlanetCode: team.teamPlanetCode ?? team.planetCode
                        )
                    }
                }

                var results: [TeamSummary] = []
                for await summary in group {
                    if let summary = summary {
                        results.append(summary)
                    }
                }
                return results
            }
        }

        let sortedSummaries = summaries.sorted { $0.name.localizedCaseInsensitiveCompare($1.name) == .orderedAscending }
        let sortedExploreTeams = exploreTeamsData
            .sorted { $0.name.localizedCaseInsensitiveCompare($1.name) == .orderedAscending }

        _ = await MainActor.run {
            self.teams = sortedSummaries
            self.pendingJoinTeamIds = currentPendingJoin.union(self.pendingJoinTeamIds.subtracting(actualJoinedIds))
            self.availableTeams = sortedExploreTeams
        }
    }
    func fetchMemberships() async -> [TeamMembership] {
        let payload = TeamsMembershipsQuery(
            selector: TeamsMembershipsQuery.Selector(
                userId: "org.couchdb.user:\(username)",
                teamType: nil,
                docType: "membership",
                status: TeamsMembershipsQuery.Selector.Status(
                    or: [
                        ["$exists": .bool(false)],
                        ["$ne": .string("archived")]
                    ]
                )
            )
        )
        let response: TeamsMembershipsResponse? = await performTeamsRequest(body: payload)
        return response?.docs ?? []
    }
    func fetchTeams(teamIds: [String]) async -> [TeamDetails] {
        let payload = TeamsDetailsQuery(
            selector: TeamsDetailsQuery.Selector(
                status: "active",
                type: "team",
                teamType: nil,
                id: TeamsDetailsQuery.Selector.TeamIds(in: teamIds)
            )
        )
        let response: TeamsDetailsResponse? = await performTeamsRequest(body: payload)
        return response?.docs ?? []
    }
    func fetchMemberCount(teamId: String) async -> Int {
        let payload = TeamMembersCountQuery(
            selector: TeamMembersCountQuery.Selector(
                teamId: teamId,
                docType: "membership",
                status: TeamMembersCountQuery.Selector.Status(
                    or: [
                        ["$exists": .bool(false)],
                        ["$ne": .string("archived")]
                    ]
                )
            ),
            fields: ["_id"]
        )
        let response: TeamMembersCountResponse? = await performTeamsRequest(body: payload)
        return response?.docs.count ?? 0
    }
    func fetchAvailableTeams(excludedTeamIds: [String], skip: Int = 0, limit: Int = 25) async -> [AvailableTeamSummary] {
        let payload = TeamsExploreQuery(
            selector: TeamsExploreQuery.Selector(
                id: TeamsExploreQuery.Selector.ExcludedIds(nin: excludedTeamIds),
                status: "active",
                type: "team",
                teamType: nil
            ),
            limit: limit,
            skip: skip
        )
        let response: TeamsExploreResponse? = await performTeamsRequest(body: payload)
        let docs = response?.docs ?? []
        return docs.map {
            AvailableTeamSummary(
                id: $0.id, name: $0.name,
                teamType: $0.teamType, teamPlanetCode: $0.teamPlanetCode ?? $0.planetCode,
                description: $0.description, coverFileName: $0.coverFileName, isPublic: $0.isPublic
            )
        }
    }
    func fetchJoinRequests() async -> [TeamJoinRequest] {
        let payload = TeamsJoinRequestsQuery(
            selector: TeamsJoinRequestsQuery.Selector(
                docType: "request",
                teamType: nil,
                userId: "org.couchdb.user:\(username)"
            )
        )
        let response: TeamsJoinRequestsResponse? = await performTeamsRequest(body: payload)
        return response?.docs ?? []
    }
    func performTeamsRequest<T: Encodable, U: Decodable>(body: T) async -> U? {
        let baseHost = serverHost.hasSuffix("/") ? serverHost : "\(serverHost)/"
        guard let url = URL(string: "\(baseHost)db/teams/_find") else { return nil }
        guard let bodyData = try? JSONEncoder().encode(body) else { return nil }

        var request = URLRequest(url: url)
        request.httpMethod = "POST"
        request.setValue("application/json", forHTTPHeaderField: "Content-Type")
        if !authSessionCookie.isEmpty {
            request.setValue("AuthSession=\(authSessionCookie)", forHTTPHeaderField: "Cookie")
        }
        if !rememberedUsername.isEmpty, !rememberedPassword.isEmpty {
            let credentials = "\(rememberedUsername):\(rememberedPassword)"
            if let encoded = credentials.data(using: .utf8)?.base64EncodedString() {
                request.setValue("Basic \(encoded)", forHTTPHeaderField: "Authorization")
            }
        }
        request.httpBody = bodyData

        do {
            let (data, response) = try await URLSession.shared.data(for: request)
            guard let httpResponse = response as? HTTPURLResponse,
                  (200...299).contains(httpResponse.statusCode) else {
                return nil
            }
            return try JSONDecoder().decode(U.self, from: data)
        } catch {
            return nil
        }
    }
    func requestTeamMembership(team: AvailableTeamSummary) async {
        guard !isJoinPending(for: team.id) else { return }

        let payload = JoinTeamRequest(
            docType: "request",
            teamId: team.id,
            teamType: team.teamType.flatMap { $0.isEmpty ? nil : $0 } ?? "local",
            teamPlanetCode: team.teamPlanetCode.flatMap { $0.isEmpty ? nil : $0 } ?? userPlanetCode,
            userId: "org.couchdb.user:\(username)",
            userPlanetCode: userPlanetCode,
            createdDate: Int64(Date().timeIntervalSince1970 * 1000)
        )

        let baseHost = serverHost.hasSuffix("/") ? serverHost : "\(serverHost)/"
        guard let url = URL(string: "\(baseHost)db/teams") else { return }
        guard let bodyData = try? JSONEncoder().encode(payload) else { return }

        var request = URLRequest(url: url)
        request.httpMethod = "POST"
        request.setValue("application/json", forHTTPHeaderField: "Content-Type")
        if !authSessionCookie.isEmpty {
            request.setValue("AuthSession=\(authSessionCookie)", forHTTPHeaderField: "Cookie")
        }
        if !rememberedUsername.isEmpty, !rememberedPassword.isEmpty {
            let credentials = "\(rememberedUsername):\(rememberedPassword)"
            if let encoded = credentials.data(using: .utf8)?.base64EncodedString() {
                request.setValue("Basic \(encoded)", forHTTPHeaderField: "Authorization")
            }
        }
        request.httpBody = bodyData

        _ = await MainActor.run {
            pendingJoinTeamIds.insert(team.id)
        }

        do {
            let (_, response) = try await URLSession.shared.data(for: request)

            guard let httpResponse = response as? HTTPURLResponse,
                  (200...299).contains(httpResponse.statusCode) else {
                _ = await MainActor.run {
                    pendingJoinTeamIds.remove(team.id)
                }
                return
            }
            _ = await MainActor.run {
                recentlyLeftTeamIds.remove(team.id)
            }
            if payload.teamType == "sync" {
                // Best effort, like Planet: the request is saved even if the image copy fails.
                _ = try? await manageClient.replicateProfileImage()
            }
            await loadTeams()
        } catch {
            _ = await MainActor.run {
                pendingJoinTeamIds.remove(team.id)
            }
            return
        }
    }
    func leaveTeam(membership: TeamMembership) async {
        guard let membershipId = membership.id,
              let membershipRev = membership.rev else { return }
        let payload = TeamLeaveRequest(id: membershipId, rev: membershipRev, deleted: true)
        let baseHost = serverHost.hasSuffix("/") ? serverHost : "\(serverHost)/"
        guard let url = URL(string: "\(baseHost)db/teams") else { return }
        guard let bodyData = try? JSONEncoder().encode(payload) else { return }

        var request = URLRequest(url: url)
        request.httpMethod = "POST"
        request.setValue("application/json", forHTTPHeaderField: "Content-Type")
        if !authSessionCookie.isEmpty {
            request.setValue("AuthSession=\(authSessionCookie)", forHTTPHeaderField: "Cookie")
        }
        if !rememberedUsername.isEmpty, !rememberedPassword.isEmpty {
            let credentials = "\(rememberedUsername):\(rememberedPassword)"
            if let encoded = credentials.data(using: .utf8)?.base64EncodedString() {
                request.setValue("Basic \(encoded)", forHTTPHeaderField: "Authorization")
            }
        }
        request.httpBody = bodyData

        do {
            let (_, response) = try await URLSession.shared.data(for: request)
            guard let httpResponse = response as? HTTPURLResponse,
                  (200...299).contains(httpResponse.statusCode) else {
                return
            }
            let teamId = membership.teamId
            _ = await MainActor.run {
                recentlyLeftTeamIds.insert(teamId)
                if selectedTeamId == teamId {
                    selectedTeamId = ""
                    selectedTeamName = ""
                }
                onBack()
            }
        } catch {
            return
        }
    }
    func isJoinPending(for teamId: String) -> Bool {
        pendingJoinTeamIds.contains(teamId) && !recentlyLeftTeamIds.contains(teamId)
    }
}
