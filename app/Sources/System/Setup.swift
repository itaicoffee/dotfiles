import AppKit
import Foundation

/// One thing `make install` takes care of, and whether this Mac has it.
struct SetupItem: Identifiable, Equatable {
    enum Group: String, CaseIterable { case files = "Settings", apps = "Apps", running = "Running", local = "Only on This Mac" }
    var group: Group
    var title: String
    var detail: String
    var done: Bool
    var optional = false
    var id: String { "setup:\(group.rawValue):\(title)" }
}

struct Setup {
    var root: URL
    static let home = FileManager.default.homeDirectoryForCurrentUser
    static let xbarPlugins = home.appendingPathComponent("Library/Application Support/xbar/plugins")
    static let bin = home.appendingPathComponent(".local/bin")

    /// Where each config file has to be linked to take effect.
    static let links: [(file: String, link: String)] = [
        (ZshFile.path, ".zshrc"), (SkhdFile.path, ".config/skhd/skhdrc"), (YabaiFile.path, ".config/yabai/yabairc"),
        (WeztermFile.path, ".config/wezterm/wezterm.lua"), (BookmarksFile.path, ".config/book/config.json"),
    ]

    static func sameFile(_ a: URL, _ b: URL) -> Bool {
        var x = stat(), y = stat()
        return stat(a.path, &x) == 0 && stat(b.path, &y) == 0 && x.st_ino == y.st_ino && x.st_dev == y.st_dev
    }

    /// Whether this repo is the one the Mac is actually using for `file`.
    func isLive(_ file: String) -> Bool {
        guard let link = Self.links.first(where: { $0.file == file })?.link else { return false }
        return Self.sameFile(Self.home.appendingPathComponent(link), root.appendingPathComponent(file))
    }

    func isLinked(_ plugin: Plugin) -> Bool {
        Self.sameFile(Self.xbarPlugins.appendingPathComponent(plugin.script.name), root.appendingPathComponent(plugin.script.path))
    }

    func check(scripts: [Script], plugins: [Plugin]) async -> [SetupItem] {
        var items = Self.links.map { SetupItem(group: .files, title: $0.file, detail: "~/" + $0.link, done: isLive($0.file)) }
        let linked = scripts.filter { Self.sameFile(Self.bin.appendingPathComponent($0.name), root.appendingPathComponent($0.path)) }.count
        items.append(.init(group: .files, title: "Scripts", detail: "\(linked) of \(scripts.count) in ~/.local/bin", done: linked == scripts.count))
        let on = plugins.filter(\.enabled), shown = on.filter(isLinked).count
        items.append(.init(group: .files, title: "Menu bar plugins", detail: "\(shown) of \(on.count) linked for xbar", done: shown == on.count))

        func app(_ name: String) -> Bool {
            ["/Applications/", NSHomeDirectory() + "/Applications/"].contains { FileManager.default.fileExists(atPath: $0 + name + ".app") }
        }
        let tools = [("yabai", "Tiles windows", Shell.find("yabai") != nil), ("skhd", "Listens for shortcuts", Shell.find("skhd") != nil),
                     ("WezTerm", "Terminal", app("WezTerm")), ("xbar", "Menu bar plugins", app("xbar")),
                     ("zoxide", "Jumps between folders", Shell.find("zoxide") != nil)]
        items += tools.map { SetupItem(group: .apps, title: $0.0, detail: $0.1, done: $0.2) }

        for p in ["yabai", "skhd", "xbar"] {
            let up = await Shell.run(["pgrep", "-xq", p]).ok
            items.append(.init(group: .running, title: p, detail: up ? "Running" : "Not running", done: up))
        }
        let profile = (try? String(contentsOf: Self.home.appendingPathComponent(".profile"), encoding: .utf8))
        items.append(.init(group: .local, title: "~/.profile", detail: "Machine-specific settings, never committed", done: profile != nil))
        items.append(.init(group: .local, title: "Chrome profiles", detail: "Run make check-chrome-profiles in a terminal",
                           done: profile?.contains("CHROME_PROFILE_") == true, optional: true))
        return items
    }
}
