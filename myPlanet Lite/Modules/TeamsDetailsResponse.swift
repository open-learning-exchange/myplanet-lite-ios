import SwiftUI
import UIKit
import PhotosUI
import Network
import Combine

struct TeamsDetailsResponse: Decodable {
    let docs: [TeamDetails]
}
