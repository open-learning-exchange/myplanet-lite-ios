import SwiftUI
import UIKit
import PhotosUI
import Network
import Combine

struct TeamsExploreResponse: Decodable {
    let docs: [TeamDetails]
}
