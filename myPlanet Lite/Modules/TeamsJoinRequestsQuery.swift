import SwiftUI
import UIKit
import PhotosUI
import Network
import Combine

struct TeamsJoinRequestsQuery: Encodable {
    let selector: Selector

    struct Selector: Encodable {
        let docType: String
        let teamType: String?
        let userId: String
    }
}
