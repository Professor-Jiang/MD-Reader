import Foundation

@main struct RecentDocumentsCheck {
    @MainActor static func main() throws {
        let name="MarkNoteRecentCheck-"+UUID().uuidString
        let defaults=UserDefaults(suiteName:name)!
        let directory=FileManager.default.temporaryDirectory.appendingPathComponent(name,isDirectory:true)
        try FileManager.default.createDirectory(at:directory,withIntermediateDirectories:true)
        defer { defaults.removePersistentDomain(forName:name);try? FileManager.default.removeItem(at:directory) }
        let first=directory.appendingPathComponent("first",isDirectory:true),second=directory.appendingPathComponent("second",isDirectory:true),cache=directory.appendingPathComponent("cache",isDirectory:true)
        for url in [first,second,cache]{try FileManager.default.createDirectory(at:url,withIntermediateDirectories:true)}
        let a=first.appendingPathComponent("a.md"),b=first.appendingPathComponent("b.md"),other=second.appendingPathComponent("other.md")
        try "# A".write(to:a,atomically:true,encoding:.utf8);try "# B".write(to:b,atomically:true,encoding:.utf8);try "# Other".write(to:other,atomically:true,encoding:.utf8)
        let model=VaultModel(defaults:defaults,cacheDirectory:cache)
        precondition(model.openVault(first));model.open(a);model.open(b);model.open(a)
        precondition(model.recentDocuments == [a,b],"open order or deduplication failed")
        model.showWorkspace();precondition(model.selected == nil && model.recentDocuments == [a,b],"workspace discarded history")
        let restored=VaultModel(defaults:defaults,cacheDirectory:cache)
        precondition(restored.openVault(first));precondition(restored.recentDocuments == [a,b],"history not persisted")
        precondition(model.openVault(second));precondition(model.recentDocuments.isEmpty,"vault history leaked")
        model.open(other);precondition(model.recentDocuments == [other])
        precondition(model.openVault(first));precondition(model.recentDocuments == [a,b])
        try FileManager.default.removeItem(at:b);model.refresh(rebuild:false)
        precondition(model.recentDocuments == [a],"deleted file still shown")
        let invalid=first.appendingPathComponent("bad.md");try Data([0xff,0xfe,0xff]).write(to:invalid);model.open(invalid)
        precondition(model.recentDocuments == [a],"failed open recorded")
        print("PASS: recent open order, deduplication, persistence, vault isolation, workspace return and removed/unreadable documents")
    }
}
