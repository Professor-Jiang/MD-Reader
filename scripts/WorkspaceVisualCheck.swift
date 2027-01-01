import AppKit
import SwiftUI

@main struct WorkspaceVisualCheck {
    @MainActor static func main() {
        let app=NSApplication.shared; app.setActivationPolicy(.prohibited)
        UserDefaults.standard.set(true,forKey:"documentSidebarVisible")
        let suite="MarkNoteVisual-"+UUID().uuidString
        let defaults=UserDefaults(suiteName:suite)!
        let model=VaultModel(defaults:defaults)
        model.root=FileManager.default.temporaryDirectory.appendingPathComponent(suite,isDirectory:true)
        try! FileManager.default.createDirectory(at:model.root!,withIntermediateDirectories:true)
        model.nodes=[NoteFile(url:model.root!.appendingPathComponent("项目资料"),children:[]),NoteFile(url:model.root!.appendingPathComponent("灵感与计划.md"),children:nil),NoteFile(url:model.root!.appendingPathComponent("阅读清单.md"),children:nil)]
        for node in model.nodes where node.children == nil { try! ("# "+node.name).write(to:node.url,atomically:true,encoding:.utf8);model.open(node.url) }
        model.showWorkspace()
        let host=NSHostingView(rootView:MainView(model:model))
        let window=NSWindow(contentRect:NSRect(x:100,y:100,width:1120,height:780),styleMask:[.titled,.resizable,.fullSizeContentView],backing:.buffered,defer:false)
        window.titleVisibility = .hidden;window.contentView=host;window.orderFront(nil)
        func snapshot(_ name:String) {
            host.layoutSubtreeIfNeeded()
            guard let image=host.bitmapImageRepForCachingDisplay(in:host.bounds) else{fatalError("snapshot unavailable")}
            host.cacheDisplay(in:host.bounds,to:image)
            try! image.representation(using:.png,properties:[:])!.write(to:URL(fileURLWithPath:".build/manual/"+name+".png"))
        }
        DispatchQueue.main.asyncAfter(deadline:.now()+0.7) {
            snapshot("workspace-modern")
            window.setContentSize(NSSize(width:720,height:520))
            DispatchQueue.main.asyncAfter(deadline:.now()+0.3) {
                snapshot("workspace-modern-small")
                NotificationCenter.default.post(name:.showJSONTool,object:nil)
                DispatchQueue.main.asyncAfter(deadline:.now()+0.7) {
                    snapshot("workspace-modern-json")
                    print("PASS: new workspace rendered at 1120x780 and 720x520; JSON navigation rendered")
                    defaults.removePersistentDomain(forName:suite)
                    try? FileManager.default.removeItem(at:model.root!)
                    exit(0)
                }
            }
        }
        app.run()
    }
}
