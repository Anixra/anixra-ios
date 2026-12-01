import SwiftUI

/// Only the qualities the extractor actually returned. No invented "Auto".
struct QualityPanel: View {
    let model: PlayerViewModel

    var body: some View {
        ScrollView {
            if model.streams.isEmpty {
                PlayerPanelMessage(
                    title: "Качество недоступно",
                    message: "Источник не отдал ни одного потока"
                )
            } else {
                LazyVStack(spacing: 2) {
                    ForEach(model.streams) { stream in
                        PlayerPanelRow(
                            title: stream.quality,
                            subtitle: stream.kind == .hls ? "HLS" : "MP4",
                            isSelected: model.selectedStream?.id == stream.id
                        ) {
                            model.select(stream: stream)
                        }
                    }
                }
                .padding(8)
            }
        }
    }
}
