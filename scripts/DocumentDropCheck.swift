import AppKit
import Foundation

@main struct DocumentDropCheck {
    @MainActor static func main() async throws {
        let directory = FileManager.default.temporaryDirectory.appendingPathComponent("MarkNote-drop-" + UUID().uuidString)
        let vault = directory.appendingPathComponent("vault")
        let outside = directory.appendingPathComponent("outside")
        for path in [vault, outside] { try FileManager.default.createDirectory(at: path, withIntermediateDirectories: true) }
        let suite = "MarkNote-drop-test-" + UUID().uuidString
        let defaults = UserDefaults(suiteName: suite)!
        defer { defaults.removePersistentDomain(forName: suite); try? FileManager.default.removeItem(at: directory) }
        let model = VaultModel(defaults: defaults, cacheDirectory: directory.appendingPathComponent("cache"))
        let first = vault.appendingPathComponent("first.md"), second = vault.appendingPathComponent("第二篇.MD")
        try "# first".write(to: first, atomically: true, encoding: .utf8)
        try "# second".write(to: second, atomically: true, encoding: .utf8)
        precondition(model.openVault(vault))
        model.open(first); model.changed("unsaved first")
        precondition(model.openDroppedDocument(second))
        let saved = try String(contentsOf: first)
        precondition(saved == "unsaved first" && model.root == vault && model.selected == second && model.content == "# second")
        let unreadable = outside.appendingPathComponent("invalid.md")
        try Data([0xff,0xfe,0xff]).write(to: unreadable)
        precondition(!model.openDroppedDocument(unreadable))
        precondition(model.root == vault && model.selected == second && model.content == "# second")
        precondition(!model.openDroppedDocument(outside.appendingPathComponent("missing.md")))
        precondition(model.root == vault && model.selected == second)
        let external = outside.appendingPathComponent("external.markdown")
        let original = "# external\n\n![image](attachments/picture.png)"
        try original.write(to: external, atomically: true, encoding: .utf8)
        model.changed("saved second")
        precondition(model.openDroppedDocument(external))
        let savedSecond = try String(contentsOf: second), unchanged = try String(contentsOf: external)
        precondition(savedSecond == "saved second" && unchanged == original)
        precondition(model.root?.standardizedFileURL.path == outside.standardizedFileURL.path && model.selected?.standardizedFileURL.path == external.standardizedFileURL.path && model.content == original)
        precondition(SafeStorage.flatten(model.nodes).contains { $0.standardizedFileURL.path == external.standardizedFileURL.path })
        precondition(!model.openDroppedDocument(outside.appendingPathComponent("image.png")))
        precondition(model.selected?.standardizedFileURL.path == external.standardizedFileURL.path)
        model.changed(original + "\n\n自动保存的编辑")
        try await Task.sleep(nanoseconds: 700_000_000)
        let autoSaved = try String(contentsOf: external)
        precondition(autoSaved == original + "\n\n自动保存的编辑")
        let pasteboard = NSPasteboard(name: NSPasteboard.Name("MarkNote-drop-" + UUID().uuidString))
        defer { pasteboard.releaseGlobally() }
        pasteboard.writeObjects([external as NSURL, outside.appendingPathComponent("image.png") as NSURL])
        precondition(DocumentDropWebView.markdownURLs(on: pasteboard) == [external])
        try await Task.sleep(nanoseconds: 150_000_000)
        print("PASS: edits automatically saved to disk, dropped Markdown opens in place, internal drop preserves vault, external drop switches parent, unsaved edits saved, unreadable files preserve note, .markdown appears in tree, image drops excluded from document interception")
    }
}
