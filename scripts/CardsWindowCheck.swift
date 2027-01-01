import AppKit
import SwiftUI
import WebKit
import Carbon

@main struct CardsWindowCheck {
    @MainActor static func main() {
        let app=NSApplication.shared;app.setActivationPolicy(.regular)
        let dir=FileManager.default.temporaryDirectory.appendingPathComponent("CardsWindow-"+UUID().uuidString)
        try! FileManager.default.createDirectory(at:dir,withIntermediateDirectories:true)
        let savedHistory=UserDefaults.standard.object(forKey:"lastCardByVault")
        let savedWidth=UserDefaults.standard.object(forKey:"documentSidebarVisible");UserDefaults.standard.set(true,forKey:"documentSidebarVisible")
        let defaults=UserDefaults(suiteName:dir.lastPathComponent)!,model=VaultModel(defaults:defaults);model.root=dir
        let store=CardsStore.shared;precondition(store.attach(dir));precondition(store.newCard());store.draft="# 随手记\n\n记录今天的灵感。";precondition(store.flush())
        let host=NSHostingView(rootView:MainView(model:model)),window=NSWindow(contentRect:NSRect(x:100,y:100,width:1120,height:780),styleMask:[.titled,.resizable,.miniaturizable],backing:.buffered,defer:false)
        window.contentView=host;window.makeKeyAndOrderFront(nil)
        func find<T:NSView>(_ view:NSView,_ type:T.Type)->T?{if let result=view as? T{return result};return view.subviews.lazy.compactMap{find($0,type)}.first}
        func screenshot(_ view:NSView,_ name:String){view.layoutSubtreeIfNeeded();if let bitmap=view.bitmapImageRepForCachingDisplay(in:view.bounds){view.cacheDisplay(in:view.bounds,to:bitmap);try? bitmap.representation(using:.png,properties:[:])?.write(to:URL(fileURLWithPath:".build/manual/"+name+".png"))}}
        func finish(_ ok:Bool,_ message:String){
            _=store.flush();_=store.attach(nil)
            if let savedHistory{UserDefaults.standard.set(savedHistory,forKey:"lastCardByVault")}else{UserDefaults.standard.removeObject(forKey:"lastCardByVault")}
            if let savedWidth{UserDefaults.standard.set(savedWidth,forKey:"documentSidebarVisible")}else{UserDefaults.standard.removeObject(forKey:"documentSidebarVisible")}
            defaults.removePersistentDomain(forName:dir.lastPathComponent);try? FileManager.default.removeItem(at:dir);print("\(ok ? "PASS":"FAIL"): \(message)");exit(ok ? 0:1)
        }
        Task { @MainActor in
            do{
                try await Task.sleep(nanoseconds:500_000_000)
                NotificationCenter.default.post(name:.showCards,object:nil);try await Task.sleep(nanoseconds:300_000_000);screenshot(host,"cards-board")
                QuickCardWindow.shared.show();try await Task.sleep(nanoseconds:250_000_000)
                guard let quick=app.windows.first(where:{$0.title=="随手记 · 灵感卡片"}),let input=find(quick.contentView!,CardInputTextView.self),input.bounds.width>100 else{finish(false,"quick editor missing or unusable frame");return}
                guard window.attachedSheet==nil,quick.sheetParent==nil,app.modalWindow==nil else{finish(false,"card still blocks main window");return}
                QuickCardWindow.shared.toggleWorkspace();try await Task.sleep(nanoseconds:250_000_000)
                guard window.isMiniaturized,quick.isVisible else{finish(false,"minimizing workspace hid card");return}
                QuickCardWindow.shared.toggleFloating();guard quick.level == .floating else{finish(false,"floating level not applied");return}
                QuickCardWindow.shared.toggleWorkspace();try await Task.sleep(nanoseconds:250_000_000)
                guard !window.isMiniaturized,quick.isVisible else{finish(false,"workspace restoration failed");return}
                QuickCardWindow.shared.toggleFloating()
                let content="# 快捷卡片\n\n- [ ] 整理片段\n\n```swift\nlet value = 42\n```"
                input.string=content;input.didChangeText();input.setSelectedRange((content as NSString).range(of:"片段"));input.wrap(prefix:"**",suffix:"**")
                try await Task.sleep(nanoseconds:650_000_000)
                guard store.draft.contains("**片段**"),store.status=="已保存" else{finish(false,"native input/format/autosave failed");return}
                let body=store.draft;quick.performClose(nil);QuickCardWindow.shared.show();try await Task.sleep(nanoseconds:150_000_000)
                guard store.draft==body,app.windows.filter({$0.title=="随手记 · 灵感卡片"}).count==1 else{finish(false,"quick draft restore or singleton failed");return}
                guard let reopenedInput=find(quick.contentView!,CardInputTextView.self) else{finish(false,"reopened input missing");return}
                reopenedInput.setSelectedRange(NSRange(location:(reopenedInput.string as NSString).length,length:0))
                reopenedInput.setMarkedText("中文",selectedRange:NSRange(location:2,length:0),replacementRange:NSRange(location:NSNotFound,length:0));reopenedInput.didChangeText()
                quick.performClose(nil)
                guard !quick.isVisible,store.draft.hasSuffix("中文"),store.status=="已保存" else{finish(false,"composition close did not commit/save input");return}
                QuickCardWindow.shared.show();try await Task.sleep(nanoseconds:100_000_000)
                screenshot(quick.contentView!,"cards-quick")
                quick.performClose(nil)
                var event:EventRef?;CreateEvent(nil,OSType(kEventClassKeyboard),UInt32(kEventHotKeyPressed),GetCurrentEventTime(),0,&event)
                var key=EventHotKeyID(signature:0x4d4e4344,id:1)
                SetEventParameter(event,EventParamName(kEventParamDirectObject),EventParamType(typeEventHotKeyID),MemoryLayout<EventHotKeyID>.size,&key)
                let result=SendEventToEventTarget(event,GetApplicationEventTarget());ReleaseEvent(event)
                try await Task.sleep(nanoseconds:200_000_000)
                guard result==noErr,quick.isVisible else{finish(false,"global shortcut event did not reopen window");return}
                let preview=NSWindow(contentRect:NSRect(x:0,y:0,width:560,height:500),styleMask:[.titled],backing:.buffered,defer:false);preview.contentView=NSHostingView(rootView:CardPreviewView(text:store.draft));preview.makeKeyAndOrderFront(nil)
                try await Task.sleep(nanoseconds:700_000_000)
                guard let web=find(preview.contentView!,WKWebView.self) else{finish(false,"preview missing");return}
                var rendered: Bool? = false
                for _ in 0..<15 {
                rendered=try await web.evaluateJavaScript("!!document.querySelector('.tiptap h1')&&!!document.querySelector('[data-type=taskList]')&&document.querySelector('pre code').textContent.includes('let value = 42')&&getComputedStyle(document.querySelector('#toolbar')).display==='none'&&document.querySelector('.tiptap').getAttribute('contenteditable')==='false'") as? Bool
                if rendered == true { break };try await Task.sleep(nanoseconds:100_000_000)
                }
                guard rendered==true else{let detail=try await web.evaluateJavaScript("JSON.stringify({html:document.querySelector('.tiptap')?.innerHTML,mode:document.body.dataset.mode,editable:document.querySelector('.tiptap')?.getAttribute('contenteditable'),toolbar:getComputedStyle(document.querySelector('#toolbar')).display})");finish(false,"Markdown preview not rendered/read-only: \(detail)");return}
                let image=try await web.takeSnapshot(configuration:nil);if let tiff=image.tiffRepresentation,let bitmap=NSBitmapImageRep(data:tiff){try? bitmap.representation(using:.png,properties:[:])?.write(to:URL(fileURLWithPath:".build/manual/cards-preview.png"))}
                finish(true,"independent nonmodal card; main window minimize/restore; floating toggle; cards board; native quick input/format/autosave; close/reopen draft; shortcut event; task/code preview")
            }catch{finish(false,"\(error)")}
        }
        DispatchQueue.main.asyncAfter(deadline:.now()+20){finish(false,"timed out")};app.run()
    }
}
