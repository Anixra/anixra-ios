import Foundation
import SwiftUI
import Testing
@testable import Anixra

@Suite("Stage 19: Visual Polish & Authoritative Bookmark Sync")
struct Stage19VisualAndSyncTests {
    private static func makeRelease(id: Int, title: String) -> AnimeRelease {
        AnimeRelease(id: id, titleRu: title)
    }

    @Test("syncRemoteSnapshots updates moved statuses, drops removed server items, preserves offline items, and adds new remote items")
    @MainActor
    func syncRemoteSnapshotsReconcilesAccurately() {
        let suiteName = "test.library.stage19.\(UUID().uuidString)"
        let defaults = UserDefaults(suiteName: suiteName)!
        defer { defaults.removePersistentDomain(forName: suiteName) }

        let store = LocalLibraryStore(defaults: defaults)
        let moved = Self.makeRelease(id: 1, title: "Moved")
        let deleted = Self.makeRelease(id: 2, title: "Deleted on Android")
        let offlineNew = Self.makeRelease(id: 3, title: "Added Offline")
        let addedRemote = Self.makeRelease(id: 4, title: "Added on Android")

        // Seed 1 & 2 as server-synced (.distantPast) and 3 as local unsynced (Date()).
        store.mergeRemote([moved, deleted], status: .watching)
        store.setBookmark(offlineNew, status: .planned)

        let snapshots: [BookmarkStatus: [AnimeRelease]] = [
            .watching: [],
            .planned: [addedRemote],
            .completed: [moved],
            .postponed: [],
            .dropped: [],
        ]
        store.syncRemoteSnapshots(snapshots)

        #expect(store.status(for: 1) == .completed)
        #expect(store.status(for: 2) == nil)
        #expect(store.status(for: 3) == .planned)
        #expect(store.status(for: 4) == .planned)
        #expect(store.bookmarks.count == 3)
    }

    @Test("ProfileListArcChart computes valid normalized non-overlapping arc ranges")
    func arcRangesAreNormalizedAndNonOverlapping() {
        let empty = ProfileListArcChart.arcRanges(for: [
            .init(id: "a", value: 0, color: .green),
            .init(id: "b", value: 0, color: .blue),
        ])
        #expect(empty.isEmpty)

        let single = ProfileListArcChart.arcRanges(for: [
            .init(id: "only", value: 42, color: .green),
            .init(id: "zero", value: 0, color: .red),
        ])
        #expect(single.count == 1)
        #expect(single[0].start == 0)
        #expect(single[0].end == 1)

        let multi = ProfileListArcChart.arcRanges(for: [
            .init(id: "watching", value: 30, color: .green),
            .init(id: "planned", value: 40, color: .indigo),
            .init(id: "completed", value: 13, color: .blue),
        ])
        #expect(multi.count == 3)
        for index in multi.indices {
            #expect(multi[index].start >= 0)
            #expect(multi[index].end <= 1)
            #expect(multi[index].end > multi[index].start)
            if index > 0 {
                #expect(multi[index].start > multi[index - 1].end)
            }
        }
    }
}
