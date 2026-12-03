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

    init(api: any EpisodeDownloadAPI, extractor: any StreamResolving = VideoExtractorResolver()) {
        self.api = api
        self.extractor = extractor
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
        // `AVAssetDownloadTask` downloads an HLS presentation, so HLS wins
        // even when an MP4 of the same height exists; the highest height is
        // the best copy to keep on a phone.
        let best = streams
            .filter { $0.kind == .hls }
            .max { $0.height < $1.height }
        if let best { return best }
        if streams.contains(where: { $0.kind == .mp4 }) {
            throw OfflineDownloadError.progressiveNotSupported
        }
        throw OfflineDownloadError.noStreams
    }
}
