import Foundation

@MainActor
enum SessionCredentials {
    private(set) static var username = ""
    private(set) static var password = ""

    static func set(username: String, password: String) {
        self.username = username
        self.password = password
    }

    static func clear() {
        username = ""
        password = ""
    }

    static func clearAuthCookies(in storage: HTTPCookieStorage = .shared) {
        storage.cookies?
            .filter { $0.name == "AuthSession" }
            .forEach(storage.deleteCookie)
    }
}
