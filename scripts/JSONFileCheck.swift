import AppKit
import Foundation

@main struct JSONFileCheck {
    @MainActor static func main() throws {
        NSApplication.shared.setActivationPolicy(.prohibited)
        let folder=FileManager.default.temporaryDirectory.appendingPathComponent("MarkNote-JSON-"+UUID().uuidString)
        try FileManager.default.createDirectory(at:folder,withIntermediateDirectories:true)
        defer{try? FileManager.default.removeItem(at:folder)}
        let file=folder.appendingPathComponent("example.JSON"),bad=folder.appendingPathComponent("bad.json"),large=folder.appendingPathComponent("large.json")
        let original=Data([0xef,0xbb,0xbf])+Data("{\"id\":900719925474099312345}".utf8)
        try original.write(to:file)
        let model=JSONToolModel()
        precondition(model.open(file));precondition(model.text=="{\"id\":900719925474099312345}")
        model.text="changed draft"
        let disk=try Data(contentsOf:file);precondition(disk==original)
        try Data([0xff,0xff]).write(to:bad);precondition(!model.open(bad));precondition(model.text=="changed draft")
        try Data(count:21*1024*1024).write(to:large);precondition(!model.open(large));precondition(model.text=="changed draft")
        let board=NSPasteboard(name:NSPasteboard.Name("MarkNote-JSON-check-"+UUID().uuidString));defer{board.releaseGlobally()}
        let image=folder.appendingPathComponent("image.png"),note=folder.appendingPathComponent("note.md")
        board.writeObjects([file as NSURL,image as NSURL,note as NSURL])
        precondition(JSONDropWebView.jsonURLs(on:board)==[file])
        precondition(DocumentDropWebView.documentURLs(on:board,includeJSON:true)==[file,note])
        precondition(DocumentDropWebView.markdownURLs(on:board)==[note])
        print("PASS: JSON UTF-8/BOM loading, precise number text, original file untouched, unreadable/oversize drops retain draft, file routing separates JSON/Markdown/images")
    }
}
