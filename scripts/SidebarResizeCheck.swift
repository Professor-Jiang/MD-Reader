import AppKit

@main struct SidebarResizeCheck {
    @MainActor static func main() {
        let app = NSApplication.shared
        app.setActivationPolicy(.prohibited)
        let window = NSWindow(contentRect: NSRect(x:100,y:100,width:800,height:500), styleMask:[.titled], backing:.buffered, defer:false)
        let divider = SidebarResizeView(frame:NSRect(x:250,y:0,width:8,height:500))
        window.contentView!.addSubview(divider)
        precondition(window.contentView!.hitTest(NSPoint(x:254,y:200)) === divider)
        precondition(!divider.mouseDownCanMoveWindow)
        divider.sidebarWidth=250;divider.maximum=520
        var updates:[Double]=[];divider.onWidthChanged={updates.append($0)}
        func event(_ type:NSEvent.EventType,_ x:CGFloat)->NSEvent {
            NSEvent.mouseEvent(with:type,location:NSPoint(x:x,y:200),modifierFlags:[],timestamp:0,windowNumber:window.windowNumber,context:nil,eventNumber:0,clickCount:1,pressure:1)!
        }
        divider.mouseDown(with:event(.leftMouseDown,254))
        divider.mouseDragged(with:event(.leftMouseDragged,354))
        precondition(divider.sidebarWidth==350)
        divider.mouseDragged(with:event(.leftMouseDragged,154))
        precondition(divider.sidebarWidth==190)
        divider.mouseDragged(with:event(.leftMouseDragged,654))
        precondition(divider.sidebarWidth==520)
        divider.mouseUp(with:event(.leftMouseUp,654))
        divider.maximum=300
        divider.mouseDown(with:event(.leftMouseDown,254))
        divider.mouseDragged(with:event(.leftMouseDragged,274))
        precondition(divider.sidebarWidth==300)
        divider.mouseUp(with:event(.leftMouseUp,274))
        precondition(updates == [350,190,520,300])
        print("PASS: native splitter receives pointer events, drags right and left, clamps width, respects narrow-window maximum, does not move the window")
    }
}
