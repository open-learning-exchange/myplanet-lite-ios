import SwiftUI
import UIKit
import PhotosUI
import Network
import Combine

struct TeamDetails: Decodable {
    let id: String
    let name: String
    let teamType: String?
    let teamPlanetCode: String?
    let planetCode: String?
    let description: String?
    let coverFileName: String?
    let isPublic: Bool

    enum CodingKeys: String, CodingKey {
        case id = "_id"
        case name
        case teamType, teamPlanetCode, planetCode, description, coverFileName
        case isPublic = "public"
    }

    init(from decoder: Decoder) throws {
        let box = try decoder.container(keyedBy: CodingKeys.self)
        id = try box.decode(String.self, forKey: .id)
        name = (try? box.decode(String.self, forKey: .name)) ?? ""
        teamType = try? box.decodeIfPresent(String.self, forKey: .teamType)
        teamPlanetCode = try? box.decodeIfPresent(String.self, forKey: .teamPlanetCode)
        planetCode = try? box.decodeIfPresent(String.self, forKey: .planetCode)
        description = try? box.decodeIfPresent(String.self, forKey: .description)
        coverFileName = try? box.decodeIfPresent(String.self, forKey: .coverFileName)
        isPublic = (try? box.decodeIfPresent(Bool.self, forKey: .isPublic)) ?? false
    }
}
