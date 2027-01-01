import Foundation
import CSQLite

struct NoteFile: Identifiable, Hashable {
    let url: URL
    var id: String { url.path }
    var name: String { url.deletingPathExtension().lastPathComponent }
    var children: [NoteFile]?
}
struct SearchHit: Identifiable {
    var id: String { path + ":" + String(line) }
    let path: String
    let line: Int
    let excerpt: String
}
struct SafeStorage {
    static func write(_ text: String, to url: URL, expected: Data?) throws -> URL? {
        var coordinationError: NSError?
        var result: Result<URL?, Error>?
        NSFileCoordinator().coordinate(writingItemAt: url, options: .forReplacing, error: &coordinationError) { coordinatedURL in
            result = Result { try checkedWrite(text, to: coordinatedURL, expected: expected) }
        }
        if let coordinationError { throw coordinationError }
        guard let result else { throw CocoaError(.fileWriteUnknown) }
        return try result.get()
    }
    private static func checkedWrite(_ text: String, to url: URL, expected: Data?) throws -> URL? {
        let disk = try? Data(contentsOf: url)
        if disk != expected {
            let formatter = DateFormatter()
            formatter.dateFormat = "yyyyMMdd-HHmmss"
            let stem = url.deletingPathExtension().lastPathComponent + ".conflict-" + formatter.string(from: Date())
            let copy = uniqueURL(in: url.deletingLastPathComponent(), stem: stem, ext: "md")
            try Data(text.utf8).write(to: copy, options: .atomic)
            return copy
        }
        try Data(text.utf8).write(to: url, options: .atomic)
        return nil
    }
    static func uniqueURL(in directory: URL, stem: String, ext: String = "") -> URL {
        var i = 0
        while true {
            let name = stem + (i == 0 ? "" : "-\(i)") + (ext.isEmpty ? "" : ".\(ext)")
            let url = directory.appendingPathComponent(name)
            if !FileManager.default.fileExists(atPath: url.path) { return url }
            i += 1
        }
    }
    static func tree(_ root: URL) -> [NoteFile] {
        let urls = (try? FileManager.default.contentsOfDirectory(at: root, includingPropertiesForKeys: [.isDirectoryKey], options: [.skipsHiddenFiles])) ?? []
        return urls.compactMap { url in
            let directory = (try? url.resourceValues(forKeys: [.isDirectoryKey]).isDirectory) == true
            if directory && url.lastPathComponent == "attachments" { return nil }
            guard directory || ["md", "markdown"].contains(url.pathExtension.lowercased()) else { return nil }
            return NoteFile(url: url, children: directory ? tree(url) : nil)
        }.sorted { a, b in
            if (a.children != nil) != (b.children != nil) { return a.children != nil }
            return a.url.lastPathComponent.localizedStandardCompare(b.url.lastPathComponent) == .orderedAscending
        }
    }
    static func flatten(_ nodes: [NoteFile]) -> [URL] { nodes.flatMap { $0.children.map(flatten) ?? [$0.url] } }
}

final class SearchIndex {
    private var db: OpaquePointer?
    private let url: URL
    init(url: URL) throws {
        self.url = url
        guard sqlite3_open(url.path, &db) == SQLITE_OK else { throw CocoaError(.fileReadUnknown) }
        guard sqlite3_exec(db, "CREATE VIRTUAL TABLE IF NOT EXISTS notes USING fts5(path UNINDEXED, body, tokenize='trigram');", nil, nil, nil) == SQLITE_OK else {
            throw NSError(domain: "SQLite", code: 1, userInfo: [NSLocalizedDescriptionKey: String(cString: sqlite3_errmsg(db))])
        }
    }
    deinit { sqlite3_close(db) }
    func rebuild(_ files: [URL], root: URL) {
        if !FileManager.default.fileExists(atPath: url.path) {
            sqlite3_close(db); db = nil
            sqlite3_open(url.path, &db)
            sqlite3_exec(db, "CREATE VIRTUAL TABLE IF NOT EXISTS notes USING fts5(path UNINDEXED, body, tokenize='trigram');", nil, nil, nil)
        }
        sqlite3_exec(db, "BEGIN; DELETE FROM notes;", nil, nil, nil)
        for file in files {
            if let body = try? String(contentsOf: file, encoding: .utf8) { update(file: file, body: body, root: root) }
        }
        sqlite3_exec(db, "COMMIT;", nil, nil, nil)
    }
    func remove(path: String) { execute("DELETE FROM notes WHERE path = ?", values: [path]) }
    func update(file: URL, body: String, root: URL) {
        let path = String(file.path.dropFirst(root.path.count + 1))
        execute("DELETE FROM notes WHERE path = ?", values: [path])
        execute("INSERT INTO notes(path, body) VALUES(?, ?)", values: [path, body])
    }
    private func execute(_ sql: String, values: [String]) {
        var statement: OpaquePointer?
        guard sqlite3_prepare_v2(db, sql, -1, &statement, nil) == SQLITE_OK else { return }
        defer { sqlite3_finalize(statement) }
        for (i, value) in values.enumerated() {
            value.withCString { ptr in _ = sqlite3_bind_text(statement, Int32(i + 1), ptr, -1, unsafeBitCast(-1, to: sqlite3_destructor_type.self)) }
        }
        sqlite3_step(statement)
    }
    func search(_ query: String) -> [SearchHit] {
        guard !query.isEmpty else { return [] }
        // Trigram MATCH accelerates substring queries; short queries use a bounded LIKE scan.
        let long = query.count >= 3
        let sql = long ? "SELECT path, body FROM notes WHERE notes MATCH ? ORDER BY rank LIMIT 100" : "SELECT path, body FROM notes WHERE body LIKE ? OR path LIKE ? LIMIT 100"
        var statement: OpaquePointer?
        guard sqlite3_prepare_v2(db, sql, -1, &statement, nil) == SQLITE_OK else { return [] }
        defer { sqlite3_finalize(statement) }
        let parameter = long ? "\"" + query.replacingOccurrences(of: "\"", with: "\"\"") + "\"" : "%" + query + "%"
        parameter.withCString { ptr in
            _ = sqlite3_bind_text(statement, 1, ptr, -1, unsafeBitCast(-1, to: sqlite3_destructor_type.self))
            if !long { _ = sqlite3_bind_text(statement, 2, ptr, -1, unsafeBitCast(-1, to: sqlite3_destructor_type.self)) }
        }
        var hits: [SearchHit] = []
        while sqlite3_step(statement) == SQLITE_ROW {
            let path = String(cString: sqlite3_column_text(statement, 0))
            let body = String(cString: sqlite3_column_text(statement, 1))
            let lines = body.components(separatedBy: "\n")
            let line = lines.firstIndex { $0.localizedCaseInsensitiveContains(query) } ?? 0
            hits.append(SearchHit(path: path, line: line + 1, excerpt: String(lines[line].prefix(240))))
        }
        return hits
    }
}
