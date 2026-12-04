import SwiftUI

/// Renderer for one typed article block (06_SOCIAL_PROFILE.md: typed DTO -> presentation mapping). Text is shown as plain text: markup from the payload is never executed, an embed never opens by itself, and an unknown block stays visible as `.unsupported` instead of dropping the whole article.
struct ArticleBlockView: View {
    let block: ArticleBlock
    var onOpenImage: ((String) -> Void)? = nil

    var body: some View {
        switch block.presentation {
        case .heading(let text, let level):
            Text(AnixartHTMLFormatter.attributedString(from: text))
                .font(level <= 2 ? .title3.weight(.bold) : .headline)
                .frame(maxWidth: .infinity, alignment: .leading)
        case .paragraph(let text):
            Text(AnixartHTMLFormatter.attributedString(from: text))
                .font(.body)
                .frame(maxWidth: .infinity, alignment: .leading)
        case .quote(let text, let caption, _):
            HStack(alignment: .top, spacing: 10) {
                RoundedRectangle(cornerRadius: 2)
                    .fill(Color.accentColor.opacity(0.6))
                    .frame(width: 3)
                VStack(alignment: .leading, spacing: 4) {
                    Text(AnixartHTMLFormatter.attributedString(from: text)).font(.body.italic())
                    if !caption.isEmpty {
                        Text(AnixartHTMLFormatter.attributedString(from: caption))
                            .font(.caption)
                            .foregroundStyle(.secondary)
                    }
                }
            }
            .frame(maxWidth: .infinity, alignment: .leading)
        case .list(let style, let items):
            VStack(alignment: .leading, spacing: 6) {
                ForEach(Array(items.enumerated()), id: \.offset) { index, item in
                    HStack(alignment: .top, spacing: 8) {
                        Text(style == "ordered" ? "\(index + 1)." : "•")
                            .font(.body.weight(.semibold))
                            .foregroundStyle(.secondary)
                        Text(AnixartHTMLFormatter.attributedString(from: item)).font(.body)
                    }
                }
            }
            .frame(maxWidth: .infinity, alignment: .leading)
        case .media(let items):
            if items.count == 1, let item = items.first {
                Button {
                    if let raw = item.imageURL?.absoluteString { onOpenImage?(raw) }
                } label: {
                    Color.clear
                        .aspectRatio(item.aspectRatio, contentMode: .fit)
                        .frame(maxHeight: 380)
                        .overlay { PosterImage(url: item.imageURL) }
                        .clipShape(RoundedRectangle(cornerRadius: 14, style: .continuous))
                }
                .buttonStyle(.plain)
                .accessibilityLabel("Изображение из записи")
            } else if items.count > 1 {
                TabView {
                    ForEach(Array(items.enumerated()), id: \.offset) { index, item in
                        Button {
                            if let raw = item.imageURL?.absoluteString { onOpenImage?(raw) }
                        } label: {
                            ZStack(alignment: .topTrailing) {
                                Color.clear
                                    .frame(height: 240)
                                    .overlay { PosterImage(url: item.imageURL) }
                                    .clipShape(RoundedRectangle(cornerRadius: 14, style: .continuous))
                                Text("\(index + 1)/\(items.count)")
                                    .font(.caption2.weight(.semibold))
                                    .foregroundStyle(.white)
                                    .padding(.horizontal, 8)
                                    .padding(.vertical, 4)
                                    .background(.black.opacity(0.6), in: Capsule())
                                    .padding(10)
                            }
                        }
                        .buttonStyle(.plain)
                    }
                }
                .tabViewStyle(.page(indexDisplayMode: .automatic))
                .frame(height: 250)
                .accessibilityLabel("Галерея изображений: \(items.count)")
            }
        case .embed(let embed):
            embedCard(embed)
        case .delimiter:
            HStack(spacing: 6) {
                ForEach(0..<3, id: \.self) { _ in
                    Circle().fill(Color.secondary.opacity(0.6)).frame(width: 5, height: 5)
                }
            }
            .frame(maxWidth: .infinity)
            .padding(.vertical, 4)
        case .unsupported:
            EmptyView()
        }
    }

    @ViewBuilder
    private func embedCard(_ embed: ArticleEmbed) -> some View {
        let title = embed.title.isEmpty ? (embed.siteName.isEmpty ? "Ссылка" : embed.siteName) : embed.title
        VStack(alignment: .leading, spacing: 8) {
            if let image = embed.imageURL {
                Color.clear
                    .aspectRatio(16.0 / 9.0, contentMode: .fit)
                    .overlay { PosterImage(url: image) }
                    .clipShape(RoundedRectangle(cornerRadius: 12, style: .continuous))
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
                    Label(embed.siteName.isEmpty ? "Открыть ссылку" : embed.siteName, systemImage: "link")
                        .font(.caption.weight(.semibold))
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
                ArticleBlockView(block: block, onOpenImage: onOpenImage)
            }
        }
        .frame(maxWidth: .infinity, alignment: .leading)
    }
}

/// Compact feed-card preview for 1 or more images attached to an article.
struct FeedMediaPreviewStrip: View {
    let urls: [URL]

    var body: some View {
        if urls.count == 1, let url = urls.first {
            Color.clear
                .aspectRatio(16.0 / 9.0, contentMode: .fit)
                .frame(maxHeight: 210)
                .overlay { PosterImage(url: url) }
                .clipShape(RoundedRectangle(cornerRadius: 12, style: .continuous))
        } else if urls.count == 2 {
            HStack(spacing: 6) {
                ForEach(0..<2, id: \.self) { index in
                    Color.clear
                        .aspectRatio(4.0 / 3.0, contentMode: .fit)
                        .frame(maxHeight: 165)
                        .overlay { PosterImage(url: urls[index]) }
                        .clipShape(RoundedRectangle(cornerRadius: 10, style: .continuous))
                }
            }
        } else if urls.count >= 3 {
            HStack(spacing: 6) {
                Color.clear
                    .frame(height: 196)
                    .overlay { PosterImage(url: urls[0]) }
                    .clipShape(RoundedRectangle(cornerRadius: 10, style: .continuous))

                VStack(spacing: 6) {
                    Color.clear
                        .frame(height: 95)
                        .overlay { PosterImage(url: urls[1]) }
                        .clipShape(RoundedRectangle(cornerRadius: 10, style: .continuous))

                    ZStack(alignment: .bottomTrailing) {
                        Color.clear
                            .frame(height: 95)
                            .overlay { PosterImage(url: urls[2]) }
                            .clipShape(RoundedRectangle(cornerRadius: 10, style: .continuous))
                        if urls.count > 3 {
                            Text("+\(urls.count - 3)")
                                .font(.caption.weight(.bold))
                                .foregroundStyle(.white)
                                .padding(.horizontal, 8)
                                .padding(.vertical, 4)
                                .background(.black.opacity(0.68), in: Capsule())
                                .padding(6)
                        }
                    }
                }
                .frame(width: 124)
            }
        }
    }
}
