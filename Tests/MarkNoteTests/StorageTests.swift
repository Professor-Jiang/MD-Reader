import XCTest
@testable import MarkNote
final class StorageTests: XCTestCase {
    func testAtomicSaveAndConflictPreserveBothVersions() throws {
        let root = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString)
        try FileManager.default.createDirectory(at: root, withIntermediateDirectories: true)
        defer { try? FileManager.default.removeItem(at: root) }
        let file = root.appendingPathComponent("note.md")
        try Data("original".utf8).write(to: file)
        XCTAssertNil(try SafeStorage.write("local", to: file, expected: Data("original".utf8)))
        XCTAssertEqual(try String(contentsOf: file), "local")
        try Data("external".utf8).write(to: file)
        let conflict = try XCTUnwrap(SafeStorage.write("unsaved", to: file, expected: Data("local".utf8)))
        XCTAssertEqual(try String(contentsOf: file), "external")
        XCTAssertEqual(try String(contentsOf: conflict), "unsaved")
        let second = try XCTUnwrap(SafeStorage.write("second", to: file, expected: Data("local".utf8)))
        XCTAssertNotEqual(conflict, second)
    }
    func testDeletedFileCreatesConflictInsteadOfRecreatingOriginal() throws {
        let root = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString)
        try FileManager.default.createDirectory(at: root, withIntermediateDirectories: true)
        defer { try? FileManager.default.removeItem(at: root) }
        let file = root.appendingPathComponent("removed.md")
        let conflict = try XCTUnwrap(SafeStorage.write("mine", to: file, expected: Data("old".utf8)))
        XCTAssertFalse(FileManager.default.fileExists(atPath: file.path))
        XCTAssertEqual(try String(contentsOf: conflict), "mine")
    }
    func testSearchRebuildAndChinese() throws {
        let root = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString)
        try FileManager.default.createDirectory(at: root, withIntermediateDirectories: true)
        defer { try? FileManager.default.removeItem(at: root) }
        let file = root.appendingPathComponent("hello.md")
        try "# 标题\n本地笔记搜索\nSQLite indexing".write(to: file, atomically: true, encoding: .utf8)
        let index = try SearchIndex(url: root.appendingPathComponent("index.sqlite"))
        index.rebuild([file], root: root)
        XCTAssertEqual(index.search("笔记").first?.line, 2)
        XCTAssertEqual(index.search("SQLite").first?.path, "hello.md")
        index.rebuild([], root: root)
        XCTAssertTrue(index.search("SQLite").isEmpty)
    }
}
