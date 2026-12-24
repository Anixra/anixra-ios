import SwiftUI

/// Non-blocking inline banner shown when the device is offline, keeping local
/// bookmarks, history, and downloaded episodes directly accessible.
struct OfflineStatusBanner: View {
    let onOpenDownloads: () -> Void

    var body: some View {
        HStack(spacing: 12) {
            Image(systemName: "wifi.slash")
                .font(.body.weight(.semibold))
                .foregroundStyle(.orange)
                .frame(width: 28, height: 28)

            VStack(alignment: .leading, spacing: 2) {
                Text("Нет подключения к сети")
                    .font(.subheadline.weight(.semibold))
                    .foregroundStyle(.primary)
                Text("Локальные закладки, история и загрузки доступны офлайн")
                    .font(.caption)
                    .foregroundStyle(.secondary)
                    .lineLimit(2)
            }

            Spacer(minLength: 4)

            Button {
                AnixraHaptics.light()
                onOpenDownloads()
            } label: {
                Label("Загрузки", systemImage: "arrow.down.circle.fill")
                    .font(.caption.weight(.semibold))
                    .foregroundStyle(Color.accentColor)
                    .labelStyle(.titleAndIcon)
                    .padding(.horizontal, 10)
                    .padding(.vertical, 6)
                    .background(Color.accentColor.opacity(0.14), in: Capsule())
            }
            .buttonStyle(.plain)
            .accessibilityLabel("Открыть офлайн-загрузки")
        }
        .padding(.horizontal, 14)
        .padding(.vertical, 12)
        .anixraCardSurface(cornerRadius: 16)
    }
}
