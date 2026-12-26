import SwiftUI

struct FindResult: Identifiable {
    var pane: Pane
    var item: String?
    var title: String
    var detail: String
    var hotkey: Hotkey?
    var haystack: String
    var opens = true
    var id: String { pane.rawValue + (item ?? "") }
}

/// Start typing anywhere and go straight to a setting.
struct QuickFind: View {
    @EnvironmentObject var store: Store
    @State private var query = ""
    @State private var choice = 0
    @State private var caretPlaced = false
    @FocusState private var focused: Bool

    private var everything: [FindResult] {
        var out = Pane.allCases.map { FindResult(pane: $0, item: nil, title: $0.title, detail: "", haystack: $0.title) }
        func add(_ p: Pane, _ id: String, _ title: String, _ detail: String, hotkey: Hotkey? = nil, extra: String = "", opens: Bool = true) {
            out.append(.init(pane: p, item: id, title: title, detail: detail, hotkey: hotkey, haystack: "\(title) \(detail) \(extra)", opens: opens))
        }
        for s in store.skhd.shortcuts { add(.shortcuts, s.id, s.title, "", hotkey: s.hotkey, extra: s.hotkey.source + " " + s.hotkey.display + " " + s.command + " " + (s.comment ?? "")) }
        for s in store.yabai.settings { add(.windows, s.id, YabaiOption.all.first { $0.key == s.key }?.title ?? s.key.replacingOccurrences(of: "_", with: " ").capitalizedFirst, s.value, extra: s.key, opens: false) }
        for r in store.yabai.rules { add(.windows, r.id, r.apps?.joined(separator: ", ") ?? "Rule", "never tiled", extra: r.raw, opens: false) }
        for r in store.yabai.routes { add(.windows, r.id, "Space \(r.space): \(r.label)", r.apps?.joined(separator: ", ") ?? "", opens: false) }
        for s in store.wezterm.settings where s.context == nil { add(.terminal, s.id, s.key.replacingOccurrences(of: "_", with: " ").capitalizedFirst, s.string ?? s.value, extra: s.key + " terminal", opens: false) }
        for a in store.zsh.aliases + store.zsh.exports { add(.shell, a.id, a.name, a.value.text) }
        for f in store.zsh.functions { add(.shell, f.id, f.name, f.note ?? "") }
        for p in store.zsh.paths { add(.shell, p.id, p.value, "path") }
        for b in store.books.bookmarks { add(.bookmarks, b.id, b.name, "") }
        for p in store.plugins { add(.menubar, p.id, p.title, p.interval.map(Plugin.spoken) ?? "") }
        for s in store.scripts { add(.scripts, s.id, s.name, s.summary ?? "") }
        return out
    }

    private var results: [FindResult] {
        let words = query.lowercased().split(separator: " ").map(String.init)
        guard !words.isEmpty else { return [] }
        // "cmd shift l" means those keys, not any row containing an "l".
        func keys(_ r: FindResult) -> Bool {
            guard let k = r.hotkey else { return false }
            return Set(words).isSubset(of: Set(k.mods.map(\.rawValue) + [k.key])) && words.contains(k.key)
        }
        func score(_ r: FindResult) -> Int {
            if words.count > 1, keys(r) { return -1 }
            let t = r.title.lowercased(), q = query.lowercased().trimmed
            return t == q ? 0 : t.hasPrefix(q) ? 1 : t.components(separatedBy: " ").contains { $0.hasPrefix(q) } ? 2 : t.contains(q) ? 3 : 4
        }
        return everything.filter { r in let h = r.haystack.lowercased(); return words.allSatisfy(h.contains) }
            .enumerated().sorted { (score($0.element), $0.offset) < (score($1.element), $1.offset) }.prefix(9).map(\.element)
    }

    var body: some View {
        let results = results
        VStack(spacing: 0) {
            HStack(spacing: 8) {
                Image(systemName: "magnifyingglass").font(.system(size: 14)).foregroundStyle(Color.inkFaint)
                TextField("Quick Find", text: $query).textFieldStyle(.plain).font(.system(size: 15)).focused($focused)
                    .onSubmit { if results.indices.contains(choice) { pick(results[choice]) } }
                    .onKeyPress(.downArrow) { choice = min(choice + 1, max(results.count - 1, 0)); return .handled }
                    .onKeyPress(.upArrow) { choice = max(choice - 1, 0); return .handled }
                    .onKeyPress(.escape) { store.finding = false; return .handled }
            }
            .padding(.horizontal, 14).frame(height: 44)
            if !query.trimmed.isEmpty {
                Rectangle().fill(Color.hairline).frame(height: 1)
                VStack(spacing: 1) {
                    ForEach(Array(results.enumerated()), id: \.element.id) { i, r in
                        Button { pick(r) } label: {
                            HStack(spacing: 10) {
                                Image(systemName: r.pane.symbol).font(.system(size: 11.5, weight: .semibold)).foregroundStyle(r.pane.tint).frame(width: 18)
                                Text(r.title).font(.row).foregroundStyle(Color.ink).lineLimit(1).layoutPriority(1)
                                Text(r.detail).font(.system(size: 12)).foregroundStyle(Color.inkFaint).lineLimit(1)
                                Spacer(minLength: 8)
                                if let k = r.hotkey { KeyCaps(hotkey: k) }
                            }
                            .padding(.horizontal, 10).frame(height: 31)
                            .background(RoundedRectangle(cornerRadius: 6).fill(i == choice ? Color.selection : .clear)).contentShape(Rectangle())
                        }
                        .buttonStyle(.plain)
                    }
                    if results.isEmpty { Text("Nothing called “\(query.trimmed)”").font(.row).foregroundStyle(Color.inkFaint).padding(.vertical, 14) }
                }
                .padding(6)
            }
        }
        .frame(width: 460)
        .background(RoundedRectangle(cornerRadius: 11).fill(Color.card).shadow(color: .black.opacity(0.28), radius: 24, y: 10).shadow(color: .black.opacity(0.18), radius: 1))
        .onAppear { query = store.findSeed; caretPlaced = query.isEmpty; focused = true }
        // Focusing a field selects its text, so the next key would replace the letter
        // that opened this. Undo that selection, once.
        .onReceive(NotificationCenter.default.publisher(for: NSTextView.didChangeSelectionNotification)) { n in
            guard !caretPlaced, let field = n.object as? NSTextView, field.string == store.findSeed, field.selectedRange().length > 0 else { return }
            caretPlaced = true
            field.setSelectedRange(NSRange(location: field.string.utf16.count, length: 0))
        }
        .onChange(of: query) { choice = 0 }
    }

    private func pick(_ r: FindResult) {
        store.finding = false
        store.go(r.pane, item: r.item, opening: r.opens)
    }
}
