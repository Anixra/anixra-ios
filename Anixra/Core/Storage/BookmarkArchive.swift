import Foundation

/// Versioned JSON backup of the local bookmark list.
///
/// The file is meant to survive app updates and to be readable by a human, so
/// it carries a version number, the export date and ISO-8601 dates. A future
/// build may add fields; `version` is what tells this build whether it can read
/// the file at all.
struct BookmarkArchive: Codable, Sendable, Equatable {
    static let currentVersion = 1

    var version: Int
    var exportedAt: Date
    var bookmarks: [BookmarkRecord]

    init(bookmarks: [BookmarkRecord], exportedAt: Date = Date()) {
        self.version = Self.currentVersion
        self.exportedAt = exportedAt
        self.bookmarks = bookmarks
    }

    func encoded() throws -> Data {
        try Self.makeEncoder().encode(self)
    }

    /// Refuses a file from a newer app instead of silently dropping the fields
    /// this build does not know: a half-read backup is worse than an error.
    static func decode(from data: Data) throws -> BookmarkArchive {
        let archive: BookmarkArchive
        do {
            archive = try makeDecoder().decode(BookmarkArchive.self, from: data)
        } catch {
            throw BookmarkArchiveError.unreadable
        }
        guard archive.version >= 1 else {
            throw BookmarkArchiveError.unsupportedVersion(archive.version)
        }
        guard archive.version <= currentVersion else {
            throw BookmarkArchiveError.unsupportedVersion(archive.version)
        }
        return archive
    }

    private static func makeEncoder() -> JSONEncoder {
        let encoder = JSONEncoder()
        encoder.dateEncodingStrategy = .iso8601
        encoder.outputFormatting = [.prettyPrinted, .sortedKeys, .withoutEscapingSlashes]
        return encoder
    }

    private static func makeDecoder() -> JSONDecoder {
        let decoder = JSONDecoder()
        decoder.dateDecodingStrategy = .iso8601
        return decoder
    }
}

enum BookmarkArchiveError: LocalizedError, Equatable {
    case unreadable
    case unsupportedVersion(Int)

    var errorDescription: String? {
        switch self {
        case .unreadable:
            "Файл не похож на резервную копию закладок Anixra"
        case let .unsupportedVersion(version):
            "Файл версии \(version) создан более новой версией приложения"
        }
    }
}

struct BookmarkImportResult: Equatable, Sendable {
    var added = 0
    var updated = 0

    var total: Int { added + updated }
}
