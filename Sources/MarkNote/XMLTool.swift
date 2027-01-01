import SwiftUI
import AppKit
import Foundation

private struct XMLBranch: Identifiable {
    let id = UUID()
    let name: String
    let attributes: String
    var text = ""
    var children: [XMLBranch] = []
}
private class XMLTreeParser: NSObject, XMLParserDelegate {
    var roots: [XMLBranch] = []
    var stack: [XMLBranch] = []
    func parser(_ parser: XMLParser, didStartElement name: String, namespaceURI: String?, qualifiedName: String?, attributes: [String:String]) {
        stack.append(XMLBranch(name: name, attributes: attributes.sorted { $0.key < $1.key }.map { "\($0.key)=\"\($0.value)\"" }.joined(separator: " ")))
    }
    func parser(_ parser: XMLParser, foundCharacters string: String) {
        if !stack.isEmpty { stack[stack.count-1].text += string }
    }
    func parser(_ parser: XMLParser, didEndElement name: String, namespaceURI: String?, qualifiedName: String?) {
        guard let node = stack.popLast() else { return }
        if stack.isEmpty { roots.append(node) } else { stack[stack.count-1].children.append(node) }
    }
}
private struct XMLTreeRow: View {
    let node: XMLBranch
    @State private var expanded = false
    var body: some View {
        if node.children.isEmpty {
            label.padding(.vertical, 4).padding(.leading, 16)
        } else {
            VStack(alignment: .leading, spacing: 3) {
                Button { expanded.toggle() } label: {
                    HStack(alignment: .top, spacing: 6) {
                        Image(systemName: expanded ? "chevron.down" : "chevron.right").font(.system(size: 10)).frame(width: 14)
                        label
                    }
                }.buttonStyle(.plain)
                if expanded {
                    ForEach(node.children) { child in XMLTreeRow(node: child).padding(.leading, 20) }
                }
            }
        }
    }
    private var label: some View {
        VStack(alignment: .leading, spacing: 3) {
            Text("<" + node.name + (node.attributes.isEmpty ? "" : " " + node.attributes) + ">")
                .foregroundStyle(.secondary)
            if !node.text.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty {
                Text(node.text).textSelection(.enabled)
            }
        }.font(.system(size: 12, design: .monospaced))
    }
}
struct XMLToolView: View {
    @Binding var text: String
    @State private var roots: [XMLBranch] = []
    @State private var status = "等待输入 XML"
    @State private var stacked = false
    private func parse() {
        guard !text.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty else { roots = []; status = "等待输入 XML"; return }
        let delegate = XMLTreeParser()
        let parser = XMLParser(data: Data(normalized(text).utf8))
        parser.shouldResolveExternalEntities = false
        parser.delegate = delegate
        if parser.parse() { roots = delegate.roots; status = "XML 有效" }
        else { roots = []; status = "第 \(parser.lineNumber) 行，第 \(parser.columnNumber) 列：\(parser.parserError?.localizedDescription ?? "格式错误")" }
    }
    private func normalized(_ input: String) -> String {
        var value = input.trimmingCharacters(in: .whitespacesAndNewlines)
        for _ in 0..<5 {
            let probe = XMLParser(data: Data(value.utf8))
            probe.shouldResolveExternalEntities = false
            if probe.parse() { break }
            let next = value.replacingOccurrences(of: "\\\\", with: "\\")
                .replacingOccurrences(of: "\\\"", with: "\"")
                .replacingOccurrences(of: "\\n", with: "\n")
                .replacingOccurrences(of: "\\r", with: "\r")
                .replacingOccurrences(of: "\\t", with: "\t")
            if next == value { break }
            value = next
        }
        return value
    }
    private func format() {
        do {
            let doc = try XMLDocument(xmlString: normalized(text), options: [.nodeLoadExternalEntitiesNever])
            text = doc.xmlString(options: [.nodePrettyPrint])
        } catch { status = error.localizedDescription }
    }
    private func open() {
        let panel = NSOpenPanel(); panel.allowedFileTypes = ["xml"]
        if panel.runModal() == .OK, let url = panel.url {
            do { text = try String(contentsOf: url, encoding: .utf8) } catch { status = error.localizedDescription }
        }
    }
    private func save() {
        let panel = NSSavePanel(); panel.allowedFileTypes = ["xml"]; panel.nameFieldStringValue = "document.xml"
        if panel.runModal() == .OK, let url = panel.url {
            do { try Data(text.utf8).write(to: url, options: .atomic); status = "已保存" } catch { status = error.localizedDescription }
        }
    }
    var body: some View {
        VStack(alignment: .leading, spacing: 12) {
            HStack {
                Button("格式化", action: format)
                Button("压缩") {
                    do {
                        let doc = try XMLDocument(xmlString: normalized(text), options: [.nodeLoadExternalEntitiesNever])
                        text = doc.xmlString(options: [])
                    } catch { status = error.localizedDescription }
                }
                Spacer()
                Button("打开文件", action: open)
                Button("粘贴") { if let value = NSPasteboard.general.string(forType: .string) { text = value } }
                Button("保存为文件", action: save)
                Button("清空") { text = "" }
                Button(stacked ? "左右分栏" : "上下分栏") { stacked.toggle() }
            }
            if stacked {
                VSplitView { inputPane; treePane }
            } else {
                HSplitView { inputPane; treePane }
            }
            Text(status).font(.caption).foregroundStyle(.secondary).textSelection(.enabled)
        }.padding(20).onAppear(perform: parse).onChange(of: text) { _ in parse() }
    }
    private var inputPane: some View {
                VStack(alignment: .leading) {
                    Text("XML 输入").font(.headline)
                    TextEditor(text: $text).font(.system(size: 13, design: .monospaced)).padding(4)
                }.padding(10).frame(minWidth: 180, maxWidth: .infinity, maxHeight: .infinity)
    }
    private var treePane: some View {
                VStack(alignment: .leading) {
                    Text("树形视图").font(.headline)
                    if roots.isEmpty { Spacer(); Text("输入有效 XML 后显示结构").foregroundStyle(.secondary).frame(maxWidth: .infinity); Spacer() }
                    else { ScrollView { VStack(alignment: .leading) { ForEach(roots) { XMLTreeRow(node: $0) } }.frame(maxWidth: .infinity, alignment: .leading) } }
                }.padding(10).frame(minWidth: 180, maxWidth: .infinity, maxHeight: .infinity)
    }
}
