import Foundation

/// Identity of one downloadable episode. The same episode number exists in
/// every voice-over and every provider, so all three ids form the key — the
/// pair (release, position) alone would collide across dubbers.
struct OfflineEpisodeKey: Codable, Hashable, Sendable {
    var releaseId: Int
    var sourceId: Int
    var position: Int

    var id: String { "\(releaseId)-\(sourceId)-\(position)" }
}

enum OfflineDownloadState: String, Codable, Sendable {
    /// Accepted, waiting for its turn in the queue.
    case queued
    /// The system is downloading the presentation right now.
    case downloading
    /// The asset is on disk and plays with no network.
    case completed
    case failed
}

/// One row of the downloads screen and one line of its index file.
///
/// Everything the offline player needs is copied here at enqueue time: the
/// release title and poster, the dubber and the provider. Playing a downloaded
/// episode must never wait for a network round-trip to learn what it is.
struct OfflineDownloadRecord: Codable, Sendable, Identifiable, Hashable {
    var key: OfflineEpisodeKey
    var releaseTitle: String
    var releaseImage: String
    var episodeName: String
    var dubberID: Int
    var dubberName: String
    var sourceName: String
    var kind: VideoStreamKind
    var state: OfflineDownloadState
    var progress: Double
    var bytes: Int64
    var createdAt: Date
    /// Name inside the downloads directory: a `.movpkg` folder for HLS.
    var fileName: String?
    var error: String?

    var id: String { key.id }

    /// 0…1. The delegate reports fractional time ranges that can overshoot.
    static func clamped(_ value: Double) -> Double {
        guard value.isFinite else { return 0 }
        return min(max(value, 0), 1)
    }

    var formattedSize: String? {
        guard bytes > 0 else { return nil }
        return ByteCountFormatter.string(fromByteCount: bytes, countStyle: .file)
    }
}

/// Why a download cannot start. The two server codes are the ones the APK
/// reads (`DOWNLOAD_RESTRICTED = 2`, `DOWNLOAD_SOURCE_RESTRICTED = 3`), so the
/// message can say which of the two rules the account or the provider hit
/// instead of a generic "ошибка".
enum OfflineDownloadError: LocalizedError, Sendable, Equatable {
    case restrictedAccount
    case restrictedSource
    case unavailable(code: Int)
    case progressiveNotSupported
    case noStreams
    case needsSignIn

    var errorDescription: String? {
        switch self {
        case .restrictedAccount:
            "Загрузки недоступны для этого аккаунта: сервер ответил «запрещено»."
        case .restrictedSource:
            "Источник запрещает скачивание этой серии."
        case .unavailable(let code):
            "Сервер отклонил загрузку (код \(code))."
        case .progressiveNotSupported:
            "Источник отдаёт MP4-файл: офлайн-загрузка пока поддерживает только HLS."
        case .noStreams:
            "Не удалось получить поток для скачивания."
        case .needsSignIn:
            "Войдите в аккаунт: у гостя загрузки запрещены сервером."
        }
    }
}
