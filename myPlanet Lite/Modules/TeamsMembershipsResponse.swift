import SwiftUI
import UIKit
import PhotosUI
import Network
import Combine

struct TeamsMembershipsResponse: Decodable {
    let docs: [TeamMembership]
}
