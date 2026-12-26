import AppKit
import SwiftUI

enum Pane: String, CaseIterable, Identifiable {
    case changes, history, shortcuts, windows, terminal, shell, bookmarks, menubar, scripts, setup
    var id: String { rawValue }

    var title: String {
        switch self {
        case .changes: "Changes"; case .history: "Logbook"; case .shortcuts: "Shortcuts"; case .windows: "Windows"
        case .terminal: "Terminal"; case .shell: "Shell"; case .bookmarks: "Bookmarks"; case .menubar: "Menu Bar"
        case .scripts: "Scripts"; case .setup: "This Mac"
        }
    }
    var symbol: String {
        switch self {
        case .changes: "tray.fill"; case .history: "book.closed.fill"; case .shortcuts: "command"
        case .windows: "rectangle.split.2x1.fill"; case .terminal: "terminal.fill"; case .shell: "chevron.right.2"
        case .bookmarks: "bookmark.fill"; case .menubar: "menubar.rectangle"; case .scripts: "scroll.fill"
        case .setup: "laptopcomputer"
        }
    }
    var tint: Color {
        switch self {
        case .changes: .thingsBlue; case .history: .thingsGreen; case .shortcuts: .thingsPink; case .windows: .thingsTeal
        case .terminal: .thingsSlate; case .shell: .thingsPurple; case .bookmarks: .thingsRed; case .menubar: .thingsOrange
        case .scripts: .thingsYellow; case .setup: .thingsBlue
        }
    }
    /// The one text file this pane is a view of.
    var file: String? {
        switch self {
        case .shortcuts: SkhdFile.path; case .windows: YabaiFile.path; case .terminal: WeztermFile.path
        case .shell: ZshFile.path; case .bookmarks: BookmarksFile.path; default: nil
        }
    }
    static func owning(_ path: String) -> Pane? {
        if let p = allCases.first(where: { $0.file == path }) { return p }
        if path.hasPrefix("bin/") { return .scripts }
        if path.hasPrefix("xbar/") || path.hasPrefix("menubar/") { return .menubar }
        return nil
    }
    var addLabel: String? {
        switch self {
        case .shortcuts: "New Shortcut"; case .bookmarks: "New Bookmark"; case .shell: "New Alias"
        default: nil
        }
    }
}

struct Toast: Equatable { var text: String; var isError = false; var canUndo = false; var id = UUID() }

@MainActor
final class Store: ObservableObject {
    static let newItem = "new"

    @Published private(set) var root: URL?
    @Published private(set) var skhd = SkhdFile("")
    @Published private(set) var yabai = YabaiFile("")
    @Published private(set) var wezterm = WeztermFile("")
    @Published private(set) var zsh = ZshFile("")
    @Published private(set) var books = BookmarksFile("")
    @Published private(set) var scripts: [Script] = []
    @Published private(set) var plugins: [Plugin] = []

    @Published private(set) var changes: [FileChange] = []
    @Published private(set) var commits: [Commit] = []
    @Published private(set) var branch = ""
    @Published private(set) var ahead: Int?
    @Published var excluded: Set<String> = []
    @Published private(set) var busy = false

    @Published private(set) var setup: [SetupItem] = []
    @Published var installLog: String?
    @Published private(set) var installing = false
    @Published private(set) var needsYabaiRestart = false
    @Published private(set) var themes: [TerminalTheme] = []

    @Published private(set) var pane: Pane = .shortcuts
    @Published private(set) var openItem: String?
    @Published var highlighted: String?
    @Published var showingSource = false
    @Published var sourceLine: Int?
    @Published var finding = false
    @Published var findSeed = ""
    @Published var toast: Toast?

    /// Set by whichever card or source view is open; saves what has been typed so far.
    var commitHandler: (() throws -> Void)?

    private var watcher: FileWatcher?
    private var refreshing: Task<Void, Never>?
    private let undoManager = UndoManager()

    init(root: URL? = nil) {
        if let root = root ?? Self.locate() { use(root) }
    }

    // MARK: Finding the repo

    static func isRepo(_ url: URL) -> Bool {
        [SkhdFile.path, ZshFile.path, "Makefile"].allSatisfy { FileManager.default.fileExists(atPath: url.appendingPathComponent($0).path) }
    }

    /// The folder `make` was run from, or else wherever ~/.zshrc points.
    private static func locate() -> URL? {
        var candidates: [URL] = []
        if let p = ProcessInfo.processInfo.environment["DOTFILES_DIR"] { candidates.append(URL(fileURLWithPath: p)) }
        if let p = UserDefaults.standard.string(forKey: "repo") { candidates.append(URL(fileURLWithPath: p)) }
        if let p = Bundle.main.object(forInfoDictionaryKey: "DotfilesDirectory") as? String { candidates.append(URL(fileURLWithPath: p)) }
        candidates.append(Setup.home.appendingPathComponent(".zshrc").resolvingSymlinksInPath().deletingLastPathComponent())
        return candidates.first(where: isRepo)
    }

    func chooseRepo() {
        let panel = NSOpenPanel()
        panel.canChooseDirectories = true
        panel.canChooseFiles = false
        panel.message = "Choose your dotfiles folder"
        guard panel.runModal() == .OK, let url = panel.url else { return }
        guard Self.isRepo(url) else { return show("That folder doesn’t look like this dotfiles repo.", error: true) }
        UserDefaults.standard.set(url.path, forKey: "repo")
        use(url)
    }

    private func use(_ url: URL) {
        root = url
        watcher = FileWatcher(url) { [weak self] in MainActor.assumeIsolated { self?.refresh() } }
        reloadFiles()
        refresh()
        Task { themes = await TerminalTheme.load() }
    }

    // MARK: Reading

    func url(_ path: String) -> URL { (root ?? Setup.home).appendingPathComponent(path) }
    func read(_ path: String) -> String? { try? String(contentsOf: url(path), encoding: .utf8) }

    private func reloadFiles() {
        func load<T>(_ path: String, _ current: String, _ make: (String) -> T, _ set: (T) -> Void) {
            let text = read(path) ?? ""
            if text != current { set(make(text)) }
        }
        load(SkhdFile.path, skhd.doc.text, SkhdFile.init) { skhd = $0 }
        load(YabaiFile.path, yabai.doc.text, YabaiFile.init) { yabai = $0 }
        load(WeztermFile.path, wezterm.doc.text, WeztermFile.init) { wezterm = $0 }
        load(ZshFile.path, zsh.doc.text, ZshFile.init) { zsh = $0 }
        load(BookmarksFile.path, books.doc.text, BookmarksFile.init) { books = $0 }
        let newScripts = folder("bin").filter { $0.name != "dict" }
        if newScripts != scripts { scripts = newScripts }
        let newPlugins = (folder("xbar") + folder("menubar")).map(Plugin.init)
        if newPlugins != plugins { plugins = newPlugins }
    }

    private func folder(_ name: String) -> [Script] {
        let names = (try? FileManager.default.contentsOfDirectory(atPath: url(name).path)) ?? []
        return names.filter { !$0.hasPrefix(".") }.sorted().compactMap { f in
            read(name + "/" + f).map { Script(path: name + "/" + f, text: $0) }
        }
    }

    /// Re-reads everything. Called whenever the repo changes on disk.
    func refresh() {
        guard let root else { return }
        reloadFiles()
        refreshing?.cancel()
        refreshing = Task {
            let git = Git(root: root)
            async let status = git.status(), log = git.log(), branch = git.branch(), ahead = git.ahead()
            async let setup = Setup(root: root).check(scripts: scripts, plugins: plugins)
            let described = await describe(pairRenames(status, git), git)
            let (l, b, a, s) = await (log, branch, ahead, setup)
            guard !Task.isCancelled else { return }
            changes = described
            excluded.formIntersection(described.map(\.path))
            commits = l; self.branch = b; self.ahead = a; self.setup = s
        }
    }

    /// Turning a plugin off renames it; show that as one change, not a deletion plus a new file.
    private func pairRenames(_ list: [FileChange], _ git: Git) async -> [FileChange] {
        var list = list
        for gone in list where gone.deleted {
            guard let old = await git.committed(gone.path),
                  let i = list.firstIndex(where: { $0.untracked && $0.oldPath == nil && read($0.path) == old }) else { continue }
            list[i].oldPath = gone.path
            list.removeAll { $0.path == gone.path }
        }
        return list
    }

    private func describe(_ list: [FileChange], _ git: Git) async -> [FileChange] {
        var out: [FileChange] = []
        for var c in list {
            if let facts = Self.facts(for: c.path), !c.untracked, !c.deleted, let old = await git.committed(c.path), let new = read(c.path) {
                c.changes = SemanticChange.between(facts(old), facts(new))
            } else if let old = c.oldPath {
                let a = Plugin(script: Script(path: old, text: "")), b = Plugin(script: Script(path: c.path, text: ""))
                if a.enabled != b.enabled { c.changes.append(.init(kind: .changed, label: b.title, old: a.enabled ? "on" : "off", new: b.enabled ? "on" : "off")) }
                if a.interval != b.interval { c.changes.append(.init(kind: .changed, label: b.title + " refresh", old: a.interval, new: b.interval)) }
            }
            out.append(c)
        }
        return out
    }

    private static func facts(for path: String) -> ((String) -> [Fact])? {
        switch path {
        case SkhdFile.path: { SkhdFile($0).facts }
        case YabaiFile.path: { YabaiFile($0).facts }
        case WeztermFile.path: { WeztermFile($0).facts }
        case ZshFile.path: { ZshFile($0).facts }
        case BookmarksFile.path: { BookmarksFile($0).facts }
        default: nil
        }
    }

    // MARK: Writing

    /// Runs an edit and shows what went wrong, if anything did.
    @discardableResult
    func attempt(_ work: () throws -> Void) -> Bool {
        do { try work(); return true } catch {
            show(error.localizedDescription, error: true)
            if error as? EditError == .stale { reloadFiles() }
            return false
        }
    }

    func perform(_ path: String, _ label: String, _ edits: [LineEdit], toast: String? = nil) throws {
        guard !edits.isEmpty else { return }
        guard let before = read(path) else { throw EditError.invalid("Couldn’t read \(path).") }
        // Bottom-up, so earlier line numbers stay right.
        let after = try edits.sorted { $0.range.lowerBound > $1.range.lowerBound }
            .reduce(TextDocument(before)) { try $0.applying($1) }.text
        try replace(path, before: before, after: after, label: label)
        if let toast { self.toast = Toast(text: toast, canUndo: true) }
    }

    /// Replaces a whole file, as the source editor does. Refuses if it changed meanwhile.
    func replace(_ path: String, before: String, after: String, label: String) throws {
        guard before != after else { return }
        guard read(path) == before else { throw EditError.stale }
        try write(path, after)
        undoManager.registerUndo(withTarget: self) { store in
            MainActor.assumeIsolated {
                _ = store.attempt { try store.replace(path, before: after, after: before, label: label) }
            }
        }
        undoManager.setActionName(label)
        let oldYabai = yabai
        reloadFiles()
        if path == YabaiFile.path { applyYabai(from: oldYabai) }
    }

    /// Saves from a text editor and returns what is now on disk. If the file changed
    /// underneath, the typed text goes to the clipboard rather than being lost.
    func saveText(_ path: String, before: String, after: String) throws -> String {
        do {
            try replace(path, before: before, after: after, label: "Edit \(path)")
            return after
        } catch EditError.stale {
            NSPasteboard.general.clearContents()
            NSPasteboard.general.setString(after, forType: .string)
            show("\(path) changed on disk, so your version wasn’t saved. It’s on the clipboard.", error: true)
            return read(path) ?? ""
        }
    }

    private func write(_ path: String, _ text: String) throws {
        // Resolve links and restore permissions: an atomic write makes a new file, and scripts must stay executable.
        let target = url(path).resolvingSymlinksInPath()
        let mode = try? FileManager.default.attributesOfItem(atPath: target.path)[.posixPermissions]
        try Data(text.utf8).write(to: target, options: .atomic)
        if let mode { try FileManager.default.setAttributes([.posixPermissions: mode], ofItemAtPath: target.path) }
    }

    /// Renames a menu bar plugin and moves its xbar link along with it.
    func rename(_ plugin: Plugin, to path: String) throws {
        let old = plugin.script.path
        guard old != path else { return }
        guard !FileManager.default.fileExists(atPath: url(path).path) else {
            throw EditError.invalid("\(path) already exists.")
        }
        let oldLink = Setup.xbarPlugins.appendingPathComponent((old as NSString).lastPathComponent)
        let wasLinked = root.map { Setup(root: $0).isLinked(plugin) } ?? false
        try FileManager.default.moveItem(at: url(old), to: url(path))
        if wasLinked, (try? FileManager.default.destinationOfSymbolicLink(atPath: oldLink.path)) != nil {
            try FileManager.default.removeItem(at: oldLink)
            try FileManager.default.createSymbolicLink(at: Setup.xbarPlugins.appendingPathComponent((path as NSString).lastPathComponent),
                                                       withDestinationURL: url(path))
            Task { _ = await Shell.run(["open", "-g", "xbar://app.xbarapp.com/refreshAllPlugins"]) }
        }
        undoManager.registerUndo(withTarget: self) { store in
            MainActor.assumeIsolated {
                guard let now = store.plugins.first(where: { $0.script.path == path }) else { return }
                _ = store.attempt { try store.rename(now, to: old) }
            }
        }
        undoManager.setActionName("Change \(plugin.title)")
        openItem = nil
        reloadFiles()
    }

    /// Puts a file back to the last commit. Undoable, like every other edit.
    func discard(_ change: FileChange) {
        guard let root else { return }
        Task {
            if let old = change.oldPath, let plugin = plugins.first(where: { $0.script.path == change.path }) {
                attempt { try rename(plugin, to: old) }
            } else if let old = await Git(root: root).committed(change.path), let now = read(change.path) {
                if attempt({ try replace(change.path, before: now, after: old, label: "Discard Changes") }) {
                    toast = Toast(text: "Put \(change.path) back to the last commit", canUndo: true)
                }
            }
        }
    }

    func undo() {
        if undoManager.canUndo { undoManager.undo(); toast = nil } else { NSSound.beep() }
    }
    func redo() { if undoManager.canRedo { undoManager.redo() } else { NSSound.beep() } }

    // MARK: Taking effect

    /// skhd and WezTerm reload themselves; yabai has to be told. Only does so when
    /// this repo's yabairc is the one in use.
    private func applyYabai(from old: YabaiFile) {
        guard let root, Setup(root: root).isLive(YabaiFile.path) else { return }
        let changed = yabai.settings.filter { s in old.setting(s.key)?.value != s.value }
        let removed = old.settings.contains { yabai.setting($0.key) == nil }
        if removed || old.rules.map(\.raw) != yabai.rules.map(\.raw) || old.routes.map({ $0.label + $0.regex }) != yabai.routes.map({ $0.label + $0.regex }) {
            needsYabaiRestart = true
        }
        Task {
            for s in changed {
                let r = await Shell.run(["yabai", "-m", "config", s.key, s.value.trimmingCharacters(in: ["\""])])
                if !r.ok { show("Saved, but yabai said: \(r.err.trimmed)", error: true) }
            }
        }
    }

    func restartYabai() {
        Task {
            let r = await Shell.run(["yabai", "--restart-service"])
            if r.ok { needsYabaiRestart = false; show("yabai restarted") } else { show(r.err.trimmed, error: true) }
        }
    }

    /// When an edit to this pane's file is picked up.
    func effect(of pane: Pane) -> String? {
        guard let file = pane.file, let root else { return nil }
        guard Setup(root: root).isLive(file) else { return "Not linked on this Mac yet" }
        switch pane {
        case .shortcuts, .terminal, .windows: return "Changes apply right away"
        case .shell: return "Changes apply in new terminal windows"
        default: return nil
        }
    }

    func runCommand(_ command: String) {
        Task {
            let r = await Shell.run(["sh", "-c", command])
            if !r.ok { show(r.err.trimmed.isEmpty ? "The command failed." : r.err.trimmed, error: true) }
        }
    }

    func linkPlugin(_ plugin: Plugin) {
        attempt {
            let link = Setup.xbarPlugins.appendingPathComponent(plugin.script.name)
            try FileManager.default.createDirectory(at: Setup.xbarPlugins, withIntermediateDirectories: true)
            if (try? FileManager.default.destinationOfSymbolicLink(atPath: link.path)) != nil { try FileManager.default.removeItem(at: link) }
            try FileManager.default.createSymbolicLink(at: link, withDestinationURL: url(plugin.script.path))
        }
        Task { _ = await Shell.run(["open", "-g", "xbar://app.xbarapp.com/refreshAllPlugins"]) }
        refresh()
    }

    func isLinked(_ plugin: Plugin) -> Bool { root.map { Setup(root: $0).isLinked(plugin) } ?? false }

    func install() {
        guard let root, !installing else { return }
        installing = true
        installLog = ""
        Task {
            // The app can't replace itself while it is the one running make.
            let r = await Shell.run(["make", "install", "INSTALL_APP=0"], in: root) { chunk in
                Task { @MainActor in self.installLog?.append(chunk) }
            }
            installing = false
            show(r.ok ? "Everything is set up" : "make stopped with an error. The log has the details.", error: !r.ok)
            if r.ok { installLog = nil }
            refresh()
        }
    }

    // MARK: Git

    var included: [FileChange] { changes.filter { !excluded.contains($0.path) } }

    var suggestedMessage: String {
        // Lead with a setting that can be named; plain file edits come after.
        let sentences = (included.filter { !$0.changes.isEmpty } + included.filter { $0.changes.isEmpty }).flatMap { c in
            c.changes.isEmpty ? ["\(c.untracked ? "Add" : c.deleted ? "Remove" : "Update") \(c.path)"] : c.changes.map(\.sentence)
        }
        guard let first = sentences.first else { return "" }
        let short = first.count > 64 ? String(first.prefix(63)) + "…" : first
        return sentences.count == 1 ? short : "\(short) and \(sentences.count - 1) more"
    }

    func commit(message: String) {
        guard let root, !included.isEmpty, !busy else { return }
        busy = true
        let text = message.trimmed.isEmpty ? suggestedMessage : message.trimmed
        Task {
            let r = await Git(root: root).commit(included, message: text)
            busy = false
            show(r.ok ? "Committed" : (r.err + r.out).trimmed, error: !r.ok)
            refresh()
        }
    }

    func push() {
        guard let root, !busy else { return }
        busy = true
        Task {
            let r = await Git(root: root).push()
            busy = false
            show(r.ok ? "Pushed" : r.err.trimmed, error: !r.ok)
            refresh()
        }
    }

    // MARK: Moving around

    func show(_ text: String, error: Bool = false) { toast = Toast(text: text, isError: error) }

    /// Saves and closes the open card. Returns false if what's typed can't be saved yet.
    @discardableResult
    func closeEditor(discardingInvalid: Bool = false) -> Bool {
        if let handler = commitHandler {
            do { try handler() } catch {
                show(error.localizedDescription, error: true)
                if error as? EditError != .stale, !discardingInvalid { return false }
                reloadFiles()
            }
        }
        commitHandler = nil
        openItem = nil
        return true
    }

    func cancelEditor() { commitHandler = nil; openItem = nil }

    func open(_ id: String) {
        guard openItem != id, closeEditor() else { return }
        highlighted = id == Self.newItem ? nil : id
        openItem = id
    }

    func go(_ pane: Pane, item: String? = nil, opening: Bool = true) {
        guard closeEditor() else { return }
        self.pane = pane
        showingSource = false
        sourceLine = nil
        highlighted = item
        if let item, opening { openItem = item }
    }

    func toggleSource(line: Int? = nil) {
        guard pane.file != nil, closeEditor() else { return }
        sourceLine = line
        showingSource = line != nil ? true : !showingSource
    }

    func addItem() {
        guard pane.addLabel != nil else { return }
        if showingSource { toggleSource() }
        open(Self.newItem)
    }

    /// Rows of the current pane in the order they're shown, for the arrow keys.
    var rows: [String] {
        switch pane {
        case .shortcuts: Shortcut.Category.allCases.flatMap { c in skhd.shortcuts.filter { $0.category == c } }.map(\.id)
        case .shell: zsh.aliases.map(\.id) + zsh.exports.map(\.id) + zsh.paths.map(\.id) + zsh.functions.map(\.id)
        case .bookmarks: books.bookmarks.map(\.id)
        case .scripts: scripts.map(\.id)
        case .menubar: plugins.map(\.id)
        case .history: commits.map(\.id)
        case .changes: changes.map(\.id)
        default: []
        }
    }

    func moveHighlight(_ step: Int) {
        let rows = rows
        guard !rows.isEmpty, !showingSource else { return }
        guard let h = highlighted, let i = rows.firstIndex(of: h) else { highlighted = step > 0 ? rows.first : rows.last; return }
        highlighted = rows[min(max(i + step, 0), rows.count - 1)]
    }

    /// Whether ⌫ has something to delete.
    func delete(_ id: String) {
        cancelEditor()
        attempt {
            if let s = skhd.shortcuts.first(where: { $0.id == id }) {
                try perform(SkhdFile.path, "Delete Shortcut", skhd.remove(s), toast: "Deleted “\(s.title)”")
            } else if let b = books.bookmarks.first(where: { $0.id == id }) {
                try perform(BookmarksFile.path, "Delete Bookmark", books.remove(b), toast: "Deleted “\(b.name)”")
            } else if let a = (zsh.aliases + zsh.exports).first(where: { $0.id == id }) {
                try perform(ZshFile.path, "Delete \(a.name)", zsh.remove(a.line..<a.line + 1), toast: "Deleted \(a.name)")
            } else if let p = zsh.paths.first(where: { $0.id == id }) {
                try perform(ZshFile.path, "Delete Folder", zsh.remove(p.line..<p.line + 1), toast: "Removed \(p.value) from PATH")
            } else if let f = zsh.functions.first(where: { $0.id == id }) {
                try perform(ZshFile.path, "Delete Function", zsh.remove(f.line..<f.line + f.lineCount), toast: "Deleted \(f.name)")
            } else { NSSound.beep() }
        }
        highlighted = nil
    }
}
