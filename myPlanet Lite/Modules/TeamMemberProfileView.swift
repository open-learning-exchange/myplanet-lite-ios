import SwiftUI

struct TeamMemberProfileView: View {
    let member: TeamMemberItem
    let client: TeamMembersClient
    @Environment(\.dismiss) private var dismiss
    @State private var profile: TeamUserDocument?
    @State private var isLoading = true

    var body: some View {
        NavigationStack {
            ScrollView {
                VStack(spacing: 18) {
                    TeamMemberAvatarView(
                        username: member.username,
                        hasAvatar: (profile ?? member.profile)?.hasAvatar == true,
                        client: client
                    )
                    .frame(width: 96, height: 96)
                    Text((profile ?? member.profile)?.fullName ?? member.fullName)
                        .font(.title2.bold())
                    Text("@\(member.username)").foregroundColor(.secondary)
                    Label(member.isLeader ? "team_members_leader" : "team_members_member", systemImage: "person.badge.shield.checkmark")
                    Divider()
                    if let value = profile ?? member.profile {
                        field("team_members_email", value.email)
                        field("team_members_phone", value.phoneNumber)
                        field("team_members_language", value.language)
                        field("team_members_level", value.level)
                        field("team_members_gender", value.gender)
                        field("team_members_birth_date", value.birthDate)
                    } else if isLoading {
                        ProgressView()
                    }
                }
                .padding(24)
            }
            .navigationTitle("team_members_profile")
            .toolbar { ToolbarItem(placement: .cancellationAction) { Button("close") { dismiss() } } }
            .task {
                profile = (try? await client.fetchProfile(username: member.username)) ?? member.profile
                isLoading = false
            }
        }
    }

    private func field(_ title: LocalizedStringKey, _ value: String?) -> some View {
        HStack(alignment: .top) {
            Text(title).fontWeight(.semibold)
            Spacer()
            Text(value?.isEmpty == false ? value! : String(localized: "team_members_unavailable"))
                .foregroundColor(.secondary).multilineTextAlignment(.trailing)
        }
    }
}
