import Foundation

/// Shared thread-safe `URLSession` provider reflecting the user's active proxy
/// configuration so video extractors and update checks obey proxy settings
/// without requiring every call site to hold an `AppSettingsStore` reference.
final class ProxySessionProvider: @unchecked Sendable {
    static let shared = ProxySessionProvider()

    private let lock = NSLock()
    private var currentSession: URLSession = .shared
    private var ownsSession = false

    private init() {}

    var session: URLSession {
        lock.lock()
        defer { lock.unlock() }
        return currentSession
    }

    func update(proxy: NetworkProxySettings, password: String?) {
        let newSession: URLSession
        let newOwns: Bool
        if proxy.isEnabled {
            newSession = URLSession(configuration: proxy.makeURLSessionConfiguration(password: password))
            newOwns = true
        } else {
            newSession = .shared
            newOwns = false
        }

        let oldOwned: URLSession?
        lock.lock()
        oldOwned = ownsSession ? currentSession : nil
        currentSession = newSession
        ownsSession = newOwns
        lock.unlock()

        oldOwned?.invalidateAndCancel()
    }
}
