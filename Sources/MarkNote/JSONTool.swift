import SwiftUI
import WebKit
import AppKit
import UniformTypeIdentifiers

@MainActor final class JSONToolModel: ObservableObject {
    @Published var text = ""
    @Published var fileName = ""
    @Published var notice: String?
    @discardableResult func open(_ url: URL) -> Bool {
        let access = url.startAccessingSecurityScopedResource()
        defer { if access { url.stopAccessingSecurityScopedResource() } }
        do {
            let size = try url.resourceValues(forKeys: [.fileSizeKey]).fileSize ?? 0
            guard size <= 20 * 1024 * 1024 else { notice = "请选择不超过 20 MB 的 JSON 文件"; return false }
            let data = try Data(contentsOf: url)
            guard var value = String(data: data, encoding: .utf8) else { notice = "无法读取，请使用 UTF-8 编码的 JSON 文件"; return false }
            if value.first == "\u{FEFF}" { value.removeFirst() }
            text = value; fileName = url.lastPathComponent
            return true
        } catch { notice = "打开 JSON 失败：\(error.localizedDescription)"; return false }
    }
}

struct JSONToolView: NSViewRepresentable {
    @ObservedObject var model: JSONToolModel
    @ObservedObject private var settings = AppSettings.shared
    func makeCoordinator() -> Coordinator { Coordinator(model: model) }
    func makeNSView(context: Context) -> WKWebView {
        let config = WKWebViewConfiguration()
        settings.inject(into: config)
        config.userContentController.add(context.coordinator, name: "jsonBridge")
        let web = JSONDropWebView(frame: .zero, configuration: config)
        web.setValue(false, forKey: "drawsBackground")
        web.setContentCompressionResistancePriority(.defaultLow, for: .horizontal)
        web.setContentHuggingPriority(.defaultLow, for: .horizontal)
        web.navigationDelegate = context.coordinator
        web.openJSON = { [weak model = model] in _ = model?.open($0) }
        context.coordinator.web = web
        #if SWIFT_PACKAGE
        let bundle = Bundle.module
        #else
        let bundle = Bundle.main
        #endif
        if let resource = bundle.url(forResource: "json-tool", withExtension: "html"), let html = try? String(contentsOf: resource) {
            web.loadHTMLString(html.replacingOccurrences(of: "__JSON_SESSION__", with: context.coordinator.session), baseURL: nil)
        }
        return web
    }
    func updateNSView(_ web: WKWebView, context: Context) { context.coordinator.model = model; context.coordinator.sync() }
    static func dismantleNSView(_ web: WKWebView, coordinator: Coordinator) { web.configuration.userContentController.removeScriptMessageHandler(forName: "jsonBridge") }
    @MainActor final class Coordinator: NSObject, WKScriptMessageHandler, WKNavigationDelegate {
        var model: JSONToolModel
        weak var web: WKWebView?
        let session = UUID().uuidString
        var ready = false
        var lastText: String?
        var lastName: String?
        var lastNotice: String?
        var lastPreferences: String?
        init(model: JSONToolModel) { self.model = model }
        func sync() {
            guard ready else { return }
            let preferences = AppSettings.shared.webJSON
            if lastPreferences != preferences {
                web?.evaluateJavaScript("window.applyAppPreferences(\(preferences))")
                lastPreferences = preferences
            }
            if lastText != model.text || lastName != model.fileName {
                lastText = model.text; lastName = model.fileName
                web?.evaluateJavaScript("window.configureJSON(\(MarkdownEditor.json(model.text)),\(MarkdownEditor.json(model.fileName)))")
            }
            if let notice = model.notice, notice != lastNotice {
                lastNotice = notice
                web?.evaluateJavaScript("window.jsonNotice(\(MarkdownEditor.json(notice)))")
                DispatchQueue.main.async { [weak self] in
                    guard let self, self.model.notice == notice else { return }
                    self.model.notice = nil; self.lastNotice = nil
                }
            }
        }
        nonisolated func userContentController(_ userContentController: WKUserContentController, didReceive message: WKScriptMessage) {
            Task { @MainActor [weak self] in self?.receive(message) }
        }
        func receive(_ message: WKScriptMessage) {
            guard let body = message.body as? [String: Any], body["session"] as? String == session, let type = body["type"] as? String else { return }
            switch type {
            case "ready": ready = true; sync()
            case "change": if let text = body["value"] as? String { lastText = text; model.text = text }
            case "fileName": if let name = body["value"] as? String { lastName = name; model.fileName = name }
            case "copy": if let text = body["value"] as? String { NSPasteboard.general.clearContents(); NSPasteboard.general.setString(text, forType: .string) }
            case "paste":
                if let text = NSPasteboard.general.string(forType: .string) { web?.evaluateJavaScript("window.pasteJSON(\(MarkdownEditor.json(text)))") }
            case "open":
                let panel = NSOpenPanel(); panel.allowedContentTypes = [.json]; panel.allowsMultipleSelection = false; panel.canChooseDirectories = false; panel.prompt = "打开 JSON"
                if panel.runModal() == .OK, let file = panel.url { model.open(file); sync() }
            case "export":
                guard let value = body["value"] as? [String: String], let text = value["text"], let name = value["name"], let ext = value["ext"], ["json", "yaml", "xml", "ts", "java"].contains(ext) else { return }
                let panel = NSSavePanel(); panel.nameFieldStringValue = name; panel.canCreateDirectories = true
                if let type = UTType(filenameExtension: ext) { panel.allowedContentTypes = [type] }
                if panel.runModal() == .OK, let url = panel.url {
                    do { try Data(text.utf8).write(to: url, options: .atomic); model.notice = "结果已导出" }
                    catch { model.notice = "导出失败：\(error.localizedDescription)" }
                    sync()
                }
            default: break
            }
        }
        nonisolated func webView(_ webView: WKWebView, decidePolicyFor navigationAction: WKNavigationAction, decisionHandler: @escaping (WKNavigationActionPolicy) -> Void) {
            decisionHandler(navigationAction.navigationType == .linkActivated ? .cancel : .allow)
        }
    }
}

final class JSONDropWebView: WKWebView {
    var openJSON: ((URL) -> Void)?
    static func jsonURLs(on pasteboard: NSPasteboard) -> [URL] {
        let urls = pasteboard.readObjects(forClasses: [NSURL.self], options: [.urlReadingFileURLsOnly: true]) as? [URL] ?? []
        return urls.filter { $0.pathExtension.lowercased() == "json" }
    }
    private func hasFiles(_ sender: NSDraggingInfo) -> Bool { sender.draggingPasteboard.canReadObject(forClasses: [NSURL.self], options: [.urlReadingFileURLsOnly: true]) }
    override func draggingEntered(_ sender: NSDraggingInfo) -> NSDragOperation { Self.jsonURLs(on: sender.draggingPasteboard).isEmpty ? (hasFiles(sender) ? [] : super.draggingEntered(sender)) : .copy }
    override func draggingUpdated(_ sender: NSDraggingInfo) -> NSDragOperation { Self.jsonURLs(on: sender.draggingPasteboard).isEmpty ? (hasFiles(sender) ? [] : super.draggingUpdated(sender)) : .copy }
    override func prepareForDragOperation(_ sender: NSDraggingInfo) -> Bool { !Self.jsonURLs(on: sender.draggingPasteboard).isEmpty || (!hasFiles(sender) && super.prepareForDragOperation(sender)) }
    override func performDragOperation(_ sender: NSDraggingInfo) -> Bool {
        if let url = Self.jsonURLs(on: sender.draggingPasteboard).first { openJSON?(url); return true }
        return !hasFiles(sender) && super.performDragOperation(sender)
    }
}
