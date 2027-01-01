import SwiftUI
import AppKit
import CryptoKit

@MainActor final class VaultModel: ObservableObject {
    @Published var root: URL?
    @Published var nodes: [NoteFile] = []
    @Published private(set) var recentDocuments: [URL] = []
    @Published var selected: URL?
    @Published var content = ""
    @Published var query = ""
    @Published var hits: [SearchHit] = []
    @Published var editing = false
    @Published var status = "准备就绪"
    @Published private(set) var saveStatus = "已保存"
    @Published private(set) var indexStatus = "尚未建立索引"
    @Published var message: String?
    @Published var targetLine = 0
    private let defaults: UserDefaults
    private let cacheDirectory: URL?
    init(defaults: UserDefaults = .standard, cacheDirectory: URL? = nil) {
        self.defaults = defaults; self.cacheDirectory = cacheDirectory
    }
    private var baseline: Data?
    private var dirty = false
    private var saveTask: Task<Void, Never>?
    private var pollTask: Task<Void, Never>?
    private var searchTask: Task<Void, Never>?
    private var fingerprints: [String: Date] = [:]
    private let indexQueue = DispatchQueue(label: "MarkNote.index", qos: .userInitiated)
    private var index: SearchIndex?
    private var accessURL: URL?

    func restore() {
        guard let data = defaults.data(forKey: "vaultBookmark") else { return }
        var stale = false
        do {
            let url = try URL(resolvingBookmarkData: data, options: [.withSecurityScope], bookmarkDataIsStale: &stale)
            openVault(url)
        } catch { message = "无法恢复笔记库，请重新选择文件夹。" }
    }
    func chooseVault() {
        let panel = NSOpenPanel()
        panel.canChooseDirectories = true; panel.canChooseFiles = false; panel.allowsMultipleSelection = false
        panel.prompt = "打开笔记库"
        if panel.runModal() == .OK, let url = panel.url { openVault(url) }
    }
    @discardableResult func openVault(_ url: URL) -> Bool {
        guard save() else { return false }
        guard CardsStore.shared.flush() else { message = "卡片尚未成功保存，请打开灵感卡片重试。"; return false }
        pollTask?.cancel()
        accessURL?.stopAccessingSecurityScopedResource()
        _ = url.startAccessingSecurityScopedResource(); accessURL = url
        do {
            try FileManager.default.createDirectory(at: url.appendingPathComponent("attachments"), withIntermediateDirectories: true)
            if let bookmark = try? url.bookmarkData(options: [.withSecurityScope], includingResourceValuesForKeys: nil, relativeTo: nil) { defaults.set(bookmark, forKey: "vaultBookmark") }
            root = url; saveStatus = "已保存"; loadRecentDocuments(); selected = nil; content = ""; baseline = nil; dirty = false; query = ""; hits = []
            let cache = try cacheDirectory ?? FileManager.default.url(for: .applicationSupportDirectory, in: .userDomainMask, appropriateFor: nil, create: true).appendingPathComponent("MarkNote", isDirectory: true)
            try FileManager.default.createDirectory(at: cache, withIntermediateDirectories: true)
            // Separate derived indexes by vault path; no index data is written into the vault.
            let key = SHA256.hash(data: Data(url.path.utf8)).map { String(format: "%02x", $0) }.joined()
            index = try SearchIndex(url: cache.appendingPathComponent(key + ".sqlite"))
            refresh(rebuild: true)
            pollTask = Task { [weak self] in
                while !Task.isCancelled {
                    try? await Task.sleep(nanoseconds: 900_000_000)
                    guard !Task.isCancelled else { break }
                    self?.refresh(rebuild: false)
                }
            }
            return true
        } catch { message = error.localizedDescription; return false }
    }
    func refresh(rebuild: Bool) {
        guard let root else { return }
        let tree = SafeStorage.tree(root)
        let files = SafeStorage.flatten(tree)
        let stamps = Dictionary(uniqueKeysWithValues: files.map { ($0.path, (try? $0.resourceValues(forKeys: [.contentModificationDateKey]).contentModificationDate) ?? .distantPast) })
        guard rebuild || stamps != fingerprints else { return }
        let previous = fingerprints
        nodes = tree; fingerprints = stamps
        loadRecentDocuments()
        if let selected {
            let disk = try? Data(contentsOf: selected)
            if disk != baseline {
                if dirty { _ = save() }
                else if let disk, let text = String(data: disk, encoding: .utf8) { content = text; baseline = disk; status = "已载入外部修改"; saveStatus = "已保存" }
                else { self.selected = nil; content = ""; baseline = nil; status = "文件已在外部移除" }
            }
        }
        if rebuild { rebuildIndex(files: files, root: root) }
        else if let index {
            let changed = files.filter { previous[$0.path] != stamps[$0.path] }
            let removed = previous.keys.filter { stamps[$0] == nil }
            indexQueue.async { [weak self] in
                for path in removed { index.remove(path: String(path.dropFirst(root.path.count + 1))) }
                for file in changed {
                    if let body = try? String(contentsOf: file, encoding: .utf8) { index.update(file: file, body: body, root: root) }
                }
                Task { @MainActor [weak self] in self?.search() }
            }
        }
    }
    func rebuildIndex(files: [URL]? = nil, root: URL? = nil) {
        guard let root = root ?? self.root, let index else { return }
        let files = files ?? SafeStorage.flatten(nodes)
        status = "正在建立索引…"; indexStatus = "正在建立索引…"
        indexQueue.async { [weak self] in
            index.rebuild(files, root: root)
            Task { @MainActor [weak self] in self?.status = "索引就绪 · \(files.count) 篇笔记"; self?.indexStatus = "索引就绪 · \(files.count) 篇笔记"; self?.search() }
        }
    }
    func open(_ url: URL, line: Int = 0) {
        guard save() else { return }
        var isDirectory: ObjCBool = false
        guard FileManager.default.fileExists(atPath: url.path, isDirectory: &isDirectory), !isDirectory.boolValue else {
            refresh(rebuild: false)
            return
        }
        do {
            let data = try Data(contentsOf: url)
            guard let text = String(data: data, encoding: .utf8) else { throw CocoaError(.fileReadInapplicableStringEncoding) }
            selected = url; saveStatus = "已保存"; baseline = data; content = text; dirty = false; editing = true; targetLine = line
            rememberDocument(url)
            NotificationCenter.default.post(name: Notification.Name("didOpenNote"), object: self)
        } catch { message = error.localizedDescription }
    }
    func showWorkspace() {
        guard save() else { return }
        selected = nil; content = ""; baseline = nil; dirty = false; editing = false; targetLine = 0
    }
    private func loadRecentDocuments() {
        guard let root else { recentDocuments = []; return }
        let all = defaults.dictionary(forKey: "recentDocumentsByVault") as? [String: [String]] ?? [:]
        recentDocuments = (all[root.standardizedFileURL.path] ?? []).compactMap { relative in
            let url = root.appendingPathComponent(relative).standardizedFileURL
            guard url.path.hasPrefix(root.standardizedFileURL.path + "/"),
                  ["md", "markdown"].contains(url.pathExtension.lowercased()),
                  (try? url.resourceValues(forKeys: [.isRegularFileKey]).isRegularFile) == true else { return nil }
            return url
        }
    }
    private func rememberDocument(_ url: URL) {
        guard let root else { return }
        let base = root.standardizedFileURL.path, file = url.standardizedFileURL
        guard file.path.hasPrefix(base + "/") else { return }
        recentDocuments.removeAll { $0.standardizedFileURL == file }
        recentDocuments.insert(file, at: 0)
        recentDocuments = Array(recentDocuments.prefix(8))
        var all = defaults.dictionary(forKey: "recentDocumentsByVault") as? [String: [String]] ?? [:]
        all[base] = recentDocuments.map { String($0.path.dropFirst(base.count + 1)) }
        defaults.set(all, forKey: "recentDocumentsByVault")
    }
    @discardableResult func openDroppedDocument(_ url: URL) -> Bool {
        guard url.isFileURL, MarkdownDocumentDropDelegate.isMarkdown(url) else {
            message = "请拖入 Markdown 文档（.md 或 .markdown）。"; return false
        }
        let file = url.standardizedFileURL.resolvingSymlinksInPath()
        let scoped = url.startAccessingSecurityScopedResource()
        defer { if scoped { url.stopAccessingSecurityScopedResource() } }
        do {
            // Validate before switching libraries, so an unreadable drop leaves the current note intact.
            let data = try Data(contentsOf: file)
            guard String(data: data, encoding: .utf8) != nil else { throw CocoaError(.fileReadInapplicableStringEncoding) }
            guard save() else { return false }
            let resolvedRoot = root?.standardizedFileURL.resolvingSymlinksInPath()
            if resolvedRoot == nil || !file.path.hasPrefix(resolvedRoot!.path + "/") {
                guard openVault(file.deletingLastPathComponent()) else { return false }
            }
            open(file)
            return selected == file
        } catch { message = "无法打开拖入的文档：\(error.localizedDescription)"; return false }
    }
    func changed(_ text: String) {
        guard text != content else { return }
        content = text; dirty = true; status = "保存中…"; saveStatus = "保存中…"; saveTask?.cancel()
        saveTask = Task { [weak self] in
            try? await Task.sleep(nanoseconds: 450_000_000)
            guard !Task.isCancelled else { return }
            _ = self?.save()
        }
    }
    @discardableResult func save() -> Bool {
        saveTask?.cancel()
        guard dirty, let selected else { return true }
        do {
            if let conflict = try SafeStorage.write(content, to: selected, expected: baseline) {
                message = "检测到外部修改。你的编辑已保存在 \(conflict.lastPathComponent)，原文件保持外部版本。"
                self.selected = conflict
            }
            baseline = Data(content.utf8); dirty = false; status = "已保存"; saveStatus = "已保存"
            if let root, let index, let file = self.selected {
                let body = content
                indexQueue.async { index.update(file: file, body: body, root: root) }
            }
            return true
        } catch { message = "保存失败，编辑仍保留在窗口中：\(error.localizedDescription)"; status = "保存失败"; saveStatus = "保存失败"; return false }
    }
    func search() {
        searchTask?.cancel()
        let query = self.query
        guard !query.isEmpty, let index else { hits = []; return }
        searchTask = Task { [weak self] in
            try? await Task.sleep(nanoseconds: 80_000_000)
            guard !Task.isCancelled else { return }
            guard let self else { return }
            self.indexQueue.async { [weak self] in
                let results = index.search(query)
                Task { @MainActor [weak self] in if self?.query == query { self?.hits = results } }
            }
        }
    }
    func create(folder: Bool, parent: URL? = nil) {
        guard let root else { return }
        let panel = NSAlert(); panel.useMarkNoteIcon(); panel.messageText = folder ? "新建文件夹" : "新建笔记"
        let field = NSTextField(string: folder ? "新文件夹" : "未命名笔记"); field.frame = NSRect(x: 0, y: 0, width: 280, height: 24)
        panel.accessoryView = field; panel.addButton(withTitle: "创建"); panel.addButton(withTitle: "取消")
        guard panel.runModal() == .alertFirstButtonReturn, validName(field.stringValue) else { return }
        let target = SafeStorage.uniqueURL(in: parent ?? root, stem: field.stringValue, ext: folder ? "" : "md")
        do {
            if folder { try FileManager.default.createDirectory(at: target, withIntermediateDirectories: false) }
            else { try Data("# \(field.stringValue)\n\n".utf8).write(to: target, options: .atomic) }
            refresh(rebuild: false)
            if !folder { open(target); editing = true }
        } catch { message = error.localizedDescription }
    }
    private func validName(_ name: String) -> Bool { !name.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty && !name.contains("/") && name != "." && name != ".." }
    func rename(_ node: NoteFile) {
        let alert = NSAlert(); alert.useMarkNoteIcon(); alert.messageText = "重命名"
        let field = NSTextField(string: node.url.lastPathComponent); field.frame = NSRect(x: 0, y: 0, width: 280, height: 24)
        alert.accessoryView = field; alert.addButton(withTitle: "重命名"); alert.addButton(withTitle: "取消")
        guard alert.runModal() == .alertFirstButtonReturn, validName(field.stringValue) else { return }
        move(node, to: node.url.deletingLastPathComponent().appendingPathComponent(field.stringValue))
    }
    func move(_ node: NoteFile, to target: URL) {
        guard save() else { return }
        do {
            try FileManager.default.moveItem(at: node.url, to: target)
            if let current = selected, current.path == node.url.path || current.path.hasPrefix(node.url.path + "/") {
                selected = URL(fileURLWithPath: target.path + String(current.path.dropFirst(node.url.path.count)))
            }
            refresh(rebuild: false)
        } catch { message = error.localizedDescription }
    }
    func moveDialog(_ node: NoteFile) {
        let panel = NSOpenPanel(); panel.canChooseDirectories = true; panel.canChooseFiles = false; panel.directoryURL = root; panel.prompt = "移动到此文件夹"
        guard panel.runModal() == .OK, let destination = panel.url, let root,
              destination.standardizedFileURL.path == root.standardizedFileURL.path || destination.standardizedFileURL.path.hasPrefix(root.standardizedFileURL.path + "/") else { return }
        move(node, to: destination.appendingPathComponent(node.url.lastPathComponent))
    }
    func trash(_ node: NoteFile) {
        guard save() else { return }
        let alert = NSAlert(); alert.useMarkNoteIcon(); alert.messageText = "将“\(node.url.lastPathComponent)”移到废纸篓？"; alert.informativeText = "可从系统废纸篓恢复。"; alert.addButton(withTitle: "移到废纸篓"); alert.addButton(withTitle: "取消")
        guard alert.runModal() == .alertFirstButtonReturn else { return }
        do { try FileManager.default.trashItem(at: node.url, resultingItemURL: nil); refresh(rebuild: false) }
        catch { message = error.localizedDescription }
    }
    func storeImage(_ data: Data, ext: String) -> String? {
        guard let root, let selected else { return nil }
        let file = root.appendingPathComponent("attachments/\(UUID().uuidString).\(ext)")
        do {
            try data.write(to: file, options: .atomic)
            let base = selected.deletingLastPathComponent().pathComponents
            let dest = file.pathComponents
            var common = 0
            while common < min(base.count, dest.count) && base[common] == dest[common] { common += 1 }
            return (Array(repeating: "..", count: base.count - common) + dest.dropFirst(common)).joined(separator: "/")
        } catch { message = error.localizedDescription; return nil }
    }
}
