import SwiftUI
import UIKit
import PhotosUI
import Network
import Combine

struct ServerOption: Identifiable {
    let host: String
    let displayName: String
    let flag: String?

    var id: String { host }

    static let defaultServers: [ServerOption] = [
        ServerOption(
            host: "http://10.82.1.30/",
            displayName: "Xela",
            flag: "🇬🇹"
        ),
        ServerOption(
            host: "https://planet.gt/",
            displayName: "Guatemala",
            flag: "🇬🇹"
        ),
        ServerOption(
            host: "https://sanpablo.planet.gt/",
            displayName: "San Pablo",
            flag: "🇬🇹"
        ),
        ServerOption(
            host: "https://planet.somalia.ole.org",
            displayName: "Somalia",
            flag: "🇸🇴"
        ),
        ServerOption(
            host: "https://planet.learning.ole.org/",
            displayName: "Learning",
            flag: "🇺🇸"
        ),
        ServerOption(
            host: "https://planet.earth.ole.org/",
            displayName: "Earth",
            flag: "🇺🇸"
        ),
        ServerOption(
            host: "https://planet.vi.ole.org/",
            displayName: "VI",
            flag: "🇺🇸"
        ),
        ServerOption(
            host: "https://planet.uriur.ole.org/",
            displayName: "Uriur",
            flag: "🇰🇪"
        )
    ]

    static let addServerHost = "add_server"
    static let clearServersHost = "clear_servers"
    static let guatemala = ServerOption(
        host: "https://planet.gt/",
        displayName: "Guatemala",
        flag: "🇬🇹"
    )
}
