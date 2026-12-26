import AppKit
import SwiftUI

struct BookmarksPane: View {
    @EnvironmentObject var store: Store
    var body: some View {
        let file = store.books
        Page(pane: .bookmarks, subtitle: "Type b and part of a name in the terminal to open one") {
            if store.openItem == Store.newItem { BookmarkCard(file: file, item: nil).id(Store.newItem) }
            if !file.editable {
                Text("\(BookmarksFile.path) isn’t one bookmark per line, so it can only be edited as text.").font(.row).foregroundStyle(Color.inkSoft).padding(.top, 20)
                Button("Show Source") { store.toggleSource() }.padding(.top, 8)
            } else {
                ForEach(file.bookmarks) { b in
                    Row(id: b.id, title: b.name) { Symbol(name: symbol(b.url)) } trailing: {
                        Text(URL(string: b.url)?.host ?? "").font(.system(size: 12)).foregroundStyle(Color.inkFaint).lineLimit(1)
                    } actions: {
                        Button { if let u = URL(string: b.url) { NSWorkspace.shared.open(u) } } label: {
                            Image(systemName: "arrow.up.right").font(.system(size: 10.5, weight: .semibold)).foregroundStyle(Color.inkSoft).frame(width: 22, height: 22).contentShape(Rectangle())
                        }
                        .buttonStyle(.plain).help("Open").accessibilityLabel("Open \(b.name)")
                    } card: { BookmarkCard(file: file, item: b) }
                }
            }
        }
    }
    private func symbol(_ url: String) -> String {
        url.contains("docs.google.com/document") ? "doc.text" : url.contains("metrics") || url.contains("sigma") ? "chart.bar" : "link"
    }
}

struct BookmarkCard: View {
    @EnvironmentObject var store: Store
    let file: BookmarksFile
    let item: Bookmark?
    @State private var name: String
    @State private var url: String
    init(file: BookmarksFile, item: Bookmark?) {
        self.file = file; self.item = item
        _name = State(initialValue: item?.name ?? ""); _url = State(initialValue: item?.url ?? "")
    }
    var body: some View {
        Card(save: save) {
            TitleField(prompt: "New Bookmark", text: $name)
            CodeField(prompt: "https://", text: $url)
            if let b = item {
                CardFooter { EmptyView() } trailing: {
                    CardButton(symbol: "arrow.up.right", help: "Open") { if let u = URL(string: url) { NSWorkspace.shared.open(u) } }
                    CardButton(symbol: "trash", help: "Delete") { store.delete(b.id) }
                }
            }
        }
    }
    private func save() throws {
        if let b = item { try store.perform(BookmarksFile.path, "Edit Bookmark", file.update(b, name: name, url: url)) }
        else if !name.trimmed.isEmpty || !url.trimmed.isEmpty {
            try store.perform(BookmarksFile.path, "New Bookmark", file.add(name: name, url: url), toast: "Added “\(name.trimmed)”")
        }
    }
}

struct ScriptsPane: View {
    @EnvironmentObject var store: Store
    var body: some View {
        Page(pane: .scripts, subtitle: "\(store.scripts.count) commands you can run from any terminal") {
            ForEach(store.scripts) { s in
                Row(id: s.id, title: s.name, note: s.summary, deletable: false) { Symbol(name: "scroll", tint: .inkFaint) } trailing: {
                    // Scripts that also have a shortcut show it.
                    if let k = store.skhd.shortcuts.first(where: { $0.enabled && CommandNamer.script($0.command) == s.name }) { KeyCaps(hotkey: k.hotkey) }
                    Text(s.language).font(.system(size: 11)).foregroundStyle(Color.inkFaint).frame(width: 44, alignment: .trailing)
                } card: { ScriptCard(script: s, title: s.name) { EmptyView() } }
            }
        }
    }
}

/// A whole file, edited in place.
struct ScriptCard<Extra: View>: View {
    @EnvironmentObject var store: Store
    let script: Script
    let title: String
    @ViewBuilder var extra: Extra
    @State private var text = ""
    @State private var saved = ""

    var body: some View {
        Card(save: { saved = try store.saveText(script.path, before: saved, after: text) }) {
            HStack { Text(title).font(.system(size: 14.5, weight: .medium)).foregroundStyle(Color.ink); Spacer(); extra }
            CodeEditor(text: $text).frame(height: editorHeight(script.text)).background(RoundedRectangle(cornerRadius: 6).fill(Color.page))
            CardFooter { Text(script.path).font(.system(size: 11, design: .monospaced)).foregroundStyle(Color.inkFaint) } trailing: {
                CardButton(symbol: "folder", help: "Show in Finder") { NSWorkspace.shared.activateFileViewerSelecting([store.url(script.path)]) }
            }
        }
        .onAppear { text = script.text; saved = script.text }
    }
}

struct MenuBarPane: View {
    @EnvironmentObject var store: Store
    @State private var outputs: [String: String] = [:]
    private static let intervals = ["5s", "10s", "30s", "1m", "5m", "15m", "1h", "6h", "1d"]

    var body: some View {
        Page(pane: .menubar, subtitle: "\(store.plugins.filter(\.enabled).count) plugins on, shown by xbar") {
            Color.clear.frame(height: 6)
            ForEach(store.plugins) { p in
                Row(id: p.id, title: p.title, note: note(p), dimmed: !p.enabled, deletable: false) { Symbol(name: "menubar.rectangle", tint: .inkFaint) } trailing: {
                    if let out = outputs[p.id] {
                        Text(out).font(.system(size: 12, weight: .medium)).foregroundStyle(Color.ink).lineLimit(1)
                            .padding(.horizontal, 8).frame(height: 21).background(Capsule().fill(Color.keycap))
                    }
                } actions: {
                    CardButton(symbol: "play", help: "Try it once") { run(p) }
                    if p.enabled, !store.isLinked(p) {
                        Button("Link") { store.linkPlugin(p) }.buttonStyle(.plain).font(.system(size: 12, weight: .medium)).foregroundStyle(Color.thingsBlue)
                            .help("Links it into xbar’s plugins folder so it appears in the menu bar")
                    }
                    SwitchControl(isOn: p.enabled) { on in store.attempt { try store.rename(p, to: p.path(enabled: on)) } }
                } card: {
                    ScriptCard(script: p.script, title: p.title) {
                        if let now = p.interval {
                            let options = Self.intervals.contains(now) ? Self.intervals : [now] + Self.intervals
                            ChoiceControl(value: now, options: options.map { ($0, Plugin.spoken($0)) }) { new in
                                // Save the text first; renaming closes the card.
                                if store.closeEditor() { store.attempt { try store.rename(p, to: p.path(interval: new)) } }
                            }
                        }
                    }
                }
            }
        }
    }

    private func note(_ p: Plugin) -> String? {
        if !p.enabled { return "Off" }
        let every = p.interval.map(Plugin.spoken)
        return store.isLinked(p) ? every : [every, "not in the menu bar yet"].compactMap { $0 }.joined(separator: ", ")
    }

    private func run(_ p: Plugin) {
        outputs[p.id] = "…"
        Task {
            let r = await Shell.run([store.url(p.script.path).path])
            let first = r.out.components(separatedBy: "\n").first?.trimmed ?? ""
            outputs[p.id] = r.ok ? (first.isEmpty ? "(empty)" : first) : "Failed"
            if !r.ok { store.show(r.err.trimmed.components(separatedBy: "\n").last ?? "The plugin failed.", error: true) }
        }
    }
}
