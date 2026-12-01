import Foundation
import Testing
@testable import Anixra

private func fixtureData(_ name: String) throws -> Data {
    let testFile = URL(fileURLWithPath: #filePath)
    let url = testFile.deletingLastPathComponent()
        .appendingPathComponent("Fixtures")
        .appendingPathComponent("\(name).json")
    guard FileManager.default.fileExists(atPath: url.path) else {
        throw NSError(domain: "AnixraTests", code: 3, userInfo: [
            NSLocalizedDescriptionKey: "Missing fixture \(name) at \(url.path)",
        ])
    }
    return try Data(contentsOf: url)
}

@Suite("Profile and Discover")
struct ProfileAndDiscoverTests {
    @Test("Discover hub decodes every guest-safe section")
    func decodeDiscoverHub() throws {
        let hub = try JSONDecoder().decode(DiscoverHub.self, from: fixtureData("discover_hub"))
        #expect(hub.code == 0)
        #expect(!hub.watching.isEmpty)
        #expect(!hub.discussing.isEmpty)
        #expect(!hub.interesting.isEmpty)
        #expect(!hub.collections.isEmpty)
        #expect(!hub.comments.isEmpty)
        // A banner with type 1 carries a release id in `action`.
        #expect(hub.interesting.contains { $0.releaseID != nil })
        // Guest requests get no recommendations from the hub.
        #expect(hub.recommendations.isEmpty)
        // Comments bring the release they were written under.
        let comment = try #require(hub.comments.first)
        #expect(comment.release != nil)
        #expect(!comment.message.isEmpty)
    }

    @Test("Collections expose preview titles, not a fabricated full list")
    func decodeCollections() throws {
        let hub = try JSONDecoder().decode(DiscoverHub.self, from: fixtureData("discover_hub"))
        let collection = try #require(hub.collections.first)
        #expect(!collection.title.isEmpty)
        #expect(collection.releaseCount >= collection.releasesPreview.count)
    }

    @Test("Profile decodes counters, badges, friends, collections and history")
    func decodeProfile() throws {
        let response = try JSONDecoder().decode(
            ProfileDetailResponse.self,
            from: fixtureData("profile_detail")
        )
        let profile = try #require(response.profile)
        #expect(profile.id == 1599555)
        #expect(profile.login == "искусства-это взрыв!")
        #expect(profile.completedCount > 0)
        #expect(profile.listCounts.count == 5)
        #expect(!profile.isCountsHidden)
        #expect(!profile.badgesPreview.isEmpty)
        #expect(!profile.friendsPreview.isEmpty)
        // `collections_preview` mixes collection objects with bare ids (25, 26
        // in the live payload); only the real object must survive.
        #expect(profile.collectionsPreview.count == 1)
        #expect(!profile.history.isEmpty)
        #expect(!profile.preferredGenres.isEmpty)
        // Badge artwork resolves through the PNG preview first.
        let badge = try #require(profile.badgesPreview.first)
        #expect(badge.artworkURL != nil)
    }
}
