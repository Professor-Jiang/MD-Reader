import Foundation
@main struct StorageCheck {
    static func main() throws {
        let root = FileManager.default.temporaryDirectory.appendingPathComponent("MarkNote-check-" + UUID().uuidString)
        try FileManager.default.createDirectory(at: root, withIntermediateDirectories: true)
        defer { try? FileManager.default.removeItem(at: root) }
        let file = root.appendingPathComponent("note.md")
        try Data("before".utf8).write(to: file)
        let first = try SafeStorage.write("local", to: file, expected: Data("before".utf8))
        precondition(first == nil)
        try Data("external".utf8).write(to: file)
        let conflict = try SafeStorage.write("mine", to: file, expected: Data("local".utf8))!
        let external = try String(contentsOf: file)
        let mine = try String(contentsOf: conflict)
        precondition(external == "external" && mine == "mine")
        let second = try SafeStorage.write("second", to: file, expected: Data("local".utf8))!
        precondition(second != conflict)
        let missing = root.appendingPathComponent("deleted.md")
        let recovered = try SafeStorage.write("recovered", to: missing, expected: Data("old".utf8))!
        precondition(FileManager.default.fileExists(atPath: recovered.path))
        precondition(!FileManager.default.fileExists(atPath: missing.path))
        print("PASS: atomic save, conflict preservation, unique conflict names, external deletion")
        try "# 标题\n本地笔记搜索\nSQLite indexing".write(to: file, atomically: true, encoding: .utf8)
        let index = try SearchIndex(url: root.appendingPathComponent("index.sqlite"))
        index.rebuild([file], root: root)
        precondition(index.search("笔记").first?.line == 2)
        precondition(index.search("SQLite").first?.path == "note.md")
        index.rebuild([], root: root)
        precondition(index.search("SQLite").isEmpty)
        try FileManager.default.removeItem(at: root.appendingPathComponent("index.sqlite"))
        index.rebuild([file], root: root)
        precondition(index.search("SQLite").first?.path == "note.md")
        precondition(FileManager.default.fileExists(atPath: root.appendingPathComponent("index.sqlite").path))
        print("PASS: SQLite FTS5, Chinese search, line targeting, index rebuild after deletion")
        var files: [URL] = []
        for i in 0..<10_000 {
            let note = root.appendingPathComponent("bench-\(i).md")
            try "# Note \(i)\nLocal first Markdown notes. Unique marker needle\(i).\n本地优先笔记".write(to: note, atomically: true, encoding: .utf8)
            files.append(note)
        }
        index.rebuild(files, root: root)
        let start = Date()
        let results = index.search("needle9876")
        let elapsed = Date().timeIntervalSince(start) * 1000
        precondition(results.first?.path == "bench-9876.md")
        print(String(format: "10,000-note FTS query: %.2f ms", elapsed))
        let shortStart = Date()
        _ = index.search("笔记")
        print(String(format: "10,000-note Chinese short query: %.2f ms", Date().timeIntervalSince(shortStart) * 1000))
    }
}
