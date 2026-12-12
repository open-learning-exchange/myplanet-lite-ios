import SwiftUI
import UIKit
import PhotosUI
import Network
import Combine

struct TeamsDashboardView: View {

    let serverHost: String
    let username: String
    let userPlanetCode: String
    let authSessionCookie: String
    var sessionPassword = ""
    let onBack: () -> Void
    @AppStorage("remembered_username") var rememberedUsername = ""
    @AppStorage("remembered_password") var rememberedPassword = ""
    @AppStorage("selected_team_id") var selectedTeamId = ""
    @AppStorage("selected_team_name") var selectedTeamName = ""
    @State var teams: [TeamSummary] = []
    @State var availableTeams: [AvailableTeamSummary] = []
    @State var pendingJoinTeamIds: Set<String> = []
    @State var recentlyLeftTeamIds: Set<String> = []
    @State var isLoading = true
    @State var hasStartedLoading = false
    @State var pendingLeaveTeam: TeamSummary?
    @AppStorage("planet_code") var planetCode = ""
    @AppStorage("planet_parent_code") var planetParentCode = ""
    @State var isCurrentUserAdmin = false
    @State var showCreateTeam = false
    @State var editingTeam: TeamEditTarget?
    @State var pendingDeleteTeam: TeamEditTarget?
    @State var manageMessageKey: String?
}
