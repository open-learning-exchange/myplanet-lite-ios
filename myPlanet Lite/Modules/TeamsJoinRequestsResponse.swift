import SwiftUI
import UIKit
import PhotosUI
import Network
import Combine

struct TeamsJoinRequestsResponse: Decodable {
    let docs: [TeamJoinRequest]
}
