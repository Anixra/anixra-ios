import SwiftUI

/// One panel at a time, over the video. Portrait: a bottom sheet. Landscape:
/// a right-hand column. Tapping the dim area closes it.
struct PlayerPanelContainer: View {
    let panel: PlayerPanel
    let model: PlayerViewModel
    @Environment(\.verticalSizeClass) private var verticalSizeClass

    private var isLandscape: Bool { verticalSizeClass == .compact }

    var body: some View {
        GeometryReader { proxy in
            // The player ignores the safe area, so the panel reads the real
            // window insets itself: in landscape the header must clear the
            // island and the last row the home indicator.
            let insets = PlayerSafeArea.insets
            let width = isLandscape ? min(340, proxy.size.width * 0.55) : proxy.size.width
            // Landscape keeps a 12 pt gutter on every side, so the panel body
            // is the safe height minus both gutters.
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
                    .background(Color(red: 0.09, green: 0.09, blue: 0.11))
                    .clipShape(RoundedRectangle(cornerRadius: 22, style: .continuous))
                    .overlay(
                        RoundedRectangle(cornerRadius: 22, style: .continuous)
                            .strokeBorder(Color.white.opacity(0.08))
                    )
                    .padding(isLandscape ? 12 : 0)
                    .padding(.top, isLandscape ? insets.top : 0)
                    .padding(.bottom, isLandscape ? insets.bottom : 0)
                    .padding(.trailing, isLandscape ? insets.trailing : 0)
            }
        }
        .ignoresSafeArea(edges: isLandscape ? [.vertical, .trailing] : .bottom)
    }

    /// A sheet sized to its content, not one fixed 72% for every panel. The
    /// quality panel with two streams stays small; a long dubber list scrolls
    /// inside the same 70% ceiling.
    private func panelHeight(in size: CGSize) -> CGFloat {
        let maxHeight = min(size.height * 0.7, 640)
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
                    .font(.system(size: 17, weight: .semibold))
                    .foregroundStyle(.white)
                Spacer()
                PlayerIconButton(
                    symbol: "xmark",
                    label: "Закрыть",
                    size: 15,
                    diameter: 40,
                    backgroundOpacity: 0
                ) {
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

/// A 48 pt selection row. Selected rows get a low-opacity fill and a checkmark.
struct PlayerPanelRow: View {
    let title: String
    var subtitle: String?
    var detail: String?
    var isSelected = false
    let action: () -> Void

    var body: some View {
        Button(action: action) {
            HStack(spacing: 12) {
                VStack(alignment: .leading, spacing: 2) {
                    Text(title)
                        .font(.system(size: 15, weight: .medium))
                        .foregroundStyle(.white)
                        .lineLimit(1)
                    if let subtitle {
                        Text(subtitle)
                            .font(.system(size: 12))
                            .foregroundStyle(.white.opacity(0.65))
                            .lineLimit(1)
                    }
                }
                Spacer(minLength: 8)
                if let detail {
                    Text(detail)
                        .font(.system(size: 12))
                        .foregroundStyle(.white.opacity(0.65))
                }
                if isSelected {
                    Image(systemName: "checkmark")
                        .font(.system(size: 14, weight: .semibold))
                        .foregroundStyle(Color.indigo)
                        .accessibilityHidden(true)
                }
            }
            .padding(.horizontal, 14)
            .frame(minHeight: 48)
            .background(
                isSelected ? Color.white.opacity(0.08) : Color.clear,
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
                .font(.system(size: 15, weight: .medium))
                .foregroundStyle(.white)
                .multilineTextAlignment(.center)
            if let message {
                Text(message)
                    .font(.system(size: 12))
                    .foregroundStyle(.white.opacity(0.65))
                    .multilineTextAlignment(.center)
            }
            if let retryTitle, let retry {
                Button(retryTitle, action: retry)
                    .buttonStyle(.bordered)
                    .tint(.white)
                    .controlSize(.small)
            }
        }
        .frame(maxWidth: .infinity)
        .padding(24)
    }
}
