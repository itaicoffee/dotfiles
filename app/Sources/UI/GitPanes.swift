import SwiftUI

struct ChangesPane: View {
    @EnvironmentObject var store: Store
    @State private var message = ""

    var body: some View {
        Page(pane: .changes, subtitle: store.changes.isEmpty ? "Everything is committed" : "Not committed yet on \(store.branch)") {
            if store.changes.isEmpty {
                VStack(spacing: 12) {
                    Image(systemName: "checkmark").font(.system(size: 30, weight: .light)).foregroundStyle(Color.inkFaint)
                    if let n = store.ahead, n > 0 {
                        Text("\(n) commit\(n == 1 ? "" : "s") ready to push").font(.row).foregroundStyle(Color.inkSoft)
                        Pill(text: store.busy ? "Pushing…" : "Push", tint: .thingsBlue) { store.push() }
                    } else {
                        Text("Edits you make show up here, ready to commit.").font(.row).foregroundStyle(Color.inkFaint)
                    }
                }
                .frame(maxWidth: .infinity).padding(.top, 120)
            } else {
                ForEach(store.changes) { c in ChangeRow(change: c) }
                HStack(spacing: 10) {
                    TextField(store.suggestedMessage.isEmpty ? "Message" : store.suggestedMessage, text: $message, axis: .vertical)
                        .textFieldStyle(.plain).font(.row).lineLimit(1...5).onSubmit(commit)
                    Pill(text: store.busy ? "Committing…" : "Commit", tint: store.included.isEmpty ? .inkFaint : .thingsBlue, action: commit)
                        .disabled(store.included.isEmpty || store.busy)
                }
                .padding(.horizontal, 14).padding(.vertical, 10)
                .background(RoundedRectangle(cornerRadius: 9).fill(Color.card).shadow(color: .black.opacity(0.14), radius: 7, y: 2).shadow(color: .black.opacity(0.1), radius: 0.7))
                .padding(.top, 26).padding(.horizontal, -6)
            }
        }
    }
    private func commit() { store.commit(message: message); message = "" }
}

struct ChangeRow: View {
    @EnvironmentObject var store: Store
    var change: FileChange
    @State private var diff: String?

    var body: some View {
        let on = !store.excluded.contains(change.path)
        VStack(alignment: .leading, spacing: 0) {
            HStack(spacing: 10) {
                Button { if on { store.excluded.insert(change.path) } else { store.excluded.remove(change.path) } } label: {
                    CheckBox(on: on)
                }
                .buttonStyle(.plain).help(on ? "Leave out of the commit" : "Include in the commit").accessibilityLabel("Include \(change.path)").accessibilityValue(on ? "on" : "off")
                Text(change.path).font(.row).foregroundStyle(Color.ink)
                if change.untracked, change.oldPath == nil { tag("New") }
                if change.deleted { tag("Deleted") }
                Spacer()
                if let p = Pane.owning(change.path) { CardButton(symbol: "arrow.right", help: "Go to \(p.title)") { store.go(p) } }
                if !change.untracked { CardButton(symbol: diff == nil ? "plus.forwardslash.minus" : "chevron.up", help: "Show the exact lines") { toggleDiff() } }
                if !change.untracked && !change.deleted || change.oldPath != nil {
                    CardButton(symbol: "arrow.uturn.backward", help: "Put back to the last commit") { store.discard(change) }
                }
            }
            .frame(minHeight: 32)
            ForEach(change.changes) { c in
                HStack(spacing: 6) {
                    Text(c.kind == .added ? "Added" : c.kind == .removed ? "Removed" : "").foregroundStyle(Color.inkFaint).frame(width: c.kind == .changed ? 0 : nil)
                    Text(c.kind == .changed ? c.label.capitalizedFirst : c.label).foregroundStyle(Color.inkSoft)
                    if c.kind == .changed {
                        Text(c.old ?? "").foregroundStyle(Color.inkFaint)
                        Image(systemName: "arrow.right").font(.system(size: 9, weight: .semibold)).foregroundStyle(Color.inkFaint)
                        Text(c.new ?? "").foregroundStyle(Color.ink)
                    }
                }
                .font(.system(size: 12.5)).lineLimit(1).padding(.leading, 28).frame(minHeight: 23)
            }
            if let diff { DiffText(text: diff).padding(.leading, 28).padding(.vertical, 8) }
        }
        .padding(.vertical, 3).opacity(on ? 1 : 0.5).id(change.id)
        .onChange(of: change) { if diff != nil { diff = nil } }
    }

    private func tag(_ s: String) -> some View {
        Text(s).font(.system(size: 10.5, weight: .medium)).foregroundStyle(Color.inkSoft).padding(.horizontal, 6).frame(height: 17).background(Capsule().fill(Color.keycap))
    }
    private func toggleDiff() {
        if diff != nil { diff = nil; return }
        guard let root = store.root else { return }
        Task { diff = await Git(root: root).diff(change.path) }
    }
}

struct CheckBox: View {
    var on: Bool
    var body: some View {
        RoundedRectangle(cornerRadius: 4).fill(on ? Color.thingsBlue : .clear)
            .overlay(RoundedRectangle(cornerRadius: 4).strokeBorder(on ? Color.thingsBlue : Color.inkFaint, lineWidth: 1.2))
            .overlay(Image(systemName: "checkmark").font(.system(size: 8.5, weight: .heavy)).foregroundStyle(.white).opacity(on ? 1 : 0))
            .frame(width: 15, height: 15).frame(width: 18, height: 18).contentShape(Rectangle())
    }
}

struct DiffText: View {
    var text: String
    var body: some View {
        // Skip git's file headers; very long diffs are better read in a terminal.
        let lines = text.components(separatedBy: "\n").filter { !$0.hasPrefix("diff --git") && !$0.hasPrefix("index ") && !$0.hasPrefix("--- ") && !$0.hasPrefix("+++ ") }
        VStack(alignment: .leading, spacing: 0) {
            ForEach(Array(lines.prefix(400).enumerated()), id: \.offset) { _, l in
                Text(l.isEmpty ? " " : l).foregroundStyle(l.hasPrefix("@@") ? Color.inkFaint : l.hasPrefix("+") ? .thingsGreen : l.hasPrefix("-") ? .thingsRed : .inkSoft)
                    .frame(maxWidth: .infinity, alignment: .leading).padding(.vertical, 1)
            }
            if lines.count > 400 { Text("\(lines.count - 400) more lines").foregroundStyle(Color.inkFaint).padding(.top, 6) }
        }
        .font(.system(size: 11, design: .monospaced)).textSelection(.enabled)
        .padding(10).background(RoundedRectangle(cornerRadius: 6).fill(Color.keycap.opacity(0.5)))
    }
}

struct HistoryPane: View {
    @EnvironmentObject var store: Store
    private static let month: DateFormatter = { let f = DateFormatter(); f.dateFormat = "MMMM yyyy"; return f }()

    var body: some View {
        let months = store.commits.reduce(into: [(String, [Commit])]()) { out, c in
            let m = Self.month.string(from: c.date)
            if out.last?.0 == m { out[out.count - 1].1.append(c) } else { out.append((m, [c])) }
        }
        Page(pane: .history, subtitle: "\(store.commits.count) commits on \(store.branch)") {
            ForEach(months, id: \.0) { name, commits in
                SectionTitle(name)
                ForEach(commits) { c in
                    Row(id: c.id, title: c.subject, deletable: false) {
                        Image(systemName: "checkmark").font(.system(size: 10, weight: .bold)).foregroundStyle(Color.thingsBlue)
                    } trailing: {
                        Text(c.date.formatted(.dateTime.day().month(.abbreviated))).font(.system(size: 12)).foregroundStyle(Color.inkFaint)
                    } card: { CommitCard(commit: c) }
                }
            }
        }
    }
}

struct CommitCard: View {
    @EnvironmentObject var store: Store
    let commit: Commit
    @State private var detail: String?
    var body: some View {
        Card(save: {}) {
            Text(commit.subject).font(.system(size: 14.5, weight: .medium)).foregroundStyle(Color.ink).textSelection(.enabled)
            if let detail { DiffText(text: detail.trimmed) } else { ProgressView().controlSize(.small) }
            CardFooter {
                Text(commit.date.formatted(date: .long, time: .shortened)).font(.system(size: 12)).foregroundStyle(Color.inkFaint)
            } trailing: {
                Text(commit.short).font(.code).foregroundStyle(Color.inkSoft).textSelection(.enabled)
            }
        }
        .task { if let root = store.root { detail = await Git(root: root).show(commit.id) } }
    }
}
