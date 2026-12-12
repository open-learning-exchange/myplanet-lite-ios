import SwiftUI

/// The three dashboards of myPlanet Lite for Android, chosen from the profile drawer.
enum DashboardMode: String {
    case learning
    case teams
    case enterprises

    /// The bottom navigation of each dashboard, in Android's order.
    var navItems: [DashboardNavItem] {
        switch self {
        case .learning: return [.home, .calendar, .courses, .resources]
        case .teams: return [.myTeams, .home, .calendar, .surveys, .members, .courses, .resources]
        case .enterprises: return [.enterprises, .home, .members, .tasks, .finance]
        }
    }
}

enum DashboardNavItem: String, CaseIterable, Identifiable {
    case myTeams
    case home
    case calendar
    case surveys
    case members
    case courses
    case resources
    case enterprises
    case tasks
    case finance

    var id: String { rawValue }

    /// Android's drawable names, converted to vector images in the asset catalog.
    var iconName: String {
        switch self {
        case .myTeams: return "ic_groups_24"
        case .home: return "ic_home_24"
        case .calendar: return "ic_calendar_24"
        case .surveys: return "ic_surveys_24"
        case .members: return "ic_team_members_24"
        case .courses: return "ic_courses_24"
        case .resources: return "ic_resources_24"
        case .enterprises: return "ic_enterprises_24"
        case .tasks: return "ic_course_step_survey_24"
        case .finance: return "ic_enterprise_finance_24"
        }
    }

    /// The name sent with feedback, like Android's section names.
    var feedbackScreen: String {
        switch self {
        case .myTeams: return "teams"
        default: return rawValue
        }
    }
}
