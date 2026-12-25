import SwiftUI

/// Semi-circular arc donut chart matching the official Anixart 11.1 profile
/// "В списках" statistics card, built natively with `Circle().trim(...)`.
struct ProfileListArcChart: View {
    struct Segment: Identifiable, Sendable {
        let id: String
        let value: Int
        let color: Color
    }

    struct ArcRange: Identifiable, Equatable {
        let id: String
        let start: CGFloat
        let end: CGFloat
        let color: Color
    }

    let segments: [Segment]
    let total: Int
    let onInfoTap: () -> Void

    private nonisolated static let totalSweepDegrees: Double = 210
    private static let startAngleDegrees: Double = 165
    private nonisolated static let arcFraction: CGFloat = CGFloat(totalSweepDegrees / 360.0)
    private nonisolated static let gapFraction: CGFloat = 0.018

    nonisolated static func arcRanges(for segments: [Segment]) -> [ArcRange] {
        let nonEmpty = segments.filter { $0.value > 0 }
        let sum = nonEmpty.reduce(0) { $0 + $1.value }
        guard sum > 0 else { return [] }
        if nonEmpty.count == 1, let only = nonEmpty.first {
            return [ArcRange(id: only.id, start: 0, end: 1, color: only.color)]
        }
        let totalGap = gapFraction * CGFloat(nonEmpty.count - 1)
        let usable = max(0.05, 1.0 - totalGap)
        var cursor: CGFloat = 0
        var ranges: [ArcRange] = []
        ranges.reserveCapacity(nonEmpty.count)
        for (index, segment) in nonEmpty.enumerated() {
            let proportion = CGFloat(segment.value) / CGFloat(sum)
            let span = max(0.01, usable * proportion)
            let end = min(1.0, cursor + span)
            ranges.append(ArcRange(id: segment.id, start: cursor, end: end, color: segment.color))
            cursor = end + (index < nonEmpty.count - 1 ? gapFraction : 0)
        }
        return ranges
    }

    var body: some View {
        let ranges = Self.arcRanges(for: segments)
        VStack(spacing: 4) {
            HStack {
                Text("В списках")
                    .font(.subheadline.weight(.semibold))
                    .foregroundStyle(.primary)
                Spacer()
                Button {
                    onInfoTap()
                } label: {
                    Image(systemName: "info.circle")
                        .font(.body)
                        .foregroundStyle(.secondary)
                        .frame(width: 28, height: 28)
                        .contentShape(Circle())
                }
                .buttonStyle(.plain)
                .accessibilityLabel("Как работает статистика")
            }

            ZStack {
                Circle()
                    .trim(from: 0, to: Self.arcFraction)
                    .stroke(
                        Color.primary.opacity(0.08),
                        style: StrokeStyle(lineWidth: 16, lineCap: .round)
                    )
                    .rotationEffect(.degrees(Self.startAngleDegrees))

                ForEach(ranges) { range in
                    Circle()
                        .trim(from: range.start * Self.arcFraction, to: range.end * Self.arcFraction)
                        .stroke(
                            range.color,
                            style: StrokeStyle(lineWidth: 16, lineCap: .round)
                        )
                        .rotationEffect(.degrees(Self.startAngleDegrees))
                }

                VStack(spacing: 2) {
                    Text(total.formatted())
                        .font(.system(size: 32, weight: .bold, design: .rounded))
                        .monospacedDigit()
                        .foregroundStyle(.primary)
                    Text("релизов")
                        .font(.caption)
                        .foregroundStyle(.secondary)
                }
                .offset(y: 10)
            }
            .frame(width: 192, height: 148)
            .padding(.bottom, -12)
        }
        .padding(.horizontal, 12)
        .padding(.top, 10)
        .padding(.bottom, 12)
        .background(Color(uiColor: .tertiarySystemGroupedBackground), in: RoundedRectangle(cornerRadius: 14, style: .continuous))
    }
}

/// Native iOS 26 full-height sheet explaining how profile statistics are computed.
struct ProfileStatisticsInfoSheet: View {
    @Environment(\.dismiss) private var dismiss

    var body: some View {
        NavigationStack {
            ScrollView {
                VStack(alignment: .leading, spacing: 14) {
                    infoCard(
                        icon: "chart.pie.fill",
                        tint: .indigo,
                        title: "Списки и прогресс",
                        text: "Здесь собираются данные о количестве релизов в ваших списках, просмотренных сериях, времени просмотра и жанровых предпочтениях."
                    )
                    infoCard(
                        icon: "clock.arrow.circlepath",
                        tint: .blue,
                        title: "Ежедневный пересчёт",
                        text: "Просмотренные серии, время и предпочтения пересчитываются раз в сутки на основе релизов из списка «Просмотрено»."
                    )
                    infoCard(
                        icon: "sparkles",
                        tint: .pink,
                        title: "Жанры, аудитория и темы",
                        text: "Предпочтения рассчитываются, если в списке «Просмотрено» не менее 10 релизов. Отображаются до 3 основных жанров и по одному для аудитории и тематики."
                    )
                    infoCard(
                        icon: "info.circle.fill",
                        tint: .green,
                        title: "Пример",
                        text: "Если вы добавили сериал из 26 серий по 24 минуты в «Просмотрено», на следующий день к статистике прибавятся ~10,4 часа и 26 серий."
                    )
                }
                .padding(16)
            }
            .navigationTitle("Как работает статистика")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .confirmationAction) {
                    Button("Понятно") { dismiss() }
                        .fontWeight(.semibold)
                }
            }
        }
        .presentationDetents([.large])
    }

    private func infoCard(icon: String, tint: Color, title: String, text: String) -> some View {
        HStack(alignment: .top, spacing: 12) {
            RoundedRectangle(cornerRadius: 10, style: .continuous)
                .fill(tint.opacity(0.16))
                .frame(width: 34, height: 34)
                .overlay {
                    Image(systemName: icon)
                        .font(.subheadline.weight(.semibold))
                        .foregroundStyle(tint)
                }
            VStack(alignment: .leading, spacing: 4) {
                Text(title)
                    .font(.subheadline.weight(.semibold))
                    .foregroundStyle(.primary)
                Text(text)
                    .font(.subheadline)
                    .foregroundStyle(.secondary)
                    .fixedSize(horizontal: false, vertical: true)
            }
            Spacer(minLength: 0)
        }
        .padding(14)
        .anixraCardSurface(cornerRadius: 16)
    }
}
