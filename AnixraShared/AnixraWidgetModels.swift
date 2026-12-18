import Foundation

enum WidgetSnapshotFile {
    static let continueWatching = "continue_watching.json"
    static let schedule = "schedule.json"
}

enum WidgetKind {
    static let continueWatching = "AnixraContinueWatchingWidget"
    static let todaySchedule = "AnixraTodayScheduleWidget"
}

enum WidgetDeepLinks {
    static func releaseURL(id: Int) -> URL {
        URL(string: "anixra://release/\(id)")!
    }

    static let scheduleURL = URL(string: "anixra://schedule")!
    static let bookmarksURL = URL(string: "anixra://tab/bookmarks")!
    static let notificationsURL = URL(string: "anixra://notifications")!
}

struct WidgetContinueItem: Codable, Equatable, Identifiable, Sendable {
    let id: Int
    let title: String
    let episodeLabel: String
    let progress: Double
    let updatedAt: Date
}

struct WidgetContinueWatchingSnapshot: Codable, Equatable, Sendable {
    let items: [WidgetContinueItem]
    let updatedAt: Date
}

struct WidgetScheduleItem: Codable, Equatable, Identifiable, Sendable {
    let id: Int
    let title: String
    let episodeSummary: String?
    let grade: Double?
    let category: String?
}

struct WidgetScheduleSnapshot: Codable, Equatable, Sendable {
    let weekday: Int
    let weekdayTitle: String
    let items: [WidgetScheduleItem]
    let updatedAt: Date
}
