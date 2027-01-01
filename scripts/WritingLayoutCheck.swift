import AppKit
import SwiftUI
import WebKit

@main struct WritingLayoutCheck {
    @MainActor static func main() {
        let app=NSApplication.shared;app.setActivationPolicy(.prohibited)
        let dir=FileManager.default.temporaryDirectory.appendingPathComponent("WritingCheck-"+UUID().uuidString)
        try! FileManager.default.createDirectory(at:dir,withIntermediateDirectories:true)
        let note=dir.appendingPathComponent("排版验收.md"),text="# 文档标题\n\n## 开篇章节\n\n### 简要说明\n\n简介。\n\n## 工作范围\n\n正文。\n\n### 工作内容\n\n"+Array(repeating:"测试长文档滚动。",count:100).joined(separator:"\n\n")+"\n\n## 最后章节\n\n保持 Markdown 内容。"
        try! text.write(to:note,atomically:true,encoding:.utf8)
        let defaults=UserDefaults(suiteName:dir.lastPathComponent)!,model=VaultModel(defaults:defaults)
        model.root=dir;model.open(note)
        let host=NSHostingView(rootView:MainView(model:model)),window=NSWindow(contentRect:NSRect(x:100,y:100,width:1200,height:800),styleMask:[.titled,.resizable],backing:.buffered,defer:false)
        window.contentView=host;window.makeKeyAndOrderFront(nil)
        func find<T:NSView>(_ view:NSView,_ type:T.Type)->T?{if let found=view as? T{return found};return view.subviews.lazy.compactMap{find($0,type)}.first}
        func finish(_ pass:Bool,_ message:String){try? FileManager.default.removeItem(at:dir);defaults.removePersistentDomain(forName:dir.lastPathComponent);print("\(pass ? "PASS":"FAIL"): \(message)");exit(pass ? 0:1)}
        Task { @MainActor in
            do {
                try await Task.sleep(nanoseconds:900_000_000)
                guard let web=find(host,DocumentDropWebView.self) else{finish(false,"editor missing");return}
                let baseline=try await web.evaluateJavaScript("window.marknote.getMarkdown()") as! String
                let ready=try await web.evaluateJavaScript("""
                window.marknote.editor.commands.blur();
                function textX(){const h=document.querySelector('.tiptap h2'),text=[...h.childNodes].find(n=>n.nodeType===3);const r=document.createRange();r.selectNodeContents(text);return r.getBoundingClientRect().left;}
                window.beforeHeadingX=textX();
                let pos=0;window.marknote.editor.state.doc.descendants((node,at)=>{if(!pos&&node.type.name==='heading'&&node.attrs.level===2)pos=at+1;});
                window.marknote.editor.commands.focus(pos);true
                """) as? Bool
                guard ready == true else{finish(false,"heading focus failed");return}
                try await Task.sleep(nanoseconds:200_000_000)
                let layout=try await web.evaluateJavaScript("""
                (()=>{const main=document.querySelector('main').getBoundingClientRect(),toolbar=document.querySelector('.toolbar-inner').getBoundingClientRect(),h2=document.querySelector('.tiptap h2'),marker=h2.querySelector('.syntax-prefix');return !!marker&&Math.abs(textX()-window.beforeHeadingX)<0.5&&marker.getBoundingClientRect().right<h2.getBoundingClientRect().left&&Math.abs(main.left-toolbar.left)<1&&getComputedStyle(h2).borderBottomWidth==='0px'&&getComputedStyle(h2).fontSize==='24px'&&h2.getBoundingClientRect().top-document.querySelector('.tiptap h1').getBoundingClientRect().bottom<=18&&Math.abs((marker.getBoundingClientRect().top+marker.getBoundingClientRect().bottom)/2-(h2.getBoundingClientRect().top+17.4))<1;})()
                """) as? Bool
                guard layout == true else{finish(false,"heading movement, marker gutter or toolbar alignment failed");return}
                let image=try await web.takeSnapshot(configuration:nil)
                if let tiff=image.tiffRepresentation,let bitmap=NSBitmapImageRep(data:tiff){try? bitmap.representation(using:.png,properties:[:])?.write(to:URL(fileURLWithPath:".build/manual/writing-layout.png"))}
                _=try await web.evaluateJavaScript("document.body.style.paddingBottom='800px';const headings=[...document.querySelectorAll('.tiptap h2')];window.scrollTo(0,headings[headings.length-1].getBoundingClientRect().top+scrollY-100);true")
                try await Task.sleep(nanoseconds:200_000_000)
                let outlineOK=try await web.evaluateJavaScript("window.marknote.activeHeading===window.marknote.getMarkdown().split('\\n').findIndex(line=>line==='## 最后章节')+1") as? Bool
                guard outlineOK==true else{finish(false,"scroll outline tracking failed");return}
                _=try await web.evaluateJavaScript("document.body.style.paddingBottom='';window.scrollTo(0,0);true")
                NotificationCenter.default.post(name:.toggleFocusMode,object:nil)
                try await Task.sleep(nanoseconds:250_000_000)
                let focused=try await web.evaluateJavaScript("document.body.classList.contains('focus-mode')&&getComputedStyle(document.querySelector('#toolbar')).display==='none'") as? Bool
                guard focused==true,find(host,SidebarResizeView.self)==nil else{finish(false,"focus mode did not hide sidebar/toolbar");return}
                NotificationCenter.default.post(name:.toggleFocusMode,object:nil)
                try await Task.sleep(nanoseconds:200_000_000)
                let after=try await web.evaluateJavaScript("window.marknote.getMarkdown()") as? String
                guard after==baseline,model.content==text,find(host,SidebarResizeView.self) != nil else{finish(false,"focus restore lost content or sidebar");return}
                window.setContentSize(NSSize(width:720,height:520));try await Task.sleep(nanoseconds:150_000_000)
                let fits=try await web.evaluateJavaScript("document.documentElement.scrollWidth<=innerWidth+1") as? Bool
                guard fits==true else{finish(false,"small window overflow");return}
                finish(true,"heading text stable with markers in gutter, toolbar aligned, title hierarchy, focus mode restoration, small window layout and unchanged Markdown")
            }catch{finish(false,"\(error)")}
        }
        DispatchQueue.main.asyncAfter(deadline:.now()+20){finish(false,"timed out")};app.run()
    }
}
