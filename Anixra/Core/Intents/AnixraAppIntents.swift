import AppIntents

struct ContinueWatchingIntent: AppIntent {
    static let title: LocalizedStringResource = "Продолжить просмотр"
    static let description = IntentDescription("Открывает последний просмотренный релиз в Anixra.")
    static let openAppWhenRun: Bool = true

    @MainActor
    func perform() async throws -> some IntentResult {
        AppQuickActionCenter.shared.enqueue(.continueWatching)
        return .result()
    }
}

struct OpenSearchIntent: AppIntent {
    static let title: LocalizedStringResource = "Поиск аниме"
    static let description = IntentDescription("Открывает поиск каталога в Anixra.")
    static let openAppWhenRun: Bool = true

    @MainActor
    func perform() async throws -> some IntentResult {
        AppQuickActionCenter.shared.enqueue(.search)
        return .result()
    }
}

struct OpenScheduleIntent: AppIntent {
    static let title: LocalizedStringResource = "Расписание онгоингов"
    static let description = IntentDescription("Открывает расписание выхода серий в Anixra.")
    static let openAppWhenRun: Bool = true

    @MainActor
    func perform() async throws -> some IntentResult {
        AppQuickActionCenter.shared.enqueue(.schedule)
        return .result()
    }
}

struct OpenRandomAnimeIntent: AppIntent {
    static let title: LocalizedStringResource = "Случайное аниме"
    static let description = IntentDescription("Подбирает случайный релиз в Anixra.")
    static let openAppWhenRun: Bool = true

    @MainActor
    func perform() async throws -> some IntentResult {
        AppQuickActionCenter.shared.enqueue(.randomRelease)
        return .result()
    }
}

struct AnixraShortcutsProvider: AppShortcutsProvider {
    static var appShortcuts: [AppShortcut] {
        AppShortcut(
            intent: ContinueWatchingIntent(),
            phrases: [
                "Продолжить в \(.applicationName)",
                "Продолжить просмотр в \(.applicationName)",
                "Continue watching in \(.applicationName)"
            ],
            shortTitle: "Продолжить",
            systemImageName: "play.circle.fill"
        )
        AppShortcut(
            intent: OpenSearchIntent(),
            phrases: [
                "Поиск в \(.applicationName)",
                "Найти аниме в \(.applicationName)",
                "Search in \(.applicationName)"
            ],
            shortTitle: "Поиск",
            systemImageName: "magnifyingglass"
        )
        AppShortcut(
            intent: OpenScheduleIntent(),
            phrases: [
                "Расписание в \(.applicationName)",
                "Что выходит сегодня в \(.applicationName)",
                "Schedule in \(.applicationName)"
            ],
            shortTitle: "Расписание",
            systemImageName: "calendar"
        )
        AppShortcut(
            intent: OpenRandomAnimeIntent(),
            phrases: [
                "Случайное аниме в \(.applicationName)",
                "Случайный релиз в \(.applicationName)",
                "Random anime in \(.applicationName)"
            ],
            shortTitle: "Случайное",
            systemImageName: "dice.fill"
        )
    }
}
