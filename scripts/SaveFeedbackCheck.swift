import Foundation

@main struct SaveFeedbackCheck {
    @MainActor static func main() async throws {
        let directory=FileManager.default.temporaryDirectory.appendingPathComponent("SaveFeedback-"+UUID().uuidString)
        try FileManager.default.createDirectory(at:directory,withIntermediateDirectories:true)
        let defaults=UserDefaults(suiteName:directory.lastPathComponent)!
        defer{defaults.removePersistentDomain(forName:directory.lastPathComponent);try? FileManager.default.removeItem(at:directory)}
        let vault=directory.appendingPathComponent("vault"),cache=directory.appendingPathComponent("cache")
        try FileManager.default.createDirectory(at:vault,withIntermediateDirectories:true)
        let file=vault.appendingPathComponent("note.md");try "# Original".write(to:file,atomically:true,encoding:.utf8)
        let model=VaultModel(defaults:defaults,cacheDirectory:cache)
        precondition(model.openVault(vault));model.open(file)
        precondition(model.saveStatus=="已保存")
        let backup=directory.appendingPathComponent("vault-backup");try FileManager.default.moveItem(at:vault,to:backup);try Data("blocked parent".utf8).write(to:vault)
        model.changed("Keep my draft");precondition(model.saveStatus=="保存中…")
        precondition(!model.save());precondition(model.saveStatus=="保存失败" && model.content=="Keep my draft")
        model.rebuildIndex();try await Task.sleep(nanoseconds:200_000_000)
        precondition(model.saveStatus=="保存失败","index status overwrote save failure")
        precondition(model.indexStatus.hasPrefix("索引就绪"))
        try FileManager.default.removeItem(at:vault);try FileManager.default.moveItem(at:backup,to:vault)
        precondition(model.save());precondition(model.saveStatus=="已保存")
        let saved = try String(contentsOf:file);precondition(saved=="Keep my draft")
        print("PASS: save progress, failure preservation during indexing, retry writes draft, saved status")
    }
}
