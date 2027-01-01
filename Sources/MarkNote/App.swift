import SwiftUI
import AppKit

@main struct MarkNoteApp: App {
    @StateObject private var model = VaultModel()
    @ObservedObject private var settings = AppSettings.shared
    @AppStorage("documentSidebarVisible") private var sidebarVisible = true
    @NSApplicationDelegateAdaptor(AppDelegate.self) private var delegate
    var body: some Scene {
        WindowGroup {
            MainView(model: model).frame(minWidth: 720, minHeight: 520)
                .onAppear { AppSettings.shared.applyAppearance(); delegate.model = model; if model.root == nil { model.restore() }; NSApp.setActivationPolicy(.regular); NSApp.windows.forEach { $0.titleVisibility = .hidden }; NSApp.activate(ignoringOtherApps: true) }
        }
        .windowStyle(.hiddenTitleBar)
        .commands {
            CommandGroup(replacing: .appSettings) {
                Button("设置…") { SettingsWindow.shared.show() }.keyboardShortcut(",", modifiers: .command)
            }
            CommandGroup(replacing: .newItem) {
                Button("新建笔记") { model.create(folder: false) }.keyboardShortcut("n")
                Button("打开笔记库…") { model.chooseVault() }.keyboardShortcut("o")
                Button("保存") { saveCurrent() }.keyboardShortcut("s")
            }
            CommandMenu("显示") {
                Button("切换专注模式") { NotificationCenter.default.post(name: .toggleFocusMode, object: nil) }.keyboardShortcut(.return, modifiers: [.command, .shift])
                Button(sidebarVisible ? "收起文档侧边栏" : "展开文档侧边栏") { sidebarVisible.toggle() }
                    .keyboardShortcut("s", modifiers: [.command, .control])
            }
            CommandMenu("卡片") {
                Button("灵感卡片") { NotificationCenter.default.post(name: .showCards, object: nil) }.keyboardShortcut("2", modifiers: [.command, .shift])
                Button("快捷记录") { QuickCardWindow.shared.show() }.keyboardShortcut("n", modifiers: [.command, .option])
            }
            CommandMenu("工具") {
                Button("JSON 工具") { NotificationCenter.default.post(name: .showJSONTool, object: nil) }
                    .keyboardShortcut("j", modifiers: [.command, .shift])
            }
            CommandMenu("笔记") {
                Button("阅读 / 编辑") { model.editing.toggle() }.keyboardShortcut("e")
                Button("搜索笔记") { NotificationCenter.default.post(name: .focusSearch, object: nil) }.keyboardShortcut("k")
                Divider()
                Group {
                Button("加粗") { command("bold") }.keyboardShortcut("b")
                Button("斜体") { command("italic") }.keyboardShortcut("i")
                Button("标题") { command("heading") }.keyboardShortcut("h", modifiers: [.command, .shift])
                Button("列表") { command("list") }.keyboardShortcut("l", modifiers: [.command, .shift])
                Button("代码块") { command("code") }.keyboardShortcut("c", modifiers: [.command, .shift])
                Button("插入表格") { command("table") }.keyboardShortcut("t", modifiers: [.command, .shift])
                Button("插入图片…") { command("image") }.keyboardShortcut("i", modifiers: [.command, .shift])
                Button("Markdown 源码 / 排版") { command("source") }.keyboardShortcut("m", modifiers: [.command, .shift])
                }
                Divider()
                Button("重建全文索引") { model.rebuildIndex() }
            }
        }
    }
    func saveCurrent() {
        if let input = NSApp.keyWindow?.firstResponder as? CardInputTextView, let window = input.window {
            window.makeFirstResponder(nil); _ = CardsStore.shared.flush(); window.makeFirstResponder(input)
        } else { model.save(); CardsStore.shared.flush() }
    }
    func command(_ value: String) {
        if let input = NSApp.keyWindow?.firstResponder as? CardInputTextView {
            let wraps: [String: (String, String)] = ["bold": ("**", "**"), "italic": ("*", "*"), "list": ("- ", ""), "code": ("\n```\n", "\n```\n"), "heading": ("## ", "")]
            if let pair = wraps[value] { input.wrap(prefix: pair.0, suffix: pair.1) }
            return
        }
        model.editing = true; NotificationCenter.default.post(name: .editorCommand, object: value) }
}
final class AppDelegate: NSObject, NSApplicationDelegate {
    weak var model: VaultModel?
    func applicationDidFinishLaunching(_ notification: Notification) {
        if let url = Bundle.main.url(forResource: "MarkNote", withExtension: "icns"), let icon = NSImage(contentsOf: url) {
            NSApp.applicationIconImage = icon
        }
    }
    func applicationShouldTerminate(_ sender: NSApplication) -> NSApplication.TerminateReply {
        for window in sender.windows where window.firstResponder is CardInputTextView { window.makeFirstResponder(nil) }
        guard model?.save() != false else { return .terminateCancel }
        guard CardsStore.shared.flush() else { QuickCardWindow.shared.show(); return .terminateCancel }
        return .terminateNow
    }
}
extension Notification.Name { static let focusSearch = Notification.Name("focusSearch"); static let showJSONTool = Notification.Name("showJSONTool"); static let toggleFocusMode = Notification.Name("toggleFocusMode") }
struct MainView: View {
    @ObservedObject var model: VaultModel
    @ObservedObject private var settings = AppSettings.shared
    @StateObject private var jsonTool = JSONToolModel()
    @StateObject private var workflow = WorkflowWorkspace()
    @ObservedObject private var cards = CardsStore.shared
    @State private var showingCards = false
    @State private var showingJSON = false
    @State private var showingXML = false
    @State private var xmlText = ""
    @State private var showingFlow = false
    @State private var headings: [Heading] = []
    @State private var tocPreference: Bool? = nil
    @State private var focusMode = false
    @State private var activeHeadingLine = 0
    @AppStorage("documentSidebarVisible") private var sidebarVisible = true
    @AppStorage("documentSidebarWidth") private var storedSidebarWidth = 250.0
    @State private var liveSidebarWidth = 250.0
    @State private var expandedFolders: Set<String> = []
    @State private var expandedCollections: Set<String> = ["documents"]
    @State private var hoveringSearch = false
    @State private var hoveringHeader = false
    @FocusState private var searching: Bool
    private var green: Color { AppPalette.accent }
    var body: some View {
        let requestedSidebarWidth = liveSidebarWidth
        let sidebarShown = sidebarVisible && !focusMode
        return GeometryReader { geometry in
        HStack(spacing: 0) {
            if sidebarShown {
                sidebar.frame(width: sidebarWidth(for: geometry.size.width, requested: requestedSidebarWidth))
                SidebarResizeHandle(width: $liveSidebarWidth, maximum: min(520, max(190, geometry.size.width - 420))).frame(width: 8).frame(maxHeight: .infinity)
            }
            VStack(spacing: 0) {
                if showingXML { HStack { Text("XML 工具").font(.headline); Spacer() }.padding(20) } else if !showingFlow && !focusMode { topbar }
                if showingXML { XMLToolView(text: $xmlText).frame(maxWidth: .infinity, maxHeight: .infinity) }
                else if showingFlow { WorkflowToolView(onBack: { showingFlow = false; model.showWorkspace() }, workspace: workflow).frame(maxWidth: .infinity, maxHeight: .infinity) }
                else if showingCards { CardsBoard(store: cards, model: model).frame(maxWidth: .infinity, maxHeight: .infinity) }
                else if showingJSON { JSONToolView(model: jsonTool).frame(minWidth: 0, maxWidth: .infinity, maxHeight: .infinity) }
                else if model.root == nil { welcome }
                else if model.selected == nil { empty }
                else {
                    HStack(spacing: 0) {
                        MarkdownEditor(model: model, headings: $headings, openJSON: { url in if model.save() { showingXML = false; showingCards = false; focusMode = false; showingFlow = false; showingJSON = true; jsonTool.open(url) } }, focusMode: focusMode, activeHeading: { line in if activeHeadingLine != line { activeHeadingLine = line } }).frame(minWidth: 0, maxWidth: .infinity, maxHeight: .infinity)
                        if (tocPreference ?? (geometry.size.width >= 1200 && headings.count >= 4)) && geometry.size.width >= 960 && !focusMode {
                            Divider()
                            ScrollView {
                                VStack(alignment: .leading, spacing: 16) {
                                    Text("文内目录").font(.caption).foregroundStyle(.secondary)
                                    ForEach(headings) { h in
                                        Button { model.targetLine = h.line } label: { Text(h.title).font(.system(size: 12, weight: activeHeadingLine == h.line ? .medium : .regular)).multilineTextAlignment(.leading).foregroundStyle(activeHeadingLine == h.line ? AppPalette.accent : Color.secondary).padding(.leading, CGFloat(max(0, h.level - 1)) * 8).padding(.vertical, 5).frame(maxWidth: .infinity, alignment: .leading).background(activeHeadingLine == h.line ? AppPalette.selection : Color.clear, in: RoundedRectangle(cornerRadius: 6)) }.buttonStyle(.plain)
                                    }
                                }.padding(20).frame(maxWidth: .infinity, alignment: .leading)
                            }.frame(width: 190)
                        }
                    }
                }
                if !showingXML && !showingFlow && !showingJSON && !showingCards && model.selected != nil && !focusMode {
                HStack {
                    Circle().fill(model.saveStatus == "保存失败" ? Color.red : model.saveStatus == "保存中…" ? Color.orange : Color.green.opacity(0.7)).frame(width: 5, height: 5)
                        .padding(7)
                        .help("\(model.saveStatus) · \(model.content.count) 字符 · UTF-8 · Markdown")
                        .accessibilityLabel(model.saveStatus)
                    Text(model.saveStatus).font(.system(size: 9, weight: model.saveStatus == "保存失败" ? .semibold : .regular)).foregroundStyle(model.saveStatus == "保存失败" ? Color.red : Color.secondary)
                    if model.saveStatus == "保存失败" { Button("重试") { model.save() }.buttonStyle(.plain).font(.system(size: 10)).foregroundStyle(.red) }
                    Spacer()
                }.padding(.horizontal, 22).frame(height: 22)
                }

            }.frame(minWidth: 0, maxWidth: .infinity, maxHeight: .infinity)
        }.background(AppPalette.paper).tint(green)
        .overlay(alignment: .topLeading) {
            if !focusMode { SidebarToggleButton(isVisible: $sidebarVisible)
                .padding(.leading, sidebarShown ? sidebarWidth(for: geometry.size.width, requested: requestedSidebarWidth) - 44 : 16)
                .padding(.top, 0) }
        }
        .overlay(alignment: .topTrailing) {
            if focusMode {
                Button {
                    focusMode = false
                } label: {
                    Image(systemName: "arrow.down.right.and.arrow.up.left")
                        .font(.system(size: 13)).frame(width: 28, height: 28)
                }
                .buttonStyle(.plain).foregroundStyle(.secondary)
                .help("退出沉浸阅读 Esc").accessibilityLabel("退出沉浸阅读")
                .padding(12)
            }
        }
        .onExitCommand { if focusMode { focusMode = false } }
        .onDrop(of: ["public.file-url"], delegate: MarkdownDocumentDropDelegate(model: model, openJSON: { url in if model.save() { showingXML = false; showingCards = false; focusMode = false; showingFlow = false; showingJSON = true; jsonTool.open(url) } }))
        }
        .preferredColorScheme(settings.colorScheme)
        .onAppear { liveSidebarWidth = storedSidebarWidth; _ = cards.attach(model.root); QuickCardWindow.shared.register(model: model) }
        .onChange(of: model.root) { _ = cards.attach($0) }
        .onReceive(NotificationCenter.default.publisher(for: .showCards)) { _ in if model.save() { showingXML = false; focusMode = false; showingFlow = false; showingJSON = false; showingCards = true; _ = cards.attach(model.root) } }
        .onChange(of: liveSidebarWidth) { storedSidebarWidth = $0 }
        .onOpenURL { url in
            if url.pathExtension.lowercased() == "json" { if model.save() { showingXML = false; showingCards = false; focusMode = false; showingFlow = false; showingJSON = true; jsonTool.open(url) } }
            else { showingJSON = false; model.openDroppedDocument(url) }
        }
        .onReceive(NotificationCenter.default.publisher(for: Notification.Name("didOpenNote"))) { event in if (event.object as? VaultModel) === model { showingXML = false; showingFlow = false; showingCards = false; showingJSON = false; activeHeadingLine = 0 } }
        .onChange(of: model.selected) { _ in showingXML = false; showingFlow = false; showingCards = false; showingJSON = false; activeHeadingLine = 0; if model.selected == nil { focusMode = false } }
        .onReceive(NotificationCenter.default.publisher(for: .toggleFocusMode)) { _ in
            if model.selected != nil && !showingJSON && !showingCards && !showingFlow && model.save() {
                if !focusMode { model.editing = false }
                focusMode.toggle()
            }
        }
        .onReceive(NotificationCenter.default.publisher(for: .showJSONTool)) { _ in if model.save() { showingXML = false; showingCards = false; focusMode = false; showingFlow = false; showingJSON = true } }
        .alert("MarkNote", isPresented: Binding(get: { model.message != nil }, set: { if !$0 { model.message = nil } })) { Button("知道了") { model.message = nil } } message: { Text(model.message ?? "") }
        .onReceive(NotificationCenter.default.publisher(for: .focusSearch)) { _ in
            sidebarVisible = true; showingXML = false; showingFlow = false; showingCards = false; showingJSON = false
            DispatchQueue.main.async { searching = true }
        }
    }
    private func sidebarWidth(for windowWidth: CGFloat, requested: Double) -> CGFloat {
        min(max(190, CGFloat(requested)), min(520, max(190, windowWidth - 420)))
    }
    private var sidebar: some View {
        VStack(alignment: .leading, spacing: 0) {
            HStack(spacing: 10) {
                Image(nsImage: NSImage(named: "MarkNote") ?? NSImage(contentsOf: Bundle.main.url(forResource: "MarkNote", withExtension: "icns") ?? URL(fileURLWithPath: "")) ?? NSImage())
                    .resizable().scaledToFit().frame(width: 34, height: 34)
                    .clipShape(RoundedRectangle(cornerRadius: 7))

                VStack(alignment: .leading, spacing: 2) {
                    Text("MarkNote").font(.system(size: 16, weight: .semibold, design: .rounded))
                    Text("本地工作空间").font(.system(size: 10, weight: .medium)).foregroundStyle(.secondary)
                }
                Spacer()
            }.padding(.top, 37).padding(.bottom, 22).padding(.horizontal, 20)
            HStack {
                Image(systemName: "magnifyingglass").foregroundStyle(.secondary)
                TextField("搜索笔记…", text: $model.query).textFieldStyle(.plain).focused($searching).onChange(of: model.query) { _ in model.search() }
                Text("⌘K").font(.system(size: 10)).foregroundStyle(.secondary).opacity(0.5)
            }.font(.system(size: 12)).padding(.horizontal, 10).padding(.vertical, 9)
            .background(Color.primary.opacity(searching || hoveringSearch ? 0.075 : 0.045), in: RoundedRectangle(cornerRadius: 10))
            .overlay(RoundedRectangle(cornerRadius: 9).stroke(AppPalette.accent.opacity(searching ? 0.2 : 0), lineWidth: 1))
            .onHover { hoveringSearch = $0 }.help("搜索笔记 ⌘K · " + model.indexStatus).padding(.horizontal, 16)
            HStack(spacing: 8) {
                SidebarGlyph(kind: .library).foregroundStyle(AppPalette.accent)
                    .frame(width: 17, height: 17).frame(width: 20).accessibilityHidden(true)
                Text("笔记库").font(.system(size: 15, weight: .semibold))
                Spacer()
                Menu {
                    Button("新建文件夹") { model.create(folder: true) }
                    Button("切换笔记库…") { model.chooseVault() }
                    Button("重建索引") { model.rebuildIndex() }
                } label: { Image(systemName: "ellipsis").frame(width: 22, height: 22) }
                .menuStyle(.borderlessButton).menuIndicator(.hidden).frame(width: 22)
                .help("笔记库操作")
            }.padding(.horizontal, 20).padding(.top, 30).padding(.bottom, 10)
            ScrollView {
                VStack(alignment: .leading, spacing: 5) {
                    if !model.query.isEmpty {
                        Text("搜索结果 · \(model.hits.count)").font(.caption).foregroundStyle(.secondary).padding(.horizontal, 20)
                        ForEach(model.hits) { hit in
                            Button {
                                if let root = model.root { showingXML = false; showingFlow = false; showingCards = false; showingJSON = false; model.open(root.appendingPathComponent(hit.path), line: hit.line) }
                            } label: {
                                VStack(alignment: .leading, spacing: 4) {
                                    Text(hit.path).font(.system(size: 12, weight: .medium)).lineLimit(1)
                                    highlighted(hit.excerpt).font(.system(size: 11)).lineLimit(2).foregroundStyle(.secondary)
                                }.padding(9).frame(maxWidth: .infinity, alignment: .leading)
                            }.buttonStyle(.plain)
                        }
                    } else {
                        collectionHeader("MD 文档", icon: "doc.text", key: "documents", active: !showingFlow && !showingCards && !showingJSON) {
                            showingXML = false; showingFlow = false; showingCards = false; showingJSON = false
                        }
                        if expandedCollections.contains("documents") {
                            ForEach(visibleNodes(model.nodes.filter { !["cards", "workflows"].contains($0.url.lastPathComponent) })) { item in
                                SidebarRow(node: item.node, depth: item.depth, selected: !showingFlow && !showingCards && !showingJSON && model.selected == item.node.url, expanded: expandedFolders.contains(item.node.id)) {
                                    if item.node.children != nil || (try? item.node.url.resourceValues(forKeys: [.isDirectoryKey]).isDirectory) == true {
                                        if !expandedFolders.insert(item.node.id).inserted { expandedFolders.remove(item.node.id) }
                                    } else if model.save() { showingXML = false; showingFlow = false; showingCards = false; showingJSON = false; model.open(item.node.url) }
                                }
                                .contextMenu {
                                    if item.node.children != nil {
                                        Button("新建笔记") { model.create(folder: false, parent: item.node.url) }
                                        Button("新建文件夹") { model.create(folder: true, parent: item.node.url) }
                                    }
                                    Button("重命名…") { model.rename(item.node) }
                                    Button("移动到…") { model.moveDialog(item.node) }
                                    Button("在 Finder 中显示") { NSWorkspace.shared.activateFileViewerSelecting([item.node.url]) }
                                    Divider()
                                    Button("移到废纸篓…", role: .destructive) { model.trash(item.node) }
                                }
                            }
                        }
                        navigationItem("灵感卡片", icon: "lightbulb", shortcut: "⇧⌘2", active: showingCards) {
                            if model.save() { showingXML = false; focusMode = false; showingFlow = false; showingJSON = false; showingCards = true; _ = cards.attach(model.root) }
                        }
                        navigationItem("工作流", icon: "arrow.triangle.branch", shortcut: "", active: showingFlow) {
                            if model.save() { showingXML = false; showingCards = false; showingJSON = false; focusMode = false; showingFlow = true }
                        }
                    }
                }.padding(.horizontal, 10)
            }.frame(maxHeight: .infinity)
            VStack(alignment: .leading, spacing: 3) {
                Rectangle().fill(Color.primary.opacity(0.09)).frame(height: 1)
                    .padding(.horizontal, 8).padding(.bottom, 6)
                navigationItem("XML 工具", icon: "chevron.left.forwardslash.chevron.right", shortcut: "", active: showingXML) {
                    if model.save() { showingCards = false; focusMode = false; showingFlow = false; showingJSON = false; showingXML = true }
                }
                navigationItem("JSON 工具", icon: "curlybraces", shortcut: "⇧⌘J", active: showingJSON) {
                    if model.save() { showingXML = false; showingCards = false; focusMode = false; showingFlow = false; showingJSON = true }
                }.help("JSON 格式化、校验与转换 ⇧⌘J")
                navigationItem("设置", icon: "gearshape", shortcut: "⌘,", active: false) {
                    SettingsWindow.shared.show()
                }.help("设置 ⌘,").accessibilityLabel("设置")
            }.padding(.horizontal, 12).padding(.top, 4).padding(.bottom, 12)
        }.background(AppPalette.sidebar)
    }
    private func collectionHeader(_ title: String, icon: String, key: String, active: Bool, action: @escaping () -> Void) -> some View {
        HStack(spacing: 2) {
            navigationItem(title, icon: icon, shortcut: "", active: active) {
                action()
                if !expandedCollections.insert(key).inserted { expandedCollections.remove(key) }
            }
        }
        .overlay(alignment: .trailing) {
            if key == "documents" {
                HStack(spacing: 0) {
                    Button { model.create(folder: false) } label: {
                        Image(systemName: "plus").font(.system(size: 10)).frame(width: 20, height: 24)
                    }.buttonStyle(.plain).help("新建文档 ⌘N").disabled(model.root == nil)
                    Button {
                        if !expandedCollections.insert(key).inserted { expandedCollections.remove(key) }
                    } label: {
                        Image(systemName: expandedCollections.contains(key) ? "chevron.down" : "chevron.right")
                            .font(.system(size: 8)).frame(width: 16, height: 24)
                    }.buttonStyle(.plain).help("展开或收起文档")
                }.foregroundStyle(.secondary).padding(.trailing, 6)
            }
        }
    }
    private func visibleNodes(_ nodes: [NoteFile], depth: Int = 0) -> [SidebarItem] {
        nodes.flatMap { node -> [SidebarItem] in
            let item = SidebarItem(node: node, depth: depth)
            guard let children = node.children, expandedFolders.contains(node.id) else { return [item] }
            return [item] + visibleNodes(children, depth: depth + 1)
        }
    }
    private var notePath: String {
        guard let root = model.root else { return "选择本地文件夹开始" }
        guard let selected = model.selected else { return root.lastPathComponent }
        return root.lastPathComponent + " / " + String(selected.path.dropFirst(root.path.count + 1))
    }
    private var topbar: some View {
        HStack(alignment: .center, spacing: 14) {
            if model.selected != nil && !showingJSON && !showingCards {
                Button { model.showWorkspace() } label: { Image(systemName: "chevron.left").font(.system(size: 12)).frame(width: 22, height: 28) }
                    .buttonStyle(.plain).foregroundStyle(.secondary).help("返回工作空间").accessibilityLabel("返回工作空间")
            }
            VStack(alignment: .leading, spacing: showingJSON ? 0 : 5) {
                Text(showingFlow ? "工作流" : showingCards ? "灵感卡片" : showingJSON ? "JSON 工具" : model.selected?.deletingPathExtension().lastPathComponent ?? "工作空间")
                    .font(.system(size: model.selected != nil && !showingJSON && !showingCards ? 13 : 17, weight: .medium)).lineLimit(1).allowsHitTesting(false)
                if !showingFlow && !showingJSON && !showingCards && model.selected == nil { Text(showingJSON ? "本地处理 · 独立草稿 · 不修改笔记" : notePath).font(.system(size: 10)).foregroundStyle(.secondary).opacity(0.65).lineLimit(1).truncationMode(.middle).allowsHitTesting(false) }
            }
            Spacer()
            if model.selected != nil && !showingJSON && !showingCards {
                Button { if model.save() { model.editing = false; focusMode = true } } label: { Image(systemName: "arrow.up.left.and.arrow.down.right").frame(width: 26, height: 26) }
                    .buttonStyle(.plain).foregroundStyle(.secondary).help("沉浸阅读 ⇧⌘↩").accessibilityLabel("沉浸阅读")
                if !focusMode { Button { model.editing.toggle() } label: {
                    Image(systemName: model.editing ? "eye" : "pencil").frame(width: 26, height: 26)
                }.buttonStyle(.plain).foregroundStyle(.secondary)
                    .opacity(hoveringHeader ? 0.8 : 0.28)
                    .help(model.editing ? "进入阅读 ⌘E" : "进入编辑 ⌘E")
                    .accessibilityLabel(model.editing ? "进入阅读" : "进入编辑")
                Button { tocPreference = !(tocPreference ?? ((NSApp.keyWindow?.frame.width ?? 0) >= 1200 && headings.count >= 4)) } label: { Image(systemName: "list.bullet.indent").frame(width: 26, height: 26) }
                    .buttonStyle(.plain).foregroundStyle(.secondary).opacity(hoveringHeader ? 0.8 : 0.28).help("文内目录") }
            }
        }.padding(.leading, sidebarVisible || focusMode ? 0 : 34).padding(.horizontal, 34).padding(.top, 14).padding(.bottom, showingJSON ? 12 : 14)
        .frame(maxWidth: .infinity)
        .background(WindowDragArea())
        .help(showingCards ? "快捷记录 ⌥⌘N · 卡片保存于笔记库 cards/" : showingJSON ? "本地处理 · 独立草稿 · 不修改笔记；双击顶部放大或恢复窗口" : notePath + " · 双击顶部放大或恢复窗口")
        .onHover { hoveringHeader = $0 }.animation(.easeInOut(duration: 0.2), value: hoveringHeader)
    }
    private func navigationItem(_ title: String, icon: String, shortcut: String, active: Bool, action: @escaping () -> Void) -> some View {
        Button(action: action) {
            HStack(spacing: 8) {
                Group {
                    if title == "灵感卡片" { SidebarGlyph(kind: .idea) }
                    else if title == "工作流" { SidebarGlyph(kind: .flow) }
                    else { Image(systemName: icon).font(.system(size: 13, weight: .regular)) }
                }.frame(width: 16, height: 16).foregroundStyle(active ? AppPalette.accent : Color.secondary)
                    .accessibilityHidden(true)
                Text(title).font(.system(size: 13, weight: active ? .semibold : .regular)).foregroundStyle(active ? Color.primary : Color.secondary)
                Spacer(minLength: 0)
                if !shortcut.isEmpty { Text(shortcut).font(.system(size: 9)).foregroundStyle(.tertiary) }

            }.padding(.horizontal, 12).frame(height: 32)
                .background(active ? AppPalette.accent.opacity(0.12) : Color.clear, in: RoundedRectangle(cornerRadius: 9))
                .overlay(alignment: .leading) { if active { Capsule().fill(AppPalette.accent).frame(width: 3, height: 15).padding(.leading, 1) } }
                .contentShape(RoundedRectangle(cornerRadius: 10))
        }.buttonStyle(.plain)
    }
    private var welcome: some View { workspaceStart(needsVault: true) }
    private var empty: some View {
        Group {
            if SafeStorage.flatten(model.nodes).isEmpty { workspaceStart(needsVault: false) }
            else { recentWorkspace }
        }
    }
    private var recentWorkspace: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: 24) {
                HStack(alignment: .center) {
                    VStack(alignment: .leading, spacing: 7) {
                        Text("继续上次的工作").font(.system(size: 23, weight: .semibold))
                        Text("最近打开的笔记，都在这里。").font(.system(size: 12)).foregroundStyle(.secondary)
                    }
                    Spacer(minLength: 12)
                    Button { model.create(folder: false) } label: {
                        Label("新建笔记", systemImage: "plus").font(.system(size: 11, weight: .medium)).padding(.horizontal, 13).padding(.vertical, 9)
                            .foregroundStyle(Color(nsColor: .textBackgroundColor)).background(AppPalette.accent, in: RoundedRectangle(cornerRadius: 8))
                    }.buttonStyle(.plain).help("新建笔记 ⌘N")
                }
                VStack(alignment: .leading, spacing: 10) {
                    Text("最近打开").font(.system(size: 10, weight: .medium)).foregroundStyle(.secondary)
                    if model.recentDocuments.isEmpty {
                        VStack(alignment: .leading, spacing: 6) {
                            Text("还没有打开记录").font(.system(size: 12, weight: .medium))
                            Text("从左侧选择一篇笔记，之后可在这里快速继续。").font(.system(size: 11)).foregroundStyle(.secondary)
                        }.frame(maxWidth: .infinity, alignment: .leading).padding(20).background(AppPalette.sidebar.opacity(0.65), in: RoundedRectangle(cornerRadius: 10))
                    } else {
                        VStack(spacing: 3) {
                            ForEach(model.recentDocuments, id: \.path) { url in
                                RecentDocumentRow(url: url, root: model.root) { model.open(url) }
                            }
                        }
                    }
                }
                HStack(spacing: 8) {
                    Image(systemName: "curlybraces").foregroundStyle(.secondary)
                    Button("打开 JSON 工具") { if model.save() { showingXML = false; showingCards = false; focusMode = false; showingFlow = false; showingJSON = true } }.buttonStyle(.plain).foregroundStyle(AppPalette.accent)
                    Text("⇧⌘J").foregroundStyle(.tertiary)
                    Spacer()
                }.font(.system(size: 11)).padding(.top, 4)
            }.frame(maxWidth: 700).padding(.horizontal, 32).padding(.top, 38).padding(.bottom, 32).frame(maxWidth: .infinity)
        }
    }
    private func workspaceStart(needsVault: Bool) -> some View {
        GeometryReader { area in
            let compact = area.size.height < 560
            ScrollView {
                VStack(spacing: 0) {
                    ZStack {
                        Circle().fill(AppPalette.accent.opacity(0.035)).frame(width: 148, height: 148)
                        RoundedRectangle(cornerRadius: 17).fill(AppPalette.accent.opacity(0.08)).frame(width: 61, height: 76).rotationEffect(.degrees(-16)).offset(x: -13, y: -4)
                        RoundedRectangle(cornerRadius: 17).fill(AppPalette.paper).frame(width: 61, height: 76).rotationEffect(.degrees(9)).offset(x: 10, y: 0)
                            .shadow(color: AppPalette.accent.opacity(0.12), radius: 13, y: 7)
                        Image(systemName: "square.and.pencil").font(.system(size: 26, weight: .light)).foregroundStyle(AppPalette.accent).offset(x: 7, y: -1)
                    }.scaleEffect(compact ? 0.52 : 1).frame(height: compact ? 76 : 148).padding(.bottom, compact ? 10 : 20)
                    Text(needsVault ? "给想法一个家。" : "下一件好事，从这里开始。")
                        .font(.system(size: compact ? 21 : 26, weight: .semibold)).tracking(-0.6).multilineTextAlignment(.center)
                    Text(needsVault ? "选择一个文件夹，开启你的本地工作空间。" : "写一篇笔记，整理一段数据，或继续上次的灵感。")
                        .font(.system(size: 12)).foregroundStyle(.secondary).multilineTextAlignment(.center).lineSpacing(5).padding(.top, compact ? 8 : 10)
                    VStack(spacing: 9) {
                        WorkspaceAction(icon: needsVault ? "folder.badge.plus" : "square.and.pencil", title: needsVault ? "打开笔记库" : "新建笔记", subtitle: needsVault ? "从你的本地文件夹开始" : "把此刻的想法写下来", key: needsVault ? "⌘O" : "⌘N", primary: true, compact: compact) {
                            if needsVault { model.chooseVault() } else { model.create(folder: false) }
                        }
                        WorkspaceAction(icon: "curlybraces", title: "JSON 工作台", subtitle: "格式化、校验与结构探索", key: "⇧⌘J", primary: false, compact: compact) {
                            if model.save() { showingXML = false; showingCards = false; focusMode = false; showingFlow = false; showingJSON = true }
                        }
                    }.frame(maxWidth: 365).padding(.top, compact ? 16 : 29)
                    HStack(spacing: 5) {
                        Image(systemName: "lock.shield").font(.system(size: 10))
                        Text("本地存储 · 无需账号 · 支持拖入 Markdown")
                    }.font(.system(size: 10)).foregroundStyle(.tertiary).padding(.top, compact ? 14 : 24)
                }.frame(maxWidth: 560).padding(.horizontal, 28).padding(.vertical, compact ? 16 : 30)
                    .frame(maxWidth: .infinity, minHeight: area.size.height)
            }
        }
    }
    func highlighted(_ value: String) -> Text {
        guard let range = value.range(of: model.query, options: .caseInsensitive) else { return Text(value) }
        return Text(String(value[..<range.lowerBound])) + Text(String(value[range])).bold().foregroundColor(green) + Text(String(value[range.upperBound...]))
    }
}

private struct SidebarToggleButton: View {
    @Binding var isVisible: Bool
    @State private var hovering = false
    private var actionLabel: String { isVisible ? "收起文档侧边栏" : "展开文档侧边栏" }
    var body: some View {
        Button {
            hovering = false
            isVisible.toggle()
        } label: {
            Image(systemName: "sidebar.left")
                .font(.system(size: 14, weight: .regular))
                .foregroundStyle(.secondary)
                .frame(width: 28, height: 28)
                .contentShape(Rectangle())
                .background(Color.primary.opacity(hovering ? 0.07 : 0), in: RoundedRectangle(cornerRadius: 8))
        }
        .buttonStyle(.plain)
        .accessibilityLabel(actionLabel)
        .accessibilityValue(isVisible ? "已展开" : "已收起")
        .onHover { hovering = $0 }
        .overlay(alignment: isVisible ? .topTrailing : .topLeading) {
            if hovering {
                HStack(spacing: 12) {
                    Text(actionLabel)
                    Text("⌃⌘S").foregroundStyle(.secondary)
                }
                .font(.system(size: 11))
                .padding(.horizontal, 10).padding(.vertical, 7)
                .background(.regularMaterial, in: RoundedRectangle(cornerRadius: 8))
                .overlay(RoundedRectangle(cornerRadius: 8).stroke(Color.primary.opacity(0.1), lineWidth: 0.5))
                .shadow(color: .black.opacity(0.12), radius: 6, y: 2)
                .fixedSize()
                .offset(y: 34)
                .allowsHitTesting(false)
            }
        }
    }
}

private struct RecentDocumentRow: View {
    @ObservedObject private var settings = AppSettings.shared
    let url: URL
    let root: URL?
    let action: () -> Void
    @State private var hovering = false
    var body: some View {
        Button(action: action) {
            HStack(spacing: 12) {
                Image(systemName: "doc.text").font(.system(size: 16, weight: .light)).foregroundStyle(AppPalette.accent).frame(width: 32, height: 36)
                VStack(alignment: .leading, spacing: 5) {
                    Text(url.deletingPathExtension().lastPathComponent).font(.system(size: 12, weight: .medium)).lineLimit(1)
                    Text(root.map { String(url.path.dropFirst($0.path.count + 1)) } ?? url.lastPathComponent).font(.system(size: 10)).foregroundStyle(.secondary).lineLimit(1).truncationMode(.middle)
                }
                Spacer(minLength: 6)
                Image(systemName: "arrow.up.right").font(.system(size: 10)).foregroundStyle(.tertiary).opacity(hovering ? 1 : 0)
            }.padding(.horizontal, 12).padding(.vertical, 11).background(hovering ? AppPalette.sidebar : Color.clear, in: RoundedRectangle(cornerRadius: 9)).contentShape(Rectangle())
        }.buttonStyle(.plain).onHover { hovering = $0 }
    }
}

private struct WorkspaceAction: View {
    @ObservedObject private var settings = AppSettings.shared
    let icon: String
    let title: String
    let subtitle: String
    let key: String
    let primary: Bool
    var compact = false
    let action: () -> Void
    @State private var hovering = false
    var body: some View {
        Button(action: action) {
            HStack(spacing: 12) {
                Image(systemName: icon).font(.system(size: 17, weight: .medium)).frame(width: compact ? 30 : 35, height: compact ? 30 : 35)
                    .foregroundStyle(primary ? AppPalette.accent : Color.secondary)
                    .background(primary ? AppPalette.accent.opacity(0.09) : Color.primary.opacity(0.035), in: RoundedRectangle(cornerRadius: 10))
                VStack(alignment: .leading, spacing: 4) {
                    Text(title).font(.system(size: 12, weight: .semibold))
                    Text(subtitle).font(.system(size: 10)).foregroundStyle(.secondary)
                }
                Spacer(minLength: 8)
                Text(key).font(.system(size: 10)).foregroundStyle(.tertiary)
                Image(systemName: "arrow.up.right").font(.system(size: 10, weight: .medium)).foregroundStyle(hovering ? AppPalette.accent : Color.secondary.opacity(0.45))
            }.padding(compact ? 10 : 13).background(AppPalette.sidebar.opacity(hovering ? 1 : 0.7), in: RoundedRectangle(cornerRadius: 13))
                .overlay(RoundedRectangle(cornerRadius: 13).stroke(primary ? AppPalette.accent.opacity(hovering ? 0.25 : 0.08) : Color.clear, lineWidth: 1))
                .contentShape(RoundedRectangle(cornerRadius: 13))
        }.buttonStyle(.plain).onHover { hovering = $0 }.animation(.easeOut(duration: 0.16), value: hovering)
    }
}

private enum AppPalette {
    static var accent: Color { (AccentChoice(rawValue: UserDefaults.standard.string(forKey: "accentChoice") ?? "") ?? .indigo).color }
    static var selection: Color { accent.opacity(0.10) }
    static var paper: Color {
        if UserDefaults.standard.string(forKey: "appearanceMode") == "sepia" { return Color(red: 247/255, green: 241/255, blue: 227/255) }
        return Color(nsColor: NSColor(name: nil) { appearance in
        appearance.bestMatch(from: [.darkAqua, .aqua]) == .darkAqua
        ? NSColor(srgbRed: 0.10, green: 0.11, blue: 0.14, alpha: 1)
        : NSColor(white: 1, alpha: 1)
    })
    }
    static var sidebar: Color {
        if UserDefaults.standard.string(forKey: "appearanceMode") == "sepia" { return Color(red: 239/255, green: 232/255, blue: 216/255) }
        return Color(nsColor: NSColor(name: nil) { appearance in
        appearance.bestMatch(from: [.darkAqua, .aqua]) == .darkAqua
        ? NSColor(srgbRed: 0.13, green: 0.14, blue: 0.18, alpha: 1)
        : NSColor(srgbRed: 0.965, green: 0.969, blue: 0.98, alpha: 1)
    })
    }
}
private struct SidebarGlyph: View {
    enum Kind { case library, idea, flow }
    let kind: Kind
    var body: some View {
        Canvas { context, size in
            let scale = min(size.width, size.height) / 20
            var transform = CGAffineTransform(scaleX: scale, y: scale)
            func stroke(_ path: Path) {
                context.stroke(path.applying(transform), with: .foreground, style: StrokeStyle(lineWidth: 1.55 * scale, lineCap: .round, lineJoin: .round))
            }
            func box(_ x: CGFloat, _ y: CGFloat, _ w: CGFloat, _ h: CGFloat, _ r: CGFloat) -> Path {
                Path(roundedRect: CGRect(x: x, y: y, width: w, height: h), cornerRadius: r)
            }
            var path = Path()
            switch kind {
            case .library:
                stroke(box(2.5, 4, 4, 12, 1))
                stroke(box(8.5, 3, 4, 13, 1))
                path.move(to: CGPoint(x: 14.5, y: 5)); path.addLine(to: CGPoint(x: 17.5, y: 15))
                path.move(to: CGPoint(x: 2, y: 18)); path.addLine(to: CGPoint(x: 18, y: 18))
            case .idea:
                path.move(to: CGPoint(x: 7, y: 13))
                path.addQuadCurve(to: CGPoint(x: 4.5, y: 8), control: CGPoint(x: 4.5, y: 11))
                path.addQuadCurve(to: CGPoint(x: 15.5, y: 8), control: CGPoint(x: 10, y: 1))
                path.addQuadCurve(to: CGPoint(x: 13, y: 13), control: CGPoint(x: 15.5, y: 11))
                path.addLine(to: CGPoint(x: 7, y: 13))
                path.move(to: CGPoint(x: 8, y: 16)); path.addLine(to: CGPoint(x: 12, y: 16))
                path.move(to: CGPoint(x: 9, y: 18)); path.addLine(to: CGPoint(x: 11, y: 18))
            case .flow:
                stroke(box(1.5, 7.5, 5, 5, 1.2))
                stroke(box(13.5, 2, 5, 5, 1.2))
                stroke(box(13.5, 13, 5, 5, 1.2))
                path.move(to: CGPoint(x: 6.5, y: 10)); path.addLine(to: CGPoint(x: 10, y: 10))
                path.addLine(to: CGPoint(x: 10, y: 4.5)); path.addLine(to: CGPoint(x: 13.5, y: 4.5))
                path.move(to: CGPoint(x: 10, y: 10)); path.addLine(to: CGPoint(x: 10, y: 15.5))
                path.addLine(to: CGPoint(x: 13.5, y: 15.5))
            }
            stroke(path)
        }
    }
}
private struct SidebarItem: Identifiable {
    let node: NoteFile
    let depth: Int
    var id: String { node.id }
}
private struct SidebarRow: View {
    @ObservedObject private var settings = AppSettings.shared
    let node: NoteFile
    let depth: Int
    let selected: Bool
    let expanded: Bool
    let action: () -> Void
    @State private var hovering = false
    var body: some View {
        Button(action: action) {
            HStack(spacing: 9) {
                Group {
                    if node.children != nil { Image(systemName: expanded ? "chevron.down" : "chevron.right").font(.system(size: 9, weight: .medium)).foregroundStyle(.secondary) }
                    else { Color.clear }
                }.frame(width: 9)
                Image(systemName: node.children == nil ? "doc.text" : "folder")
                    .font(.system(size: 13, weight: .regular)).foregroundStyle(selected ? AppPalette.accent : Color.secondary).frame(width: 16)
                Text(node.children == nil ? node.name : node.url.lastPathComponent)
                    .font(.system(size: 13, weight: selected ? .semibold : .regular)).foregroundStyle(selected ? Color.primary : Color.secondary).lineLimit(1)
                Spacer(minLength: 0)
            }.padding(.leading, 5 + CGFloat(depth) * 12).padding(.trailing, 8).frame(height: 34)
                .contentShape(Rectangle())
                .background(selected ? AppPalette.accent.opacity(0.12) : Color.primary.opacity(hovering ? 0.045 : 0), in: RoundedRectangle(cornerRadius: 9))
                .overlay(alignment: .leading) { if selected { Capsule().fill(AppPalette.accent).frame(width: 3, height: 15).padding(.leading, 1) } }

        }.buttonStyle(.plain).help(node.url.lastPathComponent).onHover { hovering = $0 }.animation(.easeInOut(duration: 0.2), value: selected).animation(.easeInOut(duration: 0.2), value: hovering)
            .accessibilityLabel(node.url.lastPathComponent)
            .accessibilityValue(node.children == nil ? "笔记" : expanded ? "已展开" : "已折叠")
    }
}
