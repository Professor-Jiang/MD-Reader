import AppKit
import SwiftUI

@main struct WindowChromeCheck {
@MainActor static func main() {
let app = NSApplication.shared
app.setActivationPolicy(.prohibited)
let model = VaultModel()
let host = NSHostingView(rootView: MainView(model: model))
let window = NSWindow(contentRect: NSRect(x: 120,y: 120,width: 1050,height: 720), styleMask: [.titled,.resizable,.closable,.fullSizeContentView], backing: .buffered,defer:false)
window.titleVisibility = .hidden
window.contentView = host
window.orderFront(nil)
func find(_ view: NSView) -> WindowDragView? {
    if let drag = view as? WindowDragView { return drag }
    return view.subviews.compactMap { find($0) }.first
}
DispatchQueue.main.asyncAfter(deadline:.now()+0.5) {
    NotificationCenter.default.post(name:.showJSONTool,object:nil)
    DispatchQueue.main.asyncAfter(deadline:.now()+0.5) {
        host.layoutSubtreeIfNeeded()
        guard let drag = find(host) else { fatalError("Missing header drag region") }
        precondition(drag.bounds.height < 60,"JSON header is still too tall")
        let point = drag.convert(NSPoint(x:drag.bounds.midX,y:drag.bounds.midY),to:host.superview)
        let hit = host.hitTest(point)
        precondition(hit === drag,"Header empty area does not route mouse events to drag handler: \(String(describing:hit))")
        let initial = window.frame
        let event = NSEvent.mouseEvent(with:.leftMouseDown, location:drag.convert(NSPoint(x:drag.bounds.midX,y:drag.bounds.midY),to:nil),modifierFlags:[],timestamp:0,windowNumber:window.windowNumber,context:nil,eventNumber:1,clickCount:2,pressure:1)!
        drag.mouseDown(with:event)
        precondition(window.frame == window.screen!.visibleFrame,"Double-click did not fill desktop")
        drag.mouseDown(with:event)
        precondition(window.frame == initial,"Second double-click did not restore original size")
        // Dispatch through NSApplication so the real local titlebar monitor is exercised.
        let top = window.contentView!.superview!.bounds.maxY
        let titlePoint = NSPoint(x: window.frame.width / 2, y: top - 6)
        precondition(WindowChrome.shared.isTitlebarBlank(titlePoint, in: window),"Top strip excluded")
        if let close = window.standardWindowButton(.closeButton) {
            let center = close.convert(NSPoint(x:close.bounds.midX,y:close.bounds.midY),to:nil)
            precondition(!WindowChrome.shared.isTitlebarBlank(center,in:window),"Traffic lights intercepted")
        }
        let topEvent = NSEvent.mouseEvent(with:.leftMouseDown,location:titlePoint,modifierFlags:[],timestamp:1,windowNumber:window.windowNumber,context:nil,eventNumber:2,clickCount:2,pressure:1)!
        app.postEvent(topEvent,atStart:true)
        DispatchQueue.main.asyncAfter(deadline:.now()+0.3) {
            precondition(window.frame == window.screen!.visibleFrame,"Real top titlebar event did not maximize")
            let restoreEvent = NSEvent.mouseEvent(with:.leftMouseDown,location:NSPoint(x:window.frame.width/2,y:window.contentView!.superview!.bounds.maxY-6),modifierFlags:[],timestamp:2,windowNumber:window.windowNumber,context:nil,eventNumber:3,clickCount:2,pressure:1)!
            app.postEvent(restoreEvent,atStart:true)
            DispatchQueue.main.asyncAfter(deadline:.now()+0.3) {
            precondition(window.frame == initial,"Real top titlebar event did not restore")
            print("PASS: top native titlebar event dispatch, traffic light exclusions, compact JSON header, native header hit testing, double-click desktop sizing and restoration")
        exit(0)
            }
        }
    }
}
app.run()

}
}
