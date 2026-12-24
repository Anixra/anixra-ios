import Foundation
import Network
import Observation

/// Lightweight `NWPathMonitor` wrapper tracking whether the device currently has
/// network connectivity. Safe to instantiate with `startMonitoring: false` in
/// deterministic unit tests.
@Observable
@MainActor
final class NetworkMonitor {
    private(set) var isOnline: Bool = true
    var isOffline: Bool { !isOnline }

    @ObservationIgnored private let monitor: NWPathMonitor?
    @ObservationIgnored private let queue = DispatchQueue(label: "app.anixra.network-monitor", qos: .utility)

    init(startMonitoring: Bool = true) {
        guard startMonitoring else {
            self.monitor = nil
            return
        }
        let pathMonitor = NWPathMonitor()
        self.monitor = pathMonitor
        pathMonitor.pathUpdateHandler = { [weak self] path in
            let satisfied = (path.status == .satisfied)
            Task { @MainActor [weak self] in
                guard let self, self.isOnline != satisfied else { return }
                self.isOnline = satisfied
            }
        }
        pathMonitor.start(queue: queue)
    }

    func setOnlineForTesting(_ online: Bool) {
        isOnline = online
    }

    deinit {
        monitor?.cancel()
    }
}
