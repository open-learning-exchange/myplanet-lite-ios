import SwiftUI
import UIKit
import PhotosUI
import Network
import Combine

struct TeamMembership: Decodable {
    let id: String?
    let rev: String?
    let teamId: String
    let role: String?
    let roles: [String]?
    let isLeaderFlag: Bool?

    enum CodingKeys: String, CodingKey {
        case id = "_id"
        case rev = "_rev"
        case teamId
        case role
        case roles
        case isLeaderFlag = "isLeader"
    }

    var isLeader: Bool {
        if let isLeaderFlag {
            return isLeaderFlag
        }
        let normalizedRoles = (roles ?? [])
            .map { $0.lowercased() }
        if normalizedRoles.contains("leader") || normalizedRoles.contains("teamleader") {
            return true
        }
        return role?.lowercased() == "leader" || role?.lowercased() == "teamleader"
    }
}
