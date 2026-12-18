import SwiftUI

/// Dedicated Schedule subpage (`AppRoute.schedule`), modelled on Android's
/// `ScheduleUiController`: orders days starting from today, shows the official
/// schedule disclaimer, displays episode progress per release, and supports
/// day filtering and instant search.
struct ScheduleScreenView: View {
    struct DaySpec: Identifiable, Hashable, Sendable {
        let weekday: Int // Calendar weekday: 2 = Mon ... 7 = Sat, 1 = Sun
        let shortTitle: String
        let fullTitle: String

        var id: Int { weekday }
    }

    nonisolated static let orderedWeekdays: [DaySpec] = [
        DaySpec(weekday: 2, shortTitle: "Пн", fullTitle: "Понедельник"),
        DaySpec(weekday: 3, shortTitle: "Вт", fullTitle: "Вторник"),
        DaySpec(weekday: 4, shortTitle: "Ср", fullTitle: "Среда"),
        DaySpec(weekday: 5, shortTitle: "Чт", fullTitle: "Четверг"),
        DaySpec(weekday: 6, shortTitle: "Пт", fullTitle: "Пятница"),
        DaySpec(weekday: 7, shortTitle: "Сб", fullTitle: "Суббота"),
        DaySpec(weekday: 1, shortTitle: "Вс", fullTitle: "Воскресенье"),
    ]

    /// Rotates the week so today comes first, matching `ScheduleUiController`.
    nonisolated static func daysStartingToday(todayWeekday: Int = Calendar.current.component(.weekday, from: Date())) -> [DaySpec] {
        guard let startIdx = orderedWeekdays.firstIndex(where: { $0.weekday == todayWeekday }) else {
            return orderedWeekdays
        }
        return Array(orderedWeekdays[startIdx...]) + Array(orderedWeekdays[..<startIdx])
    }

    @Environment(AppEnvironment.self) private var environment
    @AppStorage("schedule.hintDismissed.v1") private var hintDismissed = false
    @State private var schedule: ScheduleResponse?
    @State private var isLoading = false
    @State private var errorMessage: String?
    @State private var selectedWeekday: Int? = nil // nil = Все дни (начиная с сегодня)
    @State private var query = ""

    private var todayWeekday: Int {
        Calendar.current.component(.weekday, from: Date())
    }

    private var trimmedQuery: String {
        query.trimmingCharacters(in: .whitespacesAndNewlines)
    }

    var body: some View {
        ScrollView {
            LazyVStack(alignment: .leading, spacing: 20) {
                AnixraInlineSearchField(text: $query, prompt: "Поиск аниме в расписании")
                    .padding(.horizontal, 16)
                if !hintDismissed {
                    hintBanner
                }

                dayFilterBar

                if let schedule {
                    scheduleSections(schedule)
                } else if isLoading {
                    ProgressView("Загрузка расписания…")
                        .frame(maxWidth: .infinity, minHeight: 280)
                } else if let errorMessage {
                    ErrorRetryView(message: errorMessage) {
                        Task { await load(refresh: true) }
                    }
                    .padding(.horizontal, 16)
                }
            }
            .padding(.top, 8)
            .padding(.bottom, 28)
        }
        .scrollEdgeEffectStyle(.soft, for: .top)
        .navigationTitle("Расписание")
        .navigationBarTitleDisplayMode(.inline)
        .refreshable { await load(refresh: true) }
        .task {
            if schedule == nil {
                await load(refresh: false)
            }
        }
    }

    private var hintBanner: some View {
        HStack(alignment: .top, spacing: 12) {
            Image(systemName: "calendar.badge.clock")
                .font(.title3)
                .foregroundStyle(Color.accentColor)
                .padding(.top, 2)

            Text("В расписании указаны дни недели, в которые выходят новые серии представленных релизов в Японии и Китае. Уже переведённые серии в озвучке и субтитрах появляются позже.")
                .font(.footnote)
                .foregroundStyle(.secondary)
                .fixedSize(horizontal: false, vertical: true)

            Button {
                withAnimation(.snappy) { hintDismissed = true }
            } label: {
                Image(systemName: "xmark")
                    .font(.caption.weight(.bold))
                    .foregroundStyle(.secondary)
                    .padding(6)
            }
            .buttonStyle(.plain)
            .accessibilityLabel("Скрыть подсказку")
        }
        .padding(14)
        .anixraCardSurface(cornerRadius: 16)
        .padding(.horizontal, 16)
    }

    private var dayFilterBar: some View {
        ScrollView(.horizontal, showsIndicators: false) {
            GlassEffectContainer(spacing: 8) {
                HStack(spacing: 8) {
                    Button {
                        AnixraHaptics.chipToggle(isSelected: false)
                        selectedWeekday = nil
                    } label: {
                        Text("Все дни")
                            .anixraFilterChip(isSelected: selectedWeekday == nil)
                    }
                    .buttonStyle(.plain)

                    ForEach(Self.daysStartingToday(todayWeekday: todayWeekday)) { day in
                        Button {
                            AnixraHaptics.chipToggle()
                            selectedWeekday = day.weekday
                        } label: {
                            HStack(spacing: 5) {
                                Text(day.shortTitle)
                                if day.weekday == todayWeekday {
                                    Circle()
                                        .fill(selectedWeekday == day.weekday ? .white : Color.accentColor)
                                        .frame(width: 6, height: 6)
                                }
                            }
                            .anixraFilterChip(isSelected: selectedWeekday == day.weekday)
                        }
                        .buttonStyle(.plain)
                    }
                }
            }
        }
        .contentMargins(.horizontal, 16, for: .scrollContent)
    }

    @ViewBuilder
    private func scheduleSections(_ response: ScheduleResponse) -> some View {
        let days: [DaySpec] = {
            let rotated = Self.daysStartingToday(todayWeekday: todayWeekday)
            if let selectedWeekday {
                return rotated.filter { $0.weekday == selectedWeekday }
            }
            return rotated
        }()

        let visibleGroups: [(DaySpec, [AnimeRelease])] = days.compactMap { day in
            let items = filtered(response.releases(for: day.weekday))
            return items.isEmpty ? nil : (day, items)
        }

        if visibleGroups.isEmpty {
            ContentUnavailableView(
                trimmedQuery.isEmpty ? "Расписание пусто" : "Ничего не найдено",
                systemImage: "calendar",
                description: Text(trimmedQuery.isEmpty
                    ? "На выбранный день нет выходящих серий"
                    : "По запросу «\(trimmedQuery)» нет тайтлов в расписании")
            )
            .frame(maxWidth: .infinity, minHeight: 240)
            .padding(.horizontal, 16)
        } else {
            ForEach(visibleGroups, id: \.0.id) { day, items in
                VStack(alignment: .leading, spacing: 12) {
                    HStack(spacing: 8) {
                        Text(day.fullTitle)
                            .font(.title3.weight(.bold))
                        if day.weekday == todayWeekday {
                            Text("Сегодня")
                                .font(.caption.weight(.semibold))
                                .foregroundStyle(.white)
                                .padding(.horizontal, 8)
                                .padding(.vertical, 3)
                                .background(Color.accentColor, in: Capsule())
                        }
                        Spacer()
                        Text("\(items.count)")
                            .font(.subheadline.weight(.semibold))
                            .foregroundStyle(.secondary)
                    }
                    .padding(.horizontal, 16)

                    if selectedWeekday != nil || !trimmedQuery.isEmpty {
                        VStack(spacing: 10) {
                            ForEach(items) { release in
                                scheduleRowCard(release)
                            }
                        }
                        .padding(.horizontal, 16)
                    } else {
                        ScrollView(.horizontal, showsIndicators: false) {
                            LazyHStack(alignment: .top, spacing: 12) {
                                ForEach(items) { release in
                                    schedulePosterCard(release)
                                }
                            }
                        }
                        .contentMargins(.horizontal, 16, for: .scrollContent)
                    }
                }
            }
        }
    }

    private func schedulePosterCard(_ release: AnimeRelease) -> some View {
        NavigationLink(value: AppRoute.release(release.id)) {
            VStack(alignment: .leading, spacing: 6) {
                Color.clear
                    .frame(width: 136, height: 196)
                    .overlay {
                        PosterImage(url: release.imageURL)
                    }
                    .overlay(alignment: .bottomLeading) {
                        if let epBadge = episodeProgressText(for: release) {
                            Text(epBadge)
                                .font(.caption2.weight(.semibold))
                                .foregroundStyle(.white)
                                .padding(.horizontal, 7)
                                .padding(.vertical, 4)
                                .background(.black.opacity(0.72), in: Capsule())
                                .padding(8)
                        }
                    }
                    .clipShape(RoundedRectangle(cornerRadius: 14, style: .continuous))

                Text(release.title)
                    .font(.caption.weight(.semibold))
                    .foregroundStyle(.primary)
                    .lineLimit(2)
                    .multilineTextAlignment(.leading)
                    .frame(width: 136, alignment: .leading)
            }
        }
        .buttonStyle(.plain)
    }

    private func scheduleRowCard(_ release: AnimeRelease) -> some View {
        NavigationLink(value: AppRoute.release(release.id)) {
            HStack(spacing: 12) {
                PosterImage(url: release.imageURL)
                    .frame(width: 58, height: 84)
                    .clipShape(RoundedRectangle(cornerRadius: 10, style: .continuous))

                VStack(alignment: .leading, spacing: 4) {
                    Text(release.title)
                        .font(.subheadline.weight(.semibold))
                        .lineLimit(2)
                        .multilineTextAlignment(.leading)

                    if let epText = episodeProgressText(for: release) {
                        Text(epText)
                            .font(.caption.weight(.medium))
                            .foregroundStyle(Color.accentColor)
                    }

                    HStack(spacing: 6) {
                        if release.grade > 0 {
                            Label(
                                release.grade.formatted(.number.precision(.fractionLength(1))),
                                systemImage: "star.fill"
                            )
                            .foregroundStyle(.yellow)
                        }
                        if let category = release.category?.name, !category.isEmpty {
                            Text(category)
                                .foregroundStyle(.secondary)
                        }
                    }
                    .font(.caption)
                }

                Spacer(minLength: 4)
                Image(systemName: "chevron.right")
                    .font(.caption.weight(.semibold))
                    .foregroundStyle(.tertiary)
            }
            .padding(10)
            .anixraCardSurface(cornerRadius: 16)
        }
        .buttonStyle(.plain)
    }

    private func episodeProgressText(for release: AnimeRelease) -> String? {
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

    private func filtered(_ items: [AnimeRelease]) -> [AnimeRelease] {
        guard !trimmedQuery.isEmpty else { return items }
        return items.filter {
            $0.title.localizedCaseInsensitiveContains(trimmedQuery)
                || $0.titleOriginal.localizedCaseInsensitiveContains(trimmedQuery)
        }
    }

    private func load(refresh: Bool) async {
        guard !isLoading else { return }
        isLoading = true
        errorMessage = nil
        defer { isLoading = false }
        do {
            let loaded = try await environment.api.schedule()
            schedule = loaded
            WidgetSnapshotSync.syncSchedule(loaded)
        } catch {
            if !(error is CancellationError) {
                errorMessage = descriptiveMessage(for: error)
            }
        }
    }
}
