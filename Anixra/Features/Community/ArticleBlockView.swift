import NukeUI
import SwiftUI
import UIKit

/// Renderer for one typed article block (`header`, `paragraph`, `quote`, `list`,
/// `media`, `embed`, `delimiter`). Inline HTML is safely converted via
/// `AnixartHTMLFormatter`; unknown blocks stay `.unsupported` without crashing.
struct ArticleBlockView: View {
    let block: ArticleBlock
    var isFeedPreview: Bool = false
    var onOpenImage: ((String) -> Void)? = nil

    var body: some View {
        switch block.presentation {
        case .heading(let text, let level):
            Text(AnixartHTMLFormatter.attributedString(from: text))
                .font(headingFont(for: level))
                .multilineTextAlignment(.leading)
                .frame(maxWidth: .infinity, alignment: .leading)
                .anixraSelectableText(!isFeedPreview)

        case .paragraph(let text):
            Text(AnixartHTMLFormatter.attributedString(from: text))
                .font(isFeedPreview ? .subheadline : .body)
                .multilineTextAlignment(.leading)
                .frame(maxWidth: .infinity, alignment: .leading)
                .anixraSelectableText(!isFeedPreview)

        case .quote(let text, let caption, let alignment):
            let isCentered = alignment.lowercased() == "center"
            HStack(alignment: .top, spacing: 10) {
                if !isCentered {
                    RoundedRectangle(cornerRadius: 2)
                        .fill(Color.accentColor.opacity(0.75))
                        .frame(width: 3)
                }
                VStack(alignment: isCentered ? .center : .leading, spacing: 5) {
                    Text(AnixartHTMLFormatter.attributedString(from: text))
                        .font((isFeedPreview ? Font.subheadline : Font.body).italic())
                        .multilineTextAlignment(isCentered ? .center : .leading)
                        .anixraSelectableText(!isFeedPreview)
                    if !caption.isEmpty {
                        Text(AnixartHTMLFormatter.attributedString(from: caption))
                            .font(.caption)
                            .foregroundStyle(.secondary)
                            .multilineTextAlignment(isCentered ? .center : .leading)
                            .anixraSelectableText(!isFeedPreview)
                    }
                }
                .frame(maxWidth: .infinity, alignment: isCentered ? .center : .leading)
            }
            .padding(.vertical, 4)
            .padding(.horizontal, isCentered ? 12 : 0)

        case .list(let style, let items):
            VStack(alignment: .leading, spacing: 6) {
                ForEach(Array(items.enumerated()), id: \.offset) { index, item in
                    HStack(alignment: .top, spacing: 8) {
                        Text(style == "ordered" ? "\(index + 1)." : "•")
                            .font((isFeedPreview ? Font.subheadline : Font.body).weight(.semibold))
                            .foregroundStyle(.secondary)
                            .monospacedDigit()
                        Text(AnixartHTMLFormatter.attributedString(from: item))
                            .font(isFeedPreview ? .subheadline : .body)
                            .multilineTextAlignment(.leading)
                            .frame(maxWidth: .infinity, alignment: .leading)
                            .anixraSelectableText(!isFeedPreview)
                    }
                }
            }
            .frame(maxWidth: .infinity, alignment: .leading)

        case .media(let items):
            if !isFeedPreview && items.count > 1 {
                ArticleInlineCarouselView(items: items, cornerRadius: 14) { tappedURL in
                    onOpenImage?(tappedURL)
                }
            } else {
                ArticleMediaGridView(
                    items: items,
                    cornerRadius: isFeedPreview ? 12 : 14,
                    maxSingleHeight: isFeedPreview ? 380 : 500
                ) { tappedURL in
                    onOpenImage?(tappedURL)
                }
            }

        case .embed(let embed):
            embedCard(embed)

        case .delimiter:
            HStack(spacing: 8) {
                ForEach(0..<3, id: \.self) { _ in
                    Circle()
                        .fill(Color.secondary.opacity(0.55))
                        .frame(width: 5, height: 5)
                }
            }
            .frame(maxWidth: .infinity)
            .padding(.vertical, 6)

        case .unsupported:
            EmptyView()
        }
    }

    private func headingFont(for level: Int) -> Font {
        if isFeedPreview {
            return .headline.weight(.bold)
        }
        switch level {
        case 1: return .title2.weight(.bold)
        case 2: return .title3.weight(.bold)
        default: return .headline.weight(.bold)
        }
    }

    @ViewBuilder
    private func embedCard(_ embed: ArticleEmbed) -> some View {
        let title = embed.title.isEmpty ? (embed.siteName.isEmpty ? "Ссылка" : embed.siteName) : embed.title
        let isYouTube = embed.service.lowercased().contains("youtube")
            || embed.url.lowercased().contains("youtu")
        VStack(alignment: .leading, spacing: 8) {
            if let image = embed.imageURL {
                ZStack {
                    Color.clear
                        .aspectRatio(16.0 / 9.0, contentMode: .fit)
                        .frame(maxWidth: .infinity)
                        .overlay { PosterImage(url: image) }
                        .clipShape(RoundedRectangle(cornerRadius: 12, style: .continuous))
                    if isYouTube {
                        Circle()
                            .fill(.black.opacity(0.62))
                            .frame(width: 52, height: 52)
                            .overlay {
                                Image(systemName: "play.fill")
                                    .font(.title3)
                                    .foregroundStyle(.white)
                                    .offset(x: 2)
                            }
                    }
                }
            }
            Text(title)
                .font(.subheadline.weight(.semibold))
                .lineLimit(2)
                .anixraSelectableText(!isFeedPreview)
            if !embed.description.isEmpty {
                Text(embed.description)
                    .font(.caption)
                    .foregroundStyle(.secondary)
                    .lineLimit(3)
                    .anixraSelectableText(!isFeedPreview)
            }
            if let url = embed.linkURL {
                Link(destination: url) {
                    Label(
                        embed.siteName.isEmpty ? (url.host ?? "Открыть ссылку") : embed.siteName,
                        systemImage: isYouTube ? "play.rectangle.fill" : "link"
                    )
                    .font(.caption.weight(.semibold))
                    .foregroundStyle(Color.accentColor)
                }
            }
        }
        .frame(maxWidth: .infinity, alignment: .leading)
        .padding(12)
        .anixraCardSurface(cornerRadius: 14)
    }
}

private extension View {
    @ViewBuilder
    func anixraSelectableText(_ enabled: Bool) -> some View {
        if enabled {
            self.textSelection(.enabled)
        } else {
            self
        }
    }
}

/// The whole typed document of one article, in payload order.
struct ArticleDocumentView: View {
    let document: ArticlePayload
    var onOpenImage: ((String) -> Void)? = nil

    var body: some View {
        VStack(alignment: .leading, spacing: 14) {
            ForEach(document.blocks) { block in
                ArticleBlockView(block: block, isFeedPreview: false, onOpenImage: onOpenImage)
            }
        }
        .frame(maxWidth: .infinity, alignment: .leading)
    }
}

// MARK: - Inline Swipeable Adaptive Photo Carousel (Full Article View)

/// Swipeable inline photo gallery used in expanded article view (`ArticleDetailView`).
/// Dynamically adapts its aspect ratio to the active photo, supports direct horizontal
/// swiping, Liquid Glass counter pill, interactive dots, tap-to-lightbox, and
/// long-press save/copy context menu.
struct ArticleInlineCarouselView: View {
    let items: [ArticleMediaItem]
    var cornerRadius: CGFloat = 14
    var onTap: ((String) -> Void)? = nil

    @State private var currentIndex: Int = 0
    @State private var savedToast: String?
    @State private var toastTask: Task<Void, Never>?

    private var activeAspectRatio: Double {
        guard items.indices.contains(currentIndex) else { return 4.0 / 3.0 }
        // Clamp softly so tall portrait and panoramic slides transition smoothly.
        return min(max(items[currentIndex].rawAspectRatio, 0.72), 1.85)
    }

    var body: some View {
        VStack(spacing: 8) {
            ZStack(alignment: .topTrailing) {
                Color(uiColor: .tertiarySystemGroupedBackground)
                    .aspectRatio(activeAspectRatio, contentMode: .fit)
                    .frame(maxWidth: .infinity)
                    .frame(minHeight: 210, maxHeight: 440)
                    .overlay {
                        TabView(selection: $currentIndex) {
                            ForEach(Array(items.enumerated()), id: \.element.id) { index, item in
                                Button {
                                    if let raw = item.imageURL?.absoluteString {
                                        AnixraHaptics.light()
                                        onTap?(raw)
                                    }
                                } label: {
                                    ZStack {
                                        Color.clear
                                        LazyImage(url: item.imageURL) { state in
                                            if let image = state.image {
                                                image
                                                    .resizable()
                                                    .scaledToFit()
                                            } else if state.isLoading {
                                                ProgressView()
                                            } else {
                                                Image(systemName: "photo")
                                                    .font(.title2)
                                                    .foregroundStyle(.secondary)
                                            }
                                        }
                                    }
                                    .frame(maxWidth: .infinity, maxHeight: .infinity)
                                    .contentShape(Rectangle())
                                }
                                .buttonStyle(.plain)
                                .contextMenu {
                                    imageContextMenu(for: item)
                                }
                                .tag(index)
                            }
                        }
                        .tabViewStyle(.page(indexDisplayMode: .never))
                    }
                    .clipShape(RoundedRectangle(cornerRadius: cornerRadius, style: .continuous))
                    .animation(.snappy(duration: 0.25), value: currentIndex)

                Text("\(currentIndex + 1) / \(items.count)")
                    .font(.caption.monospacedDigit().weight(.semibold))
                    .foregroundStyle(.white)
                    .padding(.horizontal, 10)
                    .padding(.vertical, 5)
                    .background(.black.opacity(0.55), in: Capsule())
                    .padding(10)
                    .allowsHitTesting(false)

                if let savedToast {
                    VStack {
                        Spacer()
                        Label(savedToast, systemImage: "checkmark.circle.fill")
                            .font(.caption.weight(.semibold))
                            .foregroundStyle(.white)
                            .padding(.horizontal, 12)
                            .padding(.vertical, 7)
                            .background(.black.opacity(0.72), in: Capsule())
                            .padding(.bottom, 10)
                    }
                    .frame(maxWidth: .infinity)
                    .transition(.opacity)
                    .allowsHitTesting(false)
                }
            }
            .onChange(of: currentIndex) { _, _ in
                AnixraHaptics.selection()
            }

            // Interactive dot indicator
            HStack(spacing: 6) {
                ForEach(0..<min(items.count, 10), id: \.self) { index in
                    let isActive = index == currentIndex
                    Button {
                        withAnimation(.snappy(duration: 0.22)) {
                            currentIndex = index
                        }
                    } label: {
                        Capsule()
                            .fill(isActive ? Color.accentColor : Color.secondary.opacity(0.35))
                            .frame(width: isActive ? 16 : 6, height: 6)
                            .padding(.vertical, 4)
                    }
                    .buttonStyle(.plain)
                    .accessibilityLabel("Фото \(index + 1) из \(items.count)")
                }
            }
            .frame(maxWidth: .infinity)
        }
        .onDisappear { toastTask?.cancel() }
    }

    @ViewBuilder
    private func imageContextMenu(for item: ArticleMediaItem) -> some View {
        Button {
            Task {
                do {
                    try await ImageDownloadHelper.saveToPhotos(url: item.imageURL)
                    AnixraHaptics.success()
                    showToast("Сохранено в Фото")
                } catch {
                    AnixraHaptics.error()
                    showToast(error.localizedDescription)
                }
            }
        } label: {
            Label("Сохранить в Фото", systemImage: "arrow.down.to.line")
        }

        Button {
            Task {
                do {
                    try await ImageDownloadHelper.copyToPasteboard(url: item.imageURL)
                    AnixraHaptics.success()
                    showToast("Изображение скопировано")
                } catch {
                    AnixraHaptics.error()
                }
            }
        } label: {
            Label("Скопировать изображение", systemImage: "doc.on.doc")
        }

        if let raw = item.imageURL?.absoluteString {
            Button {
                onTap?(raw)
            } label: {
                Label("Открыть на весь экран", systemImage: "arrow.up.left.and.arrow.down.right")
            }
        }
    }

    private func showToast(_ text: String) {
        toastTask?.cancel()
        withAnimation(.snappy) { savedToast = text }
        toastTask = Task {
            try? await Task.sleep(for: .seconds(1.8))
            guard !Task.isCancelled else { return }
            withAnimation(.easeOut) { savedToast = nil }
        }
    }
}

// MARK: - Feed Collage Grid (APK ArticleMediaLayout)

/// Exact APK `ArticleMediaLayout` multi-photo collage (`SINGLE`, `TWO_STACKED`,
/// `TWO_ROW`, `THREE_BIG_TOP` [1 hero + 2 bottom with centered `+N`], `THREE_BIG_LEFT`).
/// Properly constrains horizontal width so portrait or wide images never shift cards left.
struct ArticleMediaGridView: View {
    let items: [ArticleMediaItem]
    var cornerRadius: CGFloat = 12
    var maxSingleHeight: CGFloat = 380
    var onTap: ((String) -> Void)? = nil

    private let gridSpacing: CGFloat = 3

    var body: some View {
        if let variant = ArticleMediaGridVariant.resolve(aspectRatios: items.map(\.rawAspectRatio)) {
            Group {
                switch variant {
                case .single:
                    if let first = items.first {
                        singleAdaptiveTile(first)
                    }

                case .twoStacked:
                    VStack(spacing: gridSpacing) {
                        mediaTile(items[0], height: 175)
                        mediaTile(items[1], height: 175)
                    }

                case .twoRow:
                    HStack(spacing: gridSpacing) {
                        mediaTile(items[0], height: 205)
                        mediaTile(items[1], height: 205)
                    }

                case .threeBigTop:
                    VStack(spacing: gridSpacing) {
                        mediaTile(items[0], aspectRatio: min(max(items[0].aspectRatio, 1.35), 2.0), maxHeight: 240)
                        HStack(spacing: gridSpacing) {
                            mediaTile(items[1], height: 138)
                            mediaTile(items[2], height: 138, overflowCount: max(0, items.count - 3))
                        }
                    }

                case .threeBigLeft:
                    HStack(spacing: gridSpacing) {
                        mediaTile(items[0], height: 248)
                            .frame(minWidth: 0, maxWidth: .infinity)
                        VStack(spacing: gridSpacing) {
                            mediaTile(items[1], height: 122.5)
                            mediaTile(items[2], height: 122.5, overflowCount: max(0, items.count - 3))
                        }
                        .frame(width: 118)
                    }
                }
            }
            .frame(minWidth: 0, maxWidth: .infinity)
            .clipShape(RoundedRectangle(cornerRadius: cornerRadius, style: .continuous))
        }
    }

    private func singleAdaptiveTile(_ item: ArticleMediaItem) -> some View {
        Button {
            if let raw = item.imageURL?.absoluteString {
                AnixraHaptics.light()
                onTap?(raw)
            }
        } label: {
            ZStack {
                Color(uiColor: .tertiarySystemGroupedBackground)
                Color.clear
                    .aspectRatio(item.aspectRatio, contentMode: .fit)
                    .frame(maxHeight: maxSingleHeight)
                    .overlay {
                        LazyImage(url: item.imageURL) { state in
                            if let image = state.image {
                                image
                                    .resizable()
                                    .scaledToFit()
                            } else if state.isLoading {
                                ProgressView()
                            } else {
                                Image(systemName: "photo")
                                    .font(.title2)
                                    .foregroundStyle(.secondary)
                            }
                        }
                    }
                    .clipped()
            }
            .frame(minWidth: 0, maxWidth: .infinity)
        }
        .buttonStyle(.plain)
        .contextMenu { tileContextMenu(for: item) }
        .accessibilityLabel("Открыть изображение")
    }

    @ViewBuilder
    private func mediaTile(
        _ item: ArticleMediaItem,
        aspectRatio: Double? = nil,
        height: CGFloat? = nil,
        maxHeight: CGFloat? = nil,
        overflowCount: Int = 0
    ) -> some View {
        Button {
            if let raw = item.imageURL?.absoluteString {
                AnixraHaptics.light()
                onTap?(raw)
            }
        } label: {
            ZStack {
                if let aspectRatio {
                    Color.clear
                        .aspectRatio(aspectRatio, contentMode: .fit)
                        .frame(minWidth: 0, maxWidth: .infinity)
                        .frame(maxHeight: maxHeight)
                        .overlay { PosterImage(url: item.imageURL) }
                        .clipped()
                } else if let height {
                    Color.clear
                        .frame(minWidth: 0, maxWidth: .infinity)
                        .frame(height: height)
                        .overlay { PosterImage(url: item.imageURL) }
                        .clipped()
                }

                if overflowCount > 0 {
                    Color.black.opacity(0.52)
                    Text("+\(overflowCount)")
                        .font(.title2.weight(.bold).monospacedDigit())
                        .foregroundStyle(.white)
                }
            }
        }
        .buttonStyle(.plain)
        .contextMenu { tileContextMenu(for: item) }
        .accessibilityLabel(overflowCount > 0 ? "Ещё \(overflowCount) фото" : "Открыть изображение")
    }

    @ViewBuilder
    private func tileContextMenu(for item: ArticleMediaItem) -> some View {
        Button {
            Task {
                do {
                    try await ImageDownloadHelper.saveToPhotos(url: item.imageURL)
                    AnixraHaptics.success()
                } catch {
                    AnixraHaptics.error()
                }
            }
        } label: {
            Label("Сохранить в Фото", systemImage: "arrow.down.to.line")
        }

        Button {
            Task {
                do {
                    try await ImageDownloadHelper.copyToPasteboard(url: item.imageURL)
                    AnixraHaptics.success()
                } catch {
                    AnixraHaptics.error()
                }
            }
        } label: {
            Label("Скопировать изображение", systemImage: "doc.on.doc")
        }

        if let raw = item.imageURL?.absoluteString {
            Button {
                onTap?(raw)
            } label: {
                Label("Открыть на весь экран", systemImage: "arrow.up.left.and.arrow.down.right")
            }
        }
    }
}

/// Compact feed-card preview for raw URLs (retained for callers without `ArticleMediaItem` dimensions).
struct FeedMediaPreviewStrip: View {
    let urls: [URL]
    var onTap: ((String) -> Void)? = nil

    var body: some View {
        let items = urls.enumerated().map { idx, url in
            ArticleMediaItem(id: "\(idx)", url: url.absoluteString, width: 1600, height: 900)
        }
        ArticleMediaGridView(items: items, cornerRadius: 12, onTap: onTap)
    }
}

// MARK: - Unified Community Post Card

/// Full-featured feed post card matching the official Anixart Android layout
/// adapted to iOS: channel header + `•••` menu, typed preview blocks with
/// `Показать ещё` positioned above media, 1+2+(+N) photo collage, nested repost
/// card, signed author caption, and interactive `[💬 N] [↪ N] ... [⌄ score ⌃]` footer.
struct CommunityArticleCard: View {
    let article: CommunityArticle
    var isPinAvailable: Bool = false
    var isMuteAvailable: Bool = true
    var isSignedIn: Bool = false
    var onOpenArticle: () -> Void
    var onOpenChannel: ((Int) -> Void)? = nil
    var onOpenAuthor: ((Int) -> Void)? = nil
    var onOpenImage: ((String, [String]) -> Void)? = nil
    var onVote: ((Int) -> Void)? = nil
    var onRepost: (() -> Void)? = nil
    var onShowVotes: (() -> Void)? = nil
    var onShowReposts: (() -> Void)? = nil
    var onPinToggle: (() -> Void)? = nil
    var onEdit: (() -> Void)? = nil
    var onDelete: (() -> Void)? = nil
    var onMuteToggle: (() -> Void)? = nil
    var onReport: (() -> Void)? = nil

    @State private var isExpanded = false

    private var shareURL: URL? {
        URL(string: "https://anixart.tv/article/\(article.id)")
    }

    private var galleryURLs: [String] {
        var urls = article.previewImages.map(\.absoluteString)
        if let repost = article.repostArticle {
            urls.append(contentsOf: repost.previewImages.map(\.absoluteString))
        }
        return urls
    }

    var body: some View {
        VStack(alignment: .leading, spacing: 10) {
            headerRow
            bodyBlocks
            if let repost = article.repostArticle {
                repostPreviewCard(repost)
            }
            if article.isSigned, let author = article.author {
                Button {
                    onOpenAuthor?(author.id)
                } label: {
                    HStack(spacing: 4) {
                        Text("Автор:")
                            .foregroundStyle(.secondary)
                        Text(author.login)
                            .foregroundStyle(.primary.opacity(0.85))
                            .fontWeight(.medium)
                    }
                    .font(.caption)
                }
                .buttonStyle(.plain)
            }
            footerRow
            if let popular = article.popularComment, !popular.isDeleted {
                popularCommentPreview(popular)
            }
        }
        .frame(minWidth: 0, maxWidth: .infinity, alignment: .leading)
        .padding(14)
        .background(
            Color(uiColor: .secondarySystemGroupedBackground),
            in: RoundedRectangle(cornerRadius: 18, style: .continuous)
        )
        .clipped()
    }

    private var headerRow: some View {
        HStack(spacing: 10) {
            Button {
                if let channel = article.channel {
                    if channel.isBlog, let profileID = channel.blogProfileId {
                        onOpenAuthor?(profileID)
                    } else {
                        onOpenChannel?(channel.id)
                    }
                } else if let author = article.author {
                    onOpenAuthor?(author.id)
                }
            } label: {
                HStack(spacing: 10) {
                    ProfileAvatar(
                        url: article.channel?.avatarURL ?? article.author?.avatarURL,
                        size: 34
                    )
                    VStack(alignment: .leading, spacing: 1) {
                        HStack(spacing: 4) {
                            Text(headerTitle)
                                .font(.subheadline.weight(.semibold))
                                .foregroundStyle(.primary)
                                .lineLimit(1)
                            if article.channel?.isVerified == true {
                                Image(systemName: "checkmark.seal.fill")
                                    .font(.caption2)
                                    .foregroundStyle(Color.accentColor)
                            }
                        }
                        HStack(spacing: 6) {
                            Text(AnixraFormatters.relativeDate(unixSeconds: article.creationDate))
                                .font(.caption2)
                                .foregroundStyle(.secondary)
                            if article.isPinned {
                                Label("Закреплено", systemImage: "pin.fill")
                                    .font(.caption2.weight(.medium))
                                    .foregroundStyle(Color.accentColor)
                            }
                        }
                    }
                }
            }
            .buttonStyle(.plain)

            Spacer(minLength: 4)

            Menu {
                if isSignedIn, isPinAvailable, article.channel?.isAdministratorOrHigher == true {
                    Button {
                        AnixraHaptics.light()
                        onPinToggle?()
                    } label: {
                        Label(
                            article.isPinned ? "Открепить" : "Закрепить",
                            systemImage: article.isPinned ? "pin.slash" : "pin"
                        )
                    }
                }

                if let onShowVotes {
                    Button { onShowVotes() } label: {
                        Label("Оценили", systemImage: "hand.thumbsup")
                    }
                }
                if let onShowReposts {
                    Button { onShowReposts() } label: {
                        Label("Репостнули", systemImage: "arrow.2.squarepath")
                    }
                }

                if !article.text.isEmpty {
                    Button {
                        UIPasteboard.general.string = article.text
                        AnixraHaptics.success()
                    } label: {
                        Label("Скопировать текст", systemImage: "doc.on.doc")
                    }
                }

                if isSignedIn, article.channel?.isAdministratorOrHigher == true {
                    Divider()
                    if let onEdit {
                        Button { onEdit() } label: {
                            Label("Редактировать", systemImage: "pencil")
                        }
                    }
                    if let onDelete {
                        Button(role: .destructive) { onDelete() } label: {
                            Label("Удалить", systemImage: "trash")
                        }
                    }
                }

                Divider()

                if let shareURL {
                    ShareLink(item: shareURL) {
                        Label("Поделиться", systemImage: "square.and.arrow.up")
                    }
                    Button {
                        UIPasteboard.general.string = shareURL.absoluteString
                        AnixraHaptics.success()
                    } label: {
                        Label("Скопировать ссылку", systemImage: "link")
                    }
                }

                if isSignedIn, isMuteAvailable, article.channel?.isCreator != true, let onMuteToggle {
                    Button { onMuteToggle() } label: {
                        Label(
                            article.isMuted ? "Отменить скрытие записи" : "Скрыть запись",
                            systemImage: article.isMuted ? "eye" : "eye.slash"
                        )
                    }
                }

                if isSignedIn, article.channel?.isCreator != true, let onReport {
                    Divider()
                    Button(role: .destructive) { onReport() } label: {
                        Label("Пожаловаться", systemImage: "exclamationmark.triangle")
                    }
                }
            } label: {
                Image(systemName: "ellipsis")
                    .font(.subheadline.weight(.semibold))
                    .foregroundStyle(.secondary)
                    .frame(width: 34, height: 34)
                    .contentShape(Rectangle())
            }
            .accessibilityLabel("Действия с записью")
        }
    }

    @ViewBuilder
    private var bodyBlocks: some View {
        let slice = isExpanded
            ? (blocks: article.document.blocks, isExpandable: false)
            : article.previewSlice()
        let expandIdx = slice.isExpandable ? article.calculateExpandPosition(in: slice.blocks) : -1

        VStack(alignment: .leading, spacing: 10) {
            ForEach(Array(slice.blocks.enumerated()), id: \.element.id) { index, block in
                if index == expandIdx {
                    expandToggleButton(isExpanded: false)
                }
                blockView(block)
            }
            if expandIdx == slice.blocks.count && slice.isExpandable {
                expandToggleButton(isExpanded: false)
            } else if isExpanded && article.previewSlice().isExpandable {
                expandToggleButton(isExpanded: true)
            }
        }
        .frame(minWidth: 0, maxWidth: .infinity, alignment: .leading)
        .contentShape(Rectangle())
        .onTapGesture { onOpenArticle() }
    }

    @ViewBuilder
    private func blockView(_ block: ArticleBlock) -> some View {
        ArticleBlockView(block: block, isFeedPreview: !isExpanded) { tappedURL in
            onOpenImage?(tappedURL, galleryURLs)
        }
    }

    private func expandToggleButton(isExpanded expanded: Bool) -> some View {
        Button {
            AnixraHaptics.light()
            if expanded {
                withAnimation(.snappy) { isExpanded = false }
            } else if article.document.blocks.count >= article.document.blockCount
                        && !article.document.blocks.contains(where: \.isTruncatedByServer)
                        && !(article.containsRepostArticle && article.repostArticle == nil) {
                withAnimation(.snappy) { isExpanded = true }
            } else {
                onOpenArticle()
            }
        } label: {
            Text(expanded ? "Скрыть до предпросмотра" : "Показать ещё")
                .font(.subheadline.weight(.medium))
                .foregroundStyle(.secondary)
                .padding(.vertical, 2)
        }
        .buttonStyle(.plain)
    }

    private func repostPreviewCard(_ repost: CommunityArticle) -> some View {
        let preview = repost.previewSlice()
        return VStack(alignment: .leading, spacing: 8) {
            HStack(spacing: 8) {
                Image(systemName: "arrow.2.squarepath")
                    .font(.caption2.weight(.semibold))
                    .foregroundStyle(.secondary)
                ProfileAvatar(url: repost.channel?.avatarURL ?? repost.author?.avatarURL, size: 22)
                Text(repost.channel?.title.isEmpty == false ? repost.channel!.title : (repost.author?.login ?? "Репост"))
                    .font(.caption.weight(.semibold))
                    .lineLimit(1)
                Spacer(minLength: 4)
                Text(AnixraFormatters.relativeDate(unixSeconds: repost.creationDate))
                    .font(.caption2)
                    .foregroundStyle(.tertiary)
            }
            ForEach(preview.blocks) { block in
                ArticleBlockView(block: block, isFeedPreview: true) { tappedURL in
                    onOpenImage?(tappedURL, galleryURLs)
                }
            }
        }
        .frame(minWidth: 0, maxWidth: .infinity, alignment: .leading)
        .padding(11)
        .background(Color(uiColor: .tertiarySystemGroupedBackground), in: RoundedRectangle(cornerRadius: 12, style: .continuous))
        .overlay {
            RoundedRectangle(cornerRadius: 12, style: .continuous)
                .stroke(Color(uiColor: .separator).opacity(0.35), lineWidth: 0.75)
        }
        .contentShape(Rectangle())
        .onTapGesture { onOpenArticle() }
    }

    private var footerRow: some View {
        HStack(spacing: 10) {
            Button {
                AnixraHaptics.light()
                onOpenArticle()
            } label: {
                HStack(spacing: 6) {
                    Image(systemName: "bubble.right")
                        .font(.caption.weight(.semibold))
                    Text("\(article.commentCount)")
                        .font(.caption.weight(.semibold).monospacedDigit())
                }
                .foregroundStyle(.secondary)
                .padding(.horizontal, 12)
                .padding(.vertical, 7)
                .background(Color(uiColor: .tertiarySystemFill), in: Capsule())
            }
            .buttonStyle(.plain)
            .accessibilityLabel("Комментарии: \(article.commentCount)")

            Button {
                AnixraHaptics.light()
                onRepost?()
            } label: {
                HStack(spacing: 6) {
                    Image(systemName: "arrowshape.turn.up.left")
                        .font(.caption.weight(.semibold))
                    Text("\(article.repostCount)")
                        .font(.caption.weight(.semibold).monospacedDigit())
                }
                .foregroundStyle(.secondary)
                .padding(.horizontal, 12)
                .padding(.vertical, 7)
                .background(Color(uiColor: .tertiarySystemFill), in: Capsule())
            }
            .buttonStyle(.plain)
            .accessibilityLabel("Репосты: \(article.repostCount)")

            Spacer(minLength: 8)

            HStack(spacing: 12) {
                Button {
                    if article.vote == 1 {
                        AnixraHaptics.voteClear()
                    } else {
                        AnixraHaptics.voteDown()
                    }
                    onVote?(1)
                } label: {
                    Image(systemName: "chevron.down")
                        .font(.subheadline.weight(.bold))
                        .foregroundStyle(article.vote == 1 ? .red : .secondary)
                        .frame(minWidth: 28, minHeight: 28)
                        .contentShape(Rectangle())
                }
                .buttonStyle(.plain)
                .accessibilityLabel("Не нравится")

                Text("\(article.voteCount)")
                    .font(.subheadline.weight(.semibold).monospacedDigit())
                    .foregroundStyle(voteScoreColor)
                    .contentTransition(.numericText())

                Button {
                    if article.vote == 2 {
                        AnixraHaptics.voteClear()
                    } else {
                        AnixraHaptics.voteUp()
                    }
                    onVote?(2)
                } label: {
                    Image(systemName: "chevron.up")
                        .font(.subheadline.weight(.bold))
                        .foregroundStyle(article.vote == 2 ? .green : .secondary)
                        .frame(minWidth: 28, minHeight: 28)
                        .contentShape(Rectangle())
                }
                .buttonStyle(.plain)
                .accessibilityLabel("Нравится")
            }
        }
        .padding(.top, 2)
    }

    private func popularCommentPreview(_ comment: ReleaseComment) -> some View {
        Button {
            onOpenArticle()
        } label: {
            HStack(alignment: .top, spacing: 8) {
                ProfileAvatar(url: comment.profile?.avatarURL, size: 22)
                VStack(alignment: .leading, spacing: 2) {
                    HStack(spacing: 6) {
                        Text(comment.profile?.login ?? "Комментарий")
                            .font(.caption.weight(.semibold))
                        Text("Популярный")
                            .font(.caption2)
                            .foregroundStyle(.secondary)
                    }
                    Text(comment.isSpoiler ? "Спойлер · откройте запись, чтобы прочитать" : comment.message)
                        .font(.caption)
                        .foregroundStyle(comment.isSpoiler ? .orange : .secondary)
                        .lineLimit(2)
                        .multilineTextAlignment(.leading)
                }
                Spacer(minLength: 0)
            }
            .padding(10)
            .background(Color(uiColor: .tertiarySystemGroupedBackground), in: RoundedRectangle(cornerRadius: 12, style: .continuous))
        }
        .buttonStyle(.plain)
    }

    private var headerTitle: String {
        if let title = article.channel?.title, !title.isEmpty { return title }
        return article.author?.login ?? "Сообщество"
    }

    private var voteScoreColor: Color {
        if article.voteCount > 0 { return .green }
        if article.voteCount < 0 { return .red }
        return .secondary
    }
}
