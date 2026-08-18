import SwiftUI
import UIKit
import PhotosUI
import Network
import Combine

extension TeamsDashboardView {
    func teamAvatar(for team: TeamSummary) -> some View {
        let initials = team.name
            .split(separator: " ")
            .prefix(2)
            .compactMap { $0.first }
            .map { String($0).uppercased() }
            .joined()
        return ZStack {
            Circle()
                .fill(Color("button_primary"))
                .frame(width: 44, height: 44)
            Text(initials.isEmpty ? "?" : initials)
                .font(.subheadline)
                .fontWeight(.semibold)
                .foregroundColor(.white)
        }
    }
    func teamAvatar(for team: AvailableTeamSummary) -> some View {
        let initials = team.name
            .split(separator: " ")
            .prefix(2)
            .compactMap { $0.first }
            .map { String($0).uppercased() }
            .joined()
        return ZStack {
            Circle()
                .fill(Color("button_primary"))
                .frame(width: 44, height: 44)
            Text(initials.isEmpty ? "?" : initials)
                .font(.subheadline)
                .fontWeight(.semibold)
                .foregroundColor(.white)
        }
    }
}
