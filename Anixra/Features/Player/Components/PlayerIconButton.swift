import SwiftUI

/// One plain icon button with a 44 pt hit area. The player is fully custom, so
/// it does not use the system bordered styles — but it also never nests circles.
struct PlayerIconButton: View {
    let symbol: String
    var label: String
    var size: CGFloat = 21
    var diameter: CGFloat = 44
    var backgroundOpacity: Double = 0.35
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
        .accessibilityLabel(label)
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
