import SwiftUI

struct CardSourceForm: View {
    @ObservedObject var store: CardsStore
    @ObservedObject private var settings = AppSettings.shared
    let card: NoteCard
    let close: () -> Void
    @State private var url: String
    @State private var title: String
    @State private var error: String?
    init(store: CardsStore, card: NoteCard, close: @escaping () -> Void) {
        self.store = store; self.card = card; self.close = close
        _url = State(initialValue: card.sourceURL); _title = State(initialValue: card.sourceTitle)
    }
    var body: some View {
        VStack(alignment: .leading, spacing: 17) {
            Text("来源（可选）").font(.system(size: 17, weight: .semibold))
            Text("可以附上论坛或网页链接，也可以留空，直接写随笔。").font(.system(size: 11)).foregroundStyle(.secondary)
            VStack(alignment: .leading, spacing: 7) { Text("链接").font(.system(size: 11)); TextField("https://…", text: $url).textFieldStyle(.roundedBorder).onSubmit(save) }
            VStack(alignment: .leading, spacing: 7) { Text("来源名称（可选）").font(.system(size: 11)); TextField("例如：一篇有意思的帖子", text: $title).textFieldStyle(.roundedBorder).onSubmit(save) }
            if let error { Text(error).font(.system(size: 11)).foregroundStyle(.red) }
            HStack {
                Button("移除来源") { url = ""; title = ""; save() }.disabled(card.sourceURL.isEmpty && card.sourceTitle.isEmpty)
                Spacer(); Button("取消", action: close).keyboardShortcut(.cancelAction); Button("保存", action: save).keyboardShortcut(.defaultAction)
            }
        }.padding(24).frame(width: 440).background(background).tint(settings.accent.color).preferredColorScheme(settings.colorScheme)
    }
    private var background: Color { settings.appearance == .sepia ? Color(red: 247/255, green: 241/255, blue: 227/255) : Color(nsColor: .textBackgroundColor) }
    private func save() {
        do { if try store.setSource(card, url: url, title: title) { close() } else { error = store.notice ?? "保存失败，请重试。" } }
        catch { self.error = error.localizedDescription }
    }
}

struct CardMergeView: View {
    @ObservedObject var store: CardsStore
    @ObservedObject private var settings = AppSettings.shared
    @State private var ordered: [NoteCard]
    @State private var title = "卡片合集"
    @State private var archive = false
    @State private var error: String?
    let onComplete: (URL) -> Void
    let onCancel: () -> Void
    let beforeMerge: () -> Bool
    init(store: CardsStore, cards: [NoteCard], onComplete: @escaping (URL) -> Void, onCancel: @escaping () -> Void, beforeMerge: @escaping () -> Bool) {
        self.store = store; _ordered = State(initialValue: cards); self.onComplete = onComplete; self.onCancel = onCancel; self.beforeMerge = beforeMerge
    }
    var body: some View {
        VStack(alignment: .leading, spacing: 16) {
            HStack { Text("合并成笔记").font(.system(size: 18, weight: .semibold)); Spacer(); Text("\(ordered.count) 张卡片").font(.system(size: 11)).foregroundStyle(.secondary) }
            TextField("笔记标题", text: $title).textFieldStyle(.roundedBorder).accessibilityLabel("合并笔记标题")
            HStack(alignment: .top, spacing: 16) {
                VStack(alignment: .leading, spacing: 10) {
                    Text("内容顺序").font(.system(size: 11, weight: .medium)).foregroundStyle(.secondary)
                    ScrollView {
                        VStack(spacing: 10) {
                            ForEach(Array(ordered.enumerated()), id: \.element.id) { index, card in
                                VStack(alignment: .leading, spacing: 8) {
                                    Text("\(index + 1). " + card.title).font(.system(size: 11, weight: .medium)).lineLimit(2)
                                    HStack(spacing: 12) {
                                        Button { ordered.swapAt(index, index - 1) } label: { Image(systemName: "arrow.up") }.disabled(index == 0).help("上移")
                                        Button { ordered.swapAt(index, index + 1) } label: { Image(systemName: "arrow.down") }.disabled(index == ordered.count - 1).help("下移")
                                        Spacer()
                                        Button { ordered.remove(at: index) } label: { Image(systemName: "xmark") }.help("从本次合并中移除，不删除原卡片")
                                    }.buttonStyle(.plain).font(.system(size: 10)).foregroundStyle(.secondary)
                                }.padding(10).background(Color.primary.opacity(0.035), in: RoundedRectangle(cornerRadius: 8))
                            }
                        }
                    }
                }.frame(width: 200)
                VStack(alignment: .leading, spacing: 10) {
                    Text("笔记预览").font(.system(size: 11, weight: .medium)).foregroundStyle(.secondary)
                    CardPreviewView(text: NoteCard.mergedMarkdown(ordered, title: title)).clipShape(RoundedRectangle(cornerRadius: 8))
                }.frame(maxWidth: .infinity, maxHeight: .infinity)
            }
            Toggle("合并后归档原卡片", isOn: $archive).font(.system(size: 11))
            Text("默认保留原卡片，卡片也可以长期独立使用。来源信息会随内容保留。").font(.system(size: 10)).foregroundStyle(.secondary)
            if let error { Text(error).font(.system(size: 11)).foregroundStyle(.red).lineLimit(3) }
            HStack { Spacer(); Button("取消", action: onCancel).keyboardShortcut(.cancelAction); Button("生成笔记") { merge() }.keyboardShortcut(.defaultAction).disabled(ordered.count < 2) }
        }.padding(24).frame(width: 700, height: 560).background(background).tint(settings.accent.color).preferredColorScheme(settings.colorScheme)
    }
    private var background: Color { settings.appearance == .sepia ? Color(red: 247/255, green: 241/255, blue: 227/255) : Color(nsColor: .textBackgroundColor) }
    private func merge() {
        guard beforeMerge() else { error = "当前文档保存失败，请先处理后再合并。"; return }
        do { onComplete(try store.merge(ordered, title: title, archiveOriginals: archive)) }
        catch { self.error = error.localizedDescription }
    }
}
