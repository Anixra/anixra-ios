import AVFoundation
import Foundation

/// The transport half of downloads: starts one `AVAssetDownloadTask` at a time
/// and reports back. Keeping it behind a protocol lets the queue, the index and
/// the state machine be tested without a network or a system session.
@MainActor
protocol OfflineDownloadTransport: AnyObject, Sendable {
    var onProgress: ((OfflineEpisodeKey, Double) -> Void)? { get set }
    var onFinish: ((OfflineEpisodeKey, URL) -> Void)? { get set }
    var onFailure: ((OfflineEpisodeKey, String) -> Void)? { get set }

    func start(key: OfflineEpisodeKey, url: URL, headers: [String: String], title: String)
    func cancel(key: OfflineEpisodeKey)
}

/// Downloads HLS through `AVAssetDownloadURLSession`: the system fetches the
/// whole presentation (all segments of the chosen variant) and hands back a
/// package AVPlayer plays with no network.
@MainActor
final class AssetDownloadTransport: NSObject, OfflineDownloadTransport {
    var onProgress: ((OfflineEpisodeKey, Double) -> Void)?
    var onFinish: ((OfflineEpisodeKey, URL) -> Void)?
    var onFailure: ((OfflineEpisodeKey, String) -> Void)?

    private var session: AVAssetDownloadURLSession?
    private var tasks: [Int: OfflineEpisodeKey] = [:]
    private var activeTask: AVAssetDownloadTask?
    private var activeKey: OfflineEpisodeKey?

    func start(key: OfflineEpisodeKey, url: URL, headers: [String: String], title: String) {
        let session = self.session ?? makeSession()
        // Same header key the player uses, so a provider that needs a Referer
        // or a User-Agent downloads exactly like it streams.
        var options: [String: Any] = headers.isEmpty
            ? [:]
            : ["AVURLAssetHTTPHeaderFieldsKey": headers]
        if UserDefaults.standard.bool(forKey: "downloads.wifiOnly.v1") {
            options[AVURLAssetAllowsCellularAccessKey] = false
        }
        let asset = AVURLAsset(url: url, options: options)
        guard let task = session.makeAssetDownloadTask(
            asset: asset,
            assetTitle: title,
            assetArtworkData: nil,
            options: nil
        ) else {
            onFailure?(key, "Система не смогла создать задачу загрузки.")
            return
        }
        activeKey = key
        activeTask = task
        tasks[task.taskIdentifier] = key
        task.resume()
    }

    func cancel(key: OfflineEpisodeKey) {
        guard activeKey == key else { return }
        activeTask?.cancel()
    }

    private func makeSession() -> AVAssetDownloadURLSession {
        if let session { return session }
        let configuration = URLSessionConfiguration.background(withIdentifier: "app.anixra.downloads")
        configuration.isDiscretionary = false
        configuration.sessionSendsLaunchEvents = true
        let created = AVAssetDownloadURLSession(
            configuration: configuration,
            assetDownloadDelegate: self,
            delegateQueue: .main
        )
        session = created
        return created
    }
}

// MARK: - AVAssetDownloadDelegate

extension AssetDownloadTransport: AVAssetDownloadDelegate {
    // AVFoundation delivers these on the delegate queue (main here) but
    // declares the requirements as nonisolated; `assumeIsolated` states that
    // fact instead of hopping with a non-Sendable task.
    nonisolated func urlSession(
        _ session: URLSession,
        assetDownloadTask: AVAssetDownloadTask,
        didLoad timeRange: CMTimeRange,
        totalTimeRangesLoaded loadedTimeRanges: [NSValue],
        timeRangeExpectedToLoad: CMTimeRange
    ) {
        let loaded = loadedTimeRanges.reduce(0.0) { $0 + $1.timeRangeValue.duration.seconds }
        let expected = timeRangeExpectedToLoad.duration.seconds
        let progress = expected > 0 ? loaded / expected : 0
        let identifier = assetDownloadTask.taskIdentifier
        MainActor.assumeIsolated {
            guard let key = tasks[identifier] else { return }
            onProgress?(key, progress)
        }
    }

    nonisolated func urlSession(
        _ session: URLSession,
        assetDownloadTask: AVAssetDownloadTask,
        didFinishDownloadingTo location: URL
    ) {
        let identifier = assetDownloadTask.taskIdentifier
        MainActor.assumeIsolated {
            guard let key = tasks.removeValue(forKey: identifier) else { return }
            if activeKey == key {
                activeKey = nil
                activeTask = nil
            }
            onFinish?(key, location)
        }
    }

    nonisolated func urlSession(
        _ session: URLSession,
        task: URLSessionTask,
        didCompleteWithError error: Error?
    ) {
        guard let error else { return }
        let identifier = task.taskIdentifier
        let message = error.localizedDescription
        MainActor.assumeIsolated {
            guard let key = tasks.removeValue(forKey: identifier) else { return }
            if activeKey == key {
                activeKey = nil
                activeTask = nil
            }
            onFailure?(key, message)
        }
    }
}
