import SwiftUI
import AppKit
import WebKit
import UniformTypeIdentifiers
import Carbon

extension Notification.Name { static let showCards = Notification.Name("showCards") }

struct CardsBoard: View {
    @ObservedObject var store: CardsStore
    @ObservedObject var model: VaultModel
    @ObservedObject private var settings = AppSettings.shared
    @State private var query = ""
    @State private var archived = false
    @State private var list = false
    @State private var selecting = false
    @State private var chosen: Set<String> = []
    @State private var mergeCards: [NoteCard] = []
    @State private var showMerge = false
    private var filtered: [NoteCard] { store.cards.filter { $0.archived == archived && (query.isEmpty || ($0.body.localizedCaseInsensitiveContains(query) || $0.sourceTitle.localizedCaseInsensitiveContains(query) || $0.sourceURL.localizedCaseInsensitiveContains(query))) }.sorted { $0.pinned == $1.pinned ? $0.updated > $1.updated : $0.pinned && !$1.pinned } }
    var body: some View {
        VStack(alignment: .leading, spacing: 20) {
            HStack {
                VStack(alignment: .leading, spacing: 5) {
                    Text(archived ? "归档卡片" : "随手记，慢慢整理。").font(.system(size: 23, weight: .semibold))
                    Text("\(filtered.count) 张卡片 · 本地 Markdown · 自动保存").font(.system(size: 11)).foregroundStyle(.secondary)
                }
                Spacer()
                Button { if model.root == nil { model.chooseVault(); _ = store.attach(model.root) }; if store.newCard() { QuickCardWindow.shared.register(model: model); QuickCardWindow.shared.show() } } label: { HStack(spacing: 6) { Image(systemName: "plus"); Text("新卡片") }.font(.system(size: 12, weight: .medium)).padding(.horizontal, 13).padding(.vertical, 8).foregroundStyle(Color(nsColor: .textBackgroundColor)).background(settings.accent.color, in: RoundedRectangle(cornerRadius: 8)) }.buttonStyle(.plain)
            }
            if !QuickCardWindow.shared.hotKeyAvailable { Text("⌥⌘N 已被占用，可通过“卡片 → 快捷记录”打开。").font(.system(size: 10)).foregroundStyle(.secondary) }
            HStack(spacing: 12) {
                HStack { Image(systemName: "magnifyingglass").foregroundStyle(.secondary); TextField("搜索内容或来源", text: $query).textFieldStyle(.plain) }.padding(9).background(Color.primary.opacity(0.035), in: RoundedRectangle(cornerRadius: 8))
                Button { archived.toggle() } label: { Label(archived ? "已归档" : "归档", systemImage: "archivebox").padding(7).background(archived ? settings.accent.color.opacity(0.1) : Color.clear, in: RoundedRectangle(cornerRadius: 7)) }
                Button(selecting ? "取消多选" : "多选") { selecting.toggle(); chosen.removeAll() }
                Button { list.toggle() } label: { Image(systemName: list ? "square.grid.2x2" : "list.bullet") }.help("切换网格 / 列表")
            }.font(.system(size: 11)).buttonStyle(.plain)
            if selecting {
                HStack {
                    Text("已选 \(chosen.count) 张").font(.system(size: 11)).foregroundStyle(.secondary)
                    Spacer()
                    Button("合并成笔记…") {
                        guard store.flush() else { return };store.refresh()
                        mergeCards = store.cards.filter { chosen.contains($0.id) }
                        if mergeCards.count >= 2 { showMerge = true } else { chosen = Set(mergeCards.map(\.id)); store.notice = "部分所选卡片已被移除，请重新选择至少两张卡片。" }
                    }.disabled(chosen.count < 2)
                }.font(.system(size: 11))
            }
            if filtered.isEmpty {
                VStack(spacing: 12) {
                    Image(systemName: query.isEmpty ? "rectangle.on.rectangle" : "magnifyingglass").font(.system(size: 32, weight: .light)).foregroundStyle(settings.accent.color.opacity(0.55))
                    Text(query.isEmpty ? (archived ? "归档的卡片会保留在这里" : "记下一个想法，不必先打开文档。") : "没有找到匹配的卡片").font(.system(size: 13)).foregroundStyle(.secondary)
                    if query.isEmpty && !archived { Text(QuickCardWindow.shared.hotKeyAvailable ? "⌥⌘N 随时呼出快捷记录窗口" : "快捷键已被占用，可通过“卡片 → 快捷记录”打开").font(.system(size: 11)).foregroundStyle(.tertiary) }
                }.frame(maxWidth: .infinity, maxHeight: .infinity)
            } else {
                ScrollView {
                    LazyVGrid(columns: list ? [GridItem(.flexible())] : [GridItem(.adaptive(minimum: 210), spacing: 14)], spacing: 14) {
                        ForEach(filtered) { card in
                            cardTile(card)
                        }
                    }.padding(.bottom, 12)
                }
            }
        }.padding(.horizontal, 28).padding(.top, 26).padding(.bottom, 20)

            .sheet(isPresented: $showMerge) {
                CardMergeView(store: store, cards: mergeCards, onComplete: { url in
                    showMerge = false; selecting = false; chosen.removeAll(); model.refresh(rebuild: false); model.open(url)
                }, onCancel: { showMerge = false }, beforeMerge: { model.save() })
            }
            .onChange(of: archived) { _ in chosen.removeAll() }
            .onAppear { _ = store.attach(model.root); store.refresh() }
            .alert("灵感卡片", isPresented: Binding(get: { store.notice != nil }, set: { if !$0 { store.notice = nil } })) { Button("知道了") { store.notice = nil } } message: { Text(store.notice ?? "") }
    }
    private func cardTile(_ card: NoteCard) -> some View {
                            Button { if selecting { if !chosen.insert(card.id).inserted { chosen.remove(card.id) } } else if store.select(card) { QuickCardWindow.shared.register(model: model); QuickCardWindow.shared.show(allowArchived: true) } } label: {
                                VStack(alignment: .leading, spacing: 10) {
                                    HStack { if selecting { Image(systemName: chosen.contains(card.id) ? "checkmark.circle.fill" : "circle").foregroundStyle(settings.accent.color) }; Text(card.title).font(.system(size: 13, weight: .semibold)).lineLimit(2); Spacer(minLength: 0); if card.pinned { Image(systemName: "pin.fill").font(.system(size: 10)).foregroundStyle(settings.accent.color) } }
                                    Text(card.body.isEmpty ? "继续写下你的想法…" : String(card.body.components(separatedBy: .newlines).dropFirst().joined(separator: "\n").prefix(240))).font(.system(size: 11)).foregroundStyle(.secondary).lineLimit(list ? 2 : 5).frame(maxWidth: .infinity, alignment: .topLeading)
                                    Spacer(minLength: 0)
                                    if !card.sourceURL.isEmpty || !card.sourceTitle.isEmpty {
                                        Label(card.sourceTitle.isEmpty ? (card.sourceLink?.host ?? "来源") : card.sourceTitle, systemImage: "link").font(.system(size: 9)).foregroundStyle(.secondary).lineLimit(1)
                                    }
                                    Text(card.updated, style: .relative).font(.system(size: 9)).foregroundStyle(.tertiary)
                                }.padding(16).frame(maxWidth: .infinity, minHeight: list ? 90 : 160, alignment: .topLeading)
                                    .background(card.color.tint.opacity(card.color == .neutral ? 0.045 : 0.085), in: RoundedRectangle(cornerRadius: 13)).overlay(RoundedRectangle(cornerRadius: 13).stroke(selecting && chosen.contains(card.id) ? settings.accent.color.opacity(0.5) : Color.clear, lineWidth: 1)).contentShape(RoundedRectangle(cornerRadius: 13))
                            }.buttonStyle(.plain).contextMenu {
                                Button(card.pinned ? "取消置顶" : "置顶") { store.update(card, pinned: !card.pinned) }
                                Menu("颜色") { ForEach(CardColor.allCases) { color in Button(color.title) { store.update(card, color: color) } } }
                                Divider()
                                if !card.archived {
                                    Button("转为笔记") { convert(card) }
                                    Button("追加到已有笔记…") { append(card) }
                                }
                                Button(card.archived ? "取消归档" : "归档") { store.update(card, archived: !card.archived) }
                                Button("在 Finder 中显示") { NSWorkspace.shared.activateFileViewerSelecting([card.url]) }
                            }
    }
    private func convert(_ card: NoteCard) { guard model.save(), let url = store.makeNote(card) else { return }; model.refresh(rebuild: false); model.open(url) }
    private func append(_ card: NoteCard) {
        guard model.save() else { return }
        let panel = NSOpenPanel(); panel.allowedContentTypes = [UTType(filenameExtension: "md") ?? .plainText, UTType(filenameExtension: "markdown") ?? .plainText]; panel.directoryURL = model.root; panel.prompt = "追加卡片"; panel.message = "选择当前笔记库中的 Markdown 文档，成功后原卡片会归档。"
        if panel.runModal() == .OK, let file = panel.url, let url = store.makeNote(card, appendingTo: file) { model.refresh(rebuild: false); model.open(url) }
    }
}

struct CardTextCommand: Equatable { let id = UUID(); let prefix: String; let suffix: String }
struct CardEditorView: View {
    @ObservedObject var store: CardsStore
    @ObservedObject private var settings = AppSettings.shared
    var close: (() -> Void)? = nil
    var onConvert: (() -> Void)? = nil
    var windowTools = false
    @ObservedObject private var windowState = QuickCardWindow.shared
    @State private var command: CardTextCommand?
    @State private var preview = false
    @State private var editingSource = false
    var body: some View {
        VStack(spacing: 0) {
            HStack(spacing: 12) {
                Image(systemName: "rectangle.on.rectangle").foregroundStyle(settings.accent.color)
                Text("灵感卡片").font(.system(size: 13, weight: .semibold))
                Spacer()
                Button { if commit(), store.newCard() { command = nil; preview = false } } label: { Image(systemName: "plus") }.help("新卡片")
                if let current = store.selected { Button { if commit() { store.update(current, pinned: !current.pinned) } } label: { Image(systemName: current.pinned ? "pin.fill" : "pin") }.help("置顶") }
                Button { if commit() { editingSource = true } } label: { Image(systemName: "link") }.help("添加或编辑来源（可选）")
                Button { if commit() { command = nil; preview.toggle() } } label: { Image(systemName: preview ? "pencil" : "eye") }.help(preview ? "编辑" : "预览")
                if let onConvert, store.selected?.archived == false {
                    Menu { Button("转为笔记") { if commit() { onConvert() } } } label: { Image(systemName: "ellipsis") }.menuStyle(.borderlessButton).frame(width: 24).help("整理卡片")
                }
                if let close { Button("完成") { if commit() { close() } } }
            }.buttonStyle(.plain).padding(18)
            if !preview {
                HStack(spacing: 14) {
                    Button("B") { command = CardTextCommand(prefix: "**", suffix: "**") }.fontWeight(.semibold).help("加粗 ⌘B")
                    Button { command = CardTextCommand(prefix: "*", suffix: "*") } label: { Image(systemName: "italic") }.help("斜体 ⌘I")
                    Button { command = CardTextCommand(prefix: "- ", suffix: "") } label: { Image(systemName: "list.bullet") }.help("列表")
                    Button { command = CardTextCommand(prefix: "> ", suffix: "") } label: { Image(systemName: "quote.bubble") }.help("引用摘录")
                    Button { command = CardTextCommand(prefix: "- [ ] ", suffix: "") } label: { Image(systemName: "checklist") }.help("待办")
                    Button { command = CardTextCommand(prefix: "\n```\n", suffix: "\n```\n") } label: { Image(systemName: "chevron.left.forwardslash.chevron.right") }.help("代码块")
                    Button { command = CardTextCommand(prefix: "[", suffix: "](https://)") } label: { Image(systemName: "link") }.help("链接")
                    Spacer()
                    if let current = store.selected { Menu { ForEach(CardColor.allCases) { color in Button(color.title) { if commit() { store.update(current, color: color) } } } } label: { Image(systemName: "circle.fill").foregroundStyle(current.color.tint) }.menuStyle(.borderlessButton).frame(width: 28) }
                }.buttonStyle(.plain).font(.system(size: 12)).foregroundStyle(.secondary).padding(.horizontal, 20).padding(.bottom, 12)
            }
            if windowTools {
                HStack(spacing: 16) {
                    Button { windowState.toggleWorkspace() } label: { Label(windowState.workspaceMinimized ? "恢复主窗口" : "收起主窗口", systemImage: windowState.workspaceMinimized ? "macwindow" : "minus.rectangle") }.help("仅最小化主窗口，卡片保持打开")
                    Button { windowState.toggleFloating() } label: { Label(windowState.floating ? "已置顶" : "窗口置顶", systemImage: "rectangle.on.rectangle") }.foregroundStyle(windowState.floating ? settings.accent.color : Color.secondary).help("卡片保持在其他窗口上方，与卡片置顶排序无关")
                    Spacer(minLength: 0)
                }.buttonStyle(.plain).font(.system(size: 10)).foregroundStyle(.secondary).padding(.horizontal, 20).padding(.bottom, 12)
            }
            if let card = store.selected, !card.sourceURL.isEmpty || !card.sourceTitle.isEmpty {
                HStack(spacing: 6) {
                    Image(systemName: "link").foregroundStyle(settings.accent.color)
                    if let url = card.sourceLink {
                        Button(card.sourceTitle.isEmpty ? (url.host ?? "查看来源") : card.sourceTitle) { NSWorkspace.shared.open(url) }.buttonStyle(.plain).help(url.absoluteString)
                    } else { Text(card.sourceTitle).foregroundStyle(.secondary) }
                    Spacer(minLength: 0)
                    Button("编辑") { if commit() { editingSource = true } }.buttonStyle(.plain).foregroundStyle(.secondary)
                }.font(.system(size: 10)).lineLimit(1).padding(.horizontal, 20).padding(.bottom, 12)
            }
            if store.selected == nil {
                VStack(spacing: 12) { Text("新建一张卡片，随手记下想法。").foregroundStyle(.secondary); Button("新卡片") { _ = store.newCard() } }.frame(maxWidth: .infinity, maxHeight: .infinity)
            } else if preview { CardPreviewView(text: store.draft) }
            else { CardTextView(text: $store.draft, command: command, composing: { store.setComposing($0) }).padding(.horizontal, 12) }
            HStack {
                Text(store.status).foregroundStyle(store.status.contains("失败") ? Color.red : Color.secondary)
                if store.status.contains("失败") { Button("重试") { _ = commit() }.buttonStyle(.plain).foregroundStyle(.red) }
                Spacer(); Text("\(store.draft.count) 字符 · Markdown").foregroundStyle(.tertiary)
            }.font(.system(size: 10)).padding(16)
            if let notice = store.notice { HStack { Text(notice).font(.system(size: 10)); Spacer(); Button { store.notice = nil } label: { Image(systemName: "xmark") } }.foregroundStyle(.orange).padding(.horizontal, 16).padding(.bottom, 12) }
        }.background(settings.appearance == .sepia ? Color(red: 247/255, green: 241/255, blue: 227/255) : Color(nsColor: .textBackgroundColor)).tint(settings.accent.color).preferredColorScheme(settings.colorScheme)
        .sheet(isPresented: $editingSource) {
            if let card = store.selected { CardSourceForm(store: store, card: card, close: { editingSource = false }).id(card.id) }
        }
    }
    @discardableResult private func commit() -> Bool { NSApp.keyWindow?.makeFirstResponder(nil); return store.flush() }
}

struct CardTextView: NSViewRepresentable {
    @Binding var text: String
    var command: CardTextCommand?
    var composing: ((Bool) -> Void)? = nil
    func makeCoordinator() -> Coordinator { Coordinator(self) }
    func makeNSView(context: Context) -> NSScrollView {
        let scroll = NSTextView.scrollableTextView(); let editor = CardInputTextView(frame: NSRect(x: 0, y: 0, width: 430, height: 220))
        editor.minSize = NSSize(width: 0, height: 180); editor.maxSize = NSSize(width: CGFloat.greatestFiniteMagnitude, height: CGFloat.greatestFiniteMagnitude)
        editor.isRichText = false; editor.isAutomaticQuoteSubstitutionEnabled = false; editor.isAutomaticDashSubstitutionEnabled = false
        editor.font = .systemFont(ofSize: 15); editor.textContainerInset = NSSize(width: 9, height: 12)
        editor.isVerticallyResizable = true; editor.isHorizontallyResizable = false; editor.autoresizingMask = .width
        editor.textContainer?.widthTracksTextView = true
        editor.textContainer?.containerSize = NSSize(width: 430 - 18, height: CGFloat.greatestFiniteMagnitude)
        editor.drawsBackground = false; scroll.drawsBackground = false; scroll.hasVerticalScroller = true
        scroll.hasHorizontalScroller = false; scroll.autohidesScrollers = true
        scroll.contentView.postsBoundsChangedNotifications = true
        let paragraph = NSMutableParagraphStyle(); paragraph.lineSpacing = 6; paragraph.lineBreakMode = .byWordWrapping; editor.defaultParagraphStyle = paragraph
        editor.delegate = context.coordinator; scroll.documentView = editor; editor.string = text
        editor.setAccessibilityLabel("卡片内容，支持 Markdown")
        DispatchQueue.main.async { if editor.window?.firstResponder == nil || editor.window?.firstResponder === editor.window { editor.window?.makeFirstResponder(editor) } }
        return scroll
    }
    func updateNSView(_ scroll: NSScrollView, context: Context) {
        context.coordinator.parent = self
        guard let editor = scroll.documentView as? CardInputTextView else { return }
        editor.textColor = .labelColor; editor.insertionPointColor = .controlAccentColor
        if editor.string != text && !editor.hasMarkedText() { editor.string = text }
        if let command, context.coordinator.lastCommand != command.id {
            context.coordinator.lastCommand = command.id; editor.window?.makeFirstResponder(editor); editor.wrap(prefix: command.prefix, suffix: command.suffix)
        }
    }
    final class Coordinator: NSObject, NSTextViewDelegate {
        var parent: CardTextView; var lastCommand: UUID?
        init(_ parent: CardTextView) { self.parent = parent }
        func textDidEndEditing(_ notification: Notification) { if let editor = notification.object as? NSTextView { parent.composing?(false); parent.text = editor.string } }
        func textDidChange(_ notification: Notification) { if let editor = notification.object as? NSTextView { parent.composing?(editor.hasMarkedText()); if !editor.hasMarkedText() { parent.text = editor.string } } }
    }
}
final class CardInputTextView: NSTextView {
    // The document view must follow the clip view, not its initial frame or text width.
    override func setFrameSize(_ newSize: NSSize) {
        var size = newSize
        if let clip = superview as? NSClipView { size.width = clip.bounds.width }
        super.setFrameSize(size)
        textContainer?.containerSize = NSSize(width: max(1, size.width - textContainerInset.width * 2), height: CGFloat.greatestFiniteMagnitude)
    }

    override func draw(_ dirtyRect: NSRect) {
        super.draw(dirtyRect)
        if string.isEmpty && !hasMarkedText() {
            NSAttributedString(string: "写下你的想法…", attributes: [.font: font ?? NSFont.systemFont(ofSize: 15), .foregroundColor: NSColor.placeholderTextColor]).draw(at: NSPoint(x: textContainerInset.width + 5, y: textContainerInset.height))
        }
    }
    func wrap(prefix: String, suffix: String) {
        let range = selectedRange(), selected = (string as NSString).substring(with: range)
        insertText(prefix + selected + suffix, replacementRange: range)
        setSelectedRange(NSRange(location: range.location + (prefix as NSString).length, length: range.length))
    }
    override func performKeyEquivalent(with event: NSEvent) -> Bool {
        if event.modifierFlags.intersection(.deviceIndependentFlagsMask) == .command {
            if event.charactersIgnoringModifiers == "b" { wrap(prefix: "**", suffix: "**"); return true }
            if event.charactersIgnoringModifiers == "i" { wrap(prefix: "*", suffix: "*"); return true }
        }
        return super.performKeyEquivalent(with: event)
    }
}

struct CardPreviewView: NSViewRepresentable {
    let text: String
    @ObservedObject private var settings = AppSettings.shared
    func makeCoordinator() -> Coordinator { Coordinator() }
    func makeNSView(context: Context) -> WKWebView {
        let configuration = WKWebViewConfiguration(); settings.inject(into: configuration)
        configuration.userContentController.addUserScript(WKUserScript(source: """
        document.addEventListener('pointerdown',event=>{if(event.target.closest('#editor,#source-preview')&&!event.target.closest('a,.code-copy,.code-collapse,.code-theme'))event.stopImmediatePropagation();},true);
        document.addEventListener('dblclick',event=>{if(event.target.closest('#editor,#source-preview')&&!event.target.closest('a'))event.stopImmediatePropagation();},true);
        """, injectionTime: .atDocumentEnd, forMainFrameOnly: true))
        configuration.userContentController.add(context.coordinator, name: "bridge")
        let web = WKWebView(frame: .zero, configuration: configuration); web.setValue(false, forKey: "drawsBackground"); web.navigationDelegate = context.coordinator
        context.coordinator.web = web
        #if SWIFT_PACKAGE
        let bundle = Bundle.module
        #else
        let bundle = Bundle.main
        #endif
        if let url = bundle.url(forResource: "editor", withExtension: "html"), let html = try? String(contentsOf: url) { web.loadHTMLString(html, baseURL: nil) }
        return web
    }
    func updateNSView(_ web: WKWebView, context: Context) { context.coordinator.text = text; context.coordinator.preferences = settings.webJSON; context.coordinator.sync() }
    static func dismantleNSView(_ web: WKWebView, coordinator: Coordinator) { web.configuration.userContentController.removeScriptMessageHandler(forName: "bridge") }
    final class Coordinator: NSObject, WKScriptMessageHandler, WKNavigationDelegate {
        weak var web: WKWebView?; var text = ""; var preferences = "{}"; var ready = false; private var previous = ""; private var previousText: String?
        func sync() { guard ready else { return }; let signature = text + preferences; guard signature != previous else { return }; previous = signature; let resetScroll = previousText != text ? "requestAnimationFrame(()=>window.scrollTo(0,0));" : ""; previousText = text; web?.evaluateJavaScript("\(resetScroll)window.applyAppPreferences(\(preferences));window.configure(\(MarkdownEditor.json(text)),false,0);window.setFocusMode(true);document.body.classList.add('card-preview');if(!document.querySelector('#card-preview-style')){const style=document.createElement('style');style.id='card-preview-style';style.textContent='.card-preview .code-insert-before{display:none}.card-preview #editor{padding-top:16px}';document.head.append(style);}document.querySelectorAll('.code-language,.code-insert-before').forEach(button=>button.disabled=true)") }
        func userContentController(_ userContentController: WKUserContentController, didReceive message: WKScriptMessage) {
            guard let body = message.body as? [String: Any], let type = body["type"] as? String else { return }
            if type == "ready" { ready = true; sync() }
            if type == "copy", let text = body["value"] as? String { NSPasteboard.general.clearContents(); NSPasteboard.general.setString(text, forType: .string) }
            if type == "openLink", let raw = body["value"] as? String, let url = URL(string: raw), ["http", "https", "mailto"].contains(url.scheme ?? "") { NSWorkspace.shared.open(url) }
        }
        func webView(_ webView: WKWebView, decidePolicyFor navigationAction: WKNavigationAction, decisionHandler: @escaping (WKNavigationActionPolicy) -> Void) { decisionHandler(navigationAction.navigationType == .linkActivated ? .cancel : .allow) }
    }
}

@MainActor final class QuickCardWindow: NSObject, ObservableObject, NSWindowDelegate {
    static let shared = QuickCardWindow()
    weak var model: VaultModel?
    private weak var workspaceWindow: NSWindow?
    private var windowObservers: [NSObjectProtocol] = []
    @Published private(set) var floating = false
    @Published private(set) var workspaceMinimized = false
    func registerWorkspace(_ window: NSWindow) {
        guard workspaceWindow !== window else { return }
        for token in windowObservers { NotificationCenter.default.removeObserver(token) }; windowObservers = []
        workspaceWindow = window; workspaceMinimized = window.isMiniaturized
        for name in [NSWindow.didMiniaturizeNotification, NSWindow.didDeminiaturizeNotification] {
            windowObservers.append(NotificationCenter.default.addObserver(forName: name, object: window, queue: .main) { [weak self, weak window] _ in
                Task { @MainActor [weak self, weak window] in self?.workspaceMinimized = window?.isMiniaturized ?? false }
            })
        }
    }
    func toggleWorkspace() {
        guard let workspaceWindow else { return }
        if workspaceWindow.isMiniaturized { workspaceWindow.deminiaturize(nil) } else { workspaceWindow.miniaturize(nil) }
        workspaceMinimized = workspaceWindow.isMiniaturized
        controller?.window?.makeKeyAndOrderFront(nil)
    }
    func toggleFloating() {
        floating.toggle(); controller?.window?.level = floating ? .floating : .normal
    }
    private var controller: NSWindowController?
    private var hotKey: EventHotKeyRef?
    private var handler: EventHandlerRef?
    private(set) var hotKeyAvailable = true
    func register(model: VaultModel) {
        self.model = model
        guard handler == nil else { return }
        var event = EventTypeSpec(eventClass: OSType(kEventClassKeyboard), eventKind: UInt32(kEventHotKeyPressed))
        InstallEventHandler(GetApplicationEventTarget(), { _, event, _ in var key = EventHotKeyID(); guard GetEventParameter(event, EventParamName(kEventParamDirectObject), EventParamType(typeEventHotKeyID), nil, MemoryLayout<EventHotKeyID>.size, nil, &key) == noErr, key.signature == 0x4d4e4344, key.id == 1 else { return OSStatus(eventNotHandledErr) }; DispatchQueue.main.async { QuickCardWindow.shared.show() }; return noErr }, 1, &event, nil, &handler)
        hotKeyAvailable = RegisterEventHotKey(UInt32(kVK_ANSI_N), UInt32(cmdKey | optionKey), EventHotKeyID(signature: 0x4d4e4344, id: 1), GetApplicationEventTarget(), 0, &hotKey) == noErr
    }
    func show(allowArchived: Bool = false) {
        let store = CardsStore.shared
        NSApp.activate(ignoringOtherApps: true)
        if store.root == nil {
            model?.chooseVault(); _ = store.attach(model?.root)
            guard store.root != nil else { return }
        }
        if (store.selected == nil || (!allowArchived && store.selected?.archived == true)) && !store.newCard() { return }
        if controller == nil {
            let window = NSWindow(contentRect: NSRect(x: 0, y: 0, width: 460, height: 420), styleMask: [.titled, .closable, .resizable, .miniaturizable], backing: .buffered, defer: false)
            window.title = "随手记 · 灵感卡片"; window.isReleasedWhenClosed = false; window.minSize = NSSize(width: 360, height: 280); window.delegate = self
            window.contentView = NSHostingView(rootView: CardEditorView(store: store, onConvert: { [weak self] in
                guard let model = self?.model, model.save(), let card = store.selected, let url = store.makeNote(card) else { return }
                model.refresh(rebuild: false); model.open(url); self?.controller?.window?.performClose(nil)
            }, windowTools: true)); window.setFrameAutosaveName("QuickCardWindowFrame"); window.collectionBehavior = [.moveToActiveSpace, .fullScreenAuxiliary]; window.level = floating ? .floating : .normal; if !window.setFrameUsingName("QuickCardWindowFrame") { window.center() }; controller = NSWindowController(window: window)
        }
        controller?.showWindow(nil); controller?.window?.makeKeyAndOrderFront(nil)
        DispatchQueue.main.async { if let view = self.controller?.window?.contentView { self.focusEditor(view) } }
    }
    private func focusEditor(_ view: NSView) { if let editor = view as? CardInputTextView { editor.window?.makeFirstResponder(editor); return }; for child in view.subviews { focusEditor(child) } }
    func windowShouldClose(_ sender: NSWindow) -> Bool { sender.makeFirstResponder(nil); return CardsStore.shared.flush() }
}
