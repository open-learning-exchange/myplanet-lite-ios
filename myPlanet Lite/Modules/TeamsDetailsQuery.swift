import SwiftUI
import UIKit
import PhotosUI
import Network
import Combine

struct TeamsDetailsQuery: Encodable {
    let selector: Selector

    struct Selector: Encodable {
        let status: String
        let type: String
        let teamType: String?
        let id: TeamIds

        struct TeamIds: Encodable {
            let `in`: [String]

            enum CodingKeys: String, CodingKey {
                case `in` = "$in"
            }
        }

        enum CodingKeys: String, CodingKey {
            case status
            case type
            case teamType
            case id = "_id"
        }
    }
}
