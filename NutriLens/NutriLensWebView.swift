import SwiftUI
import UIKit
import WebKit

enum AppConfig {
    static let appURL = URL(string: "https://nutrilens-umber.vercel.app")!
    static let allowedHost = "nutrilens-umber.vercel.app"
    static let bridgeName = "nutrilens"
}

final class WebViewState: ObservableObject {
    @Published var hasLoadedFirstPage = false
    @Published var errorMessage: String?

    weak var webView: WKWebView?

    func reload() {
        errorMessage = nil
        if let webView = webView {
            if webView.url == nil {
                webView.load(URLRequest(url: AppConfig.appURL))
            } else {
                webView.reload()
            }
        }
    }
}

struct NutriLensWebView: UIViewRepresentable {
    @ObservedObject var state: WebViewState

    func makeCoordinator() -> Coordinator {
        Coordinator(state: state)
    }

    func makeUIView(context: Context) -> WKWebView {
        let config = WKWebViewConfiguration()
        config.websiteDataStore = .default()
        config.allowsInlineMediaPlayback = true
        config.mediaTypesRequiringUserActionForPlayback = []
        config.preferences.javaScriptCanOpenWindowsAutomatically = true

        let bridgeScript = """
        window.NutriLensNative = {
            isNative: true,
            platform: "ios",
            haptic: function(style) {
                try {
                    window.webkit.messageHandlers.\(AppConfig.bridgeName).postMessage({
                        action: "haptic",
                        style: style || "light"
                    });
                } catch (e) {}
            },
            openShortcut: function(name, input) {
                try {
                    window.webkit.messageHandlers.\(AppConfig.bridgeName).postMessage({
                        action: "shortcut",
                        name: name,
                        input: input || ""
                    });
                } catch (e) {}
            }
        };
        """
        let userScript = WKUserScript(
            source: bridgeScript,
            injectionTime: .atDocumentStart,
            forMainFrameOnly: false
        )
        config.userContentController.addUserScript(userScript)
        config.userContentController.add(context.coordinator, name: AppConfig.bridgeName)

        let webView = WKWebView(frame: .zero, configuration: config)
        webView.navigationDelegate = context.coordinator
        webView.uiDelegate = context.coordinator
        webView.allowsBackForwardNavigationGestures = true
        webView.isOpaque = false
        webView.backgroundColor = UIColor(named: "LaunchBackground")
        webView.scrollView.backgroundColor = UIColor(named: "LaunchBackground")
        webView.scrollView.contentInsetAdjustmentBehavior = .never
        webView.scrollView.bounces = false

        state.webView = webView
        webView.load(URLRequest(url: AppConfig.appURL))
        return webView
    }

    func updateUIView(_ uiView: WKWebView, context: Context) {}

    final class Coordinator: NSObject, WKNavigationDelegate, WKUIDelegate, WKScriptMessageHandler, WKDownloadDelegate {
        private let state: WebViewState
        private var activeDownloadURL: URL?

        init(state: WebViewState) {
            self.state = state
        }

        // MARK: - Navigation & Downloads

        func webView(
            _ webView: WKWebView,
            decidePolicyFor navigationAction: WKNavigationAction,
            preferences: WKWebpagePreferences,
            decisionHandler: @escaping (WKNavigationActionPolicy, WKWebpagePreferences) -> Void
        ) {
            if navigationAction.shouldPerformDownload {
                decisionHandler(.download, preferences)
                return
            }

            guard let url = navigationAction.request.url else {
                decisionHandler(.allow, preferences)
                return
            }

            // Allow Apple Shortcuts handoff (e.g. Apple Health bridge)
            if url.scheme == "shortcuts" {
                UIApplication.shared.open(url)
                decisionHandler(.cancel, preferences)
                return
            }

            // Open external http(s) links tapped by the user in Safari
            if navigationAction.navigationType == .linkActivated,
               let scheme = url.scheme?.lowercased(),
               (scheme == "http" || scheme == "https"),
               url.host != AppConfig.allowedHost {
                UIApplication.shared.open(url)
                decisionHandler(.cancel, preferences)
                return
            }

            decisionHandler(.allow, preferences)
        }

        func webView(_ webView: WKWebView, navigationAction: WKNavigationAction, didBecome download: WKDownload) {
            download.delegate = self
        }

        func webView(_ webView: WKWebView, navigationResponse: WKNavigationResponse, didBecome download: WKDownload) {
            download.delegate = self
        }

        func webView(_ webView: WKWebView, didFinish navigation: WKNavigation!) {
            DispatchQueue.main.async {
                self.state.hasLoadedFirstPage = true
                self.state.errorMessage = nil
            }
        }

        func webView(_ webView: WKWebView, didFailProvisionalNavigation navigation: WKNavigation!, withError error: Error) {
            handleLoadError(error)
        }

        func webView(_ webView: WKWebView, didFail navigation: WKNavigation!, withError error: Error) {
            handleLoadError(error)
        }

        private func handleLoadError(_ error: Error) {
            let nsError = error as NSError
            if nsError.code == NSURLErrorCancelled {
                return
            }
            DispatchQueue.main.async {
                if !self.state.hasLoadedFirstPage {
                    self.state.errorMessage = "Vérifie ta connexion internet puis réessaie."
                }
            }
        }

        // MARK: - Media Capture (Camera / Mic) Auto-Grant for NutriLens

        func webView(
            _ webView: WKWebView,
            requestMediaCapturePermissionFor origin: WKSecurityOrigin,
            initiatedByFrame frame: WKFrameInfo,
            type: WKMediaCaptureType,
            decisionHandler: @escaping (WKPermissionDecision) -> Void
        ) {
            if origin.host == AppConfig.allowedHost {
                decisionHandler(.grant)
            } else {
                decisionHandler(.prompt)
            }
        }

        // MARK: - Popups & JS Alerts

        func webView(
            _ webView: WKWebView,
            createWebViewWith configuration: WKWebViewConfiguration,
            for navigationAction: WKNavigationAction,
            windowFeatures: WKWindowFeatures
        ) -> WKWebView? {
            if let url = navigationAction.request.url {
                if url.host == AppConfig.allowedHost {
                    webView.load(navigationAction.request)
                } else {
                    UIApplication.shared.open(url)
                }
            }
            return nil
        }

        func webView(
            _ webView: WKWebView,
            runJavaScriptAlertPanelWithMessage message: String,
            initiatedByFrame frame: WKFrameInfo,
            completionHandler: @escaping () -> Void
        ) {
            guard let presenter = topViewController() else {
                completionHandler()
                return
            }
            let alert = UIAlertController(title: "NutriLens", message: message, preferredStyle: .alert)
            alert.addAction(UIAlertAction(title: "OK", style: .default) { _ in completionHandler() })
            presenter.present(alert, animated: true)
        }

        func webView(
            _ webView: WKWebView,
            runJavaScriptConfirmPanelWithMessage message: String,
            initiatedByFrame frame: WKFrameInfo,
            completionHandler: @escaping (Bool) -> Void
        ) {
            guard let presenter = topViewController() else {
                completionHandler(false)
                return
            }
            let alert = UIAlertController(title: "NutriLens", message: message, preferredStyle: .alert)
            alert.addAction(UIAlertAction(title: "Annuler", style: .cancel) { _ in completionHandler(false) })
            alert.addAction(UIAlertAction(title: "OK", style: .default) { _ in completionHandler(true) })
            presenter.present(alert, animated: true)
        }

        // MARK: - File Downloads (JSON Backup Export)

        func download(
            _ download: WKDownload,
            decideDestinationUsing response: URLResponse,
            suggestedFilename: String,
            completionHandler: @escaping (URL?) -> Void
        ) {
            let safeName = suggestedFilename.isEmpty ? "nutrilens-export.json" : suggestedFilename
            let destURL = FileManager.default.temporaryDirectory.appendingPathComponent(safeName)
            try? FileManager.default.removeItem(at: destURL)
            activeDownloadURL = destURL
            completionHandler(destURL)
        }

        func downloadDidFinish(_ download: WKDownload) {
            guard let fileURL = activeDownloadURL else { return }
            DispatchQueue.main.async {
                guard let presenter = self.topViewController() else { return }
                let activityVC = UIActivityViewController(activityItems: [fileURL], applicationActivities: nil)
                if let popover = activityVC.popoverPresentationController {
                    popover.sourceView = presenter.view
                    popover.sourceRect = CGRect(x: presenter.view.bounds.midX, y: presenter.view.bounds.midY, width: 0, height: 0)
                    popover.permittedArrowDirections = []
                }
                presenter.present(activityVC, animated: true)
            }
        }

        // MARK: - Native Bridge (Haptics & Shortcuts)

        func userContentController(_ userContentController: WKUserContentController, didReceive message: WKScriptMessage) {
            guard message.name == AppConfig.bridgeName,
                  let body = message.body as? [String: Any],
                  let action = body["action"] as? String else {
                return
            }

            switch action {
            case "haptic":
                let style = (body["style"] as? String) ?? "light"
                triggerHaptic(style: style)
            case "shortcut":
                guard let name = body["name"] as? String,
                      let encodedName = name.addingPercentEncoding(withAllowedCharacters: .urlQueryAllowed) else {
                    return
                }
                var urlString = "shortcuts://run-shortcut?name=\(encodedName)"
                if let input = body["input"] as? String, !input.isEmpty,
                   let encodedInput = input.addingPercentEncoding(withAllowedCharacters: .urlQueryAllowed) {
                    urlString += "&input=text&text=\(encodedInput)"
                }
                if let url = URL(string: urlString) {
                    DispatchQueue.main.async {
                        UIApplication.shared.open(url)
                    }
                }
            default:
                break
            }
        }

        private func triggerHaptic(style: String) {
            DispatchQueue.main.async {
                switch style {
                case "medium":
                    UIImpactFeedbackGenerator(style: .medium).impactOccurred()
                case "heavy":
                    UIImpactFeedbackGenerator(style: .heavy).impactOccurred()
                case "success":
                    UINotificationFeedbackGenerator().notificationOccurred(.success)
                case "warning":
                    UINotificationFeedbackGenerator().notificationOccurred(.warning)
                case "error":
                    UINotificationFeedbackGenerator().notificationOccurred(.error)
                default:
                    UIImpactFeedbackGenerator(style: .light).impactOccurred()
                }
            }
        }

        private func topViewController() -> UIViewController? {
            let scenes = UIApplication.shared.connectedScenes.compactMap { $0 as? UIWindowScene }
            let window = scenes.flatMap { $0.windows }.first { $0.isKeyWindow }
            var top = window?.rootViewController
            while let presented = top?.presentedViewController {
                top = presented
            }
            return top
        }
    }
}
