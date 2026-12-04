import SwiftUI

/// Renderer for one typed article block (06_SOCIAL_PROFILE.md: typed DTO -> presentation mapping). Text is shown as plain text: markup from the payload is never executed, an embed never opens by itself, and an unknown block stays visible as `.unsupported` instead of dropping the whole article.
struct ArticleBlockView: View {
    let block: ArticleBlock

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
                    .fill(Color.indigo.opacity(0.55))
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
                Color.clear
                    .aspectRatio(item.aspectRatio, contentMode: .fit)
                    .frame(maxHeight: 380)
                    .overlay { PosterImage(url: item.imageURL) }
                    .clipShape(RoundedRectangle(cornerRadius: 14, style: .continuous))
                    .accessibilityLabel("Изображение из записи")
            } else if items.count > 1 {
                TabView {
                    ForEach(Array(items.enumerated()), id: \.offset) { index, item in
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

    var body: some View {
        VStack(alignment: .leading, spacing: 14) {
            ForEach(document.blocks) { block in
                ArticleBlockView(block: block)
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
                .frame(maxHeight: 200)
                .overlay { PosterImage(url: url) }
                .clipShape(RoundedRectangle(cornerRadius: 12, style: .continuous))
        } else if urls.count > 1 {
            ScrollView(.horizontal, showsIndicators: false) {
                HStack(spacing: 8) {
                    ForEach(Array(urls.prefix(5).enumerated()), id: \.offset) { index, url in
                        ZStack(alignment: .bottomTrailing) {
                            Color.clear
                                .frame(width: 156, height: 112)
                                .overlay { PosterImage(url: url) }
                                .clipShape(RoundedRectangle(cornerRadius: 12, style: .continuous))
                            if index == 4 && urls.count > 5 {
                                Text("+\(urls.count - 5)")
                                    .font(.caption.weight(.bold))
                                    .foregroundStyle(.white)
                                    .padding(.horizontal, 8)
                                    .padding(.vertical, 4)
                                    .background(.black.opacity(0.65), in: Capsule())
                                    .padding(6)
                            }
                        }
                    }
                }
            }
        }
    }
}
