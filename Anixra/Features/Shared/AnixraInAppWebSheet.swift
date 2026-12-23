import SwiftUI
import UIKit
import WebKit

/// Identifiable URL wrapper for presenting `AnixraInAppWebSheet` via `.sheet(item:)`.
struct InAppWebDestination: Identifiable, Equatable, Sendable {
    let url: URL
    var id: String { url.absoluteString }
}

/// Hosts official Anixart web pages (such as «Твои итоги 2026») inside the app
/// so `anixart://`, `anixra://`, and Android `intent://` deep links route back
/// to native Anixra screens instead of failing in external Safari.
struct AnixraInAppWebSheet: View {
    let url: URL
    let title: String
    let onAppLink: (URL) -> Void

    @Environment(\.dismiss) private var dismiss

    var body: some View {
        NavigationStack {
            AnixraInterceptingWebView(url: url) { intercepted in
                dismiss()
                Task { @MainActor in
                    try? await Task.sleep(for: .milliseconds(150))
                    onAppLink(intercepted)
                }
            }
            .ignoresSafeArea(edges: .bottom)
            .navigationTitle(title)
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .cancellationAction) {
                    Button("Закрыть") { dismiss() }
                }
                ToolbarItem(placement: .topBarTrailing) {
                    Button {
                        UIApplication.shared.open(url)
                    } label: {
                        Image(systemName: "safari")
                    }
                    .accessibilityLabel("Открыть в Safari")
                }
            }
        }
        .presentationDragIndicator(.visible)
    }
}

private struct AnixraInterceptingWebView: UIViewRepresentable {
    let url: URL
    let onAppLink: @MainActor (URL) -> Void

    func makeCoordinator() -> Coordinator {
        Coordinator(onAppLink: onAppLink)
    }

    func makeUIView(context: Context) -> WKWebView {
        let config = WKWebViewConfiguration()
        config.allowsInlineMediaPlayback = true
        config.mediaTypesRequiringUserActionForPlayback = []
        let webView = WKWebView(frame: .zero, configuration: config)
        webView.navigationDelegate = context.coordinator
        webView.uiDelegate = context.coordinator
        webView.isOpaque = false
        webView.backgroundColor = .systemBackground
        webView.scrollView.backgroundColor = .systemBackground
        webView.load(URLRequest(url: url))
        return webView
    }

    func updateUIView(_ uiView: WKWebView, context: Context) {
        context.coordinator.onAppLink = onAppLink
    }

    @MainActor
    final class Coordinator: NSObject, WKNavigationDelegate, WKUIDelegate {
        var onAppLink: @MainActor (URL) -> Void

        init(onAppLink: @escaping @MainActor (URL) -> Void) {
            self.onAppLink = onAppLink
        }

        private func shouldIntercept(_ url: URL) -> Bool {
            let scheme = url.scheme?.lowercased() ?? ""
            if scheme == "anixart" || scheme == "anixra" || scheme == "intent" {
                return true
            }
            switch AnixartLinkRouter.resolve(url) {
            case .route, .tab, .hashtag, .catalogFilter, .achievementClaim:
                return true
            case .external, .ignore:
                return false
            }
        }

        func webView(
            _ webView: WKWebView,
            decidePolicyFor navigationAction: WKNavigationAction,
            decisionHandler: @escaping @MainActor (WKNavigationActionPolicy) -> Void
        ) {
            guard let target = navigationAction.request.url else {
                decisionHandler(.allow)
                return
            }
            if shouldIntercept(target) {
                decisionHandler(.cancel)
                onAppLink(target)
                return
            }
            decisionHandler(.allow)
        }

        func webView(
            _ webView: WKWebView,
            createWebViewWith configuration: WKWebViewConfiguration,
            for navigationAction: WKNavigationAction,
            windowFeatures: WKWindowFeatures
        ) -> WKWebView? {
            if let target = navigationAction.request.url {
                if shouldIntercept(target) {
                    onAppLink(target)
                } else {
                    webView.load(navigationAction.request)
                }
            }
            return nil
        }
    }
}
