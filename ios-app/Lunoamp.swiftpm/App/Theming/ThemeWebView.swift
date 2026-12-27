import Combine
import SwiftUI
import UIKit
import WebKit
import LunoampKit

/// Shows an HTML theme and connects it to the player: the model's messages go
/// to the page through `window.lunoamp.receive`, and what the page posts to
/// `webkit.messageHandlers.lunoamp` goes to `model.perform(_:)`.
///
/// Besides the ThemeBridge commands, the page may post `{type: "showThemes"}`
/// to open the app's list of themes. That one is handled here, by the app,
/// not by the player.
struct ThemeWebView: UIViewRepresentable {
    let theme: Theme
    let root: URL
    let model: PlayerModel
    var onShowThemes: () -> Void
    var onFailure: (String) -> Void

    func makeCoordinator() -> Coordinator {
        Coordinator(self)
    }

    func makeUIView(context: Context) -> WKWebView {
        let configuration = WKWebViewConfiguration()
        configuration.userContentController.add(
            WeakScriptMessageHandler(context.coordinator), name: ThemeBridge.handlerName)
        configuration.allowsInlineMediaPlayback = true
        configuration.mediaTypesRequiringUserActionForPlayback = .all

        let webView = WKWebView(frame: .zero, configuration: configuration)
        webView.isOpaque = false
        webView.backgroundColor = theme.backgroundColor
        webView.scrollView.backgroundColor = theme.backgroundColor
        webView.scrollView.bounces = false
        webView.scrollView.contentInsetAdjustmentBehavior = .never
        webView.allowsLinkPreview = false
        webView.allowsBackForwardNavigationGestures = false
        webView.navigationDelegate = context.coordinator
        #if DEBUG
        // Lets Safari's Web Inspector (Develop menu on a Mac) look at the theme.
        if #available(iOS 16.4, *) { webView.isInspectable = true }
        #endif
        context.coordinator.attach(to: webView)
        return webView
    }

    func updateUIView(_ webView: WKWebView, context: Context) {
        context.coordinator.parent = self
        context.coordinator.loadIfNeeded()
    }

    static func dismantleUIView(_ webView: WKWebView, coordinator: Coordinator) {
        webView.configuration.userContentController.removeScriptMessageHandler(forName: ThemeBridge.handlerName)
        coordinator.detach()
    }

    @MainActor
    final class Coordinator: NSObject, WKScriptMessageHandler, WKNavigationDelegate {
        var parent: ThemeWebView
        private weak var webView: WKWebView?
        private var subscription: AnyCancellable?
        private var loadedThemeID: String?
        /// Whether the page asked for the library itself since it loaded, so
        /// it isn't sent twice.
        private var pageAskedForLibrary = false

        init(_ parent: ThemeWebView) {
            self.parent = parent
        }

        func attach(to webView: WKWebView) {
            self.webView = webView
            subscription = parent.model.messages.sink { [weak self] message in
                self?.deliver(message)
            }
            loadIfNeeded()
        }

        func detach() {
            subscription = nil
            webView?.navigationDelegate = nil
            webView = nil
        }

        func loadIfNeeded() {
            guard let webView, loadedThemeID != parent.theme.id else { return }
            loadedThemeID = parent.theme.id
            pageAskedForLibrary = false
            webView.backgroundColor = parent.theme.backgroundColor
            webView.scrollView.backgroundColor = parent.theme.backgroundColor
            webView.loadFileURL(parent.theme.entryURL, allowingReadAccessTo: parent.root)
        }

        /// Hands a message to the page. Before the page has set up
        /// `window.lunoamp` this does nothing, and the page asks for what it
        /// missed when it's ready.
        private func deliver(_ message: ThemeMessage) {
            guard let webView, let script = try? message.javaScript() else { return }
            webView.evaluateJavaScript(script) { _, _ in }
        }

        // MARK: Page to app

        func userContentController(_ userContentController: WKUserContentController,
                                   didReceive message: WKScriptMessage) {
            guard message.frameInfo.isMainFrame, isThemeFile(message.frameInfo.request.url) else { return }
            if let body = message.body as? [String: Any], body["type"] as? String == "showThemes" {
                parent.onShowThemes()
                return
            }
            do {
                let command = try ThemeCommand(messageBody: message.body)
                if command == .requestLibrary { pageAskedForLibrary = true }
                parent.model.perform(command)
            } catch {
                deliver(.notice("The app didn't understand the theme: \(error)"))
            }
        }

        // MARK: Navigation

        func webView(_ webView: WKWebView,
                     decidePolicyFor navigationAction: WKNavigationAction,
                     decisionHandler: @escaping (WKNavigationActionPolicy) -> Void) {
            // A theme is a local page: it may not go to the web or leave the
            // Themes folder.
            decisionHandler(isThemeFile(navigationAction.request.url) ? .allow : .cancel)
        }

        func webView(_ webView: WKWebView, didFinish navigation: WKNavigation!) {
            // Give the page everything it needs, in case it didn't ask.
            for message in parent.model.messagesForNewTheme() {
                if case .library = message, pageAskedForLibrary { continue }
                deliver(message)
            }
        }

        func webView(_ webView: WKWebView, didFail navigation: WKNavigation!, withError error: Error) {
            report(error)
        }

        func webView(_ webView: WKWebView, didFailProvisionalNavigation navigation: WKNavigation!,
                     withError error: Error) {
            report(error)
        }

        /// Falls back to the plain screens, unless the load was only
        /// stopped: by a newer load (switching themes quickly) or by the
        /// policy above refusing a link out of the Themes folder.
        private func report(_ error: Error) {
            let error = error as NSError
            let cancelled = error.domain == NSURLErrorDomain && error.code == NSURLErrorCancelled
            let refusedByPolicy = error.domain == "WebKitErrorDomain" && error.code == 102
            guard !cancelled, !refusedByPolicy else { return }
            parent.onFailure(error.localizedDescription)
        }

        func webViewWebContentProcessDidTerminate(_ webView: WKWebView) {
            // iOS may end the page's process while the app is in the background.
            loadedThemeID = nil
            loadIfNeeded()
        }

        private func isThemeFile(_ url: URL?) -> Bool {
            guard let url, url.isFileURL else { return false }
            let path = url.standardizedFileURL.resolvingSymlinksInPath().path
            let rootPath = parent.root.standardizedFileURL.resolvingSymlinksInPath().path
            return path == rootPath || path.hasPrefix(rootPath + "/")
        }
    }
}

/// WKUserContentController keeps its handlers alive, so it gets this
/// stand-in instead of the coordinator, which would otherwise never be freed.
private final class WeakScriptMessageHandler: NSObject, WKScriptMessageHandler {
    weak var target: WKScriptMessageHandler?

    init(_ target: WKScriptMessageHandler) {
        self.target = target
    }

    func userContentController(_ userContentController: WKUserContentController,
                               didReceive message: WKScriptMessage) {
        target?.userContentController(userContentController, didReceive: message)
    }
}
