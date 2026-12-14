import SwiftUI
import UIKit
import WebKit

/// Built-in `WKWebView` player matching Android's `WebPlayerActivity`.
/// Used automatically when a source only exposes an HTML/iframe player, or as
/// an explicit fallback when direct stream extraction fails.
struct WebPlayerView: View {
    let url: URL
    let isIframe: Bool
    let title: String
    let subtitle: String?
    let onBackToPlayer: () -> Void
    let onClose: () -> Void

    @Environment(\.openURL) private var openURL

    private var requestURL: URL {
        guard isIframe else { return url }
        let base = ExtractorConfigStore.shared.snapshot().iframeEmbedURL
        var allowed = CharacterSet.urlQueryAllowed
        allowed.remove(charactersIn: "&+=?")
        let encoded = url.absoluteString.addingPercentEncoding(withAllowedCharacters: allowed) ?? url.absoluteString
        return URL(string: base + encoded) ?? url
    }

    var body: some View {
        ZStack(alignment: .top) {
            Color.black.ignoresSafeArea()

            WebPlayerWebView(
                loadURL: requestURL,
                referer: isIframe ? nil : url.absoluteString
            )
            .ignoresSafeArea(edges: .bottom)

            HStack(spacing: 10) {
                Button(action: onClose) {
                    Image(systemName: "xmark")
                        .font(.subheadline.weight(.semibold))
                        .foregroundStyle(.white)
                        .frame(width: 36, height: 36)
                        .glassEffect(.regular.interactive(), in: .circle)
                }
                .buttonStyle(.plain)
                .accessibilityLabel("Закрыть веб-плеер")

                VStack(alignment: .leading, spacing: 1) {
                    Text(title)
                        .font(.caption.weight(.semibold))
                        .foregroundStyle(.white)
                        .lineLimit(1)
                    if let subtitle, !subtitle.isEmpty {
                        Text(subtitle)
                            .font(.caption2)
                            .foregroundStyle(.white.opacity(0.72))
                            .lineLimit(1)
                    }
                }
                .padding(.horizontal, 10)
                .padding(.vertical, 5)
                .glassEffect(.regular, in: .capsule)

                Spacer(minLength: 4)

                Button {
                    openURL(url)
                } label: {
                    Image(systemName: "safari")
                        .font(.subheadline.weight(.semibold))
                        .foregroundStyle(.white)
                        .frame(width: 36, height: 36)
                        .glassEffect(.regular.interactive(), in: .circle)
                }
                .buttonStyle(.plain)
                .accessibilityLabel("Открыть в Safari")

                Button(action: onBackToPlayer) {
                    Label("Плеер", systemImage: "play.rectangle")
                        .font(.caption.weight(.semibold))
                        .foregroundStyle(.white)
                        .padding(.horizontal, 11)
                        .frame(height: 36)
                        .glassEffect(.regular.interactive(), in: .capsule)
                }
                .buttonStyle(.plain)
            }
            .padding(.horizontal, 14)
            .padding(.top, 10)
        }
    }
}

private struct WebPlayerWebView: UIViewRepresentable {
    let loadURL: URL
    let referer: String?

    func makeCoordinator() -> Coordinator {
        Coordinator()
    }

    func makeUIView(context: Context) -> WKWebView {
        let config = WKWebViewConfiguration()
        config.allowsInlineMediaPlayback = true
        config.mediaTypesRequiringUserActionForPlayback = []
        config.allowsPictureInPictureMediaPlayback = true

        let webView = WKWebView(frame: .zero, configuration: config)
        webView.isOpaque = false
        webView.backgroundColor = .black
        webView.scrollView.backgroundColor = .black
        webView.customUserAgent = KodikExtractor.browserUserAgent
        load(in: webView, coordinator: context.coordinator)
        return webView
    }

    func updateUIView(_ uiView: WKWebView, context: Context) {
        load(in: uiView, coordinator: context.coordinator)
    }

    private func load(in webView: WKWebView, coordinator: Coordinator) {
        guard coordinator.loadedURL != loadURL else { return }
        coordinator.loadedURL = loadURL
        var req = URLRequest(url: loadURL)
        req.setValue(KodikExtractor.browserUserAgent, forHTTPHeaderField: "User-Agent")
        if let referer, !referer.isEmpty {
            req.setValue(referer, forHTTPHeaderField: "Referer")
        }
        webView.load(req)
    }

    @MainActor
    final class Coordinator {
        var loadedURL: URL?
    }
}
