import SwiftUI

/// yabai settings the app knows how to present. Anything else in the file still
/// shows up, as a plain text field.
struct YabaiOption: Identifiable {
    enum Kind { case toggle, choice([(String, String)]), slider(ClosedRange<Double>, Double, String), text }
    var key, title: String
    var help: String?
    var kind: Kind
    var initial: String
    var id: String { key }

    static let sides = ["top_padding", "bottom_padding", "left_padding", "right_padding"]
    static let mouse = [("move", "Move window"), ("resize", "Resize window")]
    static let all: [YabaiOption] = [
        .init(key: "layout", title: "Arrange windows", kind: .choice([("bsp", "Tiled"), ("stack", "Stacked"), ("float", "Floating")]), initial: "bsp"),
        .init(key: "window_gap", title: "Gap between windows", kind: .slider(0...60, 1, " pt"), initial: "8"),
        .init(key: "auto_balance", title: "Keep windows the same size", kind: .toggle, initial: "on"),
        .init(key: "window_placement", title: "New windows go", kind: .choice([("first_child", "Left or top"), ("second_child", "Right or bottom")]), initial: "second_child"),
        .init(key: "split_ratio", title: "Split ratio", kind: .slider(0.1...0.9, 0.05, ""), initial: "0.5"),
        .init(key: "window_shadow", title: "Window shadows", help: "Needs System Integrity Protection partly off", kind: .choice([("on", "All windows"), ("float", "Floating only"), ("off", "None")]), initial: "on"),
        .init(key: "window_animation_duration", title: "Animation", help: "Needs System Integrity Protection partly off", kind: .slider(0...1, 0.05, " s"), initial: "0.0"),
        .init(key: "mouse_modifier", title: "Hold to use the mouse", kind: .choice([("alt", "⌥ Option"), ("cmd", "⌘ Command"), ("ctrl", "⌃ Control"), ("shift", "⇧ Shift"), ("fn", "fn")]), initial: "alt"),
        .init(key: "mouse_action1", title: "Left-drag", kind: .choice(mouse), initial: "move"),
        .init(key: "mouse_action2", title: "Right-drag", kind: .choice(mouse), initial: "resize"),
        .init(key: "mouse_drop_action", title: "Dropping on another window", kind: .choice([("swap", "Swaps them"), ("stack", "Stacks them")]), initial: "swap"),
        .init(key: "mouse_follows_focus", title: "Pointer follows focus", kind: .toggle, initial: "off"),
        .init(key: "focus_follows_mouse", title: "Focus follows pointer", kind: .choice([("off", "Off"), ("autofocus", "Focus"), ("autoraise", "Focus and raise")]), initial: "off"),
    ]
}

struct WindowsPane: View {
    @EnvironmentObject var store: Store
    @State private var live: [String: Double] = [:]
    @State private var eachSide = false

    private func number(_ key: String) -> Double { live[key] ?? store.yabai.setting(key).flatMap { Double($0.value) } ?? 0 }
    private func set(_ key: String, _ value: String) {
        live[key] = nil
        store.attempt { try store.perform(YabaiFile.path, "Change Setting", store.yabai.set(key, value)) }
    }

    var body: some View {
        let file = store.yabai
        let paddings = YabaiOption.sides.map { number($0) }
        let known = Set(YabaiOption.all.map(\.key) + YabaiOption.sides)
        Page(pane: .windows, subtitle: ["How yabai arranges your windows", store.effect(of: .windows)].compactMap { $0 }.joined(separator: "  ·  ")) {
            if store.needsYabaiRestart {
                HStack {
                    Text("Rules and spaces take effect when yabai restarts.").font(.system(size: 12.5)).foregroundStyle(Color.inkSoft)
                    Spacer()
                    Pill(text: "Restart yabai", tint: .thingsBlue) { store.restartYabai() }
                }
                .padding(.vertical, 6)
            }
            DesktopPreview(layout: file.setting("layout")?.value ?? "bsp", gap: number("window_gap"),
                           top: paddings[0], bottom: paddings[1], left: paddings[2], right: paddings[3])
                .frame(maxWidth: .infinity).padding(.top, 10)

            SectionTitle("Layout") { addMenu(file) }
            ForEach(YabaiOption.all.filter { file.setting($0.key) != nil }) { option in
                if let s = file.setting(option.key) { row(option, s) }
                if option.key == "window_gap" { paddingRows(file, paddings) }
            }
            ForEach(file.settings.filter { !known.contains($0.key) }) { s in
                SettingRow(id: s.id, title: s.key.replacingOccurrences(of: "_", with: " ").capitalizedFirst, help: nil) {
                    TextControl(value: s.value) { set(s.key, $0) }
                }
            }

            SectionTitle("Never Tile") {
                AppMenu(exclude: file.rules.filter(\.isSimpleFloat).flatMap { $0.apps ?? [] }) { app in
                    store.attempt { try store.perform(YabaiFile.path, "Add Rule", file.addFloating(app)) }
                }
            }
            Flow(spacing: 6) {
                ForEach(file.rules.filter(\.isSimpleFloat)) { r in
                    let name = r.apps?.joined(separator: ", ") ?? ""
                    HStack(spacing: 5) {
                        AppIcon(name: r.apps?.first ?? "").frame(width: 15, height: 15)
                        Text(name).font(.system(size: 12)).foregroundStyle(Color.ink)
                        Button { store.attempt { try store.perform(YabaiFile.path, "Remove Rule", file.removeLine(r.line), toast: "\(name) will be tiled again") } }
                            label: { Image(systemName: "xmark").font(.system(size: 8, weight: .bold)).foregroundStyle(Color.inkFaint) }
                            .buttonStyle(.plain).help("Tile \(name) again").accessibilityLabel("Tile \(name) again")
                    }
                    .padding(.horizontal, 8).frame(height: 24).background(Capsule().fill(Color.keycap)).id(r.id)
                }
            }
            .padding(.vertical, 6)
            ForEach(file.rules.filter { !$0.isSimpleFloat }) { r in
                Button { store.toggleSource(line: r.line) } label: {
                    HStack(spacing: 10) {
                        AppIcon(name: r.apps?.first ?? "").frame(width: 18, height: 18)
                        Text(r.apps?.joined(separator: ", ") ?? r["app"] ?? "Rule").font(.row).foregroundStyle(Color.ink)
                        Text(r.args.filter { $0.0 != "app" }.map { "\($0.0)=\($0.1)" }.joined(separator: "  ")).font(.system(size: 11, design: .monospaced))
                            .foregroundStyle(Color.inkFaint).lineLimit(1)
                        Spacer()
                        Image(systemName: "chevron.left.forwardslash.chevron.right").font(.system(size: 10)).foregroundStyle(Color.inkFaint)
                    }
                    .frame(minHeight: 30).contentShape(Rectangle())
                }
                .buttonStyle(.plain).help("Custom rule. Opens in \(YabaiFile.path).").id(r.id)
            }

            if !file.routes.isEmpty {
                SectionTitle("Spaces") { AddButton(help: "Add a space") { store.attempt { try store.perform(YabaiFile.path, "Add Space", file.addRoute(label: "space\((file.routes.map(\.space).max() ?? 0) + 1)")) } } }
                ForEach(file.routes) { r in SpaceRow(route: r) }
            }
        }
    }

    @ViewBuilder private func row(_ o: YabaiOption, _ s: YabaiSetting) -> some View {
        SettingRow(id: s.id, title: o.title, help: o.help) {
            switch o.kind {
            case .toggle: SwitchControl(isOn: s.value == "on") { set(o.key, $0 ? "on" : "off") }
            case .choice(let options): ChoiceControl(value: s.value, options: options) { set(o.key, $0) }
            case .slider(let range, let step, let unit):
                ValueSlider(value: Double(s.value) ?? 0, range: range, step: step,
                            format: { step < 1 ? String(format: "%.2f", $0) + unit : "\(Int($0))" + unit },
                            live: { live[o.key] = $0 },
                            commit: { set(o.key, step < 1 ? String(format: "%.2f", $0) : "\(Int($0))") })
            case .text: TextControl(value: s.value) { set(o.key, $0) }
            }
        }
    }

    @ViewBuilder private func paddingRows(_ file: YabaiFile, _ paddings: [Double]) -> some View {
        let even = Set(paddings).count == 1
        if even && !eachSide {
            SettingRow(id: "padding", title: "Space around the edges", help: nil) {
                Button("Each side…") { eachSide = true }.buttonStyle(.plain).font(.system(size: 12)).foregroundStyle(Color.thingsBlue)
                ValueSlider(value: paddings[0], range: 0...60, step: 1, format: { "\(Int($0)) pt" },
                            live: { v in for k in YabaiOption.sides { live[k] = v } },
                            commit: { v in
                                for k in YabaiOption.sides { live[k] = nil }
                                // One edit and one undo step for all four lines.
                                store.attempt {
                                    try store.perform(YabaiFile.path, "Change Padding", YabaiOption.sides.flatMap { try file.set($0, "\(Int(v))") })
                                }
                            })
            }
        } else {
            ForEach(YabaiOption.sides, id: \.self) { side in
                SettingRow(id: file.setting(side)?.id ?? side, title: side.replacingOccurrences(of: "_padding", with: " edge").capitalizedFirst, help: nil) {
                    ValueSlider(value: number(side), range: 0...60, step: 1, format: { "\(Int($0)) pt" }, live: { live[side] = $0 }, commit: { set(side, "\(Int($0))") })
                }
            }
        }
    }

    private func addMenu(_ file: YabaiFile) -> some View {
        Menu {
            ForEach(YabaiOption.all.filter { file.setting($0.key) == nil }) { o in Button(o.title) { set(o.key, o.initial) } }
        } label: { Image(systemName: "plus").font(.system(size: 11, weight: .semibold)) }
            .menuStyle(.borderlessButton).menuIndicator(.hidden).fixedSize().help("Add a setting").accessibilityLabel("Add a setting")
    }
}

struct SpaceRow: View {
    @EnvironmentObject var store: Store
    var route: SpaceRoute
    var body: some View {
        HStack(alignment: .top, spacing: 12) {
            Text("\(route.space)").font(.system(size: 12, weight: .semibold)).foregroundStyle(Color.inkSoft)
                .frame(width: 24, height: 24).background(RoundedRectangle(cornerRadius: 5).fill(Color.keycap))
            TextControl(value: route.label, width: 90) { v in save(label: v) }
            if let apps = route.apps {
                AppTokens(apps: apps) { save(apps: apps + [$0]) } remove: { gone in save(apps: apps.filter { $0 != gone }) }
            } else {
                Text(route.regex).font(.code).foregroundStyle(Color.inkSoft)
                Spacer()
            }
        }
        .padding(.vertical, 6).id(route.id)
    }
    private func save(apps: [String]? = nil, label: String? = nil) {
        store.attempt { try store.perform(YabaiFile.path, "Change Space", store.yabai.setRoute(route, apps: apps, label: label)) }
    }
}

/// A tiny desktop that responds while you drag.
struct DesktopPreview: View {
    var layout: String
    var gap, top, bottom, left, right: Double
    private let size = CGSize(width: 340, height: 212)
    private let scale = 0.42      // exaggerated so single points are visible

    var body: some View {
        let g = gap * scale
        let area = CGRect(x: left * scale, y: 10 + top * scale, width: size.width - (left + right) * scale, height: size.height - 10 - (top + bottom) * scale)
        ZStack(alignment: .topLeading) {
            LinearGradient(colors: [Color(light: 0x9CC4F5, dark: 0x2C4A78), Color(light: 0xC9B6F2, dark: 0x4B3A78)], startPoint: .topLeading, endPoint: .bottomTrailing)
            Rectangle().fill(.white.opacity(0.35)).frame(height: 10)
            switch layout {
            case "float":
                window(CGRect(x: 40, y: 34, width: 170, height: 110)); window(CGRect(x: 150, y: 80, width: 150, height: 100))
            case "stack":
                window(area)
            default:
                let half = (area.width - g) / 2, tall = (area.height - g) / 2
                window(CGRect(x: area.minX, y: area.minY, width: half, height: area.height))
                window(CGRect(x: area.minX + half + g, y: area.minY, width: half, height: tall))
                window(CGRect(x: area.minX + half + g, y: area.minY + tall + g, width: half, height: tall))
            }
        }
        .frame(width: size.width, height: size.height)
        .clipShape(RoundedRectangle(cornerRadius: 10))
        .overlay(RoundedRectangle(cornerRadius: 10).strokeBorder(.black.opacity(0.12)))
        .animation(.easeOut(duration: 0.12), value: [gap, top, bottom, left, right])
        .accessibilityLabel("Preview of the window layout")
    }

    private func window(_ r: CGRect) -> some View {
        RoundedRectangle(cornerRadius: 4).fill(Color.page)
            .overlay(alignment: .topLeading) {
                HStack(spacing: 2.5) { ForEach([Color.thingsRed, .thingsYellow, .thingsGreen], id: \.self) { Circle().fill($0).frame(width: 4, height: 4) } }.padding(5)
            }
            .shadow(color: .black.opacity(0.18), radius: 2.5, y: 1)
            .frame(width: max(r.width, 1), height: max(r.height, 1)).offset(x: r.minX, y: r.minY)
    }
}
