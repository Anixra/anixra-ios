import Foundation

/// Turns one episode into a downloadable HLS stream.
///
/// The download variant of `episode/target` is the server's own gate: it
/// answers code 2 when the account may not download and code 3 when the
/// provider may not be downloaded. Resolving the stream here means the
/// downloads screen never shows a row that was never allowed in the first
/// place.
protocol OfflineDownloadResolving: Sendable {
    func downloadableStream(releaseId: Int, sourceId: Int, position: Int) async throws -> VideoStream
}

struct OfflineDownloadResolver: OfflineDownloadResolving {
    static let requestTimeout: Double = 30

    private let api: any EpisodeDownloadAPI
    private let extractor: any StreamResolving
    private let preferredQuality: @MainActor @Sendable () -> String?

    init(
        api: any EpisodeDownloadAPI,
        extractor: any StreamResolving = VideoExtractorResolver(),
        preferredQuality: @escaping @MainActor @Sendable () -> String? = { nil }
    ) {
        self.api = api
        self.extractor = extractor
        self.preferredQuality = preferredQuality
    }

    func downloadableStream(releaseId: Int, sourceId: Int, position: Int) async throws -> VideoStream {
        let api = self.api
        let target = try await withTimeout(seconds: Self.requestTimeout) {
            try await api.episodeDownloadTarget(
                releaseId: releaseId,
                sourceId: sourceId,
                position: position
            )
        }
        switch target.code {
        case 0:
            break
        case EpisodeTargetResponse.downloadRestrictedCode:
            throw OfflineDownloadError.restrictedAccount
        case EpisodeTargetResponse.downloadSourceRestrictedCode:
            throw OfflineDownloadError.restrictedSource
        default:
            throw OfflineDownloadError.unavailable(code: target.code)
        }
        guard let episode = target.episode,
              let url = URL(string: episode.url),
              let scheme = url.scheme?.lowercased(),
              scheme == "http" || scheme == "https" else {
            throw OfflineDownloadError.noStreams
        }

        let extractor = self.extractor
        let streams = try await withTimeout(seconds: Self.requestTimeout) {
            try await extractor.streams(for: url)
        }
        let quality = await preferredQuality()
        if let best = Self.pickBestHLSStream(from: streams, preferredQuality: quality) {
            return best
        }
        if streams.contains(where: { $0.kind == .mp4 }) {
            throw OfflineDownloadError.progressiveNotSupported
        }
        throw OfflineDownloadError.noStreams
    }

    /// Picks an HLS stream matching the user's preferred download quality:
    /// exact height match -> highest height <= target -> lowest height > target -> highest available.
    static func pickBestHLSStream(from streams: [VideoStream], preferredQuality: String?) -> VideoStream? {
        let hls = streams.filter { $0.kind == .hls }
        guard !hls.isEmpty else { return nil }
        guard let preferredQuality,
              let targetHeight = Int(preferredQuality.filter(\.isNumber)),
              targetHeight > 0 else {
            return hls.max { $0.height < $1.height }
        }
        if let exact = hls.first(where: { $0.height == targetHeight }) {
            return exact
        }
        if let lower = hls.filter({ $0.height > 0 && $0.height < targetHeight }).max(by: { $0.height < $1.height }) {
            return lower
        }
        return hls.min { $0.height < $1.height }
    }
}
