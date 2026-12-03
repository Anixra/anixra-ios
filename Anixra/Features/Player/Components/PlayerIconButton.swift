import SwiftUI

/// One plain icon button with a 44 pt hit area. The player is fully custom, so
/// it does not use the system bordered styles — but it also never nests circles.
struct PlayerIconButton: View {
    let symbol: String
    var label: String
    var size: CGFloat = 21
    var diameter: CGFloat = 44
    var backgroundOpacity: Double = 0.35
    var isEnabled = true
    var hint: String?
    let action: () -> Void

    var body: some View {
        Button(action: action) {
            Image(systemName: symbol)
                .font(.system(size: size, weight: .medium))
                .foregroundStyle(.white)
                .frame(width: diameter, height: diameter)
                .background(Color.black.opacity(backgroundOpacity), in: Circle())
                .contentShape(Circle())
        }
        .buttonStyle(.plain)
        .frame(minWidth: 44, minHeight: 44)
        .opacity(isEnabled ? 1 : 0.45)
        .disabled(!isEnabled)
        .accessibilityLabel(label)
        .accessibilityHint(hint ?? "")
    }
}

struct PlayerChip: View {
    let title: String
    var value: String?
    let action: () -> Void

    var body: some View {
        Button(action: action) {
            HStack(spacing: 6) {
                Text(title)
                    .font(.system(size: 13, weight: .medium))
                    .foregroundStyle(.white)
                if let value, !value.isEmpty {
                    Text(value)
                        .font(.system(size: 12))
                        .foregroundStyle(.white.opacity(0.65))
                        .lineLimit(1)
                        .frame(maxWidth: 150, alignment: .leading)
                }
            }
            .padding(.horizontal, 12)
            .frame(height: 36)
            .background(Color.white.opacity(0.10), in: Capsule())
        }
        .buttonStyle(.plain)
        .frame(minHeight: 44)
        .accessibilityLabel(value.map { "\(title): \($0)" } ?? title)
    }
}

/// The four parameter chips. Shared by the landscape bottom bar and the
/// portrait info section, so both open the same panels.
struct PlayerParameterChips: View {
    let model: PlayerViewModel

    var body: some View {
        HStack(spacing: 8) {
            PlayerChip(
                title: "Серии",
                value: model.selectedEpisode.map { "\($0.position)" }
            ) {
                model.open(.episodes)
            }
            PlayerChip(title: "Озвучка", value: model.selectedDubber?.name) {
                model.open(.dubbers)
            }
            PlayerChip(title: "Источник", value: model.selectedSource?.name) {
                model.open(.sources)
            }
            PlayerChip(title: "Качество", value: model.selectedStream?.quality) {
                model.open(.quality)
            }
        }
    }
}
