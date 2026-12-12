import SwiftUI
import UIKit
import PhotosUI
import Network
import Combine

struct JoinTeamRequest: Encodable {
    let docType: String
    let teamId: String
    let teamType: String
    let teamPlanetCode: String
    let userId: String
    let userPlanetCode: String
    let createdDate: Int64
}
