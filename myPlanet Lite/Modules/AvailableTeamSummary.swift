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
}
