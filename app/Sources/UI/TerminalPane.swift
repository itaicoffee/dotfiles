import AppKit
import SwiftUI

struct TerminalPane: View {
    @EnvironmentObject var store: Store
    @State private var live: [String: Double] = [:]
    @State private var choosingTheme = false

    private static let extras: [(String, String, String)] = [
        ("line_height", "Line height", "1.0"), ("scrollback_lines", "Lines to remember", "10000"), ("enable_scroll_bar", "Scroll bar", "true"),
        ("default_cursor_style", "Cursor", "\"BlinkingBar\""), ("use_fancy_tab_bar", "Rounded tabs", "false"), ("audible_bell", "Bell", "\"Disabled\""),
    ]
    private static let titles: [String: String] = [
        "font_size": "Text size", "window_background_opacity": "Opacity", "macos_window_background_blur": "Background blur",
        "hide_tab_bar_if_only_one_tab": "Hide tab bar with a single tab", "window_decorations": "Window frame", "font": "Font",
    ].merging(extras.map { ($0.0, $0.1) }) { a, _ in a }
    private static let openingSize = [("initial_cols", "columns"), ("initial_rows", "rows")]
    private static let sliders: [String: (ClosedRange<Double>, Double)] = [
        "font_size": (9...32, 0.5), "window_background_opacity": (0.3...1, 0.05), "macos_window_background_blur": (0...100, 5), "line_height": (0.8...1.8, 0.05),
    ]
    private static let choices: [String: [(String, String)]] = [
        "default_cursor_style": [("SteadyBlock", "Block"), ("BlinkingBlock", "Blinking block"), ("SteadyBar", "Bar"), ("BlinkingBar", "Blinking bar"), ("SteadyUnderline", "Underline"), ("BlinkingUnderline", "Blinking underline")],
        "audible_bell": [("SystemBeep", "Beep"), ("Disabled", "Silent")],
        "window_decorations": [("TITLE | RESIZE", "Title bar"), ("RESIZE", "No title bar"), ("RESIZE | MACOS_FORCE_DISABLE_SHADOW", "No title bar or shadow"), ("INTEGRATED_BUTTONS|RESIZE", "Buttons in the tab bar")],
    ]

    private func set(_ key: String, _ value: String) {
        live[key] = nil
        store.attempt { try store.perform(WeztermFile.path, "Change Setting", store.wezterm.set(key, to: value)) }
    }
    private func number(_ key: String, _ fallback: Double) -> Double { live[key] ?? store.wezterm.setting(key)?.number ?? fallback }

    var body: some View {
        let file = store.wezterm
        let themeName = file.setting("color_scheme")?.string
        let theme = store.themes.first { $0.name == themeName } ?? .fallback
        let special: Set<String> = ["color_scheme", "font", "window_padding", "initial_cols", "initial_rows"]
        Page(pane: .terminal, subtitle: ["How WezTerm looks", store.effect(of: .terminal)].compactMap { $0 }.joined(separator: "  ·  ")) {
            TerminalPreview(theme: theme, font: fontName(file), size: number("font_size", 12), opacity: number("window_background_opacity", 1),
                            padding: file.setting("window_padding")?.table.map { t in (t.first { $0.0 == "left" }?.1 ?? 0, t.first { $0.0 == "top" }?.1 ?? 0) } ?? (0, 0))
                .frame(maxWidth: .infinity).padding(.top, 10)

            SectionTitle("Appearance") { addMenu(file) }
            SettingRow(id: file.setting("color_scheme")?.id ?? "color_scheme", title: "Theme", help: nil) {
                Button { choosingTheme = true } label: {
                    HStack(spacing: 8) { Swatches(theme: theme); Text(themeName ?? "WezTerm default").font(.row).foregroundStyle(Color.ink)
                        Image(systemName: "chevron.up.chevron.down").font(.system(size: 9)).foregroundStyle(Color.inkFaint) }.contentShape(Rectangle())
                }
                .buttonStyle(.plain)
                .popover(isPresented: $choosingTheme, arrowEdge: .bottom) {
                    ThemePicker(current: themeName) { set("color_scheme", WeztermFile.literal($0)) }.environmentObject(store)
                }
            }
            SettingRow(id: file.setting("font")?.id ?? "font", title: "Font", help: nil) {
                let families = Self.monospaced
                ChoiceControl(value: fontName(file) ?? "", options: [("", "WezTerm default")] + families.map { ($0, $0) }) { name in
                    if !name.isEmpty { set("font", "wezterm.font(\(WeztermFile.literal(name)))") }
                    else if let s = store.wezterm.setting("font") { store.attempt { try store.perform(WeztermFile.path, "Change Font", [store.wezterm.doc.replacing(s.line..<s.line + 1, with: [])]) } }
                }
            }
            ForEach(file.settings.filter { $0.context == nil && !special.contains($0.key) }) { s in
                SettingRow(id: s.id, title: Self.titles[s.key] ?? s.key.replacingOccurrences(of: "_", with: " ").capitalizedFirst, help: nil) { control(s) }
            }
            if let p = file.setting("window_padding"), let sides = p.table {
                SectionTitle("Space Around the Text")
                ForEach(sides, id: \.0) { side in
                    SettingRow(id: p.id + side.0, title: side.0.capitalizedFirst, help: nil) {
                        ValueSlider(value: side.1, range: 0...60, step: 1, format: { "\(Int($0)) pt" }) { v in
                            store.attempt { try store.perform(WeztermFile.path, "Change Padding", store.wezterm.setTable(p, field: side.0, to: v)) }
                        }
                    }
                }
            }
            let opening = Self.openingSize.compactMap { key, unit in file.setting(key).map { ($0, unit) } }
            if !opening.isEmpty {
                SectionTitle("Opening Size")
                SettingRow(id: opening[0].0.id, title: "New window", help: nil) {
                    ForEach(opening, id: \.0.key) { s, unit in
                        TextControl(value: s.value, width: 52) { v in
                            if Int(v) != nil { set(s.key, v) } else { store.show("Use a whole number of \(unit).", error: true) }
                        }
                        Text(unit).font(.system(size: 12)).foregroundStyle(Color.inkSoft)
                    }
                }
            }
            if !file.keys.isEmpty {
                SectionTitle("Keys in the Terminal")
                ForEach(file.keys) { k in
                    Button { store.toggleSource(line: k.line) } label: {
                        HStack(spacing: 10) {
                            Symbol(name: "keyboard").frame(width: 18)
                            Text(Self.meaning(k.action)).font(.row).foregroundStyle(Color.ink)
                            Spacer()
                            KeyCaps(hotkey: Self.hotkey(k))
                        }
                        .frame(minHeight: 30).contentShape(Rectangle())
                    }
                    .buttonStyle(.plain).help("Opens in \(WeztermFile.path)").id(k.id)
                }
            }
        }
    }

    @ViewBuilder private func control(_ s: LuaSetting) -> some View {
        if let options = Self.choices[s.key], let v = s.string {
            ChoiceControl(value: v, options: options) { set(s.key, WeztermFile.literal($0)) }
        } else if let on = s.bool {
            SwitchControl(isOn: on) { set(s.key, $0 ? "true" : "false") }
        } else if let n = s.number, let (range, step) = Self.sliders[s.key] {
            ValueSlider(value: n, range: range, step: step, format: { s.key.hasSuffix("opacity") ? "\(Int(($0 * 100).rounded()))%" : String(format: "%g", ($0 * 100).rounded() / 100) },
                        live: { live[s.key] = $0 }, commit: { set(s.key, WeztermFile.literal($0, like: s.value)) })
        } else if let text = s.string {
            TextControl(value: text) { set(s.key, WeztermFile.literal($0)) }
        } else if let n = s.number {
            TextControl(value: s.value, width: 90) { v in
                if Double(v) != nil { set(s.key, v) } else { store.show("“\(v)” isn’t a number, so it’s still \(WeztermFile.literal(n, like: s.value)).", error: true) }
            }
        } else {
            Button { store.toggleSource(line: s.line) } label: { Text(s.value).font(.code).foregroundStyle(Color.inkSoft).lineLimit(1) }.buttonStyle(.plain)
        }
    }

    private func addMenu(_ file: WeztermFile) -> some View {
        Menu {
            ForEach(Self.extras.filter { file.setting($0.0) == nil }, id: \.0) { e in Button(e.1) { set(e.0, e.2) } }
        } label: { Image(systemName: "plus").font(.system(size: 11, weight: .semibold)) }
            .menuStyle(.borderlessButton).menuIndicator(.hidden).fixedSize().help("Add a setting").accessibilityLabel("Add a setting")
    }

    private func fontName(_ file: WeztermFile) -> String? {
        file.setting("font")?.value.firstMatch(of: #/wezterm\.font\(?\s*["']([^"']+)["']/#).map { String($0.1) }
    }
    static let monospaced: [String] = {
        let m = NSFontManager.shared
        return m.availableFontFamilies.filter { f in !f.hasPrefix(".") && NSFont(name: f, size: 12)?.isFixedPitch == true
            || m.availableMembers(ofFontFamily: f)?.first.flatMap { $0[0] as? String }.flatMap { NSFont(name: $0, size: 12) }?.isFixedPitch == true && !f.hasPrefix(".") }
    }()

    private static func hotkey(_ k: LuaKey) -> Hotkey {
        let names: [String: Hotkey.Mod] = ["CMD": .cmd, "SUPER": .cmd, "OPT": .alt, "ALT": .alt, "CTRL": .ctrl, "SHIFT": .shift]
        return Hotkey(mods: Set(k.mods.components(separatedBy: "|").compactMap { names[$0.trimmed] }), key: k.key.replacingOccurrences(of: "Arrow", with: "").lowercased())
    }
    private static func meaning(_ action: String) -> String {
        let known = [#""\x01""#: "Start of line", #""\x05""#: "End of line", #""\x1bb""#: "Back one word", #""\x1bf""#: "Forward one word"]
        return known.first { action.contains($0.key) }?.value ?? action.replacingOccurrences(of: "wezterm.action.", with: "")
    }
}

struct Swatches: View {
    var theme: TerminalTheme
    var body: some View {
        HStack(spacing: 0) { ForEach(Array(theme.ansi.dropFirst().prefix(6).enumerated()), id: \.offset) { Color(hex: $0.element).frame(width: 8) } }
            .frame(height: 14).padding(3).background(Color(hex: theme.background)).clipShape(RoundedRectangle(cornerRadius: 4))
    }
}

/// Every theme WezTerm ships with, in its own colors.
struct ThemePicker: View {
    @EnvironmentObject var store: Store
    var current: String?
    var pick: (String) -> Void
    @State private var query = ""
    @FocusState private var focused: Bool

    private var matches: [TerminalTheme] {
        query.isEmpty ? store.themes : store.themes.filter { $0.name.localizedCaseInsensitiveContains(query) }
    }

    var body: some View {
        VStack(spacing: 0) {
            HStack(spacing: 6) {
                Image(systemName: "magnifyingglass").foregroundStyle(Color.inkFaint)
                TextField("Search \(store.themes.count) themes", text: $query).textFieldStyle(.plain).focused($focused)
            }
            .padding(12)
            Divider()
            if store.themes.isEmpty { Text("Install WezTerm to see its themes.").foregroundStyle(Color.inkSoft).frame(maxHeight: .infinity) }
            ScrollViewReader { proxy in
                ScrollView {
                    LazyVStack(spacing: 6) {
                        ForEach(matches) { t in
                            Button { pick(t.name) } label: {
                                HStack {
                                    Text(t.name).font(.system(size: 12.5, design: .monospaced)).foregroundStyle(Color(hex: t.foreground)).lineLimit(1)
                                    Spacer()
                                    HStack(spacing: 4) { ForEach(Array(t.ansi.dropFirst().prefix(6).enumerated()), id: \.offset) { Circle().fill(Color(hex: $0.element)).frame(width: 9, height: 9) } }
                                    Image(systemName: "checkmark").font(.system(size: 11, weight: .bold)).foregroundStyle(Color(hex: t.foreground)).opacity(t.name == current ? 1 : 0)
                                }
                                .padding(.horizontal, 12).frame(height: 34).background(RoundedRectangle(cornerRadius: 7).fill(Color(hex: t.background))).contentShape(Rectangle())
                            }
                            .buttonStyle(.plain).id(t.name)
                        }
                    }
                    .padding(10)
                }
                .onAppear { focused = true; if let current { proxy.scrollTo(current, anchor: .center) } }
            }
        }
        .frame(width: 360, height: 420)
    }
}

/// The prompt from zshrc, in the chosen theme.
struct TerminalPreview: View {
    var theme: TerminalTheme
    var font: String?
    var size, opacity: Double
    var padding: (Double, Double)

    private func c(_ i: Int) -> Color { Color(hex: theme.ansi.indices.contains(i) ? theme.ansi[i] : theme.foreground) }
    private var face: Font { font.map { .custom($0, size: size * 0.8) } ?? .system(size: size * 0.8, design: .monospaced) }

    var body: some View {
        VStack(alignment: .leading, spacing: 5) {
            Text("\(Text("~/dotfiles ").foregroundStyle(c(2)))\(Text("(master) ").foregroundStyle(c(6)))\(Text("λ ").foregroundStyle(c(3)))\(Text("git status -s").foregroundStyle(Color(hex: theme.foreground)))")
            Text("\(Text(" M ").foregroundStyle(c(1)))\(Text("wezterm.lua").foregroundStyle(Color(hex: theme.foreground)))")
            Text("\(Text("?? ").foregroundStyle(c(5)))\(Text("ideas.md").foregroundStyle(c(4)))")
            Text("\(Text("~/dotfiles ").foregroundStyle(c(2)))\(Text("(master) ").foregroundStyle(c(6)))\(Text("λ ").foregroundStyle(c(3)))\(Text("▏").foregroundStyle(Color(hex: theme.foreground)))")
        }
        .font(face).lineLimit(1)
        .padding(.horizontal, padding.0).padding(.vertical, padding.1)
        .frame(width: 440, height: 172, alignment: .topLeading)
        .background(Color(hex: theme.background).opacity(opacity))
        .clipShape(RoundedRectangle(cornerRadius: 9))
        .overlay(RoundedRectangle(cornerRadius: 9).strokeBorder(.white.opacity(0.12)))
        .shadow(color: .black.opacity(0.25), radius: 8, y: 4)
        .padding(22)
        .background(LinearGradient(colors: [Color(light: 0x9CC4F5, dark: 0x2C4A78), Color(light: 0xF2B6C8, dark: 0x784058)], startPoint: .topLeading, endPoint: .bottomTrailing))
        .clipShape(RoundedRectangle(cornerRadius: 12))
        .accessibilityLabel("Preview of the terminal")
    }
}
