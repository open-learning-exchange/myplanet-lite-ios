import SwiftUI
import UIKit
import PhotosUI
import Network
import Combine

struct TeamMembersCountResponse: Decodable {
    let docs: [TeamMembersCountDoc]
}
