import SwiftUI
import UIKit
import PhotosUI
import Network
import Combine

extension TeamsDashboardView {
    /// The signed-in user's credentials; "remember me" may be off, so the stored ones can be empty.
    var authUsername: String { username.isEmpty ? rememberedUsername : username }
    var authPassword: String { sessionPassword.isEmpty ? rememberedPassword : sessionPassword }

    var manageClient: TeamsManageClient {
        TeamsManageClient(
            baseURL: serverHost, username: authUsername,
            password: authPassword, sessionCookie: authSessionCookie
        )
    }

    /// Planet's community id, used to remove the team's link from the community page.
    var communityId: String? {
        planetCode.isEmpty || planetParentCode.isEmpty ? nil : "\(planetCode)@\(planetParentCode)"
    }

    func teamAvatar(for team: TeamSummary) -> some View {
        TeamCoverAvatar(teamId: team.id, name: team.name, coverFileName: team.coverFileName, client: manageClient)
    }

    func teamAvatar(for team: AvailableTeamSummary) -> some View {
        TeamCoverAvatar(teamId: team.id, name: team.name, coverFileName: team.coverFileName, client: manageClient)
    }

    func editTarget(for team: TeamSummary) -> TeamEditTarget {
        TeamEditTarget(
            id: team.id, name: team.name, description: team.description ?? "",
            isPublic: team.isPublic, coverFileName: team.coverFileName
        )
    }

    func editTarget(for team: AvailableTeamSummary) -> TeamEditTarget {
        TeamEditTarget(
            id: team.id, name: team.name, description: team.description ?? "",
            isPublic: team.isPublic, coverFileName: team.coverFileName
        )
    }

    /// The leader edits and deletes the team; a super admin can delete any team, even one they do
    /// not belong to. Like Planet web, editing stays with the leader.
    @ViewBuilder
    func manageMenu(for target: TeamEditTarget, isLeader: Bool) -> some View {
        let canEdit = isLeader
        let canDelete = isLeader || isCurrentUserAdmin
        if canEdit || canDelete {
            Menu {
                if canEdit {
                    Button { editingTeam = target } label: {
                        Label { Text(LocalizedStringKey("teams_manage_edit")) } icon: { Image("ic_dashboard_edit_24") }
                    }
                }
                if canDelete {
                    Button(role: .destructive) { pendingDeleteTeam = target } label: {
                        Label { Text(LocalizedStringKey("teams_manage_delete")) } icon: { Image("ic_dashboard_delete_24") }
                    }
                }
            } label: {
                Image(systemName: "ellipsis")
                    .foregroundColor(.gray)
                    .frame(width: 24, height: 24)
                    .contentShape(Rectangle())
            }
            .accessibilityLabel(Text(LocalizedStringKey("teams_manage_actions")))
        }
    }

    func refreshAdminRights() async {
        let isAdmin = await manageClient.hasAdminRights()
        await MainActor.run { isCurrentUserAdmin = isAdmin }
    }

    func deleteTeam(_ target: TeamEditTarget) async {
        _ = await MainActor.run { isLoading = true }
        do {
            try await manageClient.archiveTeam(id: target.id, communityId: communityId)
            await MainActor.run {
                if selectedTeamId == target.id {
                    selectedTeamId = ""
                    selectedTeamName = ""
                }
                manageMessageKey = "teams_delete_success"
            }
            await loadTeams()
        } catch {
            await MainActor.run {
                isLoading = false
                manageMessageKey = "teams_delete_error"
            }
        }
    }

    func teamSaved(teamId: String, name: String) {
        if selectedTeamId == teamId { selectedTeamName = name }
        Task { await loadTeams() }
    }
}
