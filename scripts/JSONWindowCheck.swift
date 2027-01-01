import AppKit
import SwiftUI
import WebKit

@main struct JSONWindowCheck {
    static func main(){
        let app=NSApplication.shared;app.setActivationPolicy(.prohibited)
        UserDefaults.standard.set(true,forKey:"documentSidebarVisible")
        let model=VaultModel();let original="# 原来的笔记\n\n切换 JSON 工具不应修改这段内容。"
        model.root=URL(fileURLWithPath:"/tmp/MarkNote-json-window",isDirectory:true);model.selected=model.root!.appendingPathComponent("note.md");model.content=original;model.editing=true
        let window=NSWindow(contentRect:NSRect(x:100,y:100,width:1220,height:820),styleMask:[.titled,.resizable],backing:.buffered,defer:false)
        window.contentView=NSHostingView(rootView:MainView(model:model));window.makeKeyAndOrderFront(nil)
        func jsonView(_ view:NSView)->JSONDropWebView? {if let web=view as? JSONDropWebView{return web};return view.subviews.lazy.compactMap(jsonView).first}
        func noteView(_ view:NSView)->DocumentDropWebView? {if let web=view as? DocumentDropWebView{return web};return view.subviews.lazy.compactMap(noteView).first}
        DispatchQueue.main.asyncAfter(deadline:.now()+0.6){
            NotificationCenter.default.post(name:.showJSONTool,object:nil)
            DispatchQueue.main.asyncAfter(deadline:.now()+0.7){
                guard let web=jsonView(window.contentView!) else{print("FAIL: global JSON navigation did not open");exit(1)}
                web.evaluateJavaScript(#"""
                window.jsonTool.input.dispatch({changes:{from:0,to:window.jsonTool.input.state.doc.length,insert:'{"draft":12345678901234567890}'}});window.jsonTool.refresh();true
                """#){_,error in
                    guard error==nil else{print("FAIL: JSON edit \(String(describing:error))");exit(1)}
                    DispatchQueue.main.asyncAfter(deadline:.now()+0.2){
                        NotificationCenter.default.post(name:.focusSearch,object:nil)
                        DispatchQueue.main.asyncAfter(deadline:.now()+0.3){
                            guard noteView(window.contentView!) != nil,model.content==original else{print("FAIL: note content/navigation changed");exit(1)}
                            NotificationCenter.default.post(name:.showJSONTool,object:nil)
                            DispatchQueue.main.asyncAfter(deadline:.now()+0.5){
                                guard let web=jsonView(window.contentView!) else{print("FAIL: JSON reopen failed");exit(1)}
                                web.evaluateJavaScript("window.jsonTool.input.state.doc.toString()"){result,error in
                                    guard error==nil,result as? String == "{\"draft\":12345678901234567890}",model.content==original else{print("FAIL: JSON draft did not survive navigation \(String(describing:result))");exit(1)}
                                    print("PASS: full window global JSON entry, input native bridge, switch to note and back, independent draft retained, note unchanged")
                                    exit(0)
                                }
                            }
                        }
                    }
                }
            }
        }
        DispatchQueue.main.asyncAfter(deadline:.now()+12){print("FAIL: JSON window timed out");exit(1)}
        app.run()
    }
}
