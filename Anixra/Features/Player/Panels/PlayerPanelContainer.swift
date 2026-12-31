import SwiftUI

/// One Liquid Glass panel at a time, over the video. Portrait: a bottom sheet.
/// Landscape: a right-hand floating column. Tapping the dim area closes it.
struct PlayerPanelContainer: View {
    let panel: PlayerPanel
    let model: PlayerViewModel
    @Environment(\.verticalSizeClass) private var verticalSizeClass

    private var isLandscape: Bool { verticalSizeClass == .compact }

    var body: some View {
        GeometryReader { proxy in
            let insets = PlayerSafeArea.insets
            let width = isLandscape ? min(340, proxy.size.width * 0.55) : proxy.size.width
            let height = isLandscape
                ? max(proxy.size.height - insets.top - insets.bottom - 24, 0)
                : panelHeight(in: proxy.size)

            ZStack(alignment: isLandscape ? .trailing : .bottom) {
                Button {
                    model.closePanel()
                } label: {
                    Color.black.opacity(0.35)
                }
                .buttonStyle(.plain)
                .accessibilityLabel("Закрыть панель")

                panelBody(bottomInset: isLandscape ? 0 : insets.bottom)
                    .frame(width: width, height: height)
                    .glassEffect(
                        .regular.tint(Color.black.opacity(0.42)),
                        in: RoundedRectangle(cornerRadius: 26, style: .continuous)
                    )
                    .padding(isLandscape ? 12 : 0)
                    .padding(.top, isLandscape ? insets.top : 0)
                    .padding(.bottom, isLandscape ? insets.bottom : 0)
                    .padding(.trailing, isLandscape ? insets.right : 0)
            }
        }
        .ignoresSafeArea(edges: isLandscape ? [.vertical, .trailing] : .bottom)
    }

    private func panelHeight(in size: CGSize) -> CGFloat {
        let maxHeight = min(size.height * 0.72, 640)
        let rows: Int
        switch panel {
        case .episodes:
            let count = max(model.episodes.count, 1)
            rows = min(max((count + 4) / 5, 1), 6)
        case .dubbers:
            rows = min(max(model.dubbers.count, 1), 6)
        case .sources:
            rows = max(model.sources.count, 1)
        case .quality:
            rows = max(model.streams.count, 1)
        case .settings:
            rows = 8
        }
        let content = 56 + CGFloat(rows) * 48 + 24
        return min(max(content, 200), maxHeight)
    }

    private func panelBody(bottomInset: CGFloat) -> some View {
        VStack(spacing: 0) {
            HStack {
                Text(panel.title)
                    .font(.headline)
                    .foregroundStyle(.white)
                Spacer()
                PlayerIconButton(
                    symbol: "xmark",
                    label: "Закрыть",
                    size: 14,
                    diameter: 36,
                    usesGlass: true
                ) {
                    AnixraHaptics.light()
                    model.closePanel()
                }
            }
            .padding(.horizontal, 16)
            .padding(.top, 12)
            .padding(.bottom, 4)

            switch panel {
            case .episodes:
                EpisodePanel(model: model)
            case .dubbers:
                DubberPanel(model: model)
            case .sources:
                SourcePanel(model: model)
            case .quality:
                QualityPanel(model: model)
            case .settings:
                PlayerSettingsPanel(model: model)
            }
        }
        .padding(.bottom, bottomInset)
    }
}

/// A 48 pt selection row. Selected rows highlight with the user's accent tint.
struct PlayerPanelRow: View {
    let title: String
    var subtitle: String?
    var detail: String?
    var isSelected = false
    let action: () -> Void

    var body: some View {
        Button {
            AnixraHaptics.selection()
            action()
        } label: {
            HStack(spacing: 12) {
                VStack(alignment: .leading, spacing: 2) {
                    Text(title)
                        .font(.subheadline.weight(.medium))
                        .foregroundStyle(.white)
                        .lineLimit(1)
                    if let subtitle {
                        Text(subtitle)
                            .font(.caption)
                            .foregroundStyle(.white.opacity(0.65))
                            .lineLimit(1)
                    }
                }
                Spacer(minLength: 8)
                if let detail {
                    Text(detail)
                        .font(.caption)
                        .foregroundStyle(.white.opacity(0.65))
                }
                if isSelected {
                    Image(systemName: "checkmark")
                        .font(.subheadline.weight(.semibold))
                        .foregroundStyle(Color.accentColor)
                        .accessibilityHidden(true)
                }
            }
            .padding(.horizontal, 14)
            .frame(minHeight: 48)
            .background(
                isSelected ? Color.accentColor.opacity(0.18) : Color.clear,
                in: RoundedRectangle(cornerRadius: 12, style: .continuous)
            )
            .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        .accessibilityAddTraits(isSelected ? .isSelected : [])
    }
}

struct PlayerPanelMessage: View {
    let title: String
    var message: String?
    var retryTitle: String?
    var retry: (() -> Void)?

    var body: some View {
        VStack(spacing: 10) {
            Image(systemName: "tray")
                .font(.title3)
                .foregroundStyle(.white.opacity(0.5))
            Text(title)
                .font(.subheadline.weight(.medium))
                .foregroundStyle(.white)
                .multilineTextAlignment(.center)
            if let message {
                Text(message)
                    .font(.caption)
                    .foregroundStyle(.white.opacity(0.65))
                    .multilineTextAlignment(.center)
            }
            if let retryTitle, let retry {
                Button(retryTitle, action: retry)
                    .buttonStyle(.glass)
                    .controlSize(.small)
            }
        }
        .frame(maxWidth: .infinity)
        .padding(24)
    }
}
