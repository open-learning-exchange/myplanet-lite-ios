import SwiftUI
import UIKit
import PhotosUI
import Network
import Combine

struct RegistrationPayload: Codable {
    let name: String
    let firstName: String
    let lastName: String
    let middleName: String
    let password: String
    let isUserAdmin: Bool
    let joinDate: Int64
    let email: String
    let planetCode: String
    let parentCode: String
    let language: String
    let level: String
    let phoneNumber: String
    let birthDate: String
    let gender: String
    let type: String
    let betaEnabled: Bool
    let androidId: String
    let uniqueAndroidId: String
    let customDeviceName: String
    let roles: [String]
    let app: String
}
