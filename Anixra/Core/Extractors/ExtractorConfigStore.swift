import Foundation
import os

struct ExtractorRuntimeConfig: Sendable, Equatable {
    var kodikVideoLinksURL: String
    var iframeEmbedURL: String
    var sibnetUserAgent: String

    static let `default` = ExtractorRuntimeConfig(
        kodikVideoLinksURL: "https://kodikres.com/api/video-links",
        iframeEmbedURL: "https://anixmirai.com/iframe?url=",
        sibnetUserAgent: KodikExtractor.browserUserAgent
    )
}

/// Thread-safe runtime extractor settings fed by `GET /config/toggles`.
/// Extractors run on background tasks and read a point-in-time snapshot without
/// actor-hopping or blocking UI actors.
final class ExtractorConfigStore: @unchecked Sendable {
    static let shared = ExtractorConfigStore()

    private let lock = OSAllocatedUnfairLock<ExtractorRuntimeConfig>(initialState: .default)

    init(initial: ExtractorRuntimeConfig = .default) {
        lock.withLock { $0 = initial }
    }

    func snapshot() -> ExtractorRuntimeConfig {
        lock.withLock { $0 }
    }

    func update(from toggles: ConfigToggles) {
        lock.withLock { state in
            if let rawKodik = toggles.kodikVideoLinksUrl?.trimmingCharacters(in: .whitespacesAndNewlines),
               !rawKodik.isEmpty,
               rawKodik.contains("video-links"),
               let url = URL(string: rawKodik),
               let scheme = url.scheme?.lowercased(),
               scheme == "http" || scheme == "https" {
                state.kodikVideoLinksURL = rawKodik
            }
            if let rawEmbed = toggles.iframeEmbedUrl?.trimmingCharacters(in: .whitespacesAndNewlines),
               !rawEmbed.isEmpty,
               let url = URL(string: rawEmbed),
               let scheme = url.scheme?.lowercased(),
               scheme == "http" || scheme == "https" {
                state.iframeEmbedURL = rawEmbed
            }
            if toggles.sibnetRandUserAgent == true,
               let ua = toggles.sibnetUserAgent?.trimmingCharacters(in: .whitespacesAndNewlines),
               !ua.isEmpty {
                state.sibnetUserAgent = ua
            } else {
                state.sibnetUserAgent = KodikExtractor.browserUserAgent
            }
        }
    }
}
