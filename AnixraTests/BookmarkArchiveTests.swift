import Foundation
import Testing
@testable import Anixra

private func archiveRelease(_ id: Int) -> AnimeRelease {
    AnimeRelease(id: id, titleRu: "Релиз \(id)")
}

private func archiveRecord(
    _ id: Int,
    status: BookmarkStatus,
    at seconds: TimeInterval
) -> BookmarkRecord {
    BookmarkRecord(
        release: archiveRelease(id),
        status: status,
        updatedAt: Date(timeIntervalSince1970: seconds)
    )
}

@Suite("Bookmark backup")
@MainActor
struct BookmarkArchiveTests {
    private func makeDefaults() -> UserDefaults {
        UserDefaults(suiteName: "anixra.archive.tests.\(UUID().uuidString)") ?? .standard
    }

    @Test("Archive round-trips through JSON with its version and dates")
    func roundTrip() throws {
        let archive = BookmarkArchive(
            bookmarks: [
                archiveRecord(1, status: .watching, at: 1_700_000_000),
                archiveRecord(2, status: .planned, at: 1_700_000_100)
            ],
            exportedAt: Date(timeIntervalSince1970: 1_700_000_200)
        )
        let data = try archive.encoded()
        let decoded = try BookmarkArchive.decode(from: data)
        #expect(decoded.version == BookmarkArchive.currentVersion)
        #expect(decoded.exportedAt == archive.exportedAt)
        #expect(decoded.bookmarks.map(\.release.id) == [1, 2])
        #expect(decoded.bookmarks.map(\.status) == [.watching, .planned])
        #expect(decoded.bookmarks.map(\.updatedAt) == archive.bookmarks.map(\.updatedAt))
    }

    @Test("A file from a newer app version is refused, not half-read")
    func futureVersion() throws {
        let data = try JSONSerialization.data(withJSONObject: [
            "version": 2,
            "exportedAt": "2026-12-03T10:00:00Z",
            "bookmarks": []
        ])
        #expect(throws: BookmarkArchiveError.unsupportedVersion(2)) {
            try BookmarkArchive.decode(from: data)
        }
    }

    @Test("Random JSON is reported as not a backup")
    func garbage() {
        let data = Data("{\"hello\":true}".utf8)
        #expect(throws: BookmarkArchiveError.unreadable) {
            try BookmarkArchive.decode(from: data)
        }
    }

    @Test("Import adds unknown releases and keeps a newer local record")
    func mergeKeepsNewerLocal() {
        let store = LocalLibraryStore(defaults: makeDefaults())
        store.setBookmark(archiveRelease(1), status: .watching)
        let local = store.bookmarks.first { $0.release.id == 1 }
        let older = BookmarkRecord(
            release: archiveRelease(1),
            status: .completed,
            updatedAt: (local?.updatedAt ?? Date()).addingTimeInterval(-3600)
        )
        let result = store.importBookmarks([older, archiveRecord(2, status: .planned, at: 1_700_000_000)])
        #expect(result.added == 1)
        #expect(result.updated == 0)
        #expect(store.status(for: 1) == .watching)
        #expect(store.status(for: 2) == .planned)
    }

    @Test("Import replaces a local record only when the file copy is newer")
    func mergeReplacesOlderLocal() {
        let store = LocalLibraryStore(defaults: makeDefaults())
        store.setBookmark(archiveRelease(1), status: .watching)
        let newer = BookmarkRecord(
            release: archiveRelease(1),
            status: .completed,
            updatedAt: Date().addingTimeInterval(3600)
        )
        let result = store.importBookmarks([newer])
        #expect(result.updated == 1)
        #expect(store.status(for: 1) == .completed)
    }

    @Test("Importing the same file twice changes nothing the second time")
    func mergeIsIdempotent() throws {
        let store = LocalLibraryStore(defaults: makeDefaults())
        let archive = BookmarkArchive(bookmarks: [archiveRecord(1, status: .watching, at: 1_700_000_000)])
        let first = store.importBookmarks(try BookmarkArchive.decode(from: archive.encoded()).bookmarks)
        #expect(first.added == 1)
        let second = store.importBookmarks(try BookmarkArchive.decode(from: archive.encoded()).bookmarks)
        #expect(second.total == 0)
        #expect(store.bookmarks.count == 1)
    }

    @Test("Footprint counts real payload bytes and clearing frees them")
    func footprint() throws {
        let defaults = makeDefaults()
        let store = LocalLibraryStore(defaults: defaults)
        #expect(store.footprint() == LibraryFootprint())
        store.setBookmark(archiveRelease(1), status: .watching)
        let data = try JSONSerialization.data(withJSONObject: [
            "release_id": 1,
            "source_id": 10,
            "position": 2,
            "name": "Серия 2",
            "url": "https://example.test/ep",
            "iframe": true
        ])
        store.saveProgress(
            release: archiveRelease(1),
            episode: try JSONDecoder().decode(Episode.self, from: data),
            seconds: 100,
            duration: 1440
        )
        let measured = store.footprint()
        #expect(measured.bookmarksCount == 1)
        #expect(measured.historyCount == 1)
        #expect(measured.bookmarksBytes > 0)
        #expect(measured.historyBytes > 0)

        store.clearBookmarks()
        store.clearHistory()
        #expect(store.footprint() == LibraryFootprint())
        #expect(LocalLibraryStore(defaults: defaults).bookmarks.isEmpty)
    }

    @Test("Russian plurals for the data rows")
    func plurals() {
        #expect(RussianPlural.bookmarks(1) == "1 закладка")
        #expect(RussianPlural.bookmarks(3) == "3 закладки")
        #expect(RussianPlural.bookmarks(12) == "12 закладок")
        #expect(RussianPlural.records(1) == "1 запись")
        #expect(RussianPlural.records(2) == "2 записи")
        #expect(RussianPlural.records(5) == "5 записей")
    }
}
