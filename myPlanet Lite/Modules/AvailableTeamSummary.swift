import SwiftUI
import UIKit
import PhotosUI
import Network
import Combine

struct AvailableTeamSummary: Identifiable {
    let id: String
    let name: String
    var teamType: String? = nil
    var teamPlanetCode: String? = nil
    var description: String? = nil
    var coverFileName: String? = nil
    var isPublic = false
}
