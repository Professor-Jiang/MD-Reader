import Foundation

@main struct CardOrganizationCheck {
    @MainActor static func main() throws {
        let dir=FileManager.default.temporaryDirectory.appendingPathComponent("CardOrganization-"+UUID().uuidString)
        try FileManager.default.createDirectory(at:dir,withIntermediateDirectories:true)
        let defaults=UserDefaults(suiteName:dir.lastPathComponent)!
        defer{defaults.removePersistentDomain(forName:dir.lastPathComponent);try? FileManager.default.removeItem(at:dir)}
        let store=CardsStore(defaults:defaults);precondition(store.attach(dir))
        func make(_ text:String)->NoteCard{precondition(store.newCard());store.draft=text;precondition(store.flush());return store.selected!}
        let a=make("第一张随笔\n\n自己的想法，不需要来源。")
        precondition(a.sourceURL.isEmpty && a.noteContent==a.body)
        let b=make("第二张摘录\n\n> 一段论坛内容\n\n我的看法。")
        let title="论坛 \"讨论\" [摘录]\n补充"
        precondition(trySource(store, b,url:"example.com/thread?id=1&lang=zh",title:title))
        let sourced=store.selected!,decoded=try NoteCard.decode(Data(contentsOf:sourced.url),url:sourced.url)
        precondition(decoded.sourceURL=="https://example.com/thread?id=1&lang=zh" && decoded.sourceTitle==title && decoded.body==b.body)
        precondition(decoded.noteContent.contains("来源：[") && decoded.noteContent.contains("\\[摘录\\]"))
        for invalid in ["javascript://alert", "file:///tmp/private", "not a link"] {
            do{_ = try store.setSource(decoded,url:invalid,title:"");fatalError("unsafe or invalid source accepted")}catch is CardOrganizeError{}
        }
        let c=make("第三张代码\n\n```js\nconst x = 1;\n```")
        let snapshots=[c,decoded,a],bytes=try snapshots.map{try Data(contentsOf:$0.url)}
        let merged=try store.merge(snapshots,title:"我的整理")
        let body=try String(contentsOf:merged)
        precondition(body==NoteCard.mergedMarkdown(snapshots,title:"我的整理"))
        precondition(body.range(of:"第三张代码")!.lowerBound<body.range(of:"第二张摘录")!.lowerBound && body.range(of:"第二张摘录")!.lowerBound<body.range(of:"第一张随笔")!.lowerBound)
        for (index,card) in snapshots.enumerated(){let after=try Data(contentsOf:card.url);precondition(after==bytes[index],"default merge modified original card")}
        store.refresh();precondition(snapshots.allSatisfy{card in store.cards.first(where:{$0.id==card.id})?.archived==false})
        let duplicate=try store.merge(snapshots,title:"我的整理");precondition(duplicate != merged)
        do{_ = try store.merge([a,a],title:"bad");fatalError("duplicate selection accepted")}catch is CardOrganizeError{}
        let fileCount=try FileManager.default.contentsOfDirectory(atPath:dir.path).count
        try Data("External change".utf8).write(to:a.url)
        do{_ = try store.merge(snapshots,title:"stale");fatalError("stale preview accepted")}catch is CardOrganizeError{}
        precondition(tryCount(dir)==fileCount,"stale preview created a partial note")
        try bytes[2].write(to:a.url);store.refresh()
        _ = try store.merge(snapshots,title:"归档测试",archiveOriginals:true)
        precondition(snapshots.allSatisfy{card in store.cards.first(where:{$0.id==card.id})?.archived==true})
        precondition(trySource(store, decoded,url:"",title:""));store.refresh()
        precondition(store.cards.first(where:{$0.id==decoded.id})?.sourceURL.isEmpty==true)
        let d=make("独立卡片")
        precondition(trySource(store, d,url:"https://example.org/post",title:"帖子"))
        let converted=store.makeNote(store.selected!)!
        precondition(tryText(converted).contains("来源：[帖子](<https://example.org/post>)"))
        print("PASS: optional sources, JSON-quoted front matter, safe link validation, ordered merge/preview equality, originals retained by default, unique targets, stale/duplicate rejection, optional archive and attribution in notes")
    }
    @MainActor static func trySource(_ store: CardsStore, _ card: NoteCard, url: String, title: String) -> Bool { try! store.setSource(card, url: url, title: title) }
    static func tryCount(_ url:URL)->Int{try! FileManager.default.contentsOfDirectory(atPath:url.path).count}
    static func tryText(_ url:URL)->String{try! String(contentsOf:url)}
}
