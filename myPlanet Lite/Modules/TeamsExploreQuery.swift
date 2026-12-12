import SwiftUI
import UIKit
import PhotosUI
import Network
import Combine

struct TeamsExploreQuery: Encodable {
    let selector: Selector
    let limit: Int
    let skip: Int

    struct Selector: Encodable {
        let id: ExcludedIds
        let status: String
        let type: String
        let teamType: String?

        struct ExcludedIds: Encodable {
            let nin: [String]

            enum CodingKeys: String, CodingKey {
                case nin = "$nin"
            }
        }

        enum CodingKeys: String, CodingKey {
            case id = "_id"
            case status
            case type
            case teamType
        }
    }
}
