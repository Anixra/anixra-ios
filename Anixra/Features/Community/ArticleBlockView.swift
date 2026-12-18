import NukeUI
import SwiftUI
import UIKit

/// Renderer for one typed article block (`header`, `paragraph`, `quote`, `list`,
/// `media`, `embed`, `delimiter`). Inline HTML and spoilers are safely converted via
/// `AnixartHTMLFormatter`; unknown blocks stay `.unsupported` without crashing.
struct ArticleBlockView: View {
    let block: ArticleBlock
    var isFeedPreview: Bool = false
    var onOpenArticle: (() -> Void)? = nil
    var onOpenImage: ((String) -> Void)? = nil

    @State private var spoilersRevealed = false

    var body: some View {
        switch block.presentation {
        case .heading(let text, let level):
            formattedTextBlock(
                text,
                font: headingFont(for: level),
                lineSpacing: isFeedPreview ? 2.5 : 3.5
            )

        case .paragraph(let text):
            formattedTextBlock(
                text,
                font: isFeedPreview ? .callout : .body,
                lineSpacing: isFeedPreview ? 3.5 : 5.0
            )

        case .quote(let text, let caption, let alignment):
            quoteBlock(text: text, caption: caption, alignment: alignment)

        case .list(let style, let items):
            listBlock(style: style, items: items)

        case .media(let items):
            if !isFeedPreview && items.count > 3 {
                ArticleInlineCarouselView(items: items, cornerRadius: 14) { tappedURL in
                    onOpenImage?(tappedURL)
                }
            } else {
                ArticleMediaGridView(
                    items: items,
                    cornerRadius: isFeedPreview ? 12 : 14,
                    isDetail: !isFeedPreview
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

    @ViewBuilder
    private func formattedTextBlock(_ rawText: String, font: Font, lineSpacing: CGFloat) -> some View {
        let hasSpoiler = AnixartHTMLFormatter.containsSpoiler(rawText)
        let hasLinks = AnixartHTMLFormatter.hasInlineLinks(rawText)
        let attr = AnixartHTMLFormatter.attributedString(from: rawText, revealSpoilers: spoilersRevealed)

        VStack(alignment: .leading, spacing: 5) {
            Text(attr)
                .font(font)
                .lineSpacing(lineSpacing)
                .multilineTextAlignment(.leading)
                .frame(maxWidth: .infinity, alignment: .leading)
                .anixraSelectableText(!isFeedPreview && (!hasSpoiler || spoilersRevealed))

            if hasSpoiler && !spoilersRevealed {
                Label("Спойлер · нажмите, чтобы открыть", systemImage: "eye.slash")
                    .font(.caption2.weight(.medium))
                    .foregroundStyle(.secondary)
            }
        }
        .contentShape(Rectangle())
        .modifier(TextBlockTapModifier(
            hasSpoilerToReveal: hasSpoiler && !spoilersRevealed,
            allowsOpenArticle: isFeedPreview && !hasLinks && (!hasSpoiler || spoilersRevealed),
            onRevealSpoiler: {
                AnixraHaptics.spoilerReveal()
                withAnimation(.snappy(duration: 0.22)) {
                    spoilersRevealed = true
                }
            },
            onOpenArticle: onOpenArticle
        ))
    }

    private func quoteBlock(text: String, caption: String, alignment: String) -> some View {
        let isCentered = alignment.lowercased() == "center"
        let hasSpoiler = AnixartHTMLFormatter.containsSpoiler(text)
        let attr = AnixartHTMLFormatter.attributedString(from: text, revealSpoilers: spoilersRevealed)

        return HStack(alignment: .top, spacing: 10) {
            if !isCentered {
                Capsule()
                    .fill(Color.accentColor)
                    .frame(width: 3.5)
            }
            VStack(alignment: isCentered ? .center : .leading, spacing: 6) {
                Text(attr)
                    .font((isFeedPreview ? Font.callout : Font.body).italic())
                    .lineSpacing(isFeedPreview ? 3.0 : 4.5)
                    .multilineTextAlignment(isCentered ? .center : .leading)
                    .anixraSelectableText(!isFeedPreview)
                if !caption.isEmpty {
                    Text("— " + AnixartHTMLFormatter.plainText(from: caption))
                        .font(.caption.weight(.medium))
                        .foregroundStyle(.secondary)
                        .multilineTextAlignment(isCentered ? .center : .leading)
                        .anixraSelectableText(!isFeedPreview)
                }
            }
            .frame(maxWidth: .infinity, alignment: isCentered ? .center : .leading)
        }
        .padding(.horizontal, 12)
        .padding(.vertical, 10)
        .background(
            Color.accentColor.opacity(0.08),
            in: RoundedRectangle(cornerRadius: 12, style: .continuous)
        )
        .contentShape(Rectangle())
        .modifier(TextBlockTapModifier(
            hasSpoilerToReveal: hasSpoiler && !spoilersRevealed,
            allowsOpenArticle: isFeedPreview && !AnixartHTMLFormatter.hasInlineLinks(text),
            onRevealSpoiler: {
                AnixraHaptics.spoilerReveal()
                withAnimation(.snappy(duration: 0.22)) { spoilersRevealed = true }
            },
            onOpenArticle: onOpenArticle
        ))
    }

    private func listBlock(style: String, items: [String]) -> some View {
        let joinedHasSpoiler = items.contains(where: AnixartHTMLFormatter.containsSpoiler)
        return VStack(alignment: .leading, spacing: 7) {
            ForEach(Array(items.enumerated()), id: \.offset) { index, item in
                HStack(alignment: .top, spacing: 8) {
                    Text(style == "ordered" ? "\(index + 1)." : "•")
                        .font((isFeedPreview ? Font.callout : Font.body).weight(.semibold))
                        .foregroundStyle(Color.accentColor)
                        .monospacedDigit()
                    Text(AnixartHTMLFormatter.attributedString(from: item, revealSpoilers: spoilersRevealed))
                        .font(isFeedPreview ? .callout : .body)
                        .lineSpacing(isFeedPreview ? 3.0 : 4.0)
                        .multilineTextAlignment(.leading)
                        .frame(maxWidth: .infinity, alignment: .leading)
                        .anixraSelectableText(!isFeedPreview)
                }
            }
        }
        .frame(maxWidth: .infinity, alignment: .leading)
        .contentShape(Rectangle())
        .modifier(TextBlockTapModifier(
            hasSpoilerToReveal: joinedHasSpoiler && !spoilersRevealed,
            allowsOpenArticle: isFeedPreview && !items.contains(where: AnixartHTMLFormatter.hasInlineLinks),
            onRevealSpoiler: {
                AnixraHaptics.spoilerReveal()
                withAnimation(.snappy(duration: 0.22)) { spoilersRevealed = true }
            },
            onOpenArticle: onOpenArticle
        ))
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

        let cardBody = VStack(alignment: .leading, spacing: 8) {
            if let url = embed.linkURL {
                HStack(spacing: 6) {
                    Image(systemName: isYouTube ? "play.rectangle.fill" : "link")
                        .font(.caption.weight(.semibold))
                        .foregroundStyle(isYouTube ? .red : Color.accentColor)
                    Text(embed.siteName.isEmpty ? (url.host ?? "Открыть ссылку") : embed.siteName)
                        .font(.caption.weight(.semibold))
                        .foregroundStyle(.secondary)
                        .lineLimit(1)
                    Spacer(minLength: 4)
                    Image(systemName: "arrow.up.right")
                        .font(.caption2.weight(.semibold))
                        .foregroundStyle(.tertiary)
                }
            }

            Text(title)
                .font(.subheadline.weight(.bold))
                .foregroundStyle(.primary)
                .lineLimit(2)
                .multilineTextAlignment(.leading)

            if !embed.description.isEmpty {
                Text(embed.description)
                    .font(.caption)
                    .foregroundStyle(.secondary)
                    .lineSpacing(2.5)
                    .lineLimit(3)
                    .multilineTextAlignment(.leading)
            }

            if let image = embed.imageURL {
                ZStack {
                    Color.clear
                        .aspectRatio(16.0 / 9.0, contentMode: .fit)
                        .frame(maxWidth: .infinity)
                        .overlay { PosterImage(url: image) }
                        .clipShape(RoundedRectangle(cornerRadius: 11, style: .continuous))
                    if isYouTube {
                        Capsule()
                            .fill(.ultraThinMaterial)
                            .frame(width: 64, height: 42)
                            .overlay {
                                Image(systemName: "play.fill")
                                    .font(.headline)
                                    .foregroundStyle(.white)
                                    .offset(x: 1.5)
                            }
                            .overlay {
                                Capsule().stroke(.white.opacity(0.28), lineWidth: 0.75)
                            }
                            .shadow(color: .black.opacity(0.28), radius: 8, y: 3)
                    }
                }
                .padding(.top, 2)
            }
        }
        .frame(maxWidth: .infinity, alignment: .leading)
        .padding(12)
        .background(
            Color(uiColor: .tertiarySystemGroupedBackground),
            in: RoundedRectangle(cornerRadius: 14, style: .continuous)
        )
        .overlay {
            RoundedRectangle(cornerRadius: 14, style: .continuous)
                .stroke(Color(uiColor: .separator).opacity(0.32), lineWidth: 0.75)
        }

        if let url = embed.linkURL {
            Link(destination: url) {
                cardBody
            }
            .buttonStyle(.plain)
        } else {
            cardBody
        }
    }
}

private struct TextBlockTapModifier: ViewModifier {
    let hasSpoilerToReveal: Bool
    let allowsOpenArticle: Bool
    let onRevealSpoiler: () -> Void
    let onOpenArticle: (() -> Void)?

    func body(content: Content) -> some View {
        if hasSpoilerToReveal {
            content.onTapGesture(perform: onRevealSpoiler)
        } else if allowsOpenArticle, let onOpenArticle {
            content.onTapGesture(perform: onOpenArticle)
        } else {
            content
        }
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

/// Swipeable inline photo gallery used in expanded article view (`ArticleDetailView`)
/// for articles containing 4+ images. Full-bleed aspect fill (zero grey pillarbox bars),
/// Liquid Glass counter pill, interactive dots, tap-to-lightbox, and save/copy context menu.
struct ArticleInlineCarouselView: View {
    let items: [ArticleMediaItem]
    var cornerRadius: CGFloat = 14
    var onTap: ((String) -> Void)? = nil

    @Environment(AppEnvironment.self) private var environment: AppEnvironment?
    @State private var currentIndex: Int = 0

    private var activeAspectRatio: Double {
        guard items.indices.contains(currentIndex) else { return 4.0 / 3.0 }
        return min(max(items[currentIndex].rawAspectRatio, 0.72), 1.85)
    }

    var body: some View {
        VStack(spacing: 8) {
            ZStack(alignment: .topTrailing) {
                Color.clear
                    .aspectRatio(activeAspectRatio, contentMode: .fit)
                    .frame(maxWidth: .infinity)
                    .overlay {
                        TabView(selection: $currentIndex) {
                            ForEach(Array(items.enumerated()), id: \.element.id) { index, item in
                                Button {
                                    if let raw = item.imageURL?.absoluteString {
                                        AnixraHaptics.light()
                                        onTap?(raw)
                                    }
                                } label: {
                                    AnimatedOrStaticImage(url: item.imageURL, maxPixelSize: 1000)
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
            }
            .onChange(of: currentIndex) { _, _ in
                AnixraHaptics.carouselSnap()
            }

            HStack(spacing: 6) {
                ForEach(0..<min(items.count, 10), id: \.self) { index in
                    let isActive = index == currentIndex
                    Button {
                        AnixraHaptics.chipToggle()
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
    }

    @ViewBuilder
    private func imageContextMenu(for item: ArticleMediaItem) -> some View {
        Button {
            let toast = environment?.toast
            Task {
                do {
                    try await ImageDownloadHelper.saveToPhotos(url: item.imageURL)
                    toast?.success("Сохранено в Фото")
                } catch {
                    toast?.error(error.localizedDescription)
                }
            }
        } label: {
            Label("Сохранить в Фото", systemImage: "arrow.down.to.line")
        }

        Button {
            let toast = environment?.toast
            Task {
                do {
                    try await ImageDownloadHelper.copyToPasteboard(url: item.imageURL)
                    toast?.success("Изображение скопировано")
                } catch {
                    toast?.error("Не удалось скопировать изображение")
                }
            }
        } label: {
            Label("Скопировать изображение", systemImage: "doc.on.doc")
        }

        if let raw = item.imageURL?.absoluteString {
            Button {
                AnixraHaptics.light()
                onTap?(raw)
            } label: {
                Label("Открыть на весь экран", systemImage: "arrow.up.left.and.arrow.down.right")
            }
        }
    }
}

// MARK: - Feed Collage Grid (APK ArticleMediaLayout — Zero Pillarboxing)

/// Full-bleed APK `ArticleMediaLayout` multi-photo collage (`SINGLE`, `TWO_STACKED`,
/// `TWO_ROW`, `THREE_BIG_TOP` [1 hero + 2 bottom with centered `+N`], `THREE_BIG_LEFT` [50/50 split]).
struct ArticleMediaGridView: View {
    let items: [ArticleMediaItem]
    var cornerRadius: CGFloat = 12
    var isDetail: Bool = false
    var onTap: ((String) -> Void)? = nil

    @Environment(AppEnvironment.self) private var environment: AppEnvironment?
    private let gridSpacing: CGFloat = 2.5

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
                        mediaTile(items[0], aspectRatio: 1.85)
                        mediaTile(items[1], aspectRatio: 1.85)
                    }

                case .twoRow:
                    HStack(spacing: gridSpacing) {
                        mediaTile(items[0], aspectRatio: 0.78)
                        mediaTile(items[1], aspectRatio: 0.78)
                    }

                case .threeBigTop:
                    VStack(spacing: gridSpacing) {
                        mediaTile(items[0], aspectRatio: min(max(items[0].rawAspectRatio, 1.45), 1.95))
                        HStack(spacing: gridSpacing) {
                            mediaTile(items[1], aspectRatio: 1.33)
                            mediaTile(items[2], aspectRatio: 1.33, overflowCount: max(0, items.count - 3))
                        }
                    }

                case .threeBigLeft:
                    HStack(spacing: gridSpacing) {
                        mediaTile(items[0], aspectRatio: 0.495)
                        VStack(spacing: gridSpacing) {
                            mediaTile(items[1], aspectRatio: 1.0)
                            mediaTile(items[2], aspectRatio: 1.0, overflowCount: max(0, items.count - 3))
                        }
                    }
                }
            }
            .frame(minWidth: 0, maxWidth: .infinity)
            .clipShape(RoundedRectangle(cornerRadius: cornerRadius, style: .continuous))
        }
    }

    private func singleAdaptiveTile(_ item: ArticleMediaItem) -> some View {
        let clampedRatio = min(max(item.rawAspectRatio, isDetail ? 0.60 : 0.72), 2.15)
        let isGIF = item.url.lowercased().contains(".gif")

        return Button {
            if let raw = item.imageURL?.absoluteString {
                AnixraHaptics.light()
                onTap?(raw)
            }
        } label: {
            Color.clear
                .aspectRatio(clampedRatio, contentMode: .fit)
                .frame(minWidth: 0, maxWidth: .infinity)
                .overlay {
                    AnimatedOrStaticImage(url: item.imageURL, maxPixelSize: isDetail ? 1200 : 820)
                }
                .overlay(alignment: .topTrailing) {
                    if isGIF {
                        Text("GIF")
                            .font(.caption2.weight(.bold))
                            .foregroundStyle(.white)
                            .padding(.horizontal, 7)
                            .padding(.vertical, 3)
                            .background(.black.opacity(0.62), in: Capsule())
                            .padding(8)
                    }
                }
                .clipped()
                .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        .contextMenu { tileContextMenu(for: item) }
        .accessibilityLabel("Открыть изображение")
    }

    private func mediaTile(
        _ item: ArticleMediaItem,
        aspectRatio: Double,
        overflowCount: Int = 0
    ) -> some View {
        Button {
            if let raw = item.imageURL?.absoluteString {
                AnixraHaptics.light()
                onTap?(raw)
            }
        } label: {
            ZStack {
                Color.clear
                    .aspectRatio(aspectRatio, contentMode: .fit)
                    .frame(minWidth: 0, maxWidth: .infinity)
                    .overlay {
                        AnimatedOrStaticImage(url: item.imageURL, maxPixelSize: 720)
                    }
                    .clipped()

                if overflowCount > 0 {
                    Color.black.opacity(0.54)
                    Text("+\(overflowCount)")
                        .font(.title2.weight(.bold).monospacedDigit())
                        .foregroundStyle(.white)
                }
            }
            .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        .contextMenu { tileContextMenu(for: item) }
        .accessibilityLabel(overflowCount > 0 ? "Ещё \(overflowCount) фото" : "Открыть изображение")
    }

    @ViewBuilder
    private func tileContextMenu(for item: ArticleMediaItem) -> some View {
        Button {
            let toast = environment?.toast
            Task {
                do {
                    try await ImageDownloadHelper.saveToPhotos(url: item.imageURL)
                    toast?.success("Сохранено в Фото")
                } catch {
                    toast?.error(error.localizedDescription)
                }
            }
        } label: {
            Label("Сохранить в Фото", systemImage: "arrow.down.to.line")
        }

        Button {
            let toast = environment?.toast
            Task {
                do {
                    try await ImageDownloadHelper.copyToPasteboard(url: item.imageURL)
                    toast?.success("Изображение скопировано")
                } catch {
                    toast?.error("Не удалось скопировать изображение")
                }
            }
        } label: {
            Label("Скопировать изображение", systemImage: "doc.on.doc")
        }

        if let raw = item.imageURL?.absoluteString {
            Button {
                AnixraHaptics.light()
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
/// adapted to iOS 26: channel header (+ optional "Подписаться" & `•••` menu),
/// typed preview blocks with inline spoilers & `Показать ещё` positioned above media,
/// full-bleed photo collage, nested repost card, signed author pill, and interactive
/// `[💬 N] [↪ N] ... [⌄ score ⌃]` footer.
struct CommunityArticleCard: View {
    let article: CommunityArticle
    var isPinAvailable: Bool = false
    var isMuteAvailable: Bool = true
    var isSignedIn: Bool = false
    var isSubscribeAvailable: Bool = false
    var isSubscribingChannel: Bool = false
    var onOpenArticle: () -> Void
    var onOpenChannel: ((Int) -> Void)? = nil
    var onOpenAuthor: ((Int) -> Void)? = nil
    var onSubscribeChannel: (() -> Void)? = nil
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

    @Environment(AppEnvironment.self) private var environment: AppEnvironment?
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
        VStack(alignment: .leading, spacing: 11) {
            headerRow
            bodyBlocks
            if let repost = article.repostArticle {
                repostPreviewCard(repost)
            }
            if article.isSigned, let author = article.author {
                signedAuthorPill(author)
            }
            Divider()
                .opacity(0.25)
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
        .overlay {
            RoundedRectangle(cornerRadius: 18, style: .continuous)
                .stroke(Color(uiColor: .separator).opacity(0.28), lineWidth: 0.75)
                .allowsHitTesting(false)
        }
        .clipped()
    }

    private var headerRow: some View {
        HStack(spacing: 10) {
            Button {
                AnixraHaptics.light()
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
                        animationURL: article.channel?.avatarAnimationURL ?? article.author?.avatarAnimationURL,
                        size: 38
                    )
                    VStack(alignment: .leading, spacing: 2) {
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
                            if let badgeURL = article.channel?.badgeImageURL ?? article.author?.badgeImageURL {
                                PosterImage(url: badgeURL)
                                    .frame(width: 17, height: 17)
                                    .clipShape(RoundedRectangle(cornerRadius: 4, style: .continuous))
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
                .contentShape(Rectangle())
                .onTapGesture {
                    AnixraHaptics.light()
                    onOpenArticle()
                }

            if isSubscribeAvailable, let onSubscribeChannel {
                Button {
                    AnixraHaptics.primaryCTA()
                    onSubscribeChannel()
                } label: {
                    Text(isSubscribingChannel ? "…" : "Подписаться")
                        .font(.caption.weight(.semibold))
                        .foregroundStyle(Color.accentColor)
                        .padding(.horizontal, 10)
                        .padding(.vertical, 5)
                        .background(Color.accentColor.opacity(0.13), in: Capsule())
                }
                .buttonStyle(.plain)
                .disabled(isSubscribingChannel)
            }

            articleMenu
        }
    }

    private var articleMenu: some View {
        Menu {
            Button {
                AnixraHaptics.light()
                onOpenArticle()
            } label: {
                Label("Открыть запись", systemImage: "doc.plaintext")
            }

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
                Button {
                    AnixraHaptics.sheetPresent()
                    onShowVotes()
                } label: {
                    Label("Оценили", systemImage: "hand.thumbsup")
                }
            }
            if let onShowReposts {
                Button {
                    AnixraHaptics.sheetPresent()
                    onShowReposts()
                } label: {
                    Label("Репостнули", systemImage: "arrow.2.squarepath")
                }
            }

            if !article.text.isEmpty {
                Button {
                    UIPasteboard.general.string = article.text
                    environment?.toast.success("Текст записи скопирован")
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
                    environment?.toast.success("Ссылка скопирована")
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
    }

    @ViewBuilder
    private func blockView(_ block: ArticleBlock) -> some View {
        ArticleBlockView(
            block: block,
            isFeedPreview: !isExpanded,
            onOpenArticle: onOpenArticle
        ) { tappedURL in
            onOpenImage?(tappedURL, galleryURLs)
        }
    }

    private func expandToggleButton(isExpanded expanded: Bool) -> some View {
        Button {
            AnixraHaptics.chipToggle(isSelected: !expanded)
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
                .foregroundStyle(Color.accentColor)
                .padding(.vertical, 2)
        }
        .buttonStyle(.plain)
    }

    private func signedAuthorPill(_ author: ProfileSnippet) -> some View {
        Button {
            AnixraHaptics.light()
            onOpenAuthor?(author.id)
        } label: {
            HStack(spacing: 5) {
                ProfileAvatar(url: author.avatarURL, animationURL: author.avatarAnimationURL, size: 16)
                Text(author.login)
                    .font(.caption.weight(.medium))
                    .foregroundStyle(.secondary)
            }
            .padding(.horizontal, 9)
            .padding(.vertical, 4)
            .background(Color(uiColor: .tertiarySystemFill), in: Capsule())
        }
        .buttonStyle(.plain)
    }

    private func repostPreviewCard(_ repost: CommunityArticle) -> some View {
        let preview = repost.previewSlice()
        return VStack(alignment: .leading, spacing: 8) {
            Button {
                AnixraHaptics.light()
                onOpenArticle()
            } label: {
                HStack(spacing: 8) {
                    Image(systemName: "arrow.2.squarepath")
                        .font(.caption2.weight(.semibold))
                        .foregroundStyle(Color.accentColor)
                    ProfileAvatar(
                        url: repost.channel?.avatarURL ?? repost.author?.avatarURL,
                        animationURL: repost.channel?.avatarAnimationURL ?? repost.author?.avatarAnimationURL,
                        size: 22
                    )
                    Text(repost.channel?.title.isEmpty == false ? repost.channel!.title : (repost.author?.login ?? "Репост"))
                        .font(.caption.weight(.semibold))
                        .foregroundStyle(.primary)
                        .lineLimit(1)
                    Spacer(minLength: 4)
                    Text(AnixraFormatters.relativeDate(unixSeconds: repost.creationDate))
                        .font(.caption2)
                        .foregroundStyle(.tertiary)
                }
            }
            .buttonStyle(.plain)

            ForEach(preview.blocks) { block in
                ArticleBlockView(
                    block: block,
                    isFeedPreview: true,
                    onOpenArticle: onOpenArticle
                ) { tappedURL in
                    onOpenImage?(tappedURL, galleryURLs)
                }
            }
        }
        .frame(minWidth: 0, maxWidth: .infinity, alignment: .leading)
        .padding(11)
        .padding(.leading, 4)
        .background(Color(uiColor: .tertiarySystemGroupedBackground), in: RoundedRectangle(cornerRadius: 12, style: .continuous))
        .overlay(alignment: .leading) {
            Capsule()
                .fill(Color.accentColor.opacity(0.6))
                .frame(width: 3)
                .padding(.vertical, 8)
                .padding(.leading, 4)
                .allowsHitTesting(false)
        }
        .overlay {
            RoundedRectangle(cornerRadius: 12, style: .continuous)
                .stroke(Color(uiColor: .separator).opacity(0.35), lineWidth: 0.75)
                .allowsHitTesting(false)
        }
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
                AnixraHaptics.sheetPresent()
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

            HStack(spacing: 4) {
                Button {
                    if article.vote == 1 {
                        AnixraHaptics.voteClear()
                    } else {
                        AnixraHaptics.voteDown()
                    }
                    onVote?(1)
                } label: {
                    Image(systemName: "chevron.down")
                        .font(.caption.weight(.bold))
                        .foregroundStyle(article.vote == 1 ? .red : .secondary)
                        .frame(minWidth: 28, minHeight: 28)
                        .contentShape(Rectangle())
                }
                .buttonStyle(.plain)
                .accessibilityLabel("Не нравится")

                Button {
                    AnixraHaptics.sheetPresent()
                    onShowVotes?()
                } label: {
                    Text("\(article.voteCount)")
                        .font(.caption.weight(.semibold).monospacedDigit())
                        .foregroundStyle(voteScoreColor)
                        .contentTransition(.numericText())
                        .padding(.horizontal, 4)
                }
                .buttonStyle(.plain)

                Button {
                    if article.vote == 2 {
                        AnixraHaptics.voteClear()
                    } else {
                        AnixraHaptics.voteUp()
                    }
                    onVote?(2)
                } label: {
                    Image(systemName: "chevron.up")
                        .font(.caption.weight(.bold))
                        .foregroundStyle(article.vote == 2 ? .green : .secondary)
                        .frame(minWidth: 28, minHeight: 28)
                        .contentShape(Rectangle())
                }
                .buttonStyle(.plain)
                .accessibilityLabel("Нравится")
            }
            .padding(.horizontal, 4)
            .padding(.vertical, 1)
            .background(Color(uiColor: .tertiarySystemFill), in: Capsule())
        }
        .padding(.top, 2)
    }

    private func popularCommentPreview(_ comment: ReleaseComment) -> some View {
        Button {
            AnixraHaptics.light()
            onOpenArticle()
        } label: {
            HStack(alignment: .top, spacing: 8) {
                ProfileAvatar(url: comment.profile?.avatarURL, animationURL: comment.profile?.avatarAnimationURL, size: 22)
                VStack(alignment: .leading, spacing: 2) {
                    HStack(spacing: 6) {
                        Text(comment.profile?.login ?? "Комментарий")
                            .font(.caption.weight(.semibold))
                        Text("Топ")
                            .font(.caption2.weight(.semibold))
                            .foregroundStyle(Color.accentColor)
                            .padding(.horizontal, 6)
                            .padding(.vertical, 1)
                            .background(Color.accentColor.opacity(0.14), in: Capsule())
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
            .overlay {
                RoundedRectangle(cornerRadius: 12, style: .continuous)
                    .stroke(Color(uiColor: .separator).opacity(0.25), lineWidth: 0.75)
                    .allowsHitTesting(false)
            }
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
