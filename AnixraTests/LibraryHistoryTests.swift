import Foundation
import Testing
@testable import Anixra

private func historyRelease(_ id: Int) -> AnimeRelease {
    AnimeRelease(id: id, titleRu: "Релиз \(id)")
}

private func makeHistoryEpisode(release: Int, position: Int, source: Int) throws -> Episode {
    let data = try JSONSerialization.data(withJSONObject: [
        "release_id": release,
        "source_id": source,
        "position": position,
        "name": "Серия \(position)",
        "url": "https://example.test/ep",
        "iframe": true
    ])
    return try JSONDecoder().decode(Episode.self, from: data)
}

@Suite("Canonical watch history")
@MainActor
struct LibraryHistoryTests {
    private func makeDefaults() -> UserDefaults {
        UserDefaults(suiteName: "anixra.library.tests.\(UUID().uuidString)") ?? .standard
    }

    @Test("Two sources of one episode keep a single canonical record")
    func canonicalSave() throws {
        let store = LocalLibraryStore(defaults: makeDefaults())
        let release = historyRelease(1)
        let first = try makeHistoryEpisode(release: 1, position: 2, source: 10)
        let second = try makeHistoryEpisode(release: 1, position: 2, source: 20)
        store.saveProgress(release: release, episode: first, seconds: 100, duration: 1440)
        store.saveProgress(release: release, episode: second, seconds: 250, duration: 1440)
        #expect(store.history.count == 1)
        #expect(store.history.first?.episode.sourceId == 20)
        #expect(store.position(releaseId: 1, episode: 2) == 250)
        #expect(store.position(releaseId: 1, sourceId: 10, episode: 2) == 250)
    }

    @Test("Legacy per-source history migrates to the newest record with a backup")
    func migration() throws {
        let defaults = makeDefaults()
        let release = historyRelease(1)
        let oldEpisode = try makeHistoryEpisode(release: 1, position: 2, source: 10)
        let newEpisode = try makeHistoryEpisode(release: 1, position: 2, source: 20)
        let older = WatchRecord(release: release, episode: oldEpisode, position: 500, duration: 1440, updatedAt: Date(timeIntervalSince1970: 1000))
        let newer = WatchRecord(release: release, episode: newEpisode, position: 300, duration: 1440, updatedAt: Date(timeIntervalSince1970: 2000))
        defaults.set(try JSONEncoder().encode([older, newer]), forKey: "local.history.v1")
        defaults.set(["1/10/2": 500.0, "1/20/2": 300.0], forKey: "local.positions.v1")
        let store = LocalLibraryStore(defaults: defaults)
        #expect(store.history.count == 1)
        #expect(store.history.first?.episode.sourceId == 20)
        #expect(store.position(releaseId: 1, episode: 2) == 300)
        #expect(defaults.data(forKey: "local.history.v1.backup") != nil)
        let again = LocalLibraryStore(defaults: defaults)
        #expect(again.history.count == 1)
        #expect(again.position(releaseId: 1, episode: 2) == 300)
    }

    @Test("Resume entries are unique per release and removal clears progress")
    func resumeEntries() throws {
        let store = LocalLibraryStore(defaults: makeDefaults())
        store.saveProgress(release: historyRelease(1), episode: try makeHistoryEpisode(release: 1, position: 1, source: 10), seconds: 100, duration: 1440)
        store.saveProgress(release: historyRelease(2), episode: try makeHistoryEpisode(release: 2, position: 3, source: 10), seconds: 200, duration: 1440)
        store.saveProgress(release: historyRelease(1), episode: try makeHistoryEpisode(release: 1, position: 2, source: 10), seconds: 300, duration: 1440)
        #expect(store.resumeEntries.map { $0.release.id } == [1, 2])
        #expect(store.resumeEntries.first?.episode.position == 2)
        store.removeFromHistory(releaseID: 1)
        #expect(store.resumeEntries.map { $0.release.id } == [2])
        #expect(store.position(releaseId: 1, episode: 2) == 0)
    }

    @Test("Hiding from continue keeps progress and history, rewatch unhides")
    func hideFromContinue() throws {
        let defaults = makeDefaults()
        let store = LocalLibraryStore(defaults: defaults)
        let episode = try makeHistoryEpisode(release: 1, position: 2, source: 10)
        store.saveProgress(release: historyRelease(1), episode: episode, seconds: 250, duration: 1440)
        store.hideFromContinue(releaseID: 1)
        #expect(store.resumeEntries.isEmpty)
        #expect(store.latestHistoryByRelease.count == 1)
        #expect(store.position(releaseId: 1, episode: 2) == 250)
        let reloaded = LocalLibraryStore(defaults: defaults)
        #expect(reloaded.resumeEntries.isEmpty)
        reloaded.saveProgress(release: historyRelease(1), episode: episode, seconds: 300, duration: 1440)
        #expect(reloaded.resumeEntries.map { $0.release.id } == [1])
    }

    @Test("History is not silently truncated at 200 records")
    func retention() throws {
        let store = LocalLibraryStore(defaults: makeDefaults())
        for id in 1...205 {
            let episode = try makeHistoryEpisode(release: id, position: 1, source: 10)
            store.saveProgress(release: historyRelease(id), episode: episode, seconds: 10, duration: 100)
        }
        #expect(store.history.count == 205)
    }

    @Test("Clock formatting uses m:ss and h:mm:ss")
    func clock() {
        #expect(AnixraFormatters.clock(0) == "0:00")
        #expect(AnixraFormatters.clock(125) == "2:05")
        #expect(AnixraFormatters.clock(3725) == "1:02:05")
    }
}
