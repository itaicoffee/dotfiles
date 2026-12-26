import SwiftUI

struct ShellPane: View {
    @EnvironmentObject var store: Store
    @State private var adding = Kind.alias
    enum Kind { case alias, export, path }

    var body: some View {
        let file = store.zsh
        let new = store.openItem == Store.newItem
        Page(pane: .shell, subtitle: ["\(file.aliases.count) aliases, \(file.functions.count) functions", store.effect(of: .shell)].compactMap { $0 }.joined(separator: "  ·  ")) {
            if new, adding == .alias { AssignmentCard(file: file, item: nil, isExport: false).id(Store.newItem) }
            ForEach(sections(file.aliases), id: \.0) { name, items in
                SectionTitle(name)
                ForEach(items) { a in assignment(file, a, icon: "chevron.right", export: false) }
            }
            SectionTitle("Environment") { AddButton(help: "New variable") { add(.export) } }
            if new, adding == .export { AssignmentCard(file: file, item: nil, isExport: true).id(Store.newItem) }
            ForEach(file.exports) { e in assignment(file, e, icon: "equal", export: true) }

            SectionTitle("Path") { AddButton(help: "New folder") { add(.path) } }
            if new, adding == .path { PathCard(file: file, item: nil).id(Store.newItem) }
            ForEach(Array(file.paths.enumerated()), id: \.element.id) { i, p in
                Row(id: p.id, title: p.value, note: p.value == "$path" ? "Everything macOS adds" : nil) {
                    Text("\(i + 1)").font(.system(size: 11).monospacedDigit()).foregroundStyle(Color.inkFaint)
                } trailing: { EmptyView() } card: { PathCard(file: file, item: p) }
            }

            if !file.functions.isEmpty {
                SectionTitle("Functions")
                ForEach(file.functions) { f in
                    Row(id: f.id, title: f.name, note: f.note) { Symbol(name: "function") } trailing: { EmptyView() } card: { FunctionCard(file: file, item: f) }
                }
            }
        }
        .onChange(of: store.openItem) { if store.openItem != Store.newItem { adding = .alias } }
    }

    private func add(_ kind: Kind) {
        guard store.closeEditor() else { return }
        adding = kind
        store.open(Store.newItem)
    }

    private func sections(_ all: [ShellAssignment]) -> [(String, [ShellAssignment])] {
        var out: [(String, [ShellAssignment])] = []
        for a in all {
            let name = a.section ?? "Aliases"
            if let i = out.firstIndex(where: { $0.0 == name }) { out[i].1.append(a) } else { out.append((name, [a])) }
        }
        return out
    }

    private func assignment(_ file: ZshFile, _ a: ShellAssignment, icon: String, export: Bool) -> some View {
        Row(id: a.id, title: a.name, note: a.note) { Symbol(name: icon, tint: .inkFaint) } trailing: {
            Text(a.value.text).font(.code).foregroundStyle(Color.inkSoft).lineLimit(1).truncationMode(.tail)
        } card: { AssignmentCard(file: file, item: a, isExport: export) }
    }
}

struct AssignmentCard: View {
    @EnvironmentObject var store: Store
    let file: ZshFile
    let item: ShellAssignment?
    let isExport: Bool
    @State private var name: String
    @State private var value: String

    init(file: ZshFile, item: ShellAssignment?, isExport: Bool) {
        self.file = file; self.item = item; self.isExport = isExport
        _name = State(initialValue: item?.name ?? "")
        _value = State(initialValue: item?.value.text ?? "")
    }

    var body: some View {
        Card(save: save) {
            TitleField(prompt: isExport ? "NEW_VARIABLE" : "New alias", text: $name)
            CodeField(prompt: isExport ? "Value" : "Command it stands for", text: $value)
            CardFooter {
                if let n = item?.note { Text(n).font(.system(size: 12)).foregroundStyle(Color.inkFaint) }
            } trailing: {
                if let a = item {
                    CardButton(symbol: "chevron.left.forwardslash.chevron.right", help: "Show in \(ZshFile.path)") { store.toggleSource(line: a.line) }
                    CardButton(symbol: "trash", help: "Delete") { store.delete(a.id) }
                }
            }
        }
    }

    private func save() throws {
        if let a = item { try store.perform(ZshFile.path, "Edit \(a.name)", file.update(a, name: name, value: value)) }
        else if !name.trimmed.isEmpty || !value.trimmed.isEmpty {
            let edits = isExport ? try file.addExport(name: name, value: value) : try file.addAlias(name: name, value: value, section: file.aliases.last?.section)
            try store.perform(ZshFile.path, "Add \(name)", edits, toast: "Added \(name)")
        }
    }
}

struct PathCard: View {
    @EnvironmentObject var store: Store
    let file: ZshFile
    let item: PathEntry?
    @State private var value: String

    init(file: ZshFile, item: PathEntry?) { self.file = file; self.item = item; _value = State(initialValue: item?.value ?? "") }

    var body: some View {
        Card(save: save) {
            TitleField(prompt: "~/folder/bin", text: $value)
            CardFooter { Text("Folders higher up win.").font(.system(size: 12)).foregroundStyle(Color.inkFaint) } trailing: {
                if let p = item { CardButton(symbol: "trash", help: "Remove") { store.delete(p.id) } }
            }
        }
    }
    private func save() throws {
        if let p = item { try store.perform(ZshFile.path, "Edit Folder", file.setPath(p, to: value)) }
        else if !value.trimmed.isEmpty { try store.perform(ZshFile.path, "Add Folder", file.addPath(value), toast: "Added to PATH") }
    }
}

struct FunctionCard: View {
    @EnvironmentObject var store: Store
    let file: ZshFile
    let item: ShellFunction
    @State private var text: String
    init(file: ZshFile, item: ShellFunction) { self.file = file; self.item = item; _text = State(initialValue: item.body) }

    var body: some View {
        Card(save: {
            guard text != item.body else { return }
            try store.perform(ZshFile.path, "Edit \(item.name)", [file.doc.replacing(item.line..<item.line + item.lineCount, with: text.components(separatedBy: "\n"))])
        }) {
            Text(item.name).font(.system(size: 14.5, weight: .medium)).foregroundStyle(Color.ink)
            CodeEditor(text: $text).frame(height: editorHeight(text)).background(RoundedRectangle(cornerRadius: 6).fill(Color.page))
            CardFooter { if let n = item.note { Text(n).font(.system(size: 12)).foregroundStyle(Color.inkFaint) } } trailing: {
                CardButton(symbol: "trash", help: "Delete") { store.delete(item.id) }
            }
        }
    }
}

func editorHeight(_ text: String) -> CGFloat {
    min(max(CGFloat(text.components(separatedBy: "\n").count) * 15 + 24, 60), 400)
}
