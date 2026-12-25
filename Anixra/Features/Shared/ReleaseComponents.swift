import NukeUI
import SwiftUI
import UIKit

/// A remote image that always fills the space its parent gives it.
///
/// The loaded image is `scaledToFill` inside a frame that the parent proposes,
/// then clipped. Without that frame a `LazyImage` reports the bitmap's own
/// intrinsic size, which leaks into card layout and makes cells grow or
/// overflow depending on the poster's aspect ratio.
struct PosterImage: View {
    let url: URL?

    var body: some View {
        LazyImage(url: url) { state in
            if let image = state.image {
                image
                    .resizable()
                    .scaledToFill()
            } else {
                placeholder(isLoading: state.isLoading)
            }
        }
        .frame(maxWidth: .infinity, maxHeight: .infinity)
        .background(.quaternary)
        .clipped()
    }

    private func placeholder(isLoading: Bool) -> some View {
        ZStack {
            Color.indigo.opacity(0.16)
            if isLoading {
                ProgressView()
            } else {
                Image(systemName: "photo")
                    .font(.title)
                    .foregroundStyle(.secondary)
            }
        }
        .frame(maxWidth: .infinity, maxHeight: .infinity)
    }
}

struct ReleaseCard: View {
    let release: AnimeRelease
    @Environment(AppEnvironment.self) private var environment

    var body: some View {
        let bookmarkStatus = environment.library.status(for: release.id)
        NavigationLink(value: AppRoute.release(release.id)) {
            // The cell supplies the width; the card derives its height from a
            // fixed 2:3 poster ratio. A transparent sizing view (not the image)
            // owns the geometry, so the bitmap's intrinsic size can never
            // change the row height or overlap neighbouring cards.
            Color.clear
                .aspectRatio(2.0 / 3.0, contentMode: .fit)
                .overlay {
                    PosterImage(url: release.imageURL)
                }
                .overlay {
                    LinearGradient(
                        stops: [
                            .init(color: .clear, location: 0.32),
                            .init(color: .black.opacity(0.24), location: 0.62),
                            .init(color: .black.opacity(0.90), location: 1.00),
                        ],
                        startPoint: .top,
                        endPoint: .bottom
                    )
                    .allowsHitTesting(false)
                }
                .overlay(alignment: .topLeading) {
                    if let bookmarkStatus {
                        Text(bookmarkStatus.title.lowercased())
                            .font(.caption2.weight(.semibold))
                            .foregroundStyle(.white)
                            .padding(.horizontal, 7)
                            .padding(.vertical, 3)
                            .background(bookmarkStatus.tintColor.opacity(0.92), in: Capsule())
                            .padding(8)
                    }
                }
                .overlay(alignment: .bottomLeading) {
                    VStack(alignment: .leading, spacing: 5) {
                        if release.grade > 0 {
                            Label(
                                release.grade.formatted(.number.precision(.fractionLength(1))),
                                systemImage: "star.fill"
                            )
                            .font(.caption.weight(.semibold))
                            .foregroundStyle(.yellow)
                        }
                        Text(release.title)
                            .font(.subheadline.weight(.semibold))
                            .foregroundStyle(.white)
                            .lineLimit(2)
                            .multilineTextAlignment(.leading)
                            .frame(maxWidth: .infinity, alignment: .leading)
                        Text([release.year, release.category?.name].compactMap { $0 }.joined(separator: " • "))
                            .font(.caption)
                            .foregroundStyle(.white.opacity(0.76))
                            .lineLimit(1)
                            .frame(maxWidth: .infinity, alignment: .leading)
                    }
                    .padding(11)
                }
                .clipShape(RoundedRectangle(cornerRadius: 18, style: .continuous))
                .overlay {
                    RoundedRectangle(cornerRadius: 18, style: .continuous)
                        .stroke(.white.opacity(0.09))
                }
                .contentShape(RoundedRectangle(cornerRadius: 18, style: .continuous))
        }
        .buttonStyle(.plain)
        .contextMenu {
            releaseBookmarkContextMenu(release: release, currentStatus: bookmarkStatus, environment: environment)
        }
        .accessibilityLabel(release.title)
    }
}

struct ReleaseGrid: View {
    let releases: [AnimeRelease]
    @Environment(AppEnvironment.self) private var environment

    /// Adaptive columns that stay two-up on a phone and never exceed a
    /// comfortable poster width on wider screens.
    private let columns = [
        GridItem(.adaptive(minimum: 150, maximum: 220), spacing: 14, alignment: .top)
    ]

    var body: some View {
        Group {
            if environment.settings.releaseDisplayStyle == .list {
                LazyVStack(spacing: 10) {
                    ForEach(releases) { release in
                        ReleaseListRow(release: release)
                            .id(release.id)
                    }
                }
            } else {
                LazyVGrid(columns: columns, alignment: .leading, spacing: 16) {
                    ForEach(releases) { release in
                        ReleaseCard(release: release)
                            .id(release.id)
                    }
                }
            }
        }
        .padding(.horizontal, 16)
    }
}

private struct ReleaseListRow: View {
    let release: AnimeRelease
    @Environment(AppEnvironment.self) private var environment

    var body: some View {
        let bookmarkStatus = environment.library.status(for: release.id)
        NavigationLink(value: AppRoute.release(release.id)) {
            HStack(alignment: .top, spacing: 12) {
                Color.clear
                    .frame(width: 68, height: 98)
                    .overlay { PosterImage(url: release.imageURL) }
                    .overlay(alignment: .bottom) {
                        if let bookmarkStatus {
                            Text(bookmarkStatus.title.lowercased())
                                .font(.system(size: 9, weight: .semibold))
                                .foregroundStyle(.white)
                                .lineLimit(1)
                                .frame(maxWidth: .infinity)
                                .padding(.vertical, 3)
                                .background(bookmarkStatus.tintColor.opacity(0.92))
                        }
                    }
                    .clipShape(RoundedRectangle(cornerRadius: 12, style: .continuous))

                VStack(alignment: .leading, spacing: 5) {
                    Text(release.title)
                        .font(.subheadline.weight(.semibold))
                        .foregroundStyle(.primary)
                        .lineLimit(2)
                        .multilineTextAlignment(.leading)

                    HStack(spacing: 8) {
                        if release.grade > 0 {
                            Label(release.grade.formatted(.number.precision(.fractionLength(1))), systemImage: "star.fill")
                                .font(.caption.weight(.semibold).monospacedDigit())
                                .foregroundStyle(.yellow)
                        }
                        let meta = [release.year, release.category?.name].compactMap { $0 }.joined(separator: " • ")
                        if !meta.isEmpty {
                            Text(meta)
                                .font(.caption)
                                .foregroundStyle(.secondary)
                                .lineLimit(1)
                        }
                    }

                    if let genres = release.genres, !genres.isEmpty {
                        Text(genres)
                            .font(.caption2)
                            .foregroundStyle(.tertiary)
                            .lineLimit(1)
                    }
                }
                .frame(maxWidth: .infinity, alignment: .leading)
            }
            .padding(10)
            .anixraCardSurface(cornerRadius: 16)
        }
        .buttonStyle(.plain)
        .contextMenu {
            releaseBookmarkContextMenu(release: release, currentStatus: bookmarkStatus, environment: environment)
        }
    }
}

@MainActor
@ViewBuilder
private func releaseBookmarkContextMenu(
    release: AnimeRelease,
    currentStatus: BookmarkStatus?,
    environment: AppEnvironment
) -> some View {
    Menu {
        ForEach(BookmarkStatus.allCases) { status in
            Button {
                AnixraHaptics.bookmark()
                Task {
                    do {
                        try await environment.setBookmark(release, status: status)
                    } catch {
                        environment.toast.error("Не удалось обновить список")
                    }
                }
            } label: {
                if currentStatus == status {
                    Label(status.title, systemImage: "checkmark")
                } else {
                    Text(status.title)
                }
            }
        }
    } label: {
        Label(currentStatus.map { "В списке: \($0.title)" } ?? "Добавить в список", systemImage: "bookmark")
    }

    if currentStatus != nil {
        Button(role: .destructive) {
            AnixraHaptics.voteClear()
            Task {
                do {
                    try await environment.setBookmark(release, status: nil)
                } catch {
                    environment.toast.error("Не удалось удалить из списка")
                }
            }
        } label: {
            Label("Убрать из списка", systemImage: "trash")
        }
    }
}

struct ErrorRetryView: View {
    let message: String
    let retry: () -> Void

    var body: some View {
        ContentUnavailableView {
            Label("Не удалось загрузить", systemImage: "wifi.exclamationmark")
        } description: {
            Text(message)
        } actions: {
            Button("Повторить", action: retry)
                .buttonStyle(.borderedProminent)
        }
    }
}

struct SectionTitle: View {
    let title: String
    var body: some View {
        Text(title)
            .font(.title3.weight(.bold))
            .frame(maxWidth: .infinity, alignment: .leading)
            .padding(.horizontal)
    }
}

/// The signed-in avatar, or the system person glyph for a guest.
/// Supports static images, animated GIF/WebP (`url`), and animated MP4 (`animationURL`)
/// while automatically pausing when Power Saving or Reduce Motion is enabled.
struct ProfileAvatar: View {
    let url: URL?
    var animationURL: URL? = nil
    var size: CGFloat = 26
    var allowsAnimation: Bool = true

    @Environment(AppEnvironment.self) private var environment: AppEnvironment?
    @Environment(\.accessibilityReduceMotion) private var reduceMotion

    private var motionAllowed: Bool {
        allowsAnimation && !reduceMotion && !(environment?.settings.isPowerSavingActive ?? false)
    }

    var body: some View {
        Color.clear
            .frame(width: size, height: size)
            .overlay { avatarContent }
            .clipShape(Circle())
            .clipped()
            .accessibilityHidden(true)
    }
}

extension ProfileAvatar {
    @ViewBuilder
    fileprivate var avatarContent: some View {
        if url != nil || (motionAllowed && animationURL != nil) {
            Color.clear
                .overlay {
                    if let url {
                        AnimatedOrStaticImage(
                            url: url,
                            allowsAnimation: allowsAnimation && animationURL == nil,
                            maxPixelSize: max(128, size * 3)
                        )
                    } else {
                        Color.secondary.opacity(0.18)
                    }
                }
                .overlay {
                    if motionAllowed, let animationURL {
                        LoopingMediaVideoView(url: animationURL)
                            .allowsHitTesting(false)
                    }
                }
        } else {
            Image(systemName: "person.crop.circle.fill")
                .resizable()
                .scaledToFit()
                .foregroundStyle(.secondary.opacity(0.85))
        }
    }
}

/// Capsule search field for pushed screens (never `.searchable` there: it
/// deadlocks next to `Tab(role: .search)` on iOS 26).
struct AnixraInlineSearchField: View {
    @Binding var text: String
    let prompt: String

    var body: some View {
        HStack(spacing: 8) {
            Image(systemName: "magnifyingglass")
                .foregroundStyle(.secondary)
            TextField(prompt, text: $text)
                .textInputAutocapitalization(.never)
                .autocorrectionDisabled()
                .submitLabel(.search)
            if !text.isEmpty {
                Button {
                    text = ""
                } label: {
                    Image(systemName: "xmark.circle.fill")
                        .foregroundStyle(.tertiary)
                }
                .buttonStyle(.plain)
            }
        }
        .padding(.horizontal, 12)
        .padding(.vertical, 9)
        .background(Color(uiColor: .secondarySystemGroupedBackground), in: Capsule())
    }
}

/// App Store-style top-bar profile button: a `38pt` avatar inside an exact
/// `44×44pt` native Apple Liquid Glass circle (`3pt` glass rim), paired with
/// `.sharedBackgroundVisibility(.hidden)` on its `ToolbarItem` so UIKit never
/// stretches the platter into an oval.
struct ToolbarProfileButton: View {
    @Environment(AppEnvironment.self) private var environment

    var body: some View {
        let profile = environment.session.profile
        NavigationLink(value: AppRoute.profile(nil)) {
            ProfileAvatar(
                url: profile?.avatarURL,
                animationURL: profile?.avatarAnimationURL,
                size: 38
            )
            .padding(3)
            .frame(width: 44, height: 44)
            .glassEffect(.regular.interactive(), in: .circle)
            .contentShape(Circle())
        }
        .buttonStyle(.plain)
        .accessibilityLabel("Профиль")
    }
}

/// Semantic elevated surface for static scrolling cards (light & dark tuned,
/// avoiding `.ultraThinMaterial` wash-out on white backgrounds).
private struct AnixraCardSurfaceModifier: ViewModifier {
    @Environment(\.colorScheme) private var colorScheme
    let cornerRadius: CGFloat

    func body(content: Content) -> some View {
        let shape = RoundedRectangle(cornerRadius: cornerRadius, style: .continuous)
        content
            .background(Color(uiColor: .secondarySystemGroupedBackground), in: shape)
            .overlay {
                shape.stroke(Color.primary.opacity(colorScheme == .light ? 0.08 : 0.06), lineWidth: 0.75)
            }
            .shadow(
                color: .black.opacity(colorScheme == .light ? 0.05 : 0),
                radius: 6,
                y: 2
            )
    }
}

/// Interactive pill for horizontal section/quick-action bars. Uses crisp
/// semantic contrast in both Light and Dark mode without specular glare.
private struct AnixraFilterChipModifier: ViewModifier {
    @Environment(\.colorScheme) private var colorScheme
    let isSelected: Bool

    func body(content: Content) -> some View {
        content
            .font(.subheadline.weight(.semibold))
            .foregroundStyle(isSelected ? .white : .primary)
            .padding(.horizontal, 14)
            .padding(.vertical, 8)
            .background {
                if isSelected {
                    Capsule().fill(Color.accentColor)
                } else {
                    Capsule()
                        .fill(Color(uiColor: colorScheme == .light ? .secondarySystemBackground : .tertiarySystemBackground))
                        .overlay {
                            Capsule().stroke(Color.primary.opacity(colorScheme == .light ? 0.12 : 0.10), lineWidth: 0.75)
                        }
                }
            }
    }
}

/// Single-pass proportional horizontal bar without `GeometryReader`.
struct AnixraSegmentedBar: View {
    struct Segment: Identifiable {
        let id: String
        let value: Int
        let color: Color
    }

    let segments: [Segment]
    let total: Int
    var trackColor: Color = .secondary.opacity(0.18)

    var body: some View {
        Canvas { context, size in
            let fullRect = CGRect(origin: .zero, size: size)
            let capsule = Path(roundedRect: fullRect, cornerRadius: size.height / 2)
            context.clip(to: capsule)
            context.fill(Path(fullRect), with: .color(trackColor))

            guard total > 0 else { return }
            var x: CGFloat = 0
            for segment in segments where segment.value > 0 {
                let width = size.width * CGFloat(segment.value) / CGFloat(total)
                let rect = CGRect(x: x, y: 0, width: width, height: size.height)
                context.fill(Path(rect), with: .color(segment.color))
                x += width
            }
        }
        .frame(height: 8)
    }
}

extension View {
    func anixraCardSurface(cornerRadius: CGFloat = 16) -> some View {
        modifier(AnixraCardSurfaceModifier(cornerRadius: cornerRadius))
    }

    func anixraTagChip() -> some View {
        padding(.horizontal, 12)
            .padding(.vertical, 7)
            .background(Color(uiColor: .tertiarySystemFill), in: Capsule())
            .overlay {
                Capsule().stroke(Color.primary.opacity(0.06), lineWidth: 0.5)
            }
    }

    func anixraFilterChip(isSelected: Bool = false) -> some View {
        modifier(AnixraFilterChipModifier(isSelected: isSelected))
    }

    /// Legacy name retained for untouched callers; routes to the semantic tag chip.
    func glassChip() -> some View {
        anixraTagChip()
    }
}

/// Native iOS 26 full-screen gallery with adaptive ambient blurred backdrop,
/// Liquid Glass controls, pinch/double-tap zoom, swipe-to-dismiss, long-press
/// save/copy menu, and dedicated Download button.
struct MediaLightboxView: View {
    let images: [String]
    @State private var selection: Int
    @State private var showsChrome = true
    @State private var dismissDragY: CGFloat = 0
    @State private var didCrossDismissThreshold = false
    @State private var isCurrentSlideZoomed = false
    @State private var isSaving = false
    @State private var toastMessage: String?
    @State private var toastIsError = false
    @State private var toastTask: Task<Void, Never>?
    @Environment(\.dismiss) private var dismiss

    init(images: [String], initialIndex: Int) {
        self.images = images
        let bounded = images.isEmpty ? 0 : min(max(0, initialIndex), images.count - 1)
        _selection = State(initialValue: bounded)
    }

    private var currentURL: URL? {
        guard images.indices.contains(selection) else { return nil }
        return URL(string: images[selection])
    }

    private var dismissProgress: CGFloat {
        min(abs(dismissDragY) / 260, 1)
    }

    var body: some View {
        ZStack {
            // Adaptive blurred ambient backdrop strictly bounded by Color.black
            // so the full-resolution image never inflates the root ZStack size.
            Color.black
                .overlay {
                    if let url = currentURL {
                        LazyImage(url: url) { state in
                            if let image = state.image {
                                image
                                    .resizable()
                                    .scaledToFill()
                                    .blur(radius: 44)
                                    .scaleEffect(1.14)
                                    .opacity(0.48)
                            }
                        }
                        .id(selection)
                        .transition(.opacity)
                    }
                }
                .overlay {
                    Rectangle()
                        .fill(.ultraThinMaterial)
                        .environment(\.colorScheme, .dark)
                        .opacity(0.62)
                }
                .clipped()
                .ignoresSafeArea()
                .opacity(Double(1 - dismissProgress * 0.65))
                .animation(.easeInOut(duration: 0.25), value: selection)

            TabView(selection: $selection) {
                ForEach(Array(images.enumerated()), id: \.offset) { index, rawURL in
                    ZoomableImageSlide(
                        url: URL(string: rawURL),
                        onSingleTap: {
                            withAnimation(.snappy(duration: 0.22)) {
                                showsChrome.toggle()
                            }
                        },
                        onZoomStateChanged: { zoomed in
                            if index == selection {
                                isCurrentSlideZoomed = zoomed
                            }
                        },
                        onSave: { Task { await saveImage(url: URL(string: rawURL)) } },
                        onCopy: { Task { await copyImage(url: URL(string: rawURL)) } }
                    )
                    .tag(index)
                }
            }
            .tabViewStyle(.page(indexDisplayMode: .never))
            .background {
                VerticalDismissPanBridge(
                    isEnabled: !isCurrentSlideZoomed,
                    onChanged: { dy in
                        dismissDragY = dy
                        let crossed = dy > 110
                        if crossed != didCrossDismissThreshold {
                            didCrossDismissThreshold = crossed
                            AnixraHaptics.lightboxThreshold()
                        }
                    },
                    onEnded: { dy, velocity in
                        didCrossDismissThreshold = false
                        if dy > 110 || velocity > 520 {
                            AnixraHaptics.light()
                            dismiss()
                        } else {
                            withAnimation(.spring(response: 0.3, dampingFraction: 0.8)) {
                                dismissDragY = 0
                            }
                        }
                    }
                )
            }
            .offset(y: dismissDragY)
            .scaleEffect(1 - dismissProgress * 0.14)
            .ignoresSafeArea()
            .onChange(of: selection) { _, _ in
                isCurrentSlideZoomed = false
                AnixraHaptics.tabSwitch()
            }

            if showsChrome {
                VStack {
                    topGlassBar
                    Spacer()
                    if let toastMessage {
                        toastPill(toastMessage, isError: toastIsError)
                            .transition(.move(edge: .bottom).combined(with: .opacity))
                            .padding(.bottom, 8)
                    }
                    if images.count > 1 {
                        bottomThumbnailBar
                    }
                }
                .opacity(Double(1 - dismissProgress * 1.4))
                .transition(.opacity)
            } else if let toastMessage {
                VStack {
                    Spacer()
                    toastPill(toastMessage, isError: toastIsError)
                        .padding(.bottom, 28)
                }
            }
        }
        .preferredColorScheme(.dark)
        .onDisappear { toastTask?.cancel() }
    }

    private var topGlassBar: some View {
        HStack(spacing: 10) {
            if images.count > 1 {
                Text("\(selection + 1) / \(images.count)")
                    .font(.subheadline.monospacedDigit().weight(.semibold))
                    .foregroundStyle(.white)
                    .padding(.horizontal, 14)
                    .padding(.vertical, 9)
                    .glassEffect(.regular, in: .capsule)
            }

            Spacer(minLength: 8)

            GlassEffectContainer(spacing: 8) {
                HStack(spacing: 8) {
                    Button {
                        Task { await saveImage(url: currentURL) }
                    } label: {
                        Group {
                            if isSaving {
                                ProgressView()
                                    .controlSize(.small)
                                    .tint(.white)
                            } else {
                                Image(systemName: "arrow.down.to.line")
                                    .font(.subheadline.weight(.semibold))
                                    .foregroundStyle(.white)
                            }
                        }
                        .frame(width: 40, height: 40)
                        .contentShape(Circle())
                    }
                    .buttonStyle(.plain)
                    .glassEffect(.regular.interactive(), in: .circle)
                    .disabled(isSaving)
                    .accessibilityLabel("Сохранить изображение")

                    if let currentURL {
                        ShareLink(item: currentURL) {
                            Image(systemName: "square.and.arrow.up")
                                .font(.subheadline.weight(.semibold))
                                .foregroundStyle(.white)
                                .frame(width: 40, height: 40)
                                .contentShape(Circle())
                        }
                        .buttonStyle(.plain)
                        .glassEffect(.regular.interactive(), in: .circle)
                        .accessibilityLabel("Поделиться изображением")
                    }

                    Button {
                        AnixraHaptics.light()
                        dismiss()
                    } label: {
                        Image(systemName: "xmark")
                            .font(.subheadline.weight(.bold))
                            .foregroundStyle(.white)
                            .frame(width: 40, height: 40)
                            .contentShape(Circle())
                    }
                    .buttonStyle(.plain)
                    .glassEffect(.regular.interactive(), in: .circle)
                    .accessibilityLabel("Закрыть галерею")
                }
            }
        }
        .padding(.horizontal, 16)
        .padding(.top, 10)
    }

    private var bottomThumbnailBar: some View {
        ScrollViewReader { proxy in
            ScrollView(.horizontal, showsIndicators: false) {
                HStack(spacing: 8) {
                    ForEach(Array(images.enumerated()), id: \.offset) { index, rawURL in
                        let isSelected = index == selection
                        Button {
                            withAnimation(.snappy(duration: 0.24)) {
                                selection = index
                            }
                        } label: {
                            PosterImage(url: URL(string: rawURL))
                                .frame(width: isSelected ? 48 : 38, height: isSelected ? 48 : 38)
                                .clipShape(RoundedRectangle(cornerRadius: 9, style: .continuous))
                                .overlay {
                                    RoundedRectangle(cornerRadius: 9, style: .continuous)
                                        .stroke(isSelected ? Color.white : Color.white.opacity(0.22), lineWidth: isSelected ? 2 : 0.75)
                                }
                                .opacity(isSelected ? 1 : 0.65)
                        }
                        .buttonStyle(.plain)
                        .id(index)
                    }
                }
                .padding(.horizontal, 10)
                .padding(.vertical, 8)
            }
            .frame(maxWidth: 340)
            .glassEffect(.regular, in: RoundedRectangle(cornerRadius: 18, style: .continuous))
            .padding(.horizontal, 16)
            .padding(.bottom, 12)
            .onChange(of: selection) { _, newValue in
                withAnimation(.snappy) {
                    proxy.scrollTo(newValue, anchor: .center)
                }
            }
        }
    }

    private func toastPill(_ message: String, isError: Bool) -> some View {
        HStack(spacing: 8) {
            Image(systemName: isError ? "exclamationmark.triangle.fill" : "checkmark.circle.fill")
                .foregroundStyle(isError ? .orange : .green)
            Text(message)
                .font(.subheadline.weight(.medium))
                .foregroundStyle(.white)
        }
        .padding(.horizontal, 16)
        .padding(.vertical, 10)
        .glassEffect(.regular, in: .capsule)
    }

    private func saveImage(url: URL?) async {
        guard !isSaving else { return }
        isSaving = true
        defer { isSaving = false }
        do {
            try await ImageDownloadHelper.saveToPhotos(url: url)
            AnixraHaptics.success()
            showToast("Сохранено в Фото", isError: false)
        } catch {
            AnixraHaptics.error()
            showToast(error.localizedDescription, isError: true)
        }
    }

    private func copyImage(url: URL?) async {
        do {
            try await ImageDownloadHelper.copyToPasteboard(url: url)
            AnixraHaptics.success()
            showToast("Изображение скопировано", isError: false)
        } catch {
            AnixraHaptics.error()
            showToast(error.localizedDescription, isError: true)
        }
    }

    private func showToast(_ text: String, isError: Bool) {
        toastTask?.cancel()
        withAnimation(.snappy) {
            toastMessage = text
            toastIsError = isError
        }
        toastTask = Task {
            try? await Task.sleep(for: .seconds(2.2))
            guard !Task.isCancelled else { return }
            withAnimation(.easeOut) {
                toastMessage = nil
            }
        }
    }
}

private struct ZoomableImageSlide: View {
    let url: URL?
    let onSingleTap: () -> Void
    let onZoomStateChanged: (Bool) -> Void
    let onSave: () -> Void
    let onCopy: () -> Void

    @State private var scale: CGFloat = 1
    @State private var steadyScale: CGFloat = 1
    @State private var offset: CGSize = .zero
    @State private var steadyOffset: CGSize = .zero

    var body: some View {
        GeometryReader { proxy in
            let containerSize = proxy.size
            let panGesture = DragGesture(minimumDistance: 4)
                .onChanged { value in
                    let maxX = (containerSize.width * (scale - 1)) / 2
                    let maxY = (containerSize.height * (scale - 1)) / 2
                    offset = CGSize(
                        width: min(max(steadyOffset.width + value.translation.width, -maxX), maxX),
                        height: min(max(steadyOffset.height + value.translation.height, -maxY), maxY)
                    )
                }
                .onEnded { _ in
                    steadyOffset = offset
                }

            ZStack {
                Color.clear
                LazyImage(url: url) { state in
                    if let image = state.image {
                        image
                            .resizable()
                            .aspectRatio(contentMode: .fit)
                            .frame(maxWidth: containerSize.width, maxHeight: containerSize.height)
                    } else if state.isLoading {
                        ProgressView()
                            .tint(.white)
                    } else {
                        Image(systemName: "photo")
                            .font(.largeTitle)
                            .foregroundStyle(.white.opacity(0.6))
                    }
                }
                .frame(maxWidth: containerSize.width, maxHeight: containerSize.height)
            }
            .scaleEffect(scale)
            .offset(offset)
            .frame(width: containerSize.width, height: containerSize.height)
            .clipped()
            .contentShape(Rectangle())
            .contextMenu {
                Button { onSave() } label: {
                    Label("Сохранить в Фото", systemImage: "arrow.down.to.line")
                }
                Button { onCopy() } label: {
                    Label("Скопировать изображение", systemImage: "doc.on.doc")
                }
                if let url {
                    ShareLink(item: url) {
                        Label("Поделиться", systemImage: "square.and.arrow.up")
                    }
                }
            }
            .gesture(
                MagnifyGesture()
                    .onChanged { value in
                        scale = min(max(1, steadyScale * value.magnification), 4.5)
                        onZoomStateChanged(scale > 1.02)
                    }
                    .onEnded { _ in
                        withAnimation(.snappy(duration: 0.22)) {
                            if scale < 1.05 {
                                scale = 1
                                offset = .zero
                                steadyOffset = .zero
                            }
                            steadyScale = scale
                            onZoomStateChanged(scale > 1.02)
                        }
                    }
            )
            // Crucial: completely disable DragGesture at 1x zoom so TabView(.page)
            // receives 100% unobstructed horizontal swipes between photos.
            .gesture(panGesture, including: scale > 1.02 ? .all : .none)
            .onTapGesture(count: 2) {
                AnixraHaptics.light()
                withAnimation(.snappy(duration: 0.25)) {
                    if scale > 1.1 {
                        scale = 1
                        steadyScale = 1
                        offset = .zero
                        steadyOffset = .zero
                        onZoomStateChanged(false)
                    } else {
                        scale = 2.5
                        steadyScale = 2.5
                        onZoomStateChanged(true)
                    }
                }
            }
            .onTapGesture(count: 1) {
                onSingleTap()
            }
        }
    }
}

/// Attaches a UIKit `UIPanGestureRecognizer` directly to the enclosing
/// `UIViewController.view` (the fullScreenCover host), recognizing ONLY downward
/// vertical swipes (`v.y > 0 && abs(v.y) > abs(v.x) * 1.35`) when unzoomed,
/// leaving `TabView(.page)` horizontal swiping 100% native and unobstructed.
private struct VerticalDismissPanBridge: UIViewRepresentable {
    let isEnabled: Bool
    let onChanged: (CGFloat) -> Void
    let onEnded: (CGFloat, CGFloat) -> Void

    func makeCoordinator() -> Coordinator {
        Coordinator(isEnabled: isEnabled, onChanged: onChanged, onEnded: onEnded)
    }

    func makeUIView(context: Context) -> BridgeView {
        let view = BridgeView()
        view.backgroundColor = .clear
        view.isUserInteractionEnabled = false
        view.coordinator = context.coordinator
        return view
    }

    func updateUIView(_ uiView: BridgeView, context: Context) {
        context.coordinator.isEnabled = isEnabled
        context.coordinator.onChanged = onChanged
        context.coordinator.onEnded = onEnded
        uiView.attachIfNeeded()
    }

    final class BridgeView: UIView {
        weak var coordinator: Coordinator?
        private weak var attachedHost: UIView?
        private var panRecognizer: UIPanGestureRecognizer?

        override func didMoveToWindow() {
            super.didMoveToWindow()
            if window == nil {
                detach()
            } else {
                attachIfNeeded()
            }
        }

        func attachIfNeeded() {
            guard window != nil else { return }
            let targetHost = nearestViewControllerView() ?? superview
            guard let host = targetHost, attachedHost !== host else { return }
            detach()
            let pan = UIPanGestureRecognizer(target: coordinator, action: #selector(Coordinator.handlePan(_:)))
            pan.delegate = coordinator
            pan.cancelsTouchesInView = false
            host.addGestureRecognizer(pan)
            attachedHost = host
            panRecognizer = pan
        }

        private func detach() {
            if let host = attachedHost, let pan = panRecognizer {
                host.removeGestureRecognizer(pan)
            }
            attachedHost = nil
            panRecognizer = nil
        }

        private func nearestViewControllerView() -> UIView? {
            var responder: UIResponder? = self
            while let current = responder {
                if let vc = current as? UIViewController {
                    return vc.view
                }
                responder = current.next
            }
            return nil
        }
    }

    @MainActor
    final class Coordinator: NSObject, UIGestureRecognizerDelegate {
        var isEnabled: Bool
        var onChanged: (CGFloat) -> Void
        var onEnded: (CGFloat, CGFloat) -> Void

        init(isEnabled: Bool, onChanged: @escaping (CGFloat) -> Void, onEnded: @escaping (CGFloat, CGFloat) -> Void) {
            self.isEnabled = isEnabled
            self.onChanged = onChanged
            self.onEnded = onEnded
        }

        func gestureRecognizerShouldBegin(_ gestureRecognizer: UIGestureRecognizer) -> Bool {
            guard isEnabled, let pan = gestureRecognizer as? UIPanGestureRecognizer else { return false }
            let v = pan.velocity(in: pan.view)
            return v.y > 0 && abs(v.y) > abs(v.x) * 1.35
        }

        func gestureRecognizer(
            _ gestureRecognizer: UIGestureRecognizer,
            shouldRecognizeSimultaneouslyWith otherGestureRecognizer: UIGestureRecognizer
        ) -> Bool {
            false
        }

        @objc func handlePan(_ pan: UIPanGestureRecognizer) {
            let translation = pan.translation(in: pan.view)
            let velocity = pan.velocity(in: pan.view)
            switch pan.state {
            case .changed:
                onChanged(max(0, translation.y))
            case .ended, .cancelled, .failed:
                onEnded(max(0, translation.y), velocity.y)
            default:
                break
            }
        }
    }
}
