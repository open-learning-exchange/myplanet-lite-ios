import SwiftUI
import UIKit
import PhotosUI
import Network
import Combine

struct TeamsMembershipsQuery: Encodable {
    let selector: Selector

    struct Selector: Encodable {
        let userId: String
        let teamType: String?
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
