import Foundation

/// A group of consecutive notifications sharing the same logical stack key
/// (episodes of the same release+dubber, articles of the same channel, or
/// comments on the same entity), matching Android v11's `NotificationStack`.
struct NotificationStackGroup: Identifiable, Sendable, Equatable {
    let id: String
    let stackKey: String?
    let entries: [NotificationEntry]

    var primary: NotificationEntry { entries[0] }
    var extraEntries: ArraySlice<NotificationEntry> { entries.dropFirst() }
    var extraCount: Int { max(0, entries.count - 1) }
    var hasUnread: Bool { entries.contains(where: \.isUnread) }
}

enum NotificationStackBuilder {
    static func stackKey(for entry: NotificationEntry) -> String? {
        switch entry.payload {
        case .episode(let releaseID, _, _, _, let dubber, _):
            return "episode:\(releaseID):\(dubber.lowercased())"
        case .article(_, let channelID, _, _, _):
            return "article:\(channelID)"
        case .comment(_, _, _, _, _, _, let target):
            guard let target else { return nil }
            switch target {
            case .release(let id):
                return "comment:\(entry.kind.rawValue):release:\(id)"
            case .collection(let id):
                return "comment:\(entry.kind.rawValue):collection:\(id)"
            case .article(let compact):
                return "comment:\(entry.kind.rawValue):article:\(compact.id)"
            }
        case .friend, .relatedRelease:
            return nil
        }
    }

    static func group(_ entries: [NotificationEntry]) -> [NotificationStackGroup] {
        var result: [NotificationStackGroup] = []
        var buffer: [NotificationEntry] = []
        var currentKey: String?

        func flush() {
            guard let first = buffer.first else { return }
            result.append(NotificationStackGroup(
                id: first.id,
                stackKey: currentKey,
                entries: buffer
            ))
            buffer.removeAll(keepingCapacity: true)
            currentKey = nil
        }

        for entry in entries {
            let key = stackKey(for: entry)
            if let key, key == currentKey {
                buffer.append(entry)
            } else {
                flush()
                currentKey = key
                buffer.append(entry)
            }
        }
        flush()
        return result
    }

    static func stackSummaryTitle(for group: NotificationStackGroup) -> String {
        let count = group.extraCount
        switch group.primary.payload {
        case .episode:
            return "Ещё \(count) сер."
        case .article:
            return "Ещё \(count) зап."
        case .comment:
            return "Ещё \(count) отв."
        default:
            return "Ещё \(count)"
        }
    }
}
