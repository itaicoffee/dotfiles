import AppKit
import SwiftUI

// MARK: Page scaffolding

/// Title, subtitle and scrolling content, with room to breathe.
struct Page<Content: View>: View {
    @EnvironmentObject var store: Store
    var pane: Pane
    var subtitle: String
    @ViewBuilder var content: Content

    var body: some View {
        GeometryReader { area in
        ScrollViewReader { proxy in
            ScrollView {
                VStack(alignment: .leading, spacing: 0) {
                    HStack(spacing: 10) {
                        Image(systemName: pane.symbol).font(.system(size: 19, weight: .semibold)).foregroundStyle(pane.tint)
                            .frame(width: 26)
                        Text(pane.title).font(.system(size: 25, weight: .bold)).foregroundStyle(Color.ink)
                    }
                    Text(subtitle).font(.system(size: 13)).foregroundStyle(Color.inkSoft)
                        .padding(.top, 6).padding(.leading, 36)
                    VStack(alignment: .leading, spacing: 0) { content }.padding(.top, 14)
                }
                .padding(.horizontal, 44).padding(.top, 46).padding(.bottom, 90)
                .frame(maxWidth: 780, alignment: .leading)
                .frame(maxWidth: .infinity, minHeight: area.size.height, alignment: .top)
                .background {
                    // Clicking the empty page puts the open card away.
                    Button { store.closeEditor(); store.highlighted = nil } label: { Color.clear.contentShape(Rectangle()) }
                        .buttonStyle(.plain).focusable(false).accessibilityHidden(true)
                }
            }
            .onAppear { jump(proxy, animated: false) }
            .onChange(of: store.highlighted) { jump(proxy, animated: true) }
            .onChange(of: store.openItem) { if store.openItem == Store.newItem { withAnimation { proxy.scrollTo(Store.newItem, anchor: .center) } } }
        }
        }
        .animation(.settle, value: store.openItem)
    }

    private func jump(_ proxy: ScrollViewProxy, animated: Bool) {
        guard let id = store.highlighted else { return }
        DispatchQueue.main.async {
            if animated { withAnimation(.easeOut(duration: 0.15)) { proxy.scrollTo(id) } } else { proxy.scrollTo(id, anchor: .center) }
        }
    }
}

struct SectionTitle<Trailing: View>: View {
    var text: String
    @ViewBuilder var trailing: Trailing
    init(_ text: String, @ViewBuilder trailing: () -> Trailing) { self.text = text; self.trailing = trailing() }

    var body: some View {
        VStack(spacing: 5) {
            HStack {
                Text(text).font(.system(size: 14, weight: .bold)).foregroundStyle(Color.thingsBlue)
                Spacer()
                trailing
            }
            Rectangle().fill(Color.hairline).frame(height: 1)
        }
        .padding(.top, 24).padding(.bottom, 5)
    }
}
extension SectionTitle where Trailing == EmptyView {
    init(_ text: String) { self.init(text) { EmptyView() } }
}

/// Small text button that adds something to a section.
struct AddButton: View {
    var help: String
    var action: () -> Void
    var body: some View {
        Button(action: action) {
            Image(systemName: "plus").font(.system(size: 11, weight: .semibold)).foregroundStyle(Color.inkSoft)
                .frame(width: 22, height: 18).contentShape(Rectangle())
        }
        .buttonStyle(.plain).help(help).accessibilityLabel(help)
    }
}

// MARK: Rows that open into cards

/// A quiet line that opens in place into a card, like a to-do.
struct Row<Icon: View, Trailing: View, Actions: View, Card: View>: View {
    @EnvironmentObject var store: Store
    var id: String
    var title: String
    var note: String?
    var dimmed = false
    var deletable = true
    @ViewBuilder var icon: Icon
    @ViewBuilder var trailing: Trailing
    /// Controls that do something other than open the row. They sit beside the
    /// row's own button, because a button inside a button loses its clicks.
    @ViewBuilder var actions: Actions
    @ViewBuilder var card: Card

    var body: some View {
        Group {
            if store.openItem == id {
                card.transition(.opacity)
            } else {
                HStack(spacing: 10) {
                    Button { store.open(id) } label: {
                        HStack(spacing: 10) {
                            icon.frame(width: 18, height: 18)
                            Text(title).font(.row).foregroundStyle(Color.ink).lineLimit(1).layoutPriority(1)
                            if let note { Text(note).font(.system(size: 12)).foregroundStyle(Color.inkFaint).lineLimit(1).truncationMode(.tail) }
                            Spacer(minLength: 12)
                            trailing
                        }
                        .frame(minHeight: 30).opacity(dimmed ? 0.45 : 1).contentShape(Rectangle())
                    }
                    .buttonStyle(.plain)
                    actions
                }
                .padding(.horizontal, 8)
                .background(RoundedRectangle(cornerRadius: 6).fill(store.highlighted == id ? Color.selection : .clear))
                .contextMenu {
                    Button("Edit") { store.open(id) }
                    if let line = Int(id.components(separatedBy: ":").last ?? ""), store.pane.file != nil {
                        Button("Show in Source") { store.toggleSource(line: line) }
                    }
                    if deletable { Divider(); Button("Delete") { store.delete(id) } }
                }
            }
        }
        .padding(.horizontal, -8)
        .id(id)
    }
}
extension Row where Actions == EmptyView {
    init(id: String, title: String, note: String? = nil, dimmed: Bool = false, deletable: Bool = true,
         @ViewBuilder icon: () -> Icon, @ViewBuilder trailing: () -> Trailing, @ViewBuilder card: () -> Card) {
        self.init(id: id, title: title, note: note, dimmed: dimmed, deletable: deletable, icon: icon, trailing: trailing, actions: { EmptyView() }, card: card)
    }
}

/// The opened state. `save` runs when the card closes, however it closes.
struct Card<Content: View>: View {
    @EnvironmentObject var store: Store
    var save: () throws -> Void
    @ViewBuilder var content: Content

    var body: some View {
        VStack(alignment: .leading, spacing: 10) { content }
            .padding(16)
            .frame(maxWidth: .infinity, alignment: .leading)
            .background(RoundedRectangle(cornerRadius: 9).fill(Color.card)
                .shadow(color: .black.opacity(0.14), radius: 7, y: 2).shadow(color: .black.opacity(0.10), radius: 0.7))
            .contentShape(Rectangle())
            .onTapGesture {}      // taps inside must not close it
            .padding(.vertical, 10).padding(.horizontal, -6)
            .onAppear { store.commitHandler = save }
    }
}

/// Bottom line of a card: context on the left, quiet actions on the right.
struct CardFooter<Leading: View, Trailing: View>: View {
    @ViewBuilder var leading: Leading
    @ViewBuilder var trailing: Trailing
    var body: some View {
        HStack(spacing: 12) { leading; Spacer(minLength: 8); trailing }.padding(.top, 2)
    }
}

struct CardButton: View {
    var symbol: String
    var help: String
    var action: () -> Void
    var body: some View {
        Button(action: action) {
            Image(systemName: symbol).font(.system(size: 13)).foregroundStyle(Color.inkSoft).frame(width: 24, height: 22).contentShape(Rectangle())
        }
        .buttonStyle(.plain).help(help).accessibilityLabel(help)
    }
}

struct TitleField: View {
    var prompt: String
    @Binding var text: String
    @FocusState private var focused: Bool
    @EnvironmentObject var store: Store
    var body: some View {
        TextField(prompt, text: $text).textFieldStyle(.plain).font(.system(size: 14.5, weight: .medium)).foregroundStyle(Color.ink)
            .focused($focused).onAppear { focused = true }.onSubmit { store.closeEditor() }
    }
}

struct CodeField: View {
    var prompt: String
    @Binding var text: String
    @EnvironmentObject var store: Store
    var body: some View {
        TextField(prompt, text: $text, axis: .vertical).textFieldStyle(.plain).font(.code).foregroundStyle(Color.inkSoft)
            .lineLimit(1...12).onSubmit { store.closeEditor() }
    }
}

// MARK: Icons

/// The app's real icon when it's installed, a symbol otherwise.
struct AppIcon: View {
    var name: String
    var fallback = "app.dashed"
    private static var cache: [String: NSImage?] = [:]

    static func find(_ name: String) -> NSImage? {
        if let hit = cache[name] { return hit }
        let home = NSHomeDirectory()
        let dirs = ["/Applications", "/System/Applications", "/System/Applications/Utilities", "/Applications/Utilities",
                    home + "/Applications", home + "/Applications/Chrome Apps.localized"]
        let path = dirs.map { "\($0)/\(name).app" }.first { FileManager.default.fileExists(atPath: $0) }
        let image = path.map { NSWorkspace.shared.icon(forFile: $0) }
        cache[name] = image
        return image
    }

    var body: some View {
        if let image = Self.find(name) { Image(nsImage: image).resizable().interpolation(.high) }
        else { Image(systemName: fallback).font(.system(size: 13)).foregroundStyle(Color.inkFaint) }
    }
}

struct Symbol: View {
    var name: String
    var tint = Color.inkSoft
    var body: some View { Image(systemName: name).font(.system(size: 12.5, weight: .medium)).foregroundStyle(tint) }
}

// MARK: Keys

struct KeyCaps: View {
    var hotkey: Hotkey
    var warning = false
    var body: some View {
        HStack(spacing: 3) {
            ForEach(Array(hotkey.glyphs.enumerated()), id: \.offset) { _, g in
                Text(g).font(.system(size: 11.5, weight: .medium)).foregroundStyle(warning ? Color.thingsOrange : Color.inkSoft)
                    .padding(.horizontal, 5).frame(minWidth: 20, minHeight: 19)
                    .background(RoundedRectangle(cornerRadius: 4.5).fill(warning ? Color.thingsOrange.opacity(0.14) : Color.keycap))
            }
        }
        .accessibilityElement(children: .ignore).accessibilityLabel(hotkey.source)
    }
}

/// Click, press the keys, done.
struct KeyRecorder: View {
    @Binding var hotkey: Hotkey?
    @StateObject private var recorder = Recorder()

    var body: some View {
        Button { recorder.recording ? recorder.stop() : recorder.start { hotkey = $0 } } label: {
            Group {
                if recorder.recording { Text("Press the keys…").foregroundStyle(Color.thingsBlue) }
                else if let hotkey { KeyCaps(hotkey: hotkey) }
                else { Text("Record Shortcut").foregroundStyle(Color.thingsBlue) }
            }
            .font(.system(size: 12, weight: .medium)).padding(.horizontal, 6).frame(minHeight: 27)
            .background(RoundedRectangle(cornerRadius: 6).strokeBorder(recorder.recording ? Color.thingsBlue : Color.hairline))
            .contentShape(Rectangle())
        }
        .buttonStyle(.plain).help("Click, then press the new keys. Esc cancels.")
        .onDisappear { recorder.stop() }
    }
}

// MARK: Settings controls

struct SettingRow<Control: View>: View {
    @EnvironmentObject var store: Store
    var id: String
    var title: String
    var help: String?
    @ViewBuilder var control: Control
    var body: some View {
        HStack(spacing: 12) {
            VStack(alignment: .leading, spacing: 2) {
                Text(title).font(.row).foregroundStyle(Color.ink)
                if let help { Text(help).font(.system(size: 11.5)).foregroundStyle(Color.inkFaint) }
            }
            Spacer(minLength: 16)
            control
        }
        .padding(.horizontal, 8).padding(.vertical, 5).frame(minHeight: 34)
        .background(RoundedRectangle(cornerRadius: 6).fill(store.highlighted == id ? Color.selection : .clear))
        .padding(.horizontal, -8)
        .id(id)
    }
}

/// Slider that shows its value live and writes the file once, on release.
struct ValueSlider: View {
    var value: Double
    var range: ClosedRange<Double>
    var step: Double
    var format: (Double) -> String
    var live: (Double) -> Void = { _ in }
    var commit: (Double) -> Void
    @State private var draft: Double?

    var body: some View {
        HStack(spacing: 10) {
            Slider(value: Binding(get: { min(max(draft ?? value, range.lowerBound), range.upperBound) },
                                  set: { let v = ($0 / step).rounded() * step; draft = v; live(v) }), in: range) { editing in
                if !editing, let d = draft { commit(d); draft = nil }
            }
            .controlSize(.small).frame(width: 170)
            Text(format(draft ?? value)).font(.system(size: 12.5).monospacedDigit()).foregroundStyle(Color.inkSoft).frame(width: 46, alignment: .trailing)
        }
    }
}

struct SwitchControl: View {
    var isOn: Bool
    var set: (Bool) -> Void
    var body: some View {
        Toggle("", isOn: Binding(get: { isOn }, set: set)).labelsHidden().toggleStyle(.switch).controlSize(.mini)
    }
}

struct ChoiceControl: View {
    var value: String
    var options: [(String, String)]
    var set: (String) -> Void
    var body: some View {
        Picker("", selection: Binding(get: { value }, set: set)) {
            ForEach(options, id: \.0) { Text($0.1).tag($0.0) }
            if !options.contains(where: { $0.0 == value }) { Text(value).tag(value) }
        }
        .labelsHidden().fixedSize()
    }
}

/// One-line text setting, saved on Return or when it loses focus.
struct TextControl: View {
    var value: String
    var width: CGFloat = 180
    var set: (String) -> Void
    @State private var draft = ""
    @FocusState private var focused: Bool
    var body: some View {
        TextField("", text: $draft).textFieldStyle(.roundedBorder).font(.code).frame(width: width).focused($focused)
            .onAppear { draft = value }
            .onChange(of: value) { draft = value }
            .onSubmit(save)
            .onChange(of: focused) { if !focused { save() } }
    }
    private func save() { if draft != value { set(draft); draft = value } }
}

/// App names as tokens, with a menu to add one.
struct AppTokens: View {
    var apps: [String]
    var add: (String) -> Void
    var remove: (String) -> Void
    var body: some View {
        Flow(spacing: 6) {
            ForEach(apps, id: \.self) { app in
                HStack(spacing: 5) {
                    AppIcon(name: app).frame(width: 15, height: 15)
                    Text(app).font(.system(size: 12)).foregroundStyle(Color.ink)
                    Button { remove(app) } label: { Image(systemName: "xmark").font(.system(size: 8, weight: .bold)).foregroundStyle(Color.inkFaint) }
                        .buttonStyle(.plain).help("Remove \(app)").accessibilityLabel("Remove \(app)")
                }
                .padding(.horizontal, 8).frame(height: 24).background(Capsule().fill(Color.keycap))
            }
            AppMenu(exclude: apps, pick: add)
        }
    }
}

struct AppMenu: View {
    var exclude: [String]
    var pick: (String) -> Void
    /// yabai matches the name a running app reports, which is not always its file name.
    private var running: [String] {
        NSWorkspace.shared.runningApplications.filter { $0.activationPolicy == .regular }.compactMap(\.localizedName)
    }
    private var installed: [String] {
        ["/Applications", "/System/Applications"].flatMap { (try? FileManager.default.contentsOfDirectory(atPath: $0)) ?? [] }
            .filter { $0.hasSuffix(".app") }.map { String($0.dropLast(4)) }
    }
    var body: some View {
        Menu {
            let open = Set(running).subtracting(exclude).sorted(), rest = Set(installed).subtracting(running).subtracting(exclude).sorted()
            Section("Open Now") { ForEach(open, id: \.self) { n in Button(n) { pick(n) } } }
            Section("Installed") { ForEach(rest, id: \.self) { n in Button(n) { pick(n) } } }
        } label: { Image(systemName: "plus").font(.system(size: 10, weight: .semibold)) }
            .menuStyle(.borderlessButton).menuIndicator(.hidden).fixedSize().frame(height: 24).help("Add an app").accessibilityLabel("Add an app")
    }
}

struct Flow: Layout {
    var spacing: CGFloat
    func sizeThatFits(proposal: ProposedViewSize, subviews: Subviews, cache: inout ()) -> CGSize {
        let r = arrange(proposal.width ?? .infinity, subviews)
        return CGSize(width: proposal.width ?? r.width, height: r.height)
    }
    func placeSubviews(in bounds: CGRect, proposal: ProposedViewSize, subviews: Subviews, cache: inout ()) {
        for (v, p) in zip(subviews, arrange(bounds.width, subviews).points) {
            v.place(at: CGPoint(x: bounds.minX + p.x, y: bounds.minY + p.y), proposal: .unspecified)
        }
    }
    private func arrange(_ width: CGFloat, _ views: Subviews) -> (points: [CGPoint], width: CGFloat, height: CGFloat) {
        var x: CGFloat = 0, y: CGFloat = 0, line: CGFloat = 0, widest: CGFloat = 0
        var points: [CGPoint] = []
        for v in views {
            let s = v.sizeThatFits(.unspecified)
            if x > 0, x + s.width > width { x = 0; y += line + spacing; line = 0 }
            points.append(CGPoint(x: x, y: y))
            x += s.width + spacing; line = max(line, s.height); widest = max(widest, x - spacing)
        }
        return (points, widest, y + line)
    }
}

struct Pill: View {
    var text: String
    var tint: Color
    var action: () -> Void
    var body: some View {
        Button(action: action) {
            Text(text).font(.system(size: 12, weight: .semibold)).foregroundStyle(.white)
                .padding(.horizontal, 12).frame(height: 25).background(Capsule().fill(tint)).contentShape(Capsule())
        }
        .buttonStyle(.plain)
    }
}
