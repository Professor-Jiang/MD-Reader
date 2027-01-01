import Foundation
import SwiftUI

enum CardColor: String, CaseIterable, Identifiable {
    case neutral, lavender, mint, peach
    var id: String { rawValue }
    var title: String { switch self { case .neutral: return "默认"; case .lavender: return "淡紫"; case .mint: return "薄荷"; case .peach: return "暖杏" } }
    var tint: Color { switch self { case .neutral: return .secondary; case .lavender: return .indigo; case .mint: return .green; case .peach: return .orange } }
}
struct NoteCard: Identifiable, Equatable {
    var url: URL
    var body: String
    var pinned = false
    var color: CardColor = .neutral
    var archived = false
    var sourceURL = ""
    var sourceTitle = ""
    var created = Date()
    var updated = Date()
    var extra: [String] = []
    var baseline: Data?
    var id: String { url.standardizedFileURL.resolvingSymlinksInPath().path }
    var title: String { String((body.components(separatedBy: .newlines).first(where: { !$0.trimmingCharacters(in: .whitespaces).isEmpty }) ?? "未命名卡片").trimmingCharacters(in: CharacterSet(charactersIn: " #>*-\t")).prefix(80)) }
    static func decode(_ data: Data, url: URL) throws -> NoteCard {
        guard let text = String(data: data, encoding: .utf8) else { throw CocoaError(.fileReadInapplicableStringEncoding) }
        let date = (try? url.resourceValues(forKeys: [.creationDateKey, .contentModificationDateKey]))
        var card = NoteCard(url: url, body: text, created: date?.creationDate ?? Date(), updated: date?.contentModificationDate ?? Date(), baseline: data)
        let lines = text.components(separatedBy: "\n")
        guard lines.first == "---", let end = lines.dropFirst().firstIndex(of: "---"), lines[1..<end].contains("marknote-card: 1") else { return card }
        var values: [String: String] = [:]
        var extra: [String] = []
        let known: Set<String> = ["marknote-card", "pinned", "color", "archived", "created", "updated", "source-url", "source-title"]
        for line in lines[1..<end] {
            let parts = line.split(separator: ":", maxSplits: 1).map(String.init)
            if parts.count == 2 && known.contains(parts[0]) {
                guard values[parts[0]] == nil else { return card }
                values[parts[0]] = parts[1].trimmingCharacters(in: .whitespaces)
            } else { extra.append(line) }
        }
        guard [nil, "true", "false"].contains(values["pinned"]), [nil, "true", "false"].contains(values["archived"]), values["color"] == nil || CardColor(rawValue: values["color"]!) != nil else { return card }
        var sourceURL = "", sourceTitle = ""
        for key in ["source-url", "source-title"] {
            guard let raw = values[key] else { continue }
            let decoded: String
            if raw.hasPrefix("\"") {
                guard let string = (try? JSONSerialization.jsonObject(with: Data(raw.utf8), options: [.fragmentsAllowed])) as? String else { return card }
                decoded = string
            } else { decoded = raw }
            if key == "source-url" { sourceURL = decoded } else { sourceTitle = decoded }
        }
        card.sourceURL = sourceURL; card.sourceTitle = sourceTitle
        card.extra = extra
        card.body = lines.dropFirst(end + 1).joined(separator: "\n")
        card.pinned = values["pinned"] == "true"; card.archived = values["archived"] == "true"
        card.color = CardColor(rawValue: values["color"] ?? "") ?? .neutral
        let formatter = ISO8601DateFormatter(); formatter.formatOptions = [.withInternetDateTime, .withFractionalSeconds]
        let legacy = ISO8601DateFormatter()
        card.created = values["created"].flatMap { formatter.date(from: $0) ?? legacy.date(from: $0) } ?? card.created
        card.updated = values["updated"].flatMap { formatter.date(from: $0) ?? legacy.date(from: $0) } ?? card.updated
        return card
    }
    var encoded: Data {
        let formatter = ISO8601DateFormatter(); formatter.formatOptions = [.withInternetDateTime, .withFractionalSeconds]
        var header = ["---", "marknote-card: 1", "pinned: \(pinned)", "color: \(color.rawValue)", "archived: \(archived)", "created: \(formatter.string(from: created))", "updated: \(formatter.string(from: updated))"]
        if !sourceURL.isEmpty { header.append("source-url: " + Self.quoted(sourceURL)) }
        if !sourceTitle.isEmpty { header.append("source-title: " + Self.quoted(sourceTitle)) }
        header += extra + ["---"]
        return Data((header.joined(separator: "\n") + "\n" + body).utf8)
    }
    private static func quoted(_ value: String) -> String {
        String(decoding: try! JSONSerialization.data(withJSONObject: [value]), as: UTF8.self).dropFirst().dropLast().description
    }
    var sourceLink: URL? {
        guard let url = URL(string: sourceURL), ["https", "http"].contains(url.scheme?.lowercased() ?? ""), url.host?.isEmpty == false else { return nil }
        return url
    }
    private static func escaped(_ text: String) -> String {
        text.replacingOccurrences(of: "\\", with: "\\\\").replacingOccurrences(of: "[", with: "\\[").replacingOccurrences(of: "]", with: "\\]").components(separatedBy: .newlines).joined(separator: " ")
    }
    var noteContent: String {
        guard !sourceURL.isEmpty || !sourceTitle.isEmpty else { return body }
        let label = Self.escaped(sourceTitle.isEmpty ? (sourceLink?.host ?? "来源") : sourceTitle)
        let attribution = sourceLink.map { "[" + label + "](<" + $0.absoluteString + ">)" } ?? label
        return body + (body.hasSuffix("\n\n") ? "" : "\n\n") + "来源：" + attribution
    }
    static func mergedMarkdown(_ cards: [NoteCard], title: String) -> String {
        let heading = title.components(separatedBy: .newlines).joined(separator: " ").trimmingCharacters(in: .whitespaces)
        return "# " + (heading.isEmpty ? "卡片合集" : heading) + "\n\n" + cards.map(\.noteContent).joined(separator: "\n\n---\n\n")
    }

}

@MainActor final class CardsStore: ObservableObject {
    static let shared = CardsStore()
    @Published private(set) var root: URL?
    @Published private(set) var cards: [NoteCard] = []
    @Published private(set) var selectedID: String?
    @Published var draft = "" { didSet { if !loading && draft != oldValue && selectedID != nil { dirty = true; status = "保存中…"; saveTask?.cancel(); saveTask = Task { [weak self] in try? await Task.sleep(nanoseconds: 450_000_000); if !Task.isCancelled { self?.flush() } } } } }
    @Published private(set) var status = "已保存"
    @Published var notice: String?
    private let defaults: UserDefaults
    private var dirty = false
    private var loading = false
    private var composing = false
    private var lastReadFailure: String?
    func setComposing(_ active: Bool) { composing = active }
    private var expected: Data?
    private var saveTask: Task<Void, Never>?
    private var pollTask: Task<Void, Never>?
    init(defaults: UserDefaults = .standard) { self.defaults = defaults }
    var selected: NoteCard? { cards.first { $0.id == selectedID } }
    var directory: URL? { root?.appendingPathComponent("cards", isDirectory: true) }
    @discardableResult func attach(_ vault: URL?) -> Bool {
        if root == vault { return true }
        guard flush() else { return false }
        pollTask?.cancel(); lastReadFailure = nil; root = vault; cards = []; selectedID = nil; expected = nil
        loading = true; draft = ""; loading = false
        guard let directory else { return true }
        do { try FileManager.default.createDirectory(at: directory, withIntermediateDirectories: true); refresh() }
        catch { root = nil; notice = "无法打开卡片目录：\(error.localizedDescription)"; return false }
        let recent = (defaults.dictionary(forKey: "lastCardByVault") as? [String: String])?[vault!.path]
        if let recent, let card = cards.first(where: { $0.url.lastPathComponent == recent && !$0.archived }) { _ = select(card) }
        pollTask = Task { [weak self] in
            while !Task.isCancelled { try? await Task.sleep(nanoseconds: 1_000_000_000); guard !Task.isCancelled else { return }; self?.refresh() }
        }
        return true
    }
    func refresh() {
        guard !dirty, !composing, let directory else { return }
        do {
            let files = try FileManager.default.contentsOfDirectory(at: directory, includingPropertiesForKeys: [.isRegularFileKey, .isSymbolicLinkKey], options: [.skipsHiddenFiles]).filter { ["md", "markdown"].contains($0.pathExtension.lowercased()) && (try? $0.resourceValues(forKeys: [.isRegularFileKey]).isRegularFile) == true && (try? $0.resourceValues(forKeys: [.isSymbolicLinkKey]).isSymbolicLink) != true }
            var unreadable = false
            let records = files.compactMap { url -> NoteCard? in
                do { return try NoteCard.decode(Data(contentsOf: url), url: url) } catch { unreadable = true; return nil }
            }.sorted { $0.pinned == $1.pinned ? $0.updated > $1.updated : $0.pinned && !$1.pinned }
            if records != cards { cards = records }
            let failure = unreadable ? "部分卡片无法读取，原文件未改动。请检查编码或文件权限。" : nil
            if let failure, failure != lastReadFailure { notice = failure }; lastReadFailure = failure
            if let current = selected, expected != current.baseline {
                loading = true; draft = current.body; loading = false; expected = current.baseline
            } else if selectedID != nil && selected == nil { selectedID = nil; expected = nil; loading = true; draft = ""; loading = false }
        } catch { let failure = "读取卡片失败：\(error.localizedDescription)"; if lastReadFailure != failure { notice = failure }; lastReadFailure = failure }
    }
    @discardableResult func select(_ card: NoteCard) -> Bool {
        guard flush(), let current = cards.first(where: { $0.id == card.id }) else { return false }
        selectedID = current.id; expected = current.baseline; loading = true; draft = current.body; loading = false; status = "已保存"; remember(current)
        return true
    }
    @discardableResult func newCard() -> Bool {
        guard flush(), let directory else { notice = "请先选择笔记库。"; return false }
        let card = NoteCard(url: directory.appendingPathComponent(UUID().uuidString + ".md"), body: "")
        guard let saved = write(card) else { return false }; refresh();
        return select(saved)
    }
    @discardableResult func flush() -> Bool {
        saveTask?.cancel()
        guard !composing else { notice = "请先完成当前文字输入，再切换或保存卡片。"; return false }
        guard dirty, var current = selected else { return !dirty }
        current.body = draft; current.updated = Date(); current.baseline = expected
        guard let saved = write(current) else { status = "保存失败 · 草稿仍保留"; return false }
        dirty = false; selectedID = saved.id; expected = saved.baseline; status = "已保存"; refresh(); remember(saved)
        return true
    }
    private func write(_ card: NoteCard) -> NoteCard? {
        do {
            guard let directory,
                  card.url.deletingLastPathComponent().standardizedFileURL.resolvingSymlinksInPath() == directory.standardizedFileURL.resolvingSymlinksInPath(),
                  (try? card.url.resourceValues(forKeys: [.isSymbolicLinkKey]).isSymbolicLink) != true else {
                notice = "卡片路径已发生变化，请重新打开卡片后再保存。"; return nil
            }
            var saved = card
            if let conflict = try SafeStorage.write(String(decoding: card.encoded, as: UTF8.self), to: card.url, expected: card.baseline) { saved.url = conflict; notice = "检测到外部修改，已保留原文件和冲突副本。" }
            saved.baseline = card.encoded
            if let index = cards.firstIndex(where: { $0.id == saved.id }) { cards[index] = saved } else { cards.append(saved) }
            return saved
        } catch { notice = "卡片保存失败：\(error.localizedDescription)"; return nil }
    }
    private func remember(_ card: NoteCard) {
        guard let root else { return }
        var values = defaults.dictionary(forKey: "lastCardByVault") as? [String: String] ?? [:]
        values[root.path] = card.url.lastPathComponent; defaults.set(values, forKey: "lastCardByVault")
    }
    func update(_ card: NoteCard, pinned: Bool? = nil, color: CardColor? = nil, archived: Bool? = nil) {
        let wasSelected = selectedID == card.id
        guard flush(), var current = cards.first(where: { $0.id == (wasSelected ? (selectedID ?? card.id) : card.id) }) else { return }
        if let pinned { current.pinned = pinned }; if let color { current.color = color }; if let archived { current.archived = archived }
        current.updated = Date(); _ = write(current); refresh()
    }
    func makeNote(_ card: NoteCard, appendingTo target: URL? = nil) -> URL? {
        let wasSelected = selectedID == card.id
        guard flush(), let root, let current = cards.first(where: { $0.id == (wasSelected ? (selectedID ?? card.id) : card.id) }) else { return nil }
        do {
            let destination: URL, contents: String, baseline: Data?
            if let target {
                let file = target.standardizedFileURL.resolvingSymlinksInPath(), base = root.standardizedFileURL.resolvingSymlinksInPath()
                guard file.path.hasPrefix(base.path + "/"), !file.path.hasPrefix(directory!.standardizedFileURL.resolvingSymlinksInPath().path + "/"), ["md", "markdown"].contains(file.pathExtension.lowercased()) else { notice = "请选择当前笔记库中的 Markdown 文档（卡片目录除外）。"; return nil }
                baseline = try Data(contentsOf: file)
                guard let body = String(data: baseline!, encoding: .utf8) else { throw CocoaError(.fileReadInapplicableStringEncoding) }
                destination = file; contents = body + (body.hasSuffix("\n\n") ? "" : "\n\n") + current.noteContent
            } else {
                let safe = current.title.components(separatedBy: CharacterSet(charactersIn: "/:\\").union(.controlCharacters)).joined(separator: "-")
                let stem = String(safe.trimmingCharacters(in: .whitespacesAndNewlines.union(CharacterSet(charactersIn: "."))).prefix(60))
                destination = SafeStorage.uniqueURL(in: root, stem: stem.isEmpty ? "灵感笔记" : stem, ext: "md")
                baseline = nil; contents = current.noteContent
            }
            let result = try SafeStorage.write(contents, to: destination, expected: baseline) ?? destination
            update(current, archived: true)
            return result
        } catch { notice = "整理卡片失败，原卡片仍保留：\(error.localizedDescription)"; return nil }
    }
    @discardableResult func setSource(_ card: NoteCard, url raw: String, title: String) throws -> Bool {
        let wasSelected = selectedID == card.id
        guard flush(), var current = cards.first(where: { $0.id == (wasSelected ? (selectedID ?? card.id) : card.id) }) else { return false }
        let trimmed = raw.trimmingCharacters(in: .whitespacesAndNewlines)
        var normalized = ""
        if !trimmed.isEmpty {
            let candidate = trimmed.contains("://") ? trimmed : "https://" + trimmed
            guard let url = URL(string: candidate), ["https", "http"].contains(url.scheme?.lowercased() ?? ""), url.host?.isEmpty == false, !candidate.contains(where: { $0.isWhitespace }) else {
                throw CardOrganizeError.message("请输入有效的 http / https 来源链接，或留空。")
            }
            normalized = url.absoluteString
        }
        current.sourceURL = normalized; current.sourceTitle = title.trimmingCharacters(in: .whitespacesAndNewlines); current.updated = Date()
        guard let saved = write(current) else { return false }
        if wasSelected { selectedID = saved.id; expected = saved.baseline }
        refresh(); return true
    }
    func merge(_ snapshots: [NoteCard], title: String, archiveOriginals: Bool = false) throws -> URL {
        guard snapshots.count >= 2, Set(snapshots.map(\.id)).count == snapshots.count else { throw CardOrganizeError.message("请选择至少两张不同的卡片。") }
        guard flush(), let root, let directory else { throw CardOrganizeError.message("请先保存当前卡片并选择笔记库。") }
        let parent = directory.standardizedFileURL.resolvingSymlinksInPath().path
        for card in snapshots {
            guard card.url.deletingLastPathComponent().standardizedFileURL.resolvingSymlinksInPath().path == parent,
                  let expected = card.baseline,
                  (try? card.url.resourceValues(forKeys: [.isRegularFileKey]).isRegularFile) == true,
                  (try? card.url.resourceValues(forKeys: [.isSymbolicLinkKey]).isSymbolicLink) != true,
                  (try? Data(contentsOf: card.url)) == expected else {
                throw CardOrganizeError.message("有卡片在预览后被修改或移除，请取消并重新选择，避免合并旧内容。")
            }
        }
        let safe = title.components(separatedBy: CharacterSet(charactersIn: "/:\\").union(.controlCharacters)).joined(separator: "-").trimmingCharacters(in: .whitespacesAndNewlines.union(CharacterSet(charactersIn: ".")))
        let destination = SafeStorage.uniqueURL(in: root, stem: safe.isEmpty ? "卡片合集" : String(safe.prefix(60)), ext: "md")
        let result = try SafeStorage.write(NoteCard.mergedMarkdown(snapshots, title: title), to: destination, expected: nil) ?? destination
        if archiveOriginals {
            var skipped = false
            for card in snapshots {
                guard (try? Data(contentsOf: card.url)) == card.baseline else { skipped = true; continue }
                var archived = card; archived.archived = true; archived.updated = Date()
                if write(archived) == nil { skipped = true }
            }
            if skipped { notice = "合并笔记已生成，部分原卡片未能归档，已继续保留。" }
            refresh()
        }
        return result
    }

}


enum CardOrganizeError: LocalizedError {
    case message(String)
    var errorDescription: String? { switch self { case .message(let text): return text } }
}
