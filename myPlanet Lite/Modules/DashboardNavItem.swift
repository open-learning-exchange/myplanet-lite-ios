import SwiftUI
import UIKit
import PhotosUI
import Network
import Combine

enum DashboardNavItem: String, CaseIterable, Identifiable {
    case voices
    case surveys
    case teams
    case courses
    case resources

    var id: String { rawValue }

    var iconName: String {
        switch self {
        case .voices:
            return "Icon_Voices"
        case .surveys:
            return "Icon_Surveys"
        case .teams:
            return "Icon_Teams"
        case .courses:
            return "Icon_Courses"
        case .resources:
            return "books.vertical"
        }
    }

    /// Resources has no image in the asset catalog yet, so it uses an SF Symbol.
    var usesSystemImage: Bool { self == .resources }
}
