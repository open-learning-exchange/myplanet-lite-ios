import SwiftUI
import UIKit
import PhotosUI
import Network
import Combine

struct TeamMembersCountQuery: Encodable {
    let selector: Selector
    let fields: [String]

    struct Selector: Encodable {
        let teamId: String
        let docType: String
        let status: Status

        struct Status: Encodable {
            let or: [[String: EncodableValue]]

            enum CodingKeys: String, CodingKey {
                case or = "$or"
            }
        }
    }
}
