import SwiftUI
import WebKit
import UniformTypeIdentifiers

struct Heading: Identifiable { var id: Int { line }; let line: Int; let title: String; let level: Int }
extension Notification.Name { static let editorCommand = Notification.Name("editorCommand") }
struct MarkdownEditor: NSViewRepresentable {
    @ObservedObject var model: VaultModel
    @ObservedObject private var settings = AppSettings.shared
    @Binding var headings: [Heading]
    var openJSON: ((URL) -> Void)? = nil
    var focusMode = false
    var activeHeading: ((Int) -> Void)? = nil
    private var resourceBundle: Bundle {
        #if SWIFT_PACKAGE
        return Bundle.module
        #else
        return Bundle.main
        #endif
    }
    func makeCoordinator() -> Coordinator { Coordinator(self) }
    func makeNSView(context: Context) -> WKWebView {
        let config = WKWebViewConfiguration()
        settings.inject(into: config)
        config.userContentController.add(context.coordinator, name: "bridge")
        config.setURLSchemeHandler(context.coordinator, forURLScheme: "marknote")
        let web = DocumentDropWebView(frame: .zero, configuration: config)
        web.openDocument = { [weak model = model] url in model?.openDroppedDocument(url) ?? false }
        web.setContentCompressionResistancePriority(.defaultLow, for: .horizontal)
        web.setContentHuggingPriority(.defaultLow, for: .horizontal)
        web.openJSON = { [weak coordinator = context.coordinator] url in coordinator?.parent.openJSON?(url) }
        web.navigationDelegate = context.coordinator
        web.setValue(false, forKey: "drawsBackground")
        context.coordinator.web = web
        context.coordinator.observer = NotificationCenter.default.addObserver(forName: .editorCommand, object: nil, queue: .main) { [weak web] notification in
            guard let command = notification.object as? String else { return }
            web?.evaluateJavaScript("window.command(\(Self.json(command)))")
        }
        load(web, coordinator: context.coordinator)
        return web
    }
    func load(_ web: WKWebView, coordinator: Coordinator) {
        coordinator.ready = false; coordinator.loadedURL = model.selected; coordinator.session = UUID().uuidString; coordinator.lastNativeContent = nil; coordinator.lastCodeTheme = nil; coordinator.lastPreferences = nil; coordinator.lastFocusMode = nil
        guard let resource = resourceBundle.url(forResource: "editor", withExtension: "html"), let html = try? String(contentsOf: resource) else { return }
        guard let root = model.root, let selected = model.selected else { return }
        let relative = String(selected.deletingLastPathComponent().path.dropFirst(root.path.count)) + "/"
        var components = URLComponents()
        components.scheme = "marknote"; components.host = "vault"; components.path = relative
        web.loadHTMLString(html.replacingOccurrences(of: "__SESSION__", with: coordinator.session), baseURL: components.url)

    }
    func updateNSView(_ web: WKWebView, context: Context) {
        context.coordinator.parent = self
        if context.coordinator.loadedURL != model.selected { load(web, coordinator: context.coordinator) }
        context.coordinator.sync()
    }
    static func json(_ value: String) -> String { String(data: try! JSONSerialization.data(withJSONObject: [value]), encoding: .utf8)!.dropFirst().dropLast().description }
    @MainActor class Coordinator: NSObject, WKScriptMessageHandler, WKNavigationDelegate, WKURLSchemeHandler {
        var parent: MarkdownEditor; weak var web: WKWebView?; var ready = false; var loadedURL: URL?; var observer: NSObjectProtocol?; var lastLine = 0; var session = ""; var lastNativeContent: String?; var lastCodeTheme: String?; var lastPreferences: String?; var lastFocusMode: Bool?
        init(_ parent: MarkdownEditor) { self.parent = parent }
        deinit { if let observer { NotificationCenter.default.removeObserver(observer) } }
        func sync() {
            guard ready else { return }
            if lastFocusMode != parent.focusMode {
                web?.evaluateJavaScript("window.setFocusMode(\(parent.focusMode ? "true" : "false"))")
                lastFocusMode = parent.focusMode
            }
            let preferences = AppSettings.shared.webJSON
            if lastPreferences != preferences {
                web?.evaluateJavaScript("window.applyAppPreferences(\(preferences))")
                lastPreferences = preferences
            }
            let theme = AppSettings.shared.codeBackground.rawValue
            if lastCodeTheme != theme {
                web?.evaluateJavaScript("window.setCodeTheme(\(MarkdownEditor.json(theme)))")
                lastCodeTheme = theme
            }
            let m = parent.model
            let line = m.targetLine == lastLine ? 0 : m.targetLine
            lastLine = m.targetLine
            let text = lastNativeContent == m.content ? "null" : MarkdownEditor.json(m.content)
            lastNativeContent = m.content
            web?.evaluateJavaScript("window.configure(\(text),\(m.editing ? "true" : "false"),\(line))")
        }
        nonisolated func userContentController(_ userContentController: WKUserContentController, didReceive message: WKScriptMessage) {
            Task { @MainActor [weak self] in self?.receive(message) }
        }
        func receive(_ message: WKScriptMessage) {
            guard let body = message.body as? [String: Any], let type = body["type"] as? String, body["session"] as? String == session else { return }
            switch type {
            case "ready": ready = true; lastLine = 0; sync()
            case "change": if let text = body["value"] as? String { lastNativeContent = text; parent.model.changed(text) }
            case "editing": if let edit = body["value"] as? Bool { parent.model.editing = edit }
            case "activeHeading": if let line = body["value"] as? Int { parent.activeHeading?(line) }
            case "toc": if let values = body["value"] as? [[String: Any]] { parent.headings = values.compactMap { value in guard let line = value["line"] as? Int, let title = value["title"] as? String, let level = value["level"] as? Int else { return nil }; return Heading(line: line, title: title, level: level) } }
            case "pickImage":
                if let requestID = body["value"] as? String { pickImage(requestID: requestID) }
            case "openLink":
                if let link = body["value"] as? String, let selected = parent.model.selected, let url = URL(string: link, relativeTo: selected)?.absoluteURL {
                    if ["https", "http", "mailto"].contains(url.scheme ?? "") { NSWorkspace.shared.open(url) }
                    else if url.isFileURL, MarkdownDocumentDropDelegate.isMarkdown(url), let root = parent.model.root {
                        let file = url.standardizedFileURL.resolvingSymlinksInPath()
                        if file.path.hasPrefix(root.resolvingSymlinksInPath().path + "/") { parent.model.open(file) }
                    }
                }
            case "codeTheme":
                if let mode = body["value"] as? String, ["light", "dark"].contains(mode) {
                    AppSettings.shared.codeBackground = AppearanceMode(rawValue: mode) ?? .system; lastCodeTheme = mode
                }
            case "copy":
                if let text = body["value"] as? String { NSPasteboard.general.clearContents(); NSPasteboard.general.setString(text, forType: .string) }
            case "image":
                if let value = body["value"] as? [String: String], let encoded = value["data"], let data = Data(base64Encoded: encoded), let path = parent.model.storeImage(data, ext: value["ext"] ?? "png") { web?.evaluateJavaScript("window.insertImage(\(MarkdownEditor.json(path)),\(MarkdownEditor.json(value["requestID"] ?? "")))") }
            default: break
            }
        }
        func pickImage(requestID: String) {
            let originalSession = session
            let panel = NSOpenPanel()
            panel.allowedContentTypes = [.png, .jpeg, .gif, .webP, .tiff, .svg]
            panel.canChooseFiles = true; panel.canChooseDirectories = false; panel.allowsMultipleSelection = false
            panel.prompt = "插入图片"
            guard panel.runModal() == .OK, let file = panel.url, session == originalSession else {
                web?.evaluateJavaScript("window.imageCancelled(\(MarkdownEditor.json(requestID)))")
                return
            }
            do {
                let size = try file.resourceValues(forKeys: [.fileSizeKey]).fileSize ?? 0
                guard size <= 30 * 1024 * 1024 else { parent.model.message = "请选择小于 30MB 的图片。"; return }
                let data = try Data(contentsOf: file)
                guard let path = parent.model.storeImage(data, ext: file.pathExtension.lowercased()) else { return }
                web?.evaluateJavaScript("window.insertImage(\(MarkdownEditor.json(path)),\(MarkdownEditor.json(requestID)))")
            } catch { parent.model.message = "无法插入图片：\(error.localizedDescription)" }
        }
        nonisolated func webView(_ webView: WKWebView, start urlSchemeTask: WKURLSchemeTask) {
            Task { @MainActor [weak self] in self?.serve(urlSchemeTask) }
        }
        func serve(_ urlSchemeTask: WKURLSchemeTask) {
            guard let root = parent.model.root, let url = urlSchemeTask.request.url else { return }
            let file = root.appendingPathComponent(String(url.path.dropFirst())).standardizedFileURL.resolvingSymlinksInPath()
            let resolvedRoot = root.resolvingSymlinksInPath()
            guard file.path.hasPrefix(resolvedRoot.path + "/"), let data = try? Data(contentsOf: file) else {
                urlSchemeTask.didFailWithError(CocoaError(.fileReadNoPermission)); return
            }
            let types = ["png": "image/png", "jpg": "image/jpeg", "jpeg": "image/jpeg", "gif": "image/gif", "webp": "image/webp", "svg": "image/svg+xml"]
            urlSchemeTask.didReceive(URLResponse(url: url, mimeType: types[file.pathExtension.lowercased()] ?? "application/octet-stream", expectedContentLength: data.count, textEncodingName: nil))
            urlSchemeTask.didReceive(data); urlSchemeTask.didFinish()
        }
        nonisolated func webView(_ webView: WKWebView, stop urlSchemeTask: WKURLSchemeTask) {}
        nonisolated func webView(_ webView: WKWebView, decidePolicyFor navigationAction: WKNavigationAction, decisionHandler: @escaping (WKNavigationActionPolicy) -> Void) {
            Task { @MainActor [weak self] in
                guard let self else { decisionHandler(.cancel); return }
                self.navigate(navigationAction, decisionHandler: decisionHandler)
            }
        }
        func navigate(_ navigationAction: WKNavigationAction, decisionHandler: @escaping (WKNavigationActionPolicy) -> Void) {
            if navigationAction.navigationType == .linkActivated, let url = navigationAction.request.url {
                if ["https", "http", "mailto"].contains(url.scheme ?? "") { NSWorkspace.shared.open(url) }
                else if url.scheme == "marknote", MarkdownDocumentDropDelegate.isMarkdown(url), let root = parent.model.root {
                    let file = root.appendingPathComponent(String(url.path.dropFirst())).standardizedFileURL.resolvingSymlinksInPath()
                    if file.path.hasPrefix(root.resolvingSymlinksInPath().path + "/") { parent.model.open(file) }
                }
                decisionHandler(.cancel)
            } else { decisionHandler(.allow) }
        }
    }
}
