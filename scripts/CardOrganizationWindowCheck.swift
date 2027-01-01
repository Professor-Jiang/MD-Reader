import AppKit
import SwiftUI
import WebKit

@main struct CardOrganizationWindowCheck {
    @MainActor static func main() {
        let app=NSApplication.shared;app.setActivationPolicy(.regular)
        let dir=FileManager.default.temporaryDirectory.appendingPathComponent("CardOrganizeUI-"+UUID().uuidString)
        try! FileManager.default.createDirectory(at:dir,withIntermediateDirectories:true)
        let defaults=UserDefaults(suiteName:dir.lastPathComponent)!,store=CardsStore(defaults:defaults),model=VaultModel(defaults:defaults)
        model.root=dir;precondition(store.attach(dir));precondition(store.newCard());store.draft="# 一段论坛摘录\n\n> 先记录，再慢慢想。\n\n这里是我自己的看法。";precondition(store.flush());try! store.setSource(store.selected!,url:"https://example.com/forum/42",title:"论坛讨论")
        let sourced=store.selected!;precondition(store.newCard());store.draft="一则随笔\n\n今天散步时想到的小事。";precondition(store.flush());let personal=store.selected!
        let window=NSWindow(contentRect:NSRect(x:100,y:100,width:1120,height:780),styleMask:[.titled,.resizable],backing:.buffered,defer:false)
        let host=NSHostingView(rootView:CardsBoard(store:store,model:model));window.contentView=host;window.makeKeyAndOrderFront(nil)
        func screenshot(_ view:NSView,_ name:String){view.layoutSubtreeIfNeeded();if let image=view.bitmapImageRepForCachingDisplay(in:view.bounds){view.cacheDisplay(in:view.bounds,to:image);try? image.representation(using:.png,properties:[:])?.write(to:URL(fileURLWithPath:".build/manual/"+name+".png"))}}
        func find<T:NSView>(_ view:NSView,_ type:T.Type)->T?{if let result=view as? T{return result};return view.subviews.lazy.compactMap{find($0,type)}.first}
        func finish(_ pass:Bool,_ message:String){_=store.attach(nil);defaults.removePersistentDomain(forName:dir.lastPathComponent);try? FileManager.default.removeItem(at:dir);print("\(pass ? "PASS":"FAIL"): \(message)");exit(pass ? 0:1)}
        Task { @MainActor in
            do {
                try await Task.sleep(nanoseconds:350_000_000);screenshot(host,"cards-sources-board")
                let form=NSWindow(contentRect:NSRect(x:200,y:200,width:440,height:300),styleMask:[.titled,.closable],backing:.buffered,defer:false)
                form.contentView=NSHostingView(rootView:CardSourceForm(store:store,card:sourced,close:{}));form.makeKeyAndOrderFront(nil)
                try await Task.sleep(nanoseconds:200_000_000);screenshot(form.contentView!,"cards-source-form")
                let review=NSWindow(contentRect:NSRect(x:200,y:150,width:700,height:560),styleMask:[.titled,.closable],backing:.buffered,defer:false)
                review.contentView=NSHostingView(rootView:CardMergeView(store:store,cards:[sourced,personal],onComplete:{_ in},onCancel:{},beforeMerge:{true}));review.makeKeyAndOrderFront(nil)
                try await Task.sleep(nanoseconds:800_000_000)
                guard let web=find(review.contentView!,WKWebView.self) else{finish(false,"merge preview missing");return}
                var ok=false
                for _ in 0..<20 {
                    ok=(try await web.evaluateJavaScript("typeof window.marknote!=='undefined'&&document.querySelector('.tiptap').textContent.includes('今天散步')&&!!document.querySelector('.tiptap a[href=\"https://example.com/forum/42\"]')&&document.querySelector('.tiptap').getAttribute('contenteditable')==='false'") as? Bool)==true
                    if ok{break};try await Task.sleep(nanoseconds:100_000_000)
                }
                guard ok else{finish(false,"merged preview lost source or personal text");return}
                screenshot(review.contentView!,"cards-merge-review")
                let image=try await web.takeSnapshot(configuration:nil);if let data=image.tiffRepresentation,let bitmap=NSBitmapImageRep(data:data){try? bitmap.representation(using:.png,properties:[:])?.write(to:URL(fileURLWithPath:".build/manual/cards-merge-preview.png"))}
                guard store.cards.allSatisfy({!$0.archived}),store.cards.count==2 else{finish(false,"preview changed originals");return}
                finish(true,"source form, card source badges, merge order/review layout, read-only preview includes source and standalone writing, originals unchanged")
            }catch{finish(false,"\(error)")}
        }
        DispatchQueue.main.asyncAfter(deadline:.now()+20){finish(false,"timed out")};app.run()
    }
}
