import SwiftUI
import UIKit
import PhotosUI
import Network
import Combine

extension ContentView {
    func sendLoginActivity(host: String, username: String) async {
        let baseHost = host.hasSuffix("/") ? host : "\(host)/"
        guard let url = URL(string: "\(baseHost)db/login_activities") else { return }

        let now = Int64(Date().timeIntervalSince1970 * 1000)
        let oneHourLater = now + (60 * 60 * 1000)
        let deviceId = UIDevice.current.identifierForVendor?.uuidString ?? UUID().uuidString

        let payload = LoginActivityPayload(
            user: username,
            type: "login",
            loginTime: now,
            logoutTime: oneHourLater,
            createdOn: planetCode,
            parentCode: planetParentCode,
            androidId: deviceId,
            deviceName: UIDevice.current.model,
            customDeviceName: UIDevice.current.name
        )

        guard let body = try? JSONEncoder().encode(payload) else { return }

        var request = URLRequest(url: url)
        request.httpMethod = "POST"
        request.setValue("application/json", forHTTPHeaderField: "Content-Type")
        if !authSessionCookie.isEmpty {
            request.setValue("AuthSession=\(authSessionCookie)", forHTTPHeaderField: "Cookie")
        }
        request.httpBody = body

        do {
            _ = try await URLSession.shared.data(for: request)
        } catch {
        }
    }
}
