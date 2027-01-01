import AppKit
import SwiftUI

struct WindowDragArea: NSViewRepresentable {
    func makeNSView(context: Context) -> WindowDragView { WindowDragView() }
    func updateNSView(_ view: WindowDragView, context: Context) {}
}

// A hidden SwiftUI titlebar still has its own native hit region above our header.
// Observe that strip before AppKit's user-configurable titlebar action consumes it.
final class WindowChrome {
    static let shared = WindowChrome()
    private let windows = NSHashTable<NSWindow>.weakObjects()
    private let savedFrames = NSMapTable<NSWindow, NSValue>.weakToStrongObjects()
    private var monitor: Any?
    func register(_ window: NSWindow) {
        windows.add(window)
        guard monitor == nil else { return }
        monitor = NSEvent.addLocalMonitorForEvents(matching: .leftMouseDown) { [weak self] event in
            guard let self, let window = event.window, self.windows.contains(window), event.clickCount == 2,
                  self.isTitlebarBlank(event.locationInWindow, in: window) else { return event }
            self.toggleDesktopSize(window)
            return nil
        }
    }
    func isTitlebarBlank(_ point: NSPoint, in window: NSWindow) -> Bool {
        let top = window.contentView?.superview?.bounds.maxY ?? window.frame.height
        let stripHeight = max(28, top - window.contentLayoutRect.maxY)
        guard point.y >= top - stripHeight, point.y <= top else { return false }
        for type in [NSWindow.ButtonType.closeButton, .miniaturizeButton, .zoomButton] {
            if let button = window.standardWindowButton(type), !button.isHidden,
               button.convert(button.bounds.insetBy(dx: -4, dy: -4), to: nil).contains(point) { return false }
        }
        return true
    }
    func toggleDesktopSize(_ window: NSWindow) {
        guard !window.styleMask.contains(.fullScreen), let screen = window.screen else { return }
        let target = screen.visibleFrame, current = window.frame
        let fillsDesktop = abs(current.minX-target.minX)<2 && abs(current.minY-target.minY)<2 && abs(current.width-target.width)<2 && abs(current.height-target.height)<2
        if fillsDesktop, let saved = savedFrames.object(forKey: window) {
            window.setFrame(saved.rectValue, display: true)
            savedFrames.removeObject(forKey: window)
        } else if !fillsDesktop {
            savedFrames.setObject(NSValue(rect: current), forKey: window)
            window.setFrame(target, display: true)
        }
    }
}

final class WindowDragView: NSView {
    override var mouseDownCanMoveWindow: Bool { false }
    override func acceptsFirstMouse(for event: NSEvent?) -> Bool { true }
    override func viewDidMoveToWindow() {
        super.viewDidMoveToWindow()
        if let window { WindowChrome.shared.register(window); QuickCardWindow.shared.registerWorkspace(window) }
    }
    override func mouseDown(with event: NSEvent) {
        guard let window else { return }
        if event.clickCount == 2 { WindowChrome.shared.toggleDesktopSize(window) }
        else { window.performDrag(with: event) }
    }
}
