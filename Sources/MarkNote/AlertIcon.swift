import AppKit

extension NSAlert {
    func useMarkNoteIcon() {
        if let url = Bundle.main.url(forResource: "MarkNote", withExtension: "icns"),
           let image = NSImage(contentsOf: url) {
            icon = image
            return
        }
        #if SWIFT_PACKAGE
        if let url = Bundle.module.url(forResource: "MarkNote", withExtension: "icns"),
           let image = NSImage(contentsOf: url) { icon = image }
        #endif
    }
}
