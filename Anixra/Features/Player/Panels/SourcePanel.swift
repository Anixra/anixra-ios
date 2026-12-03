import SwiftUI

struct SourcePanel: View {
    let model: PlayerViewModel

    var body: some View {
        ScrollView {
            switch model.sourcesState {
            case .idle, .loading:
                PlayerPanelMessage(title: "Загрузка источников…")
            case .failed(let message):
                PlayerPanelMessage(
                    title: "Источники не загрузились",
                    message: message,
                    retryTitle: "Повторить",
                    retry: { model.retry() }
                )
            case .empty:
                PlayerPanelMessage(
                    title: "Источников нет",
                    message: "У этой озвучки нет доступных видеоисточников"
                )
            case .loaded:
                LazyVStack(spacing: 2) {
                    ForEach(model.sources) { source in
                        PlayerPanelRow(
                            title: source.name,
                            subtitle: RussianPlural.episodes(source.episodesCount),
                            isSelected: model.selectedSource?.id == source.id
                        ) {
                            model.select(source: source)
                        }
                    }
                }
                .padding(8)
            }
        }
    }
}
