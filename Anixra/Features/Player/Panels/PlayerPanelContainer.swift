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
            let width = isLandscape ? min(340, proxy.size.width * 0.55) : proxy.size.width
            let height = isLandscape ? proxy.size.height : min(proxy.size.height * 0.72, 640)

            ZStack(alignment: isLandscape ? .trailing : .bottom) {
                Color.black.opacity(0.35)
                    .ignoresSafeArea()
                    .onTapGesture { model.closePanel() }

                panelBody
                    .frame(width: width, height: height)
                    .background(Color(red: 0.09, green: 0.09, blue: 0.11))
                    .clipShape(RoundedRectangle(cornerRadius: 22, style: .continuous))
                    .overlay(
                        RoundedRectangle(cornerRadius: 22, style: .continuous)
                            .strokeBorder(Color.white.opacity(0.08))
                    )
                    .padding(isLandscape ? 12 : 0)
            }
        }
        .ignoresSafeArea(edges: isLandscape ? [.vertical, .trailing] : .bottom)
    }

    private var panelBody: some View {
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
