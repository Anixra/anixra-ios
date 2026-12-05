import Foundation
import Testing
@testable import Anixra

@Suite("Stage 7 Module 2 — Discover, Schedule, Collections Hub & Lists Reorder")
@MainActor
struct Stage7Module2DiscoverBookmarksTests {
    @Test("LibraryListSection pins Favorites first by default and persists native drag-reorder")
    @MainActor
    func listSectionOrderPersistence() {
        let suiteName = "Stage7Mod2-\(UUID().uuidString)"
        let defaults = UserDefaults(suiteName: suiteName)!
        defer { defaults.removePersistentDomain(forName: suiteName) }

        let store = LocalLibraryStore(defaults: defaults)
        #expect(store.listSections == [.favorites, .watching, .planned, .completed, .postponed, .dropped])

        // Move "Просмотрено" (index 3) to index 1 right below "Избранное"
        store.moveListSections(fromOffsets: IndexSet(integer: 3), toOffset: 1)
        #expect(store.listSections == [.favorites, .completed, .watching, .planned, .postponed, .dropped])

        let reloaded = LocalLibraryStore(defaults: defaults)
        #expect(reloaded.listSections == [.favorites, .completed, .watching, .planned, .postponed, .dropped])

        reloaded.resetListSectionsOrder()
        #expect(reloaded.listSections == LibraryListSection.defaultOrder)
    }

    @Test("ScheduleScreenView rotates weekdays so today is always first")
    func scheduleRotatesFromToday() {
        // Thursday = 5 in Foundation Calendar
        let rotated = ScheduleScreenView.daysStartingToday(todayWeekday: 5)
        #expect(rotated.map(\.shortTitle) == ["Чт", "Пт", "Сб", "Вс", "Пн", "Вт", "Ср"])

        // Sunday = 1
        let fromSunday = ScheduleScreenView.daysStartingToday(todayWeekday: 1)
        #expect(fromSunday.map(\.shortTitle) == ["Вс", "Пн", "Вт", "Ср", "Чт", "Пт", "Сб"])
    }

    @Test("CollectionsHubView sort modes match official Android APK IDs")
    func collectionsHubSortIDs() {
        #expect(CollectionsHubView.SortMode.popularSeason.rawValue == 3)
        #expect(CollectionsHubView.SortMode.popularYear.rawValue == 2)
        #expect(CollectionsHubView.SortMode.popularAll.rawValue == 1)
        #expect(CollectionsHubView.SortMode.recent.rawValue == 5)
        #expect(CollectionsHubView.SortMode.random.rawValue == 6)
    }
}
