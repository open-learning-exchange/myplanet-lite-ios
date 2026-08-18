import SwiftUI
import UIKit
import PhotosUI
import Network
import Combine

struct CustomServer: Identifiable, Codable {
    let id: UUID
    let flag: String
    let name: String
    let host: String

    init(id: UUID = UUID(), flag: String, name: String, host: String) {
        self.id = id
        self.flag = flag
        self.name = name
        self.host = host
    }
}
