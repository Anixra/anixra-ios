import Foundation
import WidgetKit

/// Bridges main-app state into the isolated `<container>/Anixra/widgets/` folder
/// and requests WidgetKit timeline reloads.
enum WidgetSnapshotSync {
    static func syncContinueWatching(
        history: [WatchRecord],
        hiddenReleaseIDs: Set<Int>,
        container: AnixraSharedContainer = .shared,
        reloadTimelines: Bool = true
    ) {
        var seen = Set<Int>()
        let latestByRelease = history
            .sorted { $0.updatedAt > $1.updatedAt }
            .filter { record in
                guard !hiddenReleaseIDs.contains(record.release.id) else { return false }
                return seen.insert(record.release.id).inserted
            }
            .prefix(6)

        let items = latestByRelease.map { record in
            let episodeName = record.episode.name.trimmingCharacters(in: .whitespacesAndNewlines)
            let label = episodeName.isEmpty ? "Серия \(record.episode.position)" : episodeName
            return WidgetContinueItem(
                id: record.release.id,
                title: record.release.title,
                episodeLabel: label,
                progress: record.progressFraction ?? 0,
                updatedAt: record.updatedAt
            )
        }

        let snapshot = WidgetContinueWatchingSnapshot(items: items, updatedAt: Date())
        if container.write(snapshot, to: .widgets, fileName: WidgetSnapshotFile.continueWatching),
           reloadTimelines {
            WidgetCenter.shared.reloadTimelines(ofKind: WidgetKind.continueWatching)
        }
    }

    static func syncSchedule(
        _ response: ScheduleResponse,
        date: Date = Date(),
        container: AnixraSharedContainer = .shared,
        reloadTimelines: Bool = true
    ) {
        let weekday = Calendar.current.component(.weekday, from: date)
        let weekdayTitle = russianWeekdayTitle(for: weekday)
        let releases = response.releases(for: weekday).prefix(8)

        let items = releases.map { release in
            WidgetScheduleItem(
                id: release.id,
                title: release.title,
                episodeSummary: episodeSummary(for: release),
                grade: release.grade > 0 ? release.grade : nil,
                category: release.category?.name
            )
        }

        let snapshot = WidgetScheduleSnapshot(
            weekday: weekday,
            weekdayTitle: weekdayTitle,
            items: items,
            updatedAt: date
        )
        if container.write(snapshot, to: .widgets, fileName: WidgetSnapshotFile.schedule),
           reloadTimelines {
            WidgetCenter.shared.reloadTimelines(ofKind: WidgetKind.todaySchedule)
        }
    }

    static func isScheduleSnapshotStale(
        container: AnixraSharedContainer = .shared,
        now: Date = Date(),
        maxAge: TimeInterval = 3 * 3600
    ) -> Bool {
        guard let existing = container.read(
            WidgetScheduleSnapshot.self,
            from: .widgets,
            fileName: WidgetSnapshotFile.schedule
        ) else {
            return true
        }
        let currentWeekday = Calendar.current.component(.weekday, from: now)
        if existing.weekday != currentWeekday { return true }
        return now.timeIntervalSince(existing.updatedAt) >= maxAge
    }

    static func russianWeekdayTitle(for weekday: Int) -> String {
        switch weekday {
        case 1: "Воскресенье"
        case 2: "Понедельник"
        case 3: "Вторник"
        case 4: "Среда"
        case 5: "Четверг"
        case 6: "Пятница"
        case 7: "Суббота"
        default: "Сегодня"
        }
    }

    private static func episodeSummary(for release: AnimeRelease) -> String? {
        let released = release.episodesReleased ?? 0
        let total = release.episodesTotal ?? 0
        if released > 0 && total > 0 {
            return "\(released) из \(total) эп."
        } else if released > 0 {
            return "\(released) из ? эп."
        } else if total > 0 {
            return "\(total) эп."
        }
        return nil
    }
}
