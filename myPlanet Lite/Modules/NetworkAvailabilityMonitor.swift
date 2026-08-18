import SwiftUI
import UIKit
import PhotosUI
import Network
import Combine

final class NetworkAvailabilityMonitor: ObservableObject {
    @Published private(set) var isOffline = false
    private let monitor = NWPathMonitor()
    private let queue = DispatchQueue(label: "org.ole.myplanet.network-monitor")

    init() {
        monitor.pathUpdateHandler = { [weak self] path in
            DispatchQueue.main.async {
                self?.isOffline = path.status != .satisfied
            }
        }
        monitor.start(queue: queue)
    }

    deinit {
        monitor.cancel()
    }

    func refresh() {
        isOffline = monitor.currentPath.status != .satisfied
    }
}
