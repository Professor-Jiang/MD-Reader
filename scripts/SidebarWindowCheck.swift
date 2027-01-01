import AppKit
import SwiftUI
import WebKit

@main struct SidebarWindowCheck {
    static func main() {
        let app=NSApplication.shared
        app.setActivationPolicy(.regular)
        app.activate(ignoringOtherApps:true)
        UserDefaults.standard.set(true,forKey:"documentSidebarVisible")
        UserDefaults.standard.set(250.0,forKey:"documentSidebarWidth")
        let window=NSWindow(contentRect:NSRect(x:100,y:100,width:1000,height:720),styleMask:[.titled,.resizable,.closable],backing:.buffered,defer:false)
        let model=VaultModel()
        model.root=URL(fileURLWithPath:"/tmp/MarkNote-window-fixture",isDirectory:true)
        model.selected=model.root!.appendingPathComponent("布局验证.md")
        model.content="# 布局验证\n\n需要在侧栏调宽时保留的正文内容。"
        model.editing=true
        window.contentView=NSHostingView(rootView:MainView(model:model))
        window.makeKeyAndOrderFront(nil)
        func find(_ view:NSView)->SidebarResizeView? {
            if let divider=view as? SidebarResizeView{return divider}
            return view.subviews.lazy.compactMap(find).first
        }
        func findWeb(_ view:NSView)->WKWebView? {
            if let web=view as? WKWebView{return web}
            return view.subviews.lazy.compactMap(findWeb).first
        }
        func sendDrag(_ divider:SidebarResizeView,delta:CGFloat) {
            let point=divider.convert(NSPoint(x:divider.bounds.midX,y:divider.bounds.midY),to:nil)
            let local=window.contentView!.convert(point,from:nil)
            let hit=window.contentView!.hitTest(local)
            print("HIT: \(String(describing:hit.map{type(of:$0)})), divider=\(divider.frame), point=\(point)")
            func event(_ kind:NSEvent.EventType,_ x:CGFloat)->NSEvent {
                NSEvent.mouseEvent(with:kind,location:NSPoint(x:x,y:point.y),modifierFlags:[],timestamp:ProcessInfo.processInfo.systemUptime,windowNumber:window.windowNumber,context:nil,eventNumber:0,clickCount:1,pressure:1)!
            }
            app.postEvent(event(.leftMouseDown,point.x),atStart:false)
            app.postEvent(event(.leftMouseDragged,point.x+delta),atStart:false)
            app.postEvent(event(.leftMouseUp,point.x+delta),atStart:false)

        }
        DispatchQueue.main.asyncAfter(deadline:.now()+0.5) {
            guard let divider=find(window.contentView!) else {print("FAIL: no divider in full MainView");exit(1)}
            print("BEFORE: stored=\(UserDefaults.standard.double(forKey:"documentSidebarWidth")), frame=\(divider.convert(divider.bounds,to:window.contentView))")
            let initialWebWidth=findWeb(window.contentView!)?.bounds.width ?? 0
            sendDrag(divider,delta:100)
            DispatchQueue.main.asyncAfter(deadline:.now()+0.5) {
                let width=UserDefaults.standard.double(forKey:"documentSidebarWidth")
                let rect=divider.convert(divider.bounds,to:window.contentView)
                print("AFTER: stored=\(width), frame=\(rect)")
                guard abs(width-350)<1,abs(rect.minX-350)<2, let web=findWeb(window.contentView!), abs(initialWebWidth-web.bounds.width-100)<2 else {print("FAIL: full-window right drag did not resize sidebar");exit(1)}
                sendDrag(divider,delta:-120)
                DispatchQueue.main.asyncAfter(deadline:.now()+0.5) {
                    let width=UserDefaults.standard.double(forKey:"documentSidebarWidth")
                    let rect=divider.convert(divider.bounds,to:window.contentView)
                    guard abs(width-230)<1,abs(rect.minX-230)<2 else {print("FAIL: full-window left drag did not resize sidebar, stored=\(width), frame=\(rect)");exit(1)}
                    guard let web=findWeb(window.contentView!),abs(web.bounds.width-initialWebWidth-20)<2 else {print("FAIL: editor did not gain width after left drag");exit(1)}
                    web.evaluateJavaScript("({width:innerWidth,ready:!!window.marknote,text:window.marknote?.getMarkdown()})") {result,error in
                        guard error == nil,let result=result as? [String:Any],let actual=result["width"] as? Double,abs(actual-web.bounds.width)<2,result["ready"] as? Bool == true,(result["text"] as? String)?.contains("需要在侧栏调宽时保留的正文内容") == true else {print("FAIL: WebKit did not resize or retain content: \(String(describing:result)) \(String(describing:error))");exit(1)}
                        print("PASS: full SwiftUI window drags 250→350→230, sidebar edge visibly moves, WebKit width follows and document content survives")
                        exit(0)
                    }
                }
            }
        }
        DispatchQueue.main.asyncAfter(deadline:.now()+8){print("FAIL: full-window drag timed out");exit(1)}
        app.run()
    }
}
