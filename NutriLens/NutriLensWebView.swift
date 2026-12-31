import SwiftUI
import UIKit
import WebKit

enum AppConfig {
    static let appURL = URL(string: "https://nutrilens-umber.vercel.app")!
    static let allowedHost = "nutrilens-umber.vercel.app"
    static let bridgeName = "nutrilens"
    static let lightBgColor = UIColor(red: 246.0 / 255.0, green: 244.0 / 255.0, blue: 239.0 / 255.0, alpha: 1.0)
    static let darkBgColor = UIColor(red: 16.0 / 255.0, green: 18.0 / 255.0, blue: 16.0 / 255.0, alpha: 1.0)
}

final class WebViewState: ObservableObject {
    @Published var hasLoadedFirstPage = false
    @Published var errorMessage: String?
    @Published var preferredColorScheme: ColorScheme?

    weak var webView: WKWebView?

    func reload() {
        errorMessage = nil
        if let webView = webView {
            if webView.url == nil || webView.url?.host != AppConfig.allowedHost {
                webView.load(URLRequest(url: AppConfig.appURL))
            } else {
                webView.reload()
            }
        }
    }
}

/// Prevents WKUserContentController from creating a strong retain cycle with Coordinator.
private final class WeakScriptMessageHandler: NSObject, WKScriptMessageHandler {
    weak var delegate: WKScriptMessageHandler?

    init(_ delegate: WKScriptMessageHandler) {
        self.delegate = delegate
    }

    func userContentController(_ userContentController: WKUserContentController, didReceive message: WKScriptMessage) {
        delegate?.userContentController(userContentController, didReceive: message)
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
        // Paired with WKAppBoundDomains in Info.plist to unlock offline Service Worker support
        config.limitsNavigationsToAppBoundDomains = true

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
            },
            setTheme: function(theme) {
                try {
                    window.webkit.messageHandlers.\(AppConfig.bridgeName).postMessage({
                        action: "theme",
                        theme: theme || "auto"
                    });
                } catch (e) {}
            },
            shareFile: function(filename, content, mimeType) {
                try {
                    window.webkit.messageHandlers.\(AppConfig.bridgeName).postMessage({
                        action: "shareFile",
                        filename: filename || "nutrilens-export.json",
                        content: content || "",
                        mimeType: mimeType || "application/json"
                    });
                    return true;
                } catch (e) {
                    return false;
                }
            },
            notifyAppReady: function() {
                try {
                    window.webkit.messageHandlers.\(AppConfig.bridgeName).postMessage({
                        action: "appReady"
                    });
                } catch (e) {}
            }
        };
        (function() {
            var lockViewport = function() {
                var meta = document.querySelector('meta[name="viewport"]');
                var content = "width=device-width, initial-scale=1.0, maximum-scale=1.0, minimum-scale=1.0, user-scalable=no, viewport-fit=cover";
                if (meta) {
                    if (meta.getAttribute("content") !== content) {
                        meta.setAttribute("content", content);
                    }
                } else if (document.head) {
                    meta = document.createElement("meta");
                    meta.name = "viewport";
                    meta.content = content;
                    document.head.appendChild(meta);
                }
            };
            lockViewport();
            document.addEventListener("DOMContentLoaded", lockViewport);
            document.addEventListener("gesturestart", function(e) { e.preventDefault(); }, { passive: false });
            document.addEventListener("gesturechange", function(e) { e.preventDefault(); }, { passive: false });
            document.addEventListener("gestureend", function(e) { e.preventDefault(); }, { passive: false });
        })();
        """
        let userScript = WKUserScript(
            source: bridgeScript,
            injectionTime: .atDocumentStart,
            forMainFrameOnly: false
        )
        config.userContentController.addUserScript(userScript)
        config.userContentController.add(
            WeakScriptMessageHandler(context.coordinator),
            name: AppConfig.bridgeName
        )

        let webView = WKWebView(frame: .zero, configuration: config)
        webView.navigationDelegate = context.coordinator
        webView.uiDelegate = context.coordinator
        // Disabled so native edge-back swipe never conflicts with horizontal tab / row swipes
        webView.allowsBackForwardNavigationGestures = false
        webView.isOpaque = false
        let launchBg = UIColor(named: "LaunchBackground") ?? AppConfig.lightBgColor
        webView.backgroundColor = launchBg
        webView.scrollView.backgroundColor = launchBg
        webView.scrollView.contentInsetAdjustmentBehavior = .never
        webView.scrollView.bounces = false
        webView.scrollView.bouncesZoom = false
        webView.scrollView.minimumZoomScale = 1.0
        webView.scrollView.maximumZoomScale = 1.0
        webView.scrollView.pinchGestureRecognizer?.isEnabled = false
        webView.scrollView.delegate = context.coordinator

        state.webView = webView
        webView.load(URLRequest(url: AppConfig.appURL))
        return webView
    }

    func updateUIView(_ uiView: WKWebView, context: Context) {}

    static func dismantleUIView(_ uiView: WKWebView, coordinator: Coordinator) {
        uiView.configuration.userContentController.removeScriptMessageHandler(forName: AppConfig.bridgeName)
        uiView.navigationDelegate = nil
        uiView.uiDelegate = nil
        uiView.scrollView.delegate = nil
    }

    final class Coordinator: NSObject, WKNavigationDelegate, WKUIDelegate, WKScriptMessageHandler, WKDownloadDelegate, UIScrollViewDelegate {
        private let state: WebViewState
        private var activeDownloadURL: URL?

        private static let shortcutQueryValueAllowed: CharacterSet = {
            var set = CharacterSet.urlQueryAllowed
            set.remove(charactersIn: "&=+?#;")
            return set
        }()

        init(state: WebViewState) {
            self.state = state
        }

        // MARK: - Scroll View (Disable Zoom)

        func viewForZooming(in scrollView: UIScrollView) -> UIView? {
            return nil
        }

        func scrollViewWillBeginZooming(_ scrollView: UIScrollView, with view: UIView?) {
            scrollView.pinchGestureRecognizer?.isEnabled = false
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
            if url.scheme?.lowercased() == "shortcuts" {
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

        /// Automatically recover if iOS reclaims the WebContent process after prolonged backgrounding.
        func webViewWebContentProcessDidTerminate(_ webView: WKWebView) {
            DispatchQueue.main.async {
                self.state.hasLoadedFirstPage = false
                self.state.errorMessage = nil
                if webView.url == nil || webView.url?.host != AppConfig.allowedHost {
                    webView.load(URLRequest(url: AppConfig.appURL))
                } else {
                    webView.reload()
                }
            }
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

        // MARK: - File Downloads (Fallback JSON Backup Export)

        func download(
            _ download: WKDownload,
            decideDestinationUsing response: URLResponse,
            suggestedFilename: String,
            completionHandler: @escaping (URL?) -> Void
        ) {
            let safeName = sanitizeFilename(suggestedFilename)
            let destURL = FileManager.default.temporaryDirectory.appendingPathComponent(safeName)
            try? FileManager.default.removeItem(at: destURL)
            activeDownloadURL = destURL
            completionHandler(destURL)
        }

        func downloadDidFinish(_ download: WKDownload) {
            guard let fileURL = activeDownloadURL else { return }
            activeDownloadURL = nil
            presentShareSheet(for: fileURL, cleanupDirectory: nil)
        }

        func download(_ download: WKDownload, didFailWithError error: Error, resumeData: Data?) {
            if let fileURL = activeDownloadURL {
                try? FileManager.default.removeItem(at: fileURL)
                activeDownloadURL = nil
            }
        }

        // MARK: - Native Bridge (Haptics, Theme, Share, Shortcuts)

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
                guard let rawName = body["name"] as? String else { return }
                let name = rawName.trimmingCharacters(in: .whitespacesAndNewlines)
                guard !name.isEmpty, let encodedName = encodeShortcutParam(name) else {
                    return
                }
                var urlString = "shortcuts://run-shortcut?name=\(encodedName)"
                if let input = body["input"] as? String, !input.isEmpty,
                   let encodedInput = encodeShortcutParam(input) {
                    urlString += "&input=text&text=\(encodedInput)"
                }
                if let url = URL(string: urlString) {
                    DispatchQueue.main.async {
                        UIApplication.shared.open(url)
                    }
                }

            case "theme":
                let theme = (body["theme"] as? String) ?? "auto"
                DispatchQueue.main.async {
                    switch theme {
                    case "dark":
                        self.state.preferredColorScheme = .dark
                        self.state.webView?.overrideUserInterfaceStyle = .dark
                        self.state.webView?.backgroundColor = AppConfig.darkBgColor
                        self.state.webView?.scrollView.backgroundColor = AppConfig.darkBgColor
                    case "light":
                        self.state.preferredColorScheme = .light
                        self.state.webView?.overrideUserInterfaceStyle = .light
                        self.state.webView?.backgroundColor = AppConfig.lightBgColor
                        self.state.webView?.scrollView.backgroundColor = AppConfig.lightBgColor
                    default:
                        self.state.preferredColorScheme = nil
                        self.state.webView?.overrideUserInterfaceStyle = .unspecified
                        let fallback = UIColor(named: "LaunchBackground") ?? AppConfig.lightBgColor
                        self.state.webView?.backgroundColor = fallback
                        self.state.webView?.scrollView.backgroundColor = fallback
                    }
                }

            case "shareFile":
                let rawFilename = (body["filename"] as? String) ?? "nutrilens-export.json"
                let content = (body["content"] as? String) ?? ""
                shareTextFile(filename: rawFilename, content: content)

            case "appReady":
                DispatchQueue.main.async {
                    self.state.hasLoadedFirstPage = true
                    self.state.errorMessage = nil
                }

            default:
                break
            }
        }

        private func encodeShortcutParam(_ value: String) -> String? {
            value.addingPercentEncoding(withAllowedCharacters: Self.shortcutQueryValueAllowed)
        }

        private func sanitizeFilename(_ raw: String) -> String {
            let trimmed = raw.trimmingCharacters(in: .whitespacesAndNewlines)
            guard !trimmed.isEmpty else { return "nutrilens-export.json" }
            let normalized = trimmed.replacingOccurrences(of: "\\", with: "/")
            let lastComponent = (normalized as NSString).lastPathComponent
            let cleaned = lastComponent
                .replacingOccurrences(of: "..", with: "")
                .replacingOccurrences(of: ":", with: "-")
                .trimmingCharacters(in: .whitespacesAndNewlines)
            if cleaned.isEmpty || cleaned == "/" || cleaned == "." || cleaned.hasPrefix(".") {
                return "nutrilens-export.json"
            }
            return cleaned
        }

        private func shareTextFile(filename: String, content: String) {
            let safeName = sanitizeFilename(filename)
            let tempDir = FileManager.default.temporaryDirectory
                .appendingPathComponent("nutrilens-share-\(UUID().uuidString)", isDirectory: true)
            let destURL = tempDir.appendingPathComponent(safeName)
            guard let data = content.data(using: .utf8) else { return }
            do {
                try FileManager.default.createDirectory(at: tempDir, withIntermediateDirectories: true)
                try data.write(to: destURL, options: .atomic)
                presentShareSheet(for: destURL, cleanupDirectory: tempDir)
            } catch {
                try? FileManager.default.removeItem(at: tempDir)
            }
        }

        private func presentShareSheet(for fileURL: URL, cleanupDirectory: URL?) {
            DispatchQueue.main.async {
                guard let presenter = self.topViewController() else {
                    try? FileManager.default.removeItem(at: cleanupDirectory ?? fileURL)
                    return
                }
                let activityVC = UIActivityViewController(activityItems: [fileURL], applicationActivities: nil)
                activityVC.completionWithItemsHandler = { _, _, _, _ in
                    try? FileManager.default.removeItem(at: cleanupDirectory ?? fileURL)
                }
                if let popover = activityVC.popoverPresentationController {
                    popover.sourceView = presenter.view
                    popover.sourceRect = CGRect(
                        x: presenter.view.bounds.midX,
                        y: presenter.view.bounds.midY,
                        width: 0,
                        height: 0
                    )
                    popover.permittedArrowDirections = []
                }
                presenter.present(activityVC, animated: true)
            }
        }

        private func triggerHaptic(style: String) {
            DispatchQueue.main.async {
                switch style {
                case "selection":
                    let gen = UISelectionFeedbackGenerator()
                    gen.prepare()
                    gen.selectionChanged()
                case "medium":
                    let gen = UIImpactFeedbackGenerator(style: .medium)
                    gen.prepare()
                    gen.impactOccurred()
                case "heavy":
                    let gen = UIImpactFeedbackGenerator(style: .heavy)
                    gen.prepare()
                    gen.impactOccurred()
                case "success":
                    let gen = UINotificationFeedbackGenerator()
                    gen.prepare()
                    gen.notificationOccurred(.success)
                case "warning":
                    let gen = UINotificationFeedbackGenerator()
                    gen.prepare()
                    gen.notificationOccurred(.warning)
                case "error":
                    let gen = UINotificationFeedbackGenerator()
                    gen.prepare()
                    gen.notificationOccurred(.error)
                default:
                    let gen = UIImpactFeedbackGenerator(style: .light)
                    gen.prepare()
                    gen.impactOccurred()
                }
            }
        }

        private func topViewController() -> UIViewController? {
            let scenes = UIApplication.shared.connectedScenes.compactMap { $0 as? UIWindowScene }
            let allWindows = scenes.flatMap { $0.windows }
            let window = allWindows.first { $0.isKeyWindow } ?? allWindows.first
            var top = window?.rootViewController
            while let presented = top?.presentedViewController {
                top = presented
            }
            return top
        }
    }
}
