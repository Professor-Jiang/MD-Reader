import SwiftUI
import AppKit

struct SidebarResizeHandle: NSViewRepresentable {
    @Binding var width: Double
    let maximum: CGFloat
    func makeNSView(context: Context) -> SidebarResizeView { SidebarResizeView() }
    func updateNSView(_ view: SidebarResizeView, context: Context) {
        view.sidebarWidth = width
        view.maximum = Double(maximum)
        view.onWidthChanged = { width = $0 }
        view.setAccessibilityValue("\(Int(width)) 点")
    }
}

// Handle mouse events in the native view itself. A cursor-only NSView behind a
// SwiftUI gesture can leave the divider participating in titlebar/window dragging.
final class SidebarResizeView: NSView {
    var sidebarWidth = 250.0
    var maximum = 520.0
    var onWidthChanged: ((Double) -> Void)?
    private var startX: CGFloat?
    private var startWidth = 250.0
    private var hovering = false
    private var tracking: NSTrackingArea?
    override var intrinsicContentSize: NSSize { NSSize(width: 8, height: NSView.noIntrinsicMetric) }
    override var mouseDownCanMoveWindow: Bool { false }
    override func acceptsFirstMouse(for event: NSEvent?) -> Bool { true }
    override func resetCursorRects() { addCursorRect(bounds, cursor: .resizeLeftRight) }
    override func updateTrackingAreas() {
        if let tracking { removeTrackingArea(tracking) }
        tracking = NSTrackingArea(rect: bounds, options: [.mouseEnteredAndExited, .activeInActiveApp, .inVisibleRect], owner: self)
        if let tracking { addTrackingArea(tracking) }
        super.updateTrackingAreas()
    }
    override func mouseEntered(with event: NSEvent) { hovering = true; needsDisplay = true }
    override func mouseExited(with event: NSEvent) { hovering = false; needsDisplay = true }
    override func mouseDown(with event: NSEvent) {
        #if SIDEBAR_RESIZE_TRACE
        print("RESIZE mouseDown", event.locationInWindow)
        #endif
        startX = window?.convertPoint(toScreen: event.locationInWindow).x ?? event.locationInWindow.x
        startWidth = min(max(190, sidebarWidth), maximum)
        needsDisplay = true
    }
    override func mouseDragged(with event: NSEvent) {
        #if SIDEBAR_RESIZE_TRACE
        print("RESIZE mouseDragged", event.locationInWindow, "start", startX as Any)
        #endif
        guard let startX else { return }
        let x = window?.convertPoint(toScreen: event.locationInWindow).x ?? event.locationInWindow.x
        sidebarWidth = min(max(190, startWidth + Double(x - startX)), maximum)
        onWidthChanged?(sidebarWidth)
        setAccessibilityValue("\(Int(sidebarWidth)) 点")
        needsDisplay = true
    }
    override func mouseUp(with event: NSEvent) {
        #if SIDEBAR_RESIZE_TRACE
        print("RESIZE mouseUp", event.locationInWindow)
        #endif
        startX = nil; needsDisplay = true }
    override func draw(_ dirtyRect: NSRect) {
        if hovering || startX != nil { NSColor.controlAccentColor.withAlphaComponent(0.2).setFill(); bounds.fill() }
        NSColor.separatorColor.withAlphaComponent(hovering || startX != nil ? 0.6 : 0).setFill()
        NSRect(x: bounds.midX - 0.5, y: 0, width: 1, height: bounds.height).fill()
    }
    override init(frame frameRect: NSRect) {
        super.init(frame: frameRect)
        toolTip = "左右拖动，调整侧栏宽度"
        setAccessibilityElement(true); setAccessibilityRole(.splitter); setAccessibilityLabel("调整侧栏宽度")
    }
    required init?(coder: NSCoder) { fatalError("init(coder:) has not been implemented") }
}
