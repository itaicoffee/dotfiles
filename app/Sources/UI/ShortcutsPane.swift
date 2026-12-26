import SwiftUI

struct ShortcutsPane: View {
    @EnvironmentObject var store: Store
    var body: some View {
        let file = store.skhd
        Page(pane: .shortcuts, subtitle: subtitle(file)) {
            if store.openItem == Store.newItem { ShortcutCard(file: file, shortcut: nil).id(Store.newItem) }
            ForEach(Shortcut.Category.allCases, id: \.self) { category in
                let rows = file.shortcuts.filter { $0.category == category }
                if !rows.isEmpty {
                    SectionTitle(category.rawValue)
                    ForEach(rows) { s in
                        let clash = s.enabled ? file.conflicts(with: s.hotkey, excluding: s.id) : []
                        Row(id: s.id, title: s.title, note: clash.isEmpty ? (s.enabled ? nil : "Off") : "Same keys as \(clash[0].title)", dimmed: !s.enabled) {
                            ShortcutIcon(shortcut: s)
                        } trailing: {
                            KeyCaps(hotkey: s.hotkey, warning: !clash.isEmpty)
                        } card: {
                            ShortcutCard(file: file, shortcut: s)
                        }
                    }
                }
            }
        }
    }

    private func subtitle(_ f: SkhdFile) -> String {
        let clashes = Set(f.shortcuts.filter { $0.enabled && !f.conflicts(with: $0.hotkey, excluding: $0.id).isEmpty }.map(\.hotkey)).count
        return ["\(f.shortcuts.count) shortcuts", clashes > 0 ? "\(clashes) used twice" : nil, store.effect(of: .shortcuts)].compactMap { $0 }.joined(separator: "  ·  ")
    }
}

struct ShortcutIcon: View {
    var shortcut: Shortcut
    private var symbol: String {
        let c = shortcut.command
        if CommandNamer.url(c) != nil { return "globe" }
        if CommandNamer.script(c) != nil { return "scroll" }
        if c.trimmed == "open ~" { return "house" }
        switch shortcut.category {
        case .apps: return "terminal"
        case .focus: return "macwindow"
        case .spaces: return "square.grid.2x2"
        case .arrange: return c.contains("--space") ? "arrow.right.square" : "arrow.left.arrow.right"
        case .resize: return "arrow.up.left.and.arrow.down.right"
        case .layout: return "rectangle.split.2x1"
        case .other: return "gearshape"
        }
    }
    var body: some View {
        if let app = CommandNamer.appName(shortcut.command) { AppIcon(name: app, fallback: CommandNamer.url(shortcut.command) == nil ? "app.dashed" : "globe") } else { Symbol(name: symbol) }
    }
}

struct ShortcutCard: View {
    @EnvironmentObject var store: Store
    let file: SkhdFile
    let shortcut: Shortcut?
    @State private var title: String
    @State private var command: String
    @State private var hotkey: Hotkey?
    @State private var enabled: Bool

    init(file: SkhdFile, shortcut: Shortcut?) {
        self.file = file
        self.shortcut = shortcut
        _title = State(initialValue: shortcut?.title ?? "")
        _command = State(initialValue: shortcut?.command ?? "")
        _hotkey = State(initialValue: shortcut?.hotkey)
        _enabled = State(initialValue: shortcut?.enabled ?? true)
    }

    private var clashes: [Shortcut] { hotkey.map { file.conflicts(with: $0, excluding: shortcut?.id) } ?? [] }

    var body: some View {
        Card(save: save) {
            // A shared comment names the whole group, so only a shortcut with its own can be renamed.
            if shortcut?.alone ?? true { TitleField(prompt: "New Shortcut", text: $title) }
            else { Text(CommandNamer.name(command) ?? title).font(.system(size: 14.5, weight: .medium)).foregroundStyle(Color.ink) }
            CodeField(prompt: "Command, like  open -a \"Notes\"", text: $command)
            if !clashes.isEmpty {
                Label("Also used by \(clashes.map(\.title).joined(separator: ", "))", systemImage: "exclamationmark.triangle.fill")
                    .font(.system(size: 12)).foregroundStyle(Color.thingsOrange)
            }
            CardFooter {
                KeyRecorder(hotkey: $hotkey)
                if shortcut == nil {
                    AppMenu(exclude: []) { app in
                        command = "open -a \"\(app)\""
                        if title.isEmpty { title = "Open \(app)" }
                    }.help("Open an app")
                }
            } trailing: {
                CardButton(symbol: "play", help: "Run it now") { store.runCommand(command) }
                if let s = shortcut {
                    CardButton(symbol: "chevron.left.forwardslash.chevron.right", help: "Show in \(SkhdFile.path)") { store.toggleSource(line: s.line) }
                    CardButton(symbol: "trash", help: "Delete") { store.delete(s.id) }
                    SwitchControl(isOn: enabled) { enabled = $0 }.help("Turned off, it stays in the file as a comment")
                }
            }
        }
    }

    private func save() throws {
        if let s = shortcut {
            try store.perform(SkhdFile.path, "Edit Shortcut", file.update(s, title: title, hotkey: hotkey, command: command, enabled: enabled))
        } else if !title.trimmed.isEmpty || !command.trimmed.isEmpty || hotkey != nil {
            guard let hotkey else { throw EditError.invalid("Record the keys for this shortcut first.") }
            try store.perform(SkhdFile.path, "New Shortcut", file.add(title: title, hotkey: hotkey, command: command), toast: "Added \(hotkey.display)")
        }
    }
}
