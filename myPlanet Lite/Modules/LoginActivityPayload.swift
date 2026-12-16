import SwiftUI
import UIKit
import PhotosUI
import Network
import Combine

struct LoginActivityPayload: Encodable {
    let user: String
    let type: String
    let loginTime: Int64
    let logoutTime: Int64
    let createdOn: String
    let parentCode: String
    let androidId: String
    let deviceName: String
    let customDeviceName: String
    var app = PlanetAppIdentity.appId
}
