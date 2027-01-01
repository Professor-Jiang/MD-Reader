import Foundation

@main struct CardsStoreCheck {
    @MainActor static func main() async throws {
        let temp=FileManager.default.temporaryDirectory.appendingPathComponent("CardsCheck-"+UUID().uuidString)
        let root=temp.appendingPathComponent("vault"),other=temp.appendingPathComponent("other")
        try FileManager.default.createDirectory(at:root,withIntermediateDirectories:true);try FileManager.default.createDirectory(at:other,withIntermediateDirectories:true)
        let defaults=UserDefaults(suiteName:temp.lastPathComponent)!
        defer{defaults.removePersistentDomain(forName:temp.lastPathComponent);try? FileManager.default.removeItem(at:temp)}
        let store=CardsStore(defaults:defaults)
        guard store.attach(root) else { fatalError("attach failed: \(store.notice ?? "unknown")") };guard store.newCard() else { fatalError("new failed: \(store.notice ?? "unknown"), count \(store.cards.count)") }
        store.draft="# 第一个想法\n\n- [ ] 记住它\n\n```swift\nlet x = 1\n```"
        try await Task.sleep(nanoseconds:600_000_000)
        precondition(store.status=="已保存")
        let first=store.selected!;precondition(tryCard(first.url).body==store.draft)
        store.update(first,pinned:true,color:.mint)
        let reopened=CardsStore(defaults:defaults);precondition(reopened.attach(root))
        precondition(reopened.selected?.id==first.id && reopened.selected?.pinned==true && reopened.selected?.color == .mint)
        precondition(reopened.draft==store.draft)
        precondition(store.newCard());store.draft="Local draft";let original=store.selected!.url
        try Data("External edit".utf8).write(to:original)
        precondition(store.flush());let conflict=store.selected!
        precondition(conflict.url != original && conflict.body=="Local draft")
        let external=try String(contentsOf:original);precondition(external=="External edit")
        guard let note=store.makeNote(conflict) else{fatalError("conversion failed")}
        let noteBody=try String(contentsOf:note);precondition(noteBody=="Local draft")
        precondition(store.cards.first(where:{$0.id==conflict.id})?.archived==true)
        precondition(store.newCard());store.draft="Appended thought";precondition(store.flush())
        let appendCard=store.selected!;precondition(store.makeNote(appendCard,appendingTo:note)?.resolvingSymlinksInPath()==note.resolvingSymlinksInPath())
        let appended=try String(contentsOf:note);precondition(appended=="Local draft\n\nAppended thought")
        precondition(store.newCard());store.draft="Must survive failure";let activeID=store.selectedID
        let bad=root.appendingPathComponent("bad.md");try Data([0xff,0xfe,0xff]).write(to:bad)
        precondition(store.makeNote(store.selected!,appendingTo:bad)==nil)
        precondition(store.selected?.archived==false)
        store.draft="Unwritten draft"
        let backup=temp.appendingPathComponent("backup");try FileManager.default.moveItem(at:root,to:backup);try Data("blocked parent".utf8).write(to:root)
        precondition(!store.flush());precondition(!store.attach(other))
        precondition(store.root==root && store.selectedID==activeID && store.draft=="Unwritten draft")
        try FileManager.default.removeItem(at:root);try FileManager.default.moveItem(at:backup,to:root)
        precondition(store.flush());precondition(tryCard(store.selected!.url).body=="Unwritten draft")
        precondition(store.attach(other));precondition(store.cards.isEmpty)
        precondition(store.attach(root));precondition(store.selectedID==activeID && store.draft=="Unwritten draft")
        var unknown=tryCard(first.url);unknown.extra=["custom: retained"];try unknown.encoded.write(to:first.url)
        store.refresh();let imported=store.cards.first(where:{$0.id==first.id})!;store.update(imported,pinned:false)
        precondition(tryCard(first.url).extra.contains("custom: retained"))
        store.setComposing(true);store.draft="composing";precondition(!store.flush());store.setComposing(false);precondition(store.flush())
        print("PASS: card autosave, Markdown metadata/pin/color, draft restore, conflicts preserve both, convert/append/archive, failed writes retain draft, vault isolation, unknown metadata, composition guard")
    }
    static func tryCard(_ url:URL)->NoteCard { try! NoteCard.decode(Data(contentsOf:url),url:url) }
}
