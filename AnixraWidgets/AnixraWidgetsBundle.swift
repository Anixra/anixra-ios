import SwiftUI
import WidgetKit

@main
struct AnixraWidgetsBundle: WidgetBundle {
    var body: some Widget {
        ContinueWatchingWidget()
        TodayScheduleWidget()
    }
}

// MARK: - Continue Watching Widget

struct ContinueWatchingEntry: TimelineEntry {
    let date: Date
    let snapshot: WidgetContinueWatchingSnapshot?
}

struct ContinueWatchingProvider: TimelineProvider {
    func placeholder(in context: Context) -> ContinueWatchingEntry {
        ContinueWatchingEntry(date: Date(), snapshot: Self.sampleSnapshot)
    }

    func getSnapshot(in context: Context, completion: @escaping (ContinueWatchingEntry) -> Void) {
        let loaded = AnixraSharedContainer.shared.read(
            WidgetContinueWatchingSnapshot.self,
            from: .widgets,
            fileName: WidgetSnapshotFile.continueWatching
        )
        completion(ContinueWatchingEntry(date: Date(), snapshot: loaded ?? (context.isPreview ? Self.sampleSnapshot : nil)))
    }

    func getTimeline(in context: Context, completion: @escaping (Timeline<ContinueWatchingEntry>) -> Void) {
        let loaded = AnixraSharedContainer.shared.read(
            WidgetContinueWatchingSnapshot.self,
            from: .widgets,
            fileName: WidgetSnapshotFile.continueWatching
        )
        let now = Date()
        let entry = ContinueWatchingEntry(date: now, snapshot: loaded)
        let nextUpdate = Calendar.current.date(byAdding: .minute, value: 30, to: now) ?? now.addingTimeInterval(1800)
        completion(Timeline(entries: [entry], policy: .after(nextUpdate)))
    }

    private static let sampleSnapshot = WidgetContinueWatchingSnapshot(
        items: [
            WidgetContinueItem(id: 1, title: "Провожающая в последний путь Фрирен", episodeLabel: "Серия 12", progress: 0.64, updatedAt: Date()),
            WidgetContinueItem(id: 2, title: "Поднятие уровня в одиночку", episodeLabel: "Серия 7", progress: 0.42, updatedAt: Date()),
        ],
        updatedAt: Date()
    )
}

struct ContinueWatchingWidget: Widget {
    let kind: String = WidgetKind.continueWatching

    var body: some WidgetConfiguration {
        StaticConfiguration(kind: kind, provider: ContinueWatchingProvider()) { entry in
            ContinueWatchingWidgetView(entry: entry)
                .containerBackground(.fill.tertiary, for: .widget)
        }
        .configurationDisplayName("Продолжить просмотр")
        .description("Быстрый переход к последним просмотренным сериям в Anixra.")
        .supportedFamilies([.systemSmall, .systemMedium])
    }
}

private struct ContinueWatchingWidgetView: View {
    let entry: ContinueWatchingEntry
    @Environment(\.widgetFamily) private var family

    var body: some View {
        let items = entry.snapshot?.items ?? []
        switch family {
        case .systemSmall:
            smallView(items: items)
        default:
            mediumView(items: items)
        }
    }

    @ViewBuilder
    private func smallView(items: [WidgetContinueItem]) -> some View {
        if let first = items.first {
            VStack(alignment: .leading, spacing: 6) {
                HStack(spacing: 4) {
                    Image(systemName: "play.circle.fill")
                        .foregroundStyle(.tint)
                    Text("Продолжить")
                        .font(.caption2.weight(.semibold))
                        .foregroundStyle(.secondary)
                        .lineLimit(1)
                }

                Spacer(minLength: 2)

                Text(first.title)
                    .font(.footnote.weight(.semibold))
                    .lineLimit(3)
                    .multilineTextAlignment(.leading)

                Text(first.episodeLabel)
                    .font(.caption2)
                    .foregroundStyle(.secondary)
                    .lineLimit(1)

                ProgressView(value: min(1, max(0, first.progress)))
                    .tint(.accentColor)
            }
            .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .leading)
            .widgetURL(WidgetDeepLinks.releaseURL(id: first.id))
        } else {
            emptyState(
                icon: "play.rectangle",
                title: "Продолжить",
                subtitle: "Начните просмотр в Anixra"
            )
            .widgetURL(WidgetDeepLinks.bookmarksURL)
        }
    }

    @ViewBuilder
    private func mediumView(items: [WidgetContinueItem]) -> some View {
        if items.isEmpty {
            emptyState(
                icon: "play.rectangle",
                title: "Продолжить просмотр",
                subtitle: "Откройте любой релиз, чтобы он появился здесь."
            )
            .widgetURL(WidgetDeepLinks.bookmarksURL)
        } else {
            VStack(alignment: .leading, spacing: 8) {
                HStack {
                    Label("Продолжить просмотр", systemImage: "play.circle.fill")
                        .font(.caption.weight(.semibold))
                        .foregroundStyle(.secondary)
                    Spacer()
                    Text("\(items.count)")
                        .font(.caption2.weight(.bold))
                        .foregroundStyle(.tertiary)
                }

                ForEach(items.prefix(3)) { item in
                    Link(destination: WidgetDeepLinks.releaseURL(id: item.id)) {
                        HStack(spacing: 10) {
                            VStack(alignment: .leading, spacing: 2) {
                                Text(item.title)
                                    .font(.caption.weight(.semibold))
                                    .foregroundStyle(.primary)
                                    .lineLimit(1)
                                Text(item.episodeLabel)
                                    .font(.caption2)
                                    .foregroundStyle(.secondary)
                                    .lineLimit(1)
                            }
                            Spacer(minLength: 4)
                            Text("\(Int((min(1, max(0, item.progress)) * 100).rounded()))%")
                                .font(.caption2.weight(.semibold).monospacedDigit())
                                .foregroundStyle(.tint)
                                .padding(.horizontal, 7)
                                .padding(.vertical, 3)
                                .background(.tint.opacity(0.14), in: Capsule())
                        }
                    }
                }
                Spacer(minLength: 0)
            }
            .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .leading)
        }
    }

    private func emptyState(icon: String, title: String, subtitle: String) -> some View {
        VStack(alignment: .leading, spacing: 6) {
            Image(systemName: icon)
                .font(.title3)
                .foregroundStyle(.tint)
            Text(title)
                .font(.footnote.weight(.semibold))
            Text(subtitle)
                .font(.caption2)
                .foregroundStyle(.secondary)
                .lineLimit(2)
        }
        .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .leading)
    }
}

// MARK: - Today Schedule Widget

struct TodayScheduleEntry: TimelineEntry {
    let date: Date
    let snapshot: WidgetScheduleSnapshot?
}

struct TodayScheduleProvider: TimelineProvider {
    func placeholder(in context: Context) -> TodayScheduleEntry {
        TodayScheduleEntry(date: Date(), snapshot: Self.sampleSnapshot)
    }

    func getSnapshot(in context: Context, completion: @escaping (TodayScheduleEntry) -> Void) {
        let loaded = AnixraSharedContainer.shared.read(
            WidgetScheduleSnapshot.self,
            from: .widgets,
            fileName: WidgetSnapshotFile.schedule
        )
        completion(TodayScheduleEntry(date: Date(), snapshot: loaded ?? (context.isPreview ? Self.sampleSnapshot : nil)))
    }

    func getTimeline(in context: Context, completion: @escaping (Timeline<TodayScheduleEntry>) -> Void) {
        let loaded = AnixraSharedContainer.shared.read(
            WidgetScheduleSnapshot.self,
            from: .widgets,
            fileName: WidgetSnapshotFile.schedule
        )
        let now = Date()
        let entry = TodayScheduleEntry(date: now, snapshot: loaded)
        let nextUpdate = Calendar.current.date(byAdding: .hour, value: 1, to: now) ?? now.addingTimeInterval(3600)
        completion(Timeline(entries: [entry], policy: .after(nextUpdate)))
    }

    private static let sampleSnapshot = WidgetScheduleSnapshot(
        weekday: 6,
        weekdayTitle: "Пятница",
        items: [
            WidgetScheduleItem(id: 1, title: "Фрирен", episodeSummary: "12 из 28 эп.", grade: 4.9, category: "Сериал"),
            WidgetScheduleItem(id: 2, title: "Монолог фармацевта", episodeSummary: "18 из 24 эп.", grade: 4.8, category: "Сериал"),
            WidgetScheduleItem(id: 3, title: "Дандадан", episodeSummary: "9 из 12 эп.", grade: 4.7, category: "Сериал"),
        ],
        updatedAt: Date()
    )
}

struct TodayScheduleWidget: Widget {
    let kind: String = WidgetKind.todaySchedule

    var body: some WidgetConfiguration {
        StaticConfiguration(kind: kind, provider: TodayScheduleProvider()) { entry in
            TodayScheduleWidgetView(entry: entry)
                .containerBackground(.fill.tertiary, for: .widget)
        }
        .configurationDisplayName("Расписание на сегодня")
        .description("Релизы, новые серии которых выходят сегодня.")
        .supportedFamilies([.systemSmall, .systemMedium])
    }
}

private struct TodayScheduleWidgetView: View {
    let entry: TodayScheduleEntry
    @Environment(\.widgetFamily) private var family

    var body: some View {
        let snapshot = entry.snapshot
        let items = snapshot?.items ?? []
        let header = snapshot?.weekdayTitle ?? "Сегодня"

        switch family {
        case .systemSmall:
            smallView(header: header, items: items)
        default:
            mediumView(header: header, items: items)
        }
    }

    @ViewBuilder
    private func smallView(header: String, items: [WidgetScheduleItem]) -> some View {
        VStack(alignment: .leading, spacing: 6) {
            HStack(spacing: 4) {
                Image(systemName: "calendar")
                    .foregroundStyle(.tint)
                Text(header)
                    .font(.caption2.weight(.semibold))
                    .foregroundStyle(.secondary)
                    .lineLimit(1)
            }

            if items.isEmpty {
                Spacer(minLength: 2)
                Text("Нет релизов")
                    .font(.footnote.weight(.semibold))
                Text("Откройте расписание в Anixra")
                    .font(.caption2)
                    .foregroundStyle(.secondary)
                    .lineLimit(2)
            } else {
                ForEach(items.prefix(2)) { item in
                    VStack(alignment: .leading, spacing: 1) {
                        Text(item.title)
                            .font(.caption.weight(.semibold))
                            .lineLimit(2)
                        if let ep = item.episodeSummary {
                            Text(ep)
                                .font(.caption2)
                                .foregroundStyle(.secondary)
                                .lineLimit(1)
                        }
                    }
                }
                Spacer(minLength: 0)
            }
        }
        .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .leading)
        .widgetURL(WidgetDeepLinks.scheduleURL)
    }

    @ViewBuilder
    private func mediumView(header: String, items: [WidgetScheduleItem]) -> some View {
        VStack(alignment: .leading, spacing: 7) {
            HStack {
                Label("\(header) · Сегодня", systemImage: "calendar")
                    .font(.caption.weight(.semibold))
                    .foregroundStyle(.secondary)
                Spacer()
                if !items.isEmpty {
                    Text("\(items.count)")
                        .font(.caption2.weight(.bold))
                        .foregroundStyle(.tertiary)
                }
            }

            if items.isEmpty {
                Spacer(minLength: 0)
                Text("На сегодня расписание пока не загружено.")
                    .font(.caption)
                    .foregroundStyle(.secondary)
                Spacer(minLength: 0)
            } else {
                ForEach(items.prefix(4)) { item in
                    Link(destination: WidgetDeepLinks.releaseURL(id: item.id)) {
                        HStack(spacing: 8) {
                            Text(item.title)
                                .font(.caption.weight(.semibold))
                                .foregroundStyle(.primary)
                                .lineLimit(1)
                            Spacer(minLength: 4)
                            if let ep = item.episodeSummary {
                                Text(ep)
                                    .font(.caption2)
                                    .foregroundStyle(.secondary)
                                    .lineLimit(1)
                            } else if let grade = item.grade, grade > 0 {
                                Text(grade.formatted(.number.precision(.fractionLength(1))))
                                    .font(.caption2.weight(.semibold))
                                    .foregroundStyle(.yellow)
                            }
                        }
                    }
                }
                Spacer(minLength: 0)
            }
        }
        .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .leading)
        .widgetURL(WidgetDeepLinks.scheduleURL)
    }
}
