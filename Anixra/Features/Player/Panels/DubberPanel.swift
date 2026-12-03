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
                LazyVStack(spacing: 2) {
                    ForEach(model.dubbers) { dubber in
                        PlayerPanelRow(
                            title: dubber.name,
                            subtitle: dubber.episodesCount > 0
                                ? RussianPlural.episodes(dubber.episodesCount)
                                : RussianPlural.views(dubber.viewCount),
                            detail: dubber.isSub ? "Субтитры" : nil,
                            isSelected: model.selectedDubber?.id == dubber.id
                        ) {
                            model.select(dubber: dubber)
                        }
                    }
                }
                .padding(8)
            }
        }
    }
}
