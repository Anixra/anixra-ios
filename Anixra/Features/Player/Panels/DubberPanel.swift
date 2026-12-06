import SwiftUI

struct DubberPanel: View {
    let model: PlayerViewModel

    var body: some View {
        ScrollView {
            switch model.dubbersState {
            case .idle, .loading:
                PlayerPanelMessage(title: "Загрузка озвучек…")
            case .failed(let message):
                PlayerPanelMessage(
                    title: "Озвучки не загрузились",
                    message: message,
                    retryTitle: "Повторить",
                    retry: { model.retry() }
                )
            case .empty:
                PlayerPanelMessage(title: "Озвучек нет")
            case .loaded:
                let groups = PlaybackSelectionPolicy.partitionedDubbers(model.dubbers)
                LazyVStack(alignment: .leading, spacing: 2) {
                    if !groups.voiceovers.isEmpty {
                        if !groups.subtitles.isEmpty {
                            sectionHeader("Озвучки", count: groups.voiceovers.count)
                        }
                        ForEach(groups.voiceovers) { dubber in
                            dubberRow(dubber, isSubtitle: false)
                        }
                    }

                    if !groups.subtitles.isEmpty {
                        if !groups.voiceovers.isEmpty {
                            Divider()
                                .overlay(.white.opacity(0.14))
                                .padding(.vertical, 6)
                                .padding(.horizontal, 8)
                        }
                        sectionHeader("Субтитры", count: groups.subtitles.count)
                        ForEach(groups.subtitles) { dubber in
                            dubberRow(dubber, isSubtitle: true)
                        }
                    }
                }
                .padding(8)
            }
        }
    }

    private func sectionHeader(_ title: String, count: Int) -> some View {
        HStack(spacing: 6) {
            Text(title)
                .font(.caption.weight(.semibold))
                .foregroundStyle(.white.opacity(0.62))
                .textCase(.uppercase)
            Text("\(count)")
                .font(.caption2.weight(.semibold).monospacedDigit())
                .foregroundStyle(.white.opacity(0.45))
        }
        .padding(.horizontal, 12)
        .padding(.top, 4)
        .padding(.bottom, 4)
    }

    private func dubberRow(_ dubber: Dubber, isSubtitle: Bool) -> some View {
        PlayerPanelRow(
            title: dubber.name,
            subtitle: dubber.episodesCount > 0
                ? RussianPlural.episodes(dubber.episodesCount)
                : RussianPlural.views(dubber.viewCount),
            detail: isSubtitle ? "Субтитры" : nil,
            isSelected: model.selectedDubber?.id == dubber.id
        ) {
            model.select(dubber: dubber)
        }
    }
}
