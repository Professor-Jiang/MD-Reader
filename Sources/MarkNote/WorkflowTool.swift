import SwiftUI
import WebKit
import AppKit
import UniformTypeIdentifiers

@MainActor final class WorkflowWorkspace: ObservableObject {
    var draft = ""
    var file: URL?
    var dirty = false
}

struct WorkflowToolView: NSViewRepresentable {
    var onBack: () -> Void
    @ObservedObject var workspace: WorkflowWorkspace
    func makeCoordinator() -> Coordinator { Coordinator(workspace: workspace, onBack: onBack) }
    func makeNSView(context: Context) -> WKWebView {
        let config = WKWebViewConfiguration()
        config.userContentController.add(context.coordinator, name: "flowBridge")
        let web = WKWebView(frame: .zero, configuration: config)
        web.setValue(false, forKey: "drawsBackground")
        context.coordinator.web = web
        #if SWIFT_PACKAGE
        let bundle = Bundle.module
        #else
        let bundle = Bundle.main
        #endif
        if let url = bundle.url(forResource: "flow-tool", withExtension: "html"), let html = try? String(contentsOf: url) {
            web.loadHTMLString(html.replacingOccurrences(of: "__FLOW_SESSION__", with: context.coordinator.session), baseURL: nil)
        }
        return web
    }
    func updateNSView(_ web: WKWebView, context: Context) {}
    static func dismantleNSView(_ web: WKWebView, coordinator: Coordinator) {
        web.configuration.userContentController.removeScriptMessageHandler(forName: "flowBridge")
    }
    @MainActor final class Coordinator: NSObject, WKScriptMessageHandler {
        let session = UUID().uuidString
        weak var web: WKWebView?
        let workspace: WorkflowWorkspace
        let onBack: () -> Void
        init(workspace: WorkflowWorkspace, onBack: @escaping () -> Void) { self.workspace = workspace; self.onBack = onBack }
        var draft: String { get { workspace.draft } set { workspace.draft = newValue } }
        var file: URL? { get { workspace.file } set { workspace.file = newValue } }
        func notice(_ text: String) { web?.evaluateJavaScript("window.flowNotice(\(MarkdownEditor.json(text)))") }
        nonisolated func userContentController(_ controller: WKUserContentController, didReceive message: WKScriptMessage) {
            Task { @MainActor [weak self] in self?.receive(message) }
        }
        func receive(_ message: WKScriptMessage) {
            guard let body = message.body as? [String: Any], body["session"] as? String == session, let type = body["type"] as? String else { return }
            switch type {
            case "back": onBack()
            case "ready": if !draft.isEmpty { configure() }
            case "change": draft = body["value"] as? String ?? ""; workspace.dirty = true; notice("未保存的修改")
            case "new":
                guard confirmDiscard() else { return }
                file = nil; workspace.dirty = false
                draft = "{\"title\":\"未命名工作流\",\"nodes\":[],\"edges\":[]}"
                configure(); notice("新工作流")
            case "open":
                guard confirmDiscard() else { return }
                let panel = NSOpenPanel(); panel.allowedContentTypes = [.json]
                if panel.runModal() == .OK, let url = panel.url {
                    do {
                        let value = try String(contentsOf: url, encoding: .utf8)
                        guard let obj = try JSONSerialization.jsonObject(with: Data(value.utf8)) as? [String: Any], obj["nodes"] is [Any] else { notice("文件不是有效的工作流"); return }
                        draft = value; file = url; workspace.dirty = false; configure(); notice("已打开 · " + url.lastPathComponent)
                    } catch { notice("打开失败：" + error.localizedDescription) }
                }
            case "save" where file != nil:
                guard let url = file, let value = body["value"] as? String else { return }
                do { try Data(value.utf8).write(to: url, options: .atomic); draft = value; workspace.dirty = false; notice("已保存") }
                catch { notice("保存失败：" + error.localizedDescription) }
            case "save", "export":
                let value = body["value"] as? String ?? draft
                let panel = NSSavePanel(); panel.allowedContentTypes = [.json]
                panel.nameFieldStringValue = file?.lastPathComponent ?? "工作流.json"
                if let file { panel.directoryURL = file.deletingLastPathComponent() }
                if panel.runModal() == .OK, let url = panel.url {
                    do { try Data(value.utf8).write(to: url, options: .atomic); draft = value; file = url; workspace.dirty = false; notice("已保存 · " + url.lastPathComponent) }
                    catch { notice("保存失败：" + error.localizedDescription) }
                }
            default: break
            }
        }
        func configure() { web?.evaluateJavaScript("window.configureFlow(\(MarkdownEditor.json(draft)))") }
        func confirmDiscard() -> Bool {
            // Confirm before replacing a working draft.
            guard workspace.dirty else { return true }
            let alert = NSAlert(); alert.useMarkNoteIcon(); alert.messageText = "替换当前工作流？"; alert.informativeText = "请先保存需要保留的修改。"
            alert.addButton(withTitle: "继续"); alert.addButton(withTitle: "取消")
            return alert.runModal() == .alertFirstButtonReturn
        }
    }
}
