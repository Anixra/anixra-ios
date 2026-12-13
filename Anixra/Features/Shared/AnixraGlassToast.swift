import SwiftUI

/// Centralized floating iOS 26 Liquid Glass capsule banner queue for brief notices,
/// warnings, and non-blocking errors (optionally paired with a "Подробнее" action).
@Observable
@MainActor
final class AnixraToastCenter {
    enum Style: Equatable, Sendable {
        case info
        case success
        case warning
        case error

        var defaultIcon: String {
            switch self {
            case .info: "info.circle.fill"
            case .success: "checkmark.circle.fill"
            case .warning: "exclamationmark.triangle.fill"
            case .error: "xmark.octagon.fill"
            }
        }

        var tintColor: Color {
            switch self {
            case .info: Color.accentColor
            case .success: .green
            case .warning: .orange
            case .error: .red
            }
        }
    }

    struct Item: Identifiable, Equatable {
        let id: UUID
        let style: Style
        let title: String
        let subtitle: String?
        let icon: String
        let actionTitle: String?
        let duration: TimeInterval
    }

    private(set) var current: Item?

    @ObservationIgnored private var actionsByID: [UUID: @MainActor () -> Void] = [:]
    @ObservationIgnored private var dismissTask: Task<Void, Never>?

    func show(
        _ title: String,
        subtitle: String? = nil,
        style: Style = .info,
        icon: String? = nil,
        duration: TimeInterval? = nil,
        actionTitle: String? = nil,
        action: (@MainActor () -> Void)? = nil
    ) {
        let trimmedTitle = title.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !trimmedTitle.isEmpty else { return }

        let resolvedDuration = duration ?? (actionTitle != nil ? 4.5 : 3.2)
        let id = UUID()
        let item = Item(
            id: id,
            style: style,
            title: trimmedTitle,
            subtitle: subtitle?.trimmingCharacters(in: .whitespacesAndNewlines),
            icon: icon ?? style.defaultIcon,
            actionTitle: actionTitle,
            duration: resolvedDuration
        )

        dismissTask?.cancel()
        actionsByID.removeAll()
        if let action {
            actionsByID[id] = action
        }

        switch style {
        case .info: AnixraHaptics.light()
        case .success: AnixraHaptics.success()
        case .warning: AnixraHaptics.warning()
        case .error: AnixraHaptics.error()
        }

        withAnimation(.spring(response: 0.36, dampingFraction: 0.84)) {
            current = item
        }

        dismissTask = Task { [weak self] in
            try? await Task.sleep(for: .seconds(resolvedDuration))
            guard !Task.isCancelled else { return }
            self?.dismiss(matchingID: id)
        }
    }

    func success(_ title: String, subtitle: String? = nil) {
        show(title, subtitle: subtitle, style: .success)
    }

    func warning(
        _ title: String,
        subtitle: String? = nil,
        actionTitle: String? = nil,
        action: (@MainActor () -> Void)? = nil
    ) {
        show(
            title,
            subtitle: subtitle,
            style: .warning,
            actionTitle: actionTitle,
            action: action
        )
    }

    func error(
        _ title: String,
        subtitle: String? = nil,
        actionTitle: String? = nil,
        action: (@MainActor () -> Void)? = nil
    ) {
        show(
            title,
            subtitle: subtitle,
            style: .error,
            actionTitle: actionTitle,
            action: action
        )
    }

    func triggerAction(for item: Item) {
        let action = actionsByID[item.id]
        dismiss()
        if let action {
            AnixraHaptics.sheetPresent()
            action()
        }
    }

    func dismiss() {
        dismissTask?.cancel()
        dismissTask = nil
        actionsByID.removeAll()
        guard current != nil else { return }
        withAnimation(.easeOut(duration: 0.2)) {
            current = nil
        }
    }

    private func dismiss(matchingID id: UUID) {
        guard current?.id == id else { return }
        actionsByID.removeValue(forKey: id)
        withAnimation(.easeOut(duration: 0.2)) {
            current = nil
        }
    }
}

/// Top floating native Liquid Glass capsule overlay hosted by `RootTabView`.
struct AnixraGlassToastOverlay: View {
    @Environment(AppEnvironment.self) private var environment
    @State private var dragY: CGFloat = 0

    var body: some View {
        VStack(spacing: 0) {
            if let item = environment.toast.current {
                toastCapsule(item)
                    .padding(.horizontal, 16)
                    .padding(.top, 8)
                    .offset(y: min(0, dragY))
                    .transition(.move(edge: .top).combined(with: .opacity))
                    .gesture(
                        DragGesture(minimumDistance: 8)
                            .onChanged { value in
                                if value.translation.height < 0 {
                                    dragY = value.translation.height
                                }
                            }
                            .onEnded { value in
                                if value.translation.height < -18 || value.predictedEndTranslation.height < -32 {
                                    AnixraHaptics.voteClear()
                                    dragY = 0
                                    environment.toast.dismiss()
                                } else {
                                    withAnimation(.snappy) { dragY = 0 }
                                }
                            }
                    )
            }
            Spacer(minLength: 0)
        }
        .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .top)
        .allowsHitTesting(environment.toast.current != nil)
        .accessibilityElement(children: .contain)
    }

    private func toastCapsule(_ item: AnixraToastCenter.Item) -> some View {
        HStack(spacing: 10) {
            Image(systemName: item.icon)
                .font(.body.weight(.semibold))
                .foregroundStyle(item.style.tintColor)

            VStack(alignment: .leading, spacing: 1) {
                Text(item.title)
                    .font(.subheadline.weight(.semibold))
                    .foregroundStyle(.primary)
                    .lineLimit(2)
                if let subtitle = item.subtitle, !subtitle.isEmpty {
                    Text(subtitle)
                        .font(.caption)
                        .foregroundStyle(.secondary)
                        .lineLimit(2)
                }
            }

            if let actionTitle = item.actionTitle {
                Spacer(minLength: 4)
                Button {
                    environment.toast.triggerAction(for: item)
                } label: {
                    Text(actionTitle)
                        .font(.caption.weight(.bold))
                        .foregroundStyle(item.style == .warning || item.style == .error ? item.style.tintColor : Color.accentColor)
                        .padding(.horizontal, 10)
                        .padding(.vertical, 6)
                        .background(
                            (item.style == .warning || item.style == .error ? item.style.tintColor : Color.accentColor).opacity(0.15),
                            in: Capsule()
                        )
                }
                .buttonStyle(.plain)
            }
        }
        .padding(.leading, 14)
        .padding(.trailing, item.actionTitle != nil ? 10 : 16)
        .padding(.vertical, 10)
        .frame(maxWidth: 460)
        .glassEffect(.regular.interactive(), in: .capsule)
        .shadow(color: .black.opacity(0.14), radius: 14, y: 6)
        .onTapGesture {
            if item.actionTitle != nil {
                environment.toast.triggerAction(for: item)
            } else {
                environment.toast.dismiss()
            }
        }
    }
}
