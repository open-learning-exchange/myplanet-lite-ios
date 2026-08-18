import SwiftUI
import UIKit
import PhotosUI
import Network
import Combine

struct SurveyRespondentDraft: Codable {
    let gender: String?
    let birthYear: String
    let firstName: String
    let middleName: String
    let lastName: String
    let birthDate: Date?
    let email: String
    let phoneNumber: String
    let language: String
    let level: String
}
