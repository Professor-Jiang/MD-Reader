import AppKit
import SwiftUI
import WebKit

@main struct SettingsIntegrationCheck {
    @MainActor static func main() {
        let app=NSApplication.shared;app.setActivationPolicy(.prohibited)
        let keys=["appearanceMode","accentChoice","documentFontSize","documentContentWidth","codeTheme"]
        let saved=keys.map{($0,UserDefaults.standard.object(forKey:$0))}
        let oldAppearance=app.appearance
        let temp=FileManager.default.temporaryDirectory.appendingPathComponent("MarkNoteSettings-"+UUID().uuidString)
        try! FileManager.default.createDirectory(at:temp,withIntermediateDirectories:true)
        let defaults=UserDefaults(suiteName:temp.lastPathComponent)!
        func finish(_ success:Bool,_ message:String) {
            for (key,value) in saved{if let value{UserDefaults.standard.set(value,forKey:key)}else{UserDefaults.standard.removeObject(forKey:key)}}
            app.appearance=oldAppearance;defaults.removePersistentDomain(forName:temp.lastPathComponent);try? FileManager.default.removeItem(at:temp)
            print("\(success ? "PASS" : "FAIL"): \(message)");exit(success ? 0:1)
        }
        let isolated=AppSettings(defaults:defaults,managesAppearance:false)
        isolated.appearance = .sepia;isolated.accent = .green;isolated.fontSize=19;isolated.contentWidth = .wide;isolated.codeBackground = .light
        let restored=AppSettings(defaults:defaults,managesAppearance:false)
        guard restored.appearance == .sepia,restored.accent == .green,restored.fontSize==19,restored.contentWidth == .wide,restored.codeBackground == .light else{finish(false,"settings persistence failed");return}
        restored.reset()
        guard restored.appearance == .system,restored.accent == .indigo,restored.fontSize==16,restored.contentWidth == .standard,restored.codeBackground == .system else{finish(false,"reset failed");return}
        let settings=AppSettings.shared;settings.reset();settings.appearance = .light
        let model=VaultModel(defaults:defaults);model.root=temp
        let note=temp.appendingPathComponent("note.md");try! "# 外观测试\n\n保持文档内容。\n\n```js\nconst x = 1;\n```".write(to:note,atomically:true,encoding:.utf8);model.open(note)
        let original=model.content
        let host=NSHostingView(rootView:MainView(model:model))
        let window=NSWindow(contentRect:NSRect(x:100,y:100,width:1120,height:780),styleMask:[.titled,.resizable],backing:.buffered,defer:false);window.contentView=host;window.orderFront(nil)
        func find<T:NSView>(_ view:NSView,_ type:T.Type)->T?{if let result=view as? T{return result};return view.subviews.lazy.compactMap{find($0,type)}.first}
        func snapshot(_ view:NSView,_ name:String) {
            view.layoutSubtreeIfNeeded();if let image=view.bitmapImageRepForCachingDisplay(in:view.bounds){view.cacheDisplay(in:view.bounds,to:image);try? image.representation(using:.png,properties:[:])?.write(to:URL(fileURLWithPath:".build/manual/"+name+".png"))}
        }
        Task { @MainActor in
            do {
                try await Task.sleep(nanoseconds:800_000_000)
                guard let web=find(host,DocumentDropWebView.self) else{finish(false,"Markdown view missing");return}
                settings.appearance = .dark;settings.accent = .green;settings.fontSize=18;settings.contentWidth = .wide;settings.codeBackground = .dark
                try await Task.sleep(nanoseconds:400_000_000)
                let noteOK=try await web.evaluateJavaScript("document.body.dataset.appearance==='dark' && getComputedStyle(document.body).fontSize==='18px' && getComputedStyle(document.querySelector('main')).maxWidth==='1040px' && document.body.dataset.codeTheme==='dark' && document.querySelector('.tiptap').textContent.includes('保持文档内容') && getComputedStyle(document.documentElement).getPropertyValue('--accent').trim()==='#9ccbb0'") as? Bool
                guard noteOK == true,model.content==original else{finish(false,"live Markdown appearance/size/width/theme lost content");return}
                snapshot(host,"appearance-document-dark")
                SettingsWindow.shared.show();try await Task.sleep(nanoseconds:200_000_000)
                guard let preferences=app.windows.first(where:{$0.title=="设置"}) else{finish(false,"settings window missing");return}
                snapshot(preferences.contentView!,"appearance-settings-dark")
                let total=app.windows.filter{$0.title=="设置"}.count;SettingsWindow.shared.show()
                guard app.windows.filter({$0.title=="设置"}).count==total else{finish(false,"settings duplicated");return}
                NotificationCenter.default.post(name:.showJSONTool,object:nil);try await Task.sleep(nanoseconds:700_000_000)
                guard let json=find(host,JSONDropWebView.self) else{finish(false,"JSON view missing");return}
                _=try await json.evaluateJavaScript("window.configureJSON('{\"value\":12345678901234567890}','test.json');document.querySelector('#tree-depth-menu').click();true")
                preferences.orderOut(nil);window.makeKeyAndOrderFront(nil)
                try await Task.sleep(nanoseconds:200_000_000)
                let jsonImage=try await json.takeSnapshot(configuration:nil)
                if let tiff=jsonImage.tiffRepresentation,let bitmap=NSBitmapImageRep(data:tiff){try? bitmap.representation(using:.png,properties:[:])?.write(to:URL(fileURLWithPath:".build/manual/appearance-json-dark.png"))}
                settings.appearance = .sepia
                try await Task.sleep(nanoseconds:250_000_000)
                let sepiaOK=try await json.evaluateJavaScript("getComputedStyle(document.documentElement).getPropertyValue('--paper').trim()==='#f7f1e3'&&getComputedStyle(document.documentElement).getPropertyValue('--canvas').trim()==='#efe8d8'&&window.jsonTool.input.state.doc.toString().includes('12345678901234567890')") as? Bool
                guard sepiaOK==true,window.effectiveAppearance.bestMatch(from:[.aqua,.darkAqua]) == .aqua else{finish(false,"sepia theme or draft retention failed");return}
                let sepiaImage=try await json.takeSnapshot(configuration:nil)
                if let tiff=sepiaImage.tiffRepresentation,let bitmap=NSBitmapImageRep(data:tiff){try? bitmap.representation(using:.png,properties:[:])?.write(to:URL(fileURLWithPath:".build/manual/appearance-json-sepia.png"))}
                settings.appearance = .light;settings.accent = .gray
                try await Task.sleep(nanoseconds:350_000_000)
                let lightOK=try await json.evaluateJavaScript("document.body.dataset.appearance==='light' && getComputedStyle(document.documentElement).getPropertyValue('--paper').trim()==='#ffffff' && window.jsonTool.input.state.doc.toString().includes('12345678901234567890') && getComputedStyle(document.documentElement).getPropertyValue('--accent').trim()==='#6e7582'") as? Bool
                guard lightOK == true,model.content==original else{finish(false,"JSON live theme changed draft or failed light override");return}
                settings.appearance = .system;try await Task.sleep(nanoseconds:200_000_000)
                guard app.appearance == nil else{finish(false,"system appearance not restored");return}
                finish(true,"settings persistence/reset including sepia; singleton window; live dark/light Markdown and JSON; font/width/accent/code theme; drafts preserved; system mode restored")
            }catch{finish(false,"\(error)")}
        }
        DispatchQueue.main.asyncAfter(deadline:.now()+20){finish(false,"timed out")}
        app.run()
    }
}
