import SwiftUI
import UIKit
import PhotosUI
import Network
import Combine

struct TeamSummary: Identifiable {
    let id: String
    let name: String
    let memberCount: Int
    let isLeader: Bool
    let membership: TeamMembership?
    var description: String? = nil
    var coverFileName: String? = nil
    var isPublic = false
    var teamType: String? = nil
    var teamPlanetCode: String? = nil
}
