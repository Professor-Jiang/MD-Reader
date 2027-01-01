import SwiftUI
import AppKit
import WebKit

enum AppearanceMode: String, CaseIterable, Identifiable {
    case system, light, dark, sepia
    var id: String { rawValue }
    var title: String { self == .system ? "跟随系统" : self == .light ? "浅色" : self == .sepia ? "护眼" : "深色" }
}
enum AccentChoice: String, CaseIterable, Identifiable {
    case indigo, green, gray
    var id: String { rawValue }
    var title: String { self == .indigo ? "靛蓝" : self == .green ? "绿色" : "灰色" }
    var color: Color {
        Color(nsColor: NSColor(name: nil) { appearance in
            let dark = appearance.bestMatch(from: [.darkAqua, .aqua]) == .darkAqua
            switch self {
            case .indigo: return dark ? NSColor(srgbRed: 0.67, green: 0.71, blue: 1, alpha: 1) : NSColor(srgbRed: 0.36, green: 0.40, blue: 0.81, alpha: 1)
            case .green: return dark ? NSColor(srgbRed: 0.61, green: 0.80, blue: 0.69, alpha: 1) : NSColor(srgbRed: 0.28, green: 0.49, blue: 0.37, alpha: 1)
            case .gray: return dark ? NSColor(srgbRed: 0.71, green: 0.75, blue: 0.80, alpha: 1) : NSColor(srgbRed: 0.43, green: 0.46, blue: 0.51, alpha: 1)
            }
        })
    }
}
enum ContentWidth: String, CaseIterable, Identifiable {
    case compact, standard, wide, ultraWide, adaptive
    var id: String { rawValue }
    var title: String {
        switch self {
        case .compact: return "紧凑"
        case .standard: return "普通"
        case .wide: return "宽幅"
        case .ultraWide: return "超宽"
        case .adaptive: return "自适应"
        }
    }
    var pixels: Int {
        switch self {
        case .compact: return 640
        case .standard: return 800
        case .wide: return 1040
        case .ultraWide: return 1440
        case .adaptive: return 0
        }
    }
}

@MainActor final class AppSettings: ObservableObject {
    static let shared = AppSettings()
    private let defaults: UserDefaults
    private let managesAppearance: Bool
    @Published var appearance: AppearanceMode { didSet { defaults.set(appearance.rawValue, forKey: "appearanceMode"); applyAppearance() } }
    @Published var accent: AccentChoice { didSet { defaults.set(accent.rawValue, forKey: "accentChoice") } }
    @Published var fontSize: Double { didSet { defaults.set(fontSize, forKey: "documentFontSize") } }
    @Published var contentWidth: ContentWidth { didSet { defaults.set(contentWidth.rawValue, forKey: "documentContentWidth") } }
    @Published var codeBackground: AppearanceMode { didSet { defaults.set(codeBackground.rawValue, forKey: "codeTheme") } }
    init(defaults: UserDefaults = .standard, managesAppearance: Bool = true) {
        self.defaults = defaults; self.managesAppearance = managesAppearance
        appearance = AppearanceMode(rawValue: defaults.string(forKey: "appearanceMode") ?? "") ?? .system
        accent = AccentChoice(rawValue: defaults.string(forKey: "accentChoice") ?? "") ?? .indigo
        let size = defaults.double(forKey: "documentFontSize")
        fontSize = (14...20).contains(size) ? size : 16
        contentWidth = ContentWidth(rawValue: defaults.string(forKey: "documentContentWidth") ?? "") ?? .adaptive
        codeBackground = AppearanceMode(rawValue: defaults.string(forKey: "codeTheme") ?? "") ?? .system
    }
    var colorScheme: ColorScheme? { appearance == .system ? nil : appearance == .dark ? .dark : .light }
    func applyAppearance() {
        guard managesAppearance else { return }
        NSApp?.appearance = appearance == .system ? nil : NSAppearance(named: appearance == .dark ? .darkAqua : .aqua)
    }
    func reset() { appearance = .system; accent = .indigo; fontSize = 16; contentWidth = .adaptive; codeBackground = .system }
    var webJSON: String {
        let data = try! JSONSerialization.data(withJSONObject: ["appearance": appearance.rawValue, "accent": accent.rawValue, "fontSize": min(20,max(14,fontSize)), "contentWidth": contentWidth.pixels, "codeTheme": codeBackground.rawValue] as [String: Any], options: [.sortedKeys])
        return String(data: data, encoding: .utf8)!
    }
    func inject(into config: WKWebViewConfiguration) {
        config.userContentController.addUserScript(WKUserScript(source: "window.marknotePreferences=\(webJSON);", injectionTime: .atDocumentStart, forMainFrameOnly: true))
    }
}

@MainActor final class SettingsWindow {
    static let shared = SettingsWindow()
    private var controller: NSWindowController?
    func show() {
        if controller == nil {
            let window = NSWindow(contentRect: NSRect(x: 0, y: 0, width: 510, height: 470), styleMask: [.titled, .closable, .miniaturizable], backing: .buffered, defer: false)
            window.title = "设置"; window.isReleasedWhenClosed = false
            window.contentView = NSHostingView(rootView: SettingsView())
            window.center(); controller = NSWindowController(window: window)
        }
        controller?.showWindow(nil); controller?.window?.makeKeyAndOrderFront(nil); NSApp.activate(ignoringOtherApps: true)
    }
}

struct SettingsView: View {
    @ObservedObject private var settings = AppSettings.shared
    var body: some View {
        VStack(alignment: .leading, spacing: 20) {
            HStack(spacing: 10) {
                Image(systemName: "slider.horizontal.3").font(.system(size: 22)).foregroundStyle(settings.accent.color)
                VStack(alignment: .leading, spacing: 4) {
                    Text("让工作空间更适合你").font(.system(size: 17, weight: .semibold))
                    Text("即时生效，自动保存在这台 Mac 上。").font(.system(size: 11)).foregroundStyle(.secondary)
                }
            }
            Form {
                Section("外观") {
                    Picker("界面风格", selection: $settings.appearance) { ForEach(AppearanceMode.allCases) { Text($0.title).tag($0) } }.pickerStyle(.segmented)
                    Picker("强调色", selection: $settings.accent) { ForEach(AccentChoice.allCases) { Text($0.title).tag($0) } }.pickerStyle(.segmented)
                }
                Section("阅读与书写") {
                    HStack {
                        Text("正文字号")
                        Slider(value: $settings.fontSize, in: 14...20, step: 1).accessibilityLabel("正文字号")
                        Text("\(Int(settings.fontSize)) px").monospacedDigit().frame(width: 42)
                    }
                    Picker("内容宽度", selection: $settings.contentWidth) { ForEach(ContentWidth.allCases) { Text($0.title).tag($0) } }.pickerStyle(.segmented)
                    Picker("代码块背景", selection: $settings.codeBackground) {
                        Text("跟随外观").tag(AppearanceMode.system)
                        Text("浅色").tag(AppearanceMode.light)
                        Text("深色").tag(AppearanceMode.dark)
                    }.pickerStyle(.segmented)
                }
            }.formStyle(.grouped)
            HStack {
                Text("字号和内容宽度应用于 Markdown 文档。").font(.system(size: 10)).foregroundStyle(.secondary)
                Spacer()
                Button("恢复默认") { settings.reset() }.buttonStyle(.plain).foregroundStyle(settings.accent.color)
            }
        }.padding(24).frame(width: 510, height: 470).background(settings.appearance == .sepia ? Color(red: 247/255, green: 241/255, blue: 227/255) : Color(nsColor: .windowBackgroundColor)).tint(settings.accent.color).preferredColorScheme(settings.colorScheme)
    }
}
