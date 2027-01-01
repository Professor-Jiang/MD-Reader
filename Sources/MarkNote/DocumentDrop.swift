import SwiftUI
import AppKit
import WebKit
import UniformTypeIdentifiers

struct MarkdownDocumentDropDelegate: DropDelegate {
    let model: VaultModel
    var openJSON: ((URL) -> Void)? = nil
    static func isMarkdown(_ url: URL) -> Bool { ["md", "markdown"].contains(url.pathExtension.lowercased()) }
    func validateDrop(info: DropInfo) -> Bool { info.hasItemsConforming(to: [UTType.fileURL.identifier]) }
    func dropUpdated(info: DropInfo) -> DropProposal? { DropProposal(operation: .copy) }
    func performDrop(info: DropInfo) -> Bool {
        let providers = info.itemProviders(for: [UTType.fileURL.identifier])
        guard !providers.isEmpty else { return false }
        var results: [Int: URL] = [:]
        var remaining = providers.count
        for (index, provider) in providers.enumerated() {
            provider.loadItem(forTypeIdentifier: UTType.fileURL.identifier, options: nil) { item, _ in
                let url: URL?
                if let value = item as? URL { url = value }
                else if let data = item as? Data { url = URL(dataRepresentation: data, relativeTo: nil) }
                else { url = nil }
                DispatchQueue.main.async {
                    if let url { results[index] = url }
                    remaining -= 1
                    if remaining == 0 {
                        if let document = results.sorted(by: { $0.key < $1.key }).map(\.value).first(where: { Self.isMarkdown($0) || (openJSON != nil && $0.pathExtension.lowercased() == "json") }) {
                            if document.pathExtension.lowercased() == "json" { openJSON?(document) } else { model.openDroppedDocument(document) }
                        } else { model.message = "请拖入 Markdown 或 JSON 文档。" }
                    }
                }
            }
        }
        return true
    }
}

// WKWebView normally inserts a dropped file into contenteditable. Intercept only
// Markdown documents; retain WebKit's existing image and internal block dragging.
final class DocumentDropWebView: WKWebView {
    var openDocument: ((URL) -> Bool)?
    var openJSON: ((URL) -> Void)?
    static func documentURLs(on pasteboard: NSPasteboard, includeJSON: Bool) -> [URL] {
        let objects = pasteboard.readObjects(forClasses: [NSURL.self], options: [.urlReadingFileURLsOnly: true]) as? [URL] ?? []
        return objects.filter { MarkdownDocumentDropDelegate.isMarkdown($0) || (includeJSON && $0.pathExtension.lowercased() == "json") }
    }
    static func markdownURLs(on pasteboard: NSPasteboard) -> [URL] { documentURLs(on: pasteboard, includeJSON: false) }
    private func document(_ sender: NSDraggingInfo) -> URL? { Self.documentURLs(on: sender.draggingPasteboard, includeJSON: openJSON != nil).first }
    override func draggingEntered(_ sender: NSDraggingInfo) -> NSDragOperation {
        if document(sender) != nil { return .copy }
        return super.draggingEntered(sender)
    }
    override func draggingUpdated(_ sender: NSDraggingInfo) -> NSDragOperation {
        if document(sender) != nil { return .copy }
        return super.draggingUpdated(sender)
    }
    override func prepareForDragOperation(_ sender: NSDraggingInfo) -> Bool {
        if document(sender) != nil { return true }
        return super.prepareForDragOperation(sender)
    }
    override func performDragOperation(_ sender: NSDraggingInfo) -> Bool {
        if let file = document(sender) {
            if file.pathExtension.lowercased() == "json" { openJSON?(file) }
            else { _ = openDocument?(file) }
            return true
        }
        return super.performDragOperation(sender)
    }
}
