import SwiftUI
import UIKit
import PhotosUI
import Network
import Combine

struct VoiceQueryResponse: Decodable {
    let docs: [VoiceDocument]

    struct VoiceDocument: Decodable {
        let id: String
        let rev: String?
        let message: String?
        let user: UserSummary?
        let time: Int64?
        let messageType: String?
        let replyTo: String?
        let docType: String?
        let createdOn: String?

        struct UserSummary: Decodable {
            let name: String?
            let userName: String?
            let firstName: String?
            let lastName: String?
        }

        private enum CodingKeys: String, CodingKey {
            case id = "_id"
            case rev = "_rev"
            case message
            case user
            case time
            case messageType
            case replyTo
            case docType
            case createdOn
        }
    }
}
