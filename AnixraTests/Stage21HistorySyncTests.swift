import Foundation
import Testing
@testable import Anixra

@Suite("Stage 21: Two-Way Watch History & Continue Watching Sync")
@MainActor
struct Stage21HistorySyncTests {
    private func makeDefaults() -> (UserDefaults, String) {
        let suite = "test.history.stage21.\(UUID().uuidString)"
        let defaults = UserDefaults(suiteName: suite)!
        return (defaults, suite)
    }

    private func makeRelease(
        id: Int,
        title: String = "Release",
        episodePosition: Int? = 1,
        episodeName: String = "",
        episodeReleaseId: Int = 0,
        episodeIsWatched: Bool = false,
        lastViewEpisodeName: String? = nil,
        lastViewTimestamp: Int = 0
    ) -> AnimeRelease {
        let episode = episodePosition.map {
            Episode(
                releaseId: episodeReleaseId,
                sourceId: 113,
                position: $0,
                name: episodeName,
                isWatched: episodeIsWatched
            )
        }
        var release = AnimeRelease(id: id, titleRu: title)
        release.lastViewEpisode = episode
        release.lastViewEpisodeName = lastViewEpisodeName
        release.lastViewTimestamp = lastViewTimestamp
        return release
    }

    @Test("Remote history populates continue rail in timestamp order and fills missing episode name")
    func remoteHistoryPopulatesAndOrders() {
        let (defaults, suite) = makeDefaults()
        defer { defaults.removePersistentDomain(forName: suite) }

        let store = LocalLibraryStore(defaults: defaults)
        let older = makeRelease(
            id: 1,
            title: "Older",
            episodePosition: 2,
            episodeName: "   ",
            episodeReleaseId: 0,
            lastViewEpisodeName: "Вторая серия",
            lastViewTimestamp: 1_700_000_100
        )
        let newer = makeRelease(
            id: 2,
            title: "Newer",
            episodePosition: 5,
            episodeName: "Пятая",
            episodeReleaseId: 2,
            lastViewTimestamp: 1_700_000_500
        )
        let skipped = makeRelease(id: 3, title: "NoEpisode", episodePosition: nil)

        let changed = store.syncRemoteHistory([older, newer, skipped])
        #expect(changed == 2)
        #expect(store.resumeEntries.map(\.release.id) == [2, 1])

        let mergedOlder = store.history.first { $0.release.id == 1 }
        #expect(mergedOlder?.episode.releaseId == 1)
        #expect(mergedOlder?.episode.name == "Вторая серия")
        #expect(mergedOlder?.updatedAt == Date(timeIntervalSince1970: 1_700_000_100))
    }

    @Test("Same episode sync preserves local playback seconds, merges watched flag, and keeps max timestamp")
    func sameEpisodePreservesLocalSeconds() {
        let (defaults, suite) = makeDefaults()
        defer { defaults.removePersistentDomain(forName: suite) }

        let store = LocalLibraryStore(defaults: defaults)
        let localRelease = makeRelease(id: 10, title: "Old Title", episodePosition: 3, episodeName: "3")
        let localEpisode = Episode(releaseId: 10, sourceId: 113, position: 3, name: "3", isWatched: false)
        store.saveProgress(release: localRelease, episode: localEpisode, seconds: 540, duration: 1_440)
        let localUpdatedAt = store.history.first!.updatedAt

        let remoteOlder = makeRelease(
            id: 10,
            title: "Fresh Title",
            episodePosition: 3,
            episodeName: "Серия 3",
            episodeReleaseId: 10,
            episodeIsWatched: true,
            lastViewTimestamp: Int(localUpdatedAt.timeIntervalSince1970) - 600
        )
        let changed = store.syncRemoteHistory([remoteOlder])
        #expect(changed == 1)

        let record = store.history.first { $0.release.id == 10 }!
        #expect(record.position == 540)
        #expect(record.duration == 1_440)
        #expect(record.release.titleRu == "Fresh Title")
        #expect(record.episode.name == "Серия 3")
        #expect(record.episode.isWatched == true)
        #expect(record.updatedAt == localUpdatedAt)
    }

    @Test("Newer remote episode unhides continue rail while older remote episode is ignored")
    func newerVsOlderRemoteEpisode() {
        let (defaults, suite) = makeDefaults()
        defer { defaults.removePersistentDomain(forName: suite) }

        let store = LocalLibraryStore(defaults: defaults)
        let release = makeRelease(id: 20, title: "Show", episodePosition: 1)
        let ep1 = Episode(releaseId: 20, sourceId: 113, position: 1, name: "1")
        store.saveProgress(release: release, episode: ep1, seconds: 300, duration: 1_200)
        store.hideFromContinue(releaseID: 20)
        #expect(store.resumeEntries.isEmpty)

        let localTime = Int(store.history.first!.updatedAt.timeIntervalSince1970)
        let olderRemote = makeRelease(
            id: 20,
            title: "Show",
            episodePosition: 2,
            lastViewTimestamp: localTime - 1_000
        )
        #expect(store.syncRemoteHistory([olderRemote]) == 0)
        #expect(store.hiddenContinueReleaseIDs.contains(20))
        #expect(store.history.count == 1)

        let newerRemote = makeRelease(
            id: 20,
            title: "Show",
            episodePosition: 2,
            lastViewTimestamp: localTime + 600
        )
        #expect(store.syncRemoteHistory([newerRemote]) == 1)
        #expect(!store.hiddenContinueReleaseIDs.contains(20))
        #expect(store.resumeEntries.first?.release.id == 20)
        #expect(store.resumeEntries.first?.episode.position == 2)
        #expect(store.resumeEntries.first?.position == 0)
    }

    @Test("Zero timestamp preserves server order without beating local Date, and millisecond timestamps normalize")
    func timestampNormalization() {
        let (defaults, suite) = makeDefaults()
        defer { defaults.removePersistentDomain(forName: suite) }

        let store = LocalLibraryStore(defaults: defaults)
        let local = makeRelease(id: 30, title: "Local", episodePosition: 1)
        store.saveProgress(
            release: local,
            episode: Episode(releaseId: 30, sourceId: 113, position: 1, name: "1"),
            seconds: 120,
            duration: 1_000
        )

        let zeroFirst = makeRelease(id: 31, title: "Zero First", episodePosition: 1, lastViewTimestamp: 0)
        let zeroSecond = makeRelease(id: 32, title: "Zero Second", episodePosition: 1, lastViewTimestamp: 0)
        let millis = makeRelease(id: 33, title: "Millis", episodePosition: 1, lastViewTimestamp: 1_700_000_000_000)

        store.syncRemoteHistory([zeroFirst, zeroSecond, millis])
        #expect(store.resumeEntries.map(\.release.id) == [30, 33, 31, 32])
        #expect(store.history.first { $0.release.id == 33 }?.updatedAt == Date(timeIntervalSince1970: 1_700_000_000))
    }

    @Test("Repeating syncRemoteHistory with identical payload is idempotent")
    func syncIsIdempotent() {
        let (defaults, suite) = makeDefaults()
        defer { defaults.removePersistentDomain(forName: suite) }

        let store = LocalLibraryStore(defaults: defaults)
        let payload = [
            makeRelease(id: 40, title: "A", episodePosition: 4, episodeName: "4", episodeReleaseId: 40, lastViewTimestamp: 1_700_000_200),
            makeRelease(id: 41, title: "B", episodePosition: 1, episodeName: "1", episodeReleaseId: 41, lastViewTimestamp: 1_700_000_100),
        ]

        #expect(store.syncRemoteHistory(payload) == 2)
        #expect(store.syncRemoteHistory(payload) == 0)
        #expect(store.history.count == 2)
    }
}
