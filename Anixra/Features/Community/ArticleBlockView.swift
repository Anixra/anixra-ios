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

        case .paragraph(let text):
            Text(AnixartHTMLFormatter.attributedString(from: text))
                .font(isFeedPreview ? .subheadline : .body)
                .multilineTextAlignment(.leading)
                .frame(maxWidth: .infinity, alignment: .leading)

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
                    if !caption.isEmpty {
                        Text(AnixartHTMLFormatter.attributedString(from: caption))
                            .font(.caption)
                            .foregroundStyle(.secondary)
                            .multilineTextAlignment(isCentered ? .center : .leading)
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
                    }
                }
            }
            .frame(maxWidth: .infinity, alignment: .leading)

        case .media(let items):
            ArticleMediaGridView(items: items, cornerRadius: isFeedPreview ? 12 : 14) { tappedURL in
                onOpenImage?(tappedURL)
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
            if !embed.description.isEmpty {
                Text(embed.description)
                    .font(.caption)
                    .foregroundStyle(.secondary)
                    .lineLimit(3)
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

/// Exact APK `ArticleMediaLayout` multi-photo collage (`SINGLE`, `TWO_STACKED`,
/// `TWO_ROW`, `THREE_BIG_TOP` [1 hero + 2 bottom with centered `+N`], `THREE_BIG_LEFT`).
struct ArticleMediaGridView: View {
    let items: [ArticleMediaItem]
    var cornerRadius: CGFloat = 12
    var onTap: ((String) -> Void)? = nil

    private let gridSpacing: CGFloat = 3

    var body: some View {
        if let variant = ArticleMediaGridVariant.resolve(aspectRatios: items.map(\.rawAspectRatio)) {
            Group {
                switch variant {
                case .single:
                    if let first = items.first {
                        mediaTile(first, aspectRatio: first.aspectRatio, maxHeight: 380)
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
                            .frame(maxWidth: .infinity)
                        VStack(spacing: gridSpacing) {
                            mediaTile(items[1], height: 122.5)
                            mediaTile(items[2], height: 122.5, overflowCount: max(0, items.count - 3))
                        }
                        .frame(width: 132)
                    }
                }
            }
            .clipShape(RoundedRectangle(cornerRadius: cornerRadius, style: .continuous))
        }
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
                onTap?(raw)
            }
        } label: {
            ZStack {
                if let aspectRatio {
                    Color.clear
                        .aspectRatio(aspectRatio, contentMode: .fit)
                        .frame(maxHeight: maxHeight)
                        .overlay { PosterImage(url: item.imageURL) }
                        .clipped()
                } else if let height {
                    Color.clear
                        .frame(maxWidth: .infinity)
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
        .accessibilityLabel(overflowCount > 0 ? "Ещё \(overflowCount) фото" : "Открыть изображение")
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
        .frame(maxWidth: .infinity, alignment: .leading)
        .padding(14)
        .background(
            Color(uiColor: .secondarySystemGroupedBackground),
            in: RoundedRectangle(cornerRadius: 18, style: .continuous)
        )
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
                    .frame(width: 32, height: 32)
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
                    onVote?(1)
                } label: {
                    Image(systemName: "chevron.down")
                        .font(.subheadline.weight(.bold))
                        .foregroundStyle(article.vote == 1 ? .red : .secondary)
                        .frame(minWidth: 26, minHeight: 26)
                        .contentShape(Rectangle())
                }
                .buttonStyle(.plain)
                .accessibilityLabel("Не нравится")

                Text("\(article.voteCount)")
                    .font(.subheadline.weight(.semibold).monospacedDigit())
                    .foregroundStyle(voteScoreColor)
                    .contentTransition(.numericText())

                Button {
                    onVote?(2)
                } label: {
                    Image(systemName: "chevron.up")
                        .font(.subheadline.weight(.bold))
                        .foregroundStyle(article.vote == 2 ? .green : .secondary)
                        .frame(minWidth: 26, minHeight: 26)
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
