import CoreSpotlight
import Foundation
import Nuke
import UIKit
import UniformTypeIdentifiers

/// Persisted inside `<container>/Anixra/spotlight/index_state.json`.
struct SpotlightIndexState: Codable, Equatable, Sendable {
    var indexedCount: Int
    var lastIndexedAt: Date?
}

/// Indexes bookmarks, watch history, and completed offline downloads into iOS Spotlight.
enum SpotlightIndexer {
    static let domainIdentifier = "app.anixra.ios.releases"
    static let uniquePrefix = "anixra-release-"
    static let stateFileName = "index_state.json"

    nonisolated static func uniqueIdentifier(for releaseID: Int) -> String {
        "\(uniquePrefix)\(releaseID)"
    }

    nonisolated static func releaseID(fromUniqueIdentifier identifier: String) -> Int? {
        guard identifier.hasPrefix(uniquePrefix) else { return nil }
        let suffix = identifier.dropFirst(uniquePrefix.count)
        guard let value = Int(suffix), value > 0 else { return nil }
        return value
    }

    @discardableResult
    static func reindex(
        bookmarks: [BookmarkRecord],
        history: [WatchRecord],
        downloads: [OfflineDownloadRecord],
        enabled: Bool,
        container: AnixraSharedContainer = .shared
    ) async -> Int {
        guard enabled else {
            await clearIndex(container: container)
            return 0
        }

        struct Entry {
            let id: Int
            let title: String
            let originalTitle: String
            let year: String?
            let genres: [String]
            let detailLine: String
            let imageURLString: String?
        }

        var entriesByID: [Int: Entry] = [:]
        var orderedIDs: [Int] = []

        func upsert(_ entry: Entry) {
            if entriesByID[entry.id] == nil {
                orderedIDs.append(entry.id)
            }
            entriesByID[entry.id] = entry
        }

        for record in bookmarks {
            let release = record.release
            let details = [
                release.titleOriginal.isEmpty ? nil : release.titleOriginal,
                record.status.title,
                release.year,
            ].compactMap { $0 }.joined(separator: " • ")
            upsert(Entry(
                id: release.id,
                title: release.title,
                originalTitle: release.titleOriginal,
                year: release.year,
                genres: release.genreList,
                detailLine: details,
                imageURLString: release.image.isEmpty ? release.poster : release.image
            ))
        }

        for record in history.sorted(by: { $0.updatedAt > $1.updatedAt }) {
            let release = record.release
            let epText = record.episode.name.isEmpty ? "Серия \(record.episode.position)" : record.episode.name
            let details = [
                release.titleOriginal.isEmpty ? nil : release.titleOriginal,
                epText,
                release.year,
            ].compactMap { $0 }.joined(separator: " • ")
            upsert(Entry(
                id: release.id,
                title: release.title,
                originalTitle: release.titleOriginal,
                year: release.year,
                genres: release.genreList,
                detailLine: details,
                imageURLString: release.image.isEmpty ? release.poster : release.image
            ))
        }

        for record in downloads where record.state == .completed {
            let id = record.key.releaseId
            guard entriesByID[id] == nil else { continue }
            let epText = record.episodeName.isEmpty ? "Серия \(record.key.position)" : record.episodeName
            upsert(Entry(
                id: id,
                title: record.releaseTitle,
                originalTitle: "",
                year: nil,
                genres: [],
                detailLine: "Офлайн • \(epText)",
                imageURLString: record.releaseImage.isEmpty ? nil : record.releaseImage
            ))
        }

        let items: [CSSearchableItem] = orderedIDs.prefix(300).compactMap { id in
            guard let entry = entriesByID[id] else { return nil }
            let attributes = CSSearchableItemAttributeSet(contentType: .content)
            attributes.title = entry.title
            attributes.contentDescription = entry.detailLine.isEmpty ? "Релиз в Anixra" : entry.detailLine
            if let thumbnail = Self.cachedThumbnailData(for: entry.imageURLString) {
                attributes.thumbnailData = thumbnail
            }
            var keywords = ["Anixra", "аниме", entry.title]
            if !entry.originalTitle.isEmpty {
                keywords.append(entry.originalTitle)
            }
            if let year = entry.year, !year.isEmpty {
                keywords.append(year)
            }
            keywords.append(contentsOf: entry.genres)
            attributes.keywords = keywords
            return CSSearchableItem(
                uniqueIdentifier: uniqueIdentifier(for: entry.id),
                domainIdentifier: domainIdentifier,
                attributeSet: attributes
            )
        }

        let index = CSSearchableIndex.default()
        try? await index.deleteSearchableItems(withDomainIdentifiers: [domainIdentifier])
        if !items.isEmpty {
            try? await index.indexSearchableItems(items)
        }

        let state = SpotlightIndexState(indexedCount: items.count, lastIndexedAt: Date())
        container.write(state, to: .spotlight, fileName: stateFileName)
        return items.count
    }

    static func clearIndex(container: AnixraSharedContainer = .shared) async {
        try? await CSSearchableIndex.default().deleteSearchableItems(withDomainIdentifiers: [domainIdentifier])
        let state = SpotlightIndexState(indexedCount: 0, lastIndexedAt: nil)
        container.write(state, to: .spotlight, fileName: stateFileName)
    }

    /// Reads an already-cached poster image from Nuke (zero network traffic) and
    /// scales it down to a compact JPEG suitable for Spotlight `thumbnailData`.
    private static func cachedThumbnailData(for urlString: String?) -> Data? {
        guard let urlString, let url = URL(string: urlString) else { return nil }
        let request = ImageRequest(url: url)
        guard let image = ImagePipeline.shared.cache.cachedImage(for: request)?.image else {
            return nil
        }
        let maxDimension: CGFloat = 180
        let size = image.size
        guard size.width > 0, size.height > 0 else { return nil }
        let scale = min(1, maxDimension / max(size.width, size.height))
        let targetSize = CGSize(width: size.width * scale, height: size.height * scale)
        let renderer = UIGraphicsImageRenderer(size: targetSize)
        let resized = renderer.image { _ in
            image.draw(in: CGRect(origin: .zero, size: targetSize))
        }
        return resized.jpegData(compressionQuality: 0.72)
    }
}
