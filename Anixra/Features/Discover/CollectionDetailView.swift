import SwiftUI

/// Collections only expose their preview titles to a guest. This screen shows
/// exactly that preview — it never pretends to know the full list.
struct CollectionDetailView: View {
    let title: String
    let details: String
    let image: URL?
    let releases: [AnimeRelease]

    @Environment(\.dismiss) private var dismiss

    var body: some View {
        NavigationStack {
            ScrollView {
                LazyVStack(alignment: .leading, spacing: 18) {
                    Color.clear
                        .aspectRatio(16.0 / 9.0, contentMode: .fit)
                        .overlay { PosterImage(url: image) }
                        .overlay {
                            LinearGradient(
                                colors: [.clear, .black.opacity(0.55)],
                                startPoint: .center,
                                endPoint: .bottom
                            )
                            .allowsHitTesting(false)
                        }
                        .clipShape(RoundedRectangle(cornerRadius: 20, style: .continuous))
                        .padding(.horizontal, 16)

                    VStack(alignment: .leading, spacing: 8) {
                        Text(title)
                            .font(.title2.weight(.bold))
                        if !details.isEmpty {
                            Text(details)
                                .font(.subheadline)
                                .foregroundStyle(.secondary)
                        }
                    }
                    .padding(.horizontal, 16)

                    if releases.isEmpty {
                        ContentUnavailableView(
                            "Предпросмотр недоступен",
                            systemImage: "square.stack",
                            description: Text("Сервер не вернул тайтлы коллекции")
                        )
                        .frame(maxWidth: .infinity, minHeight: 220)
                    } else {
                        ReleaseGrid(releases: releases)
                    }
                }
                .padding(.bottom, 24)
            }
            .appRouteDestinations()
            .navigationTitle("Коллекция")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .confirmationAction) {
                    Button("Закрыть") { dismiss() }
                }
            }
        }
    }
}
