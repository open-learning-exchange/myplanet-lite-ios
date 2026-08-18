import SwiftUI
import UIKit
import PhotosUI
import Network
import Combine

struct UserProfile: Decodable {
    let attachments: Attachments?
    let name: String?
    let firstName: String?
    let middleName: String?
    let lastName: String?

    var preferredAvatarAttachment: AvatarAttachment? {
        if let img = attachments?.img {
            return AvatarAttachment(name: "img", metadata: img)
        }
        if let imgUnderscore = attachments?.imgUnderscore {
            return AvatarAttachment(name: "img_", metadata: imgUnderscore)
        }
        return nil
    }

    struct Attachment: Decodable {
        let digest: String?
        let revpos: Int?
        let contentType: String?

        private enum CodingKeys: String, CodingKey {
            case digest
            case revpos
            case contentType = "content_type"
        }
    }

    struct Attachments: Decodable {
        let img: Attachment?
        let imgUnderscore: Attachment?

        private enum CodingKeys: String, CodingKey {
            case img
            case imgUnderscore = "img_"
        }
    }

    struct AvatarAttachment {
        let name: String
        let metadata: Attachment

        var cacheVersion: String {
            "\(name)|\(metadata.revpos ?? 0)|\(metadata.digest ?? "")"
        }
    }

    private enum CodingKeys: String, CodingKey {
        case attachments = "_attachments"
        case name
        case firstName
        case middleName
        case lastName
    }
}
