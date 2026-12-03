import SwiftUI

struct EpisodePanel: View {
    let model: PlayerViewModel

    var body: some View {
        ScrollView {
            switch model.episodesState {
            case .idle, .loading:
                PlayerPanelMessage(title: "Загрузка серий…")
            case .failed(let message):
                PlayerPanelMessage(
                    title: "Серии не загрузились",
                    message: message,
                    retryTitle: "Повторить",
                    retry: { model.retry() }
                )
            case .empty:
                PlayerPanelMessage(
                    title: "Серий нет",
                    message: "Источник пока не отдал ни одной серии",
                    retryTitle: "Повторить",
                    retry: { model.retry() }
                )
            case .loaded:
                PlayerEpisodeGrid(model: model)
                    .padding(16)
            }
        }
    }
}
