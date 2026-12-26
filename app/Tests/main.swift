import Foundation

// Plain executable instead of XCTest, so `make test_app` runs with only the
// Command Line Tools. Reads the real config files, never writes to them.

let root = URL(fileURLWithPath: CommandLine.arguments[1])
var failures = 0

func expect(_ ok: @autoclosure () throws -> Bool, _ what: String, line: Int = #line) {
    let passed = (try? ok()) ?? false
    if !passed { failures += 1; print("✗ \(what)  (line \(line))") }
}
func read(_ p: String) -> String { try! String(contentsOf: root.appendingPathComponent(p), encoding: .utf8) }
func apply(_ doc: TextDocument, _ edits: [LineEdit]) throws -> String {
    try edits.sorted { $0.range.lowerBound > $1.range.lowerBound }.reduce(doc) { try $0.applying($1) }.text
}
/// Lines that differ, ignoring everything untouched.
func delta(_ a: String, _ b: String) -> (removed: [String], added: [String]) {
    let d = b.components(separatedBy: "\n").difference(from: a.components(separatedBy: "\n"))
    var r: [String] = [], i: [String] = []
    for c in d { switch c { case .remove(_, let e, _): r.append(e); case .insert(_, let e, _): i.append(e) } }
    return (r, i)
}
func fails(_ f: () throws -> [LineEdit]) -> Bool { (try? f()) == nil }

// MARK: Real files survive parsing

for p in [SkhdFile.path, YabaiFile.path, WeztermFile.path, ZshFile.path, BookmarksFile.path] {
    expect(TextDocument(read(p)).text == read(p), "\(p) round-trips")
}
let skhdText = read(SkhdFile.path), skhd = SkhdFile(skhdText)
let bindingLines = skhdText.components(separatedBy: "\n").filter {
    !$0.hasPrefix("#") && $0.firstMatch(of: #/^[a-z0-9 +]+(- *[a-z0-9]+)? *:/#) != nil
}
expect(skhd.shortcuts.filter(\.enabled).count == bindingLines.count, "every shortcut in skhdrc is found")
for s in skhd.shortcuts {
    expect(SkhdFile.render(indent: s.indent, hotkeyText: s.hotkeyText, separator: s.separator, command: s.command,
                           enabled: s.enabled) == Array(skhd.doc.lines[s.range]), "re-rendering \(s.title) changes nothing")
    expect(try skhd.update(s, title: s.title, hotkey: s.hotkey, command: s.command).isEmpty, "saving \(s.title) untouched is a no-op")
    let off = SkhdFile(try! apply(skhd.doc, skhd.update(s, enabled: !s.enabled)))
    expect(off.shortcuts.count == skhd.shortcuts.count, "toggling \(s.title) keeps every shortcut")
    if let o = off.shortcuts.first(where: { $0.line == s.line }) {
        expect(o.enabled != s.enabled && o.command == s.command, "toggling \(s.title)")
        expect(try apply(off.doc, off.update(o, enabled: s.enabled)) == skhdText, "toggling \(s.title) twice restores the file")
    }
}
let zshText = read(ZshFile.path), zsh = ZshFile(zshText)
expect(zsh.aliases.count == zshText.components(separatedBy: "\n").filter { $0.hasPrefix("alias ") }.count, "every alias is found")
expect(zsh.exports.count == zshText.components(separatedBy: "\n").filter { $0.hasPrefix("export ") }.count, "every export is found")
for a in zsh.aliases + zsh.exports {
    expect(try zsh.update(a, name: a.name, value: a.value.text).isEmpty, "saving \(a.name) untouched is a no-op")
}
let yabaiText = read(YabaiFile.path), yabai = YabaiFile(yabaiText)
expect(yabai.settings.count == yabaiText.components(separatedBy: "\n").filter { $0.hasPrefix("yabai -m config") }.count, "every yabai setting is found")
expect(yabai.rules.count == yabaiText.components(separatedBy: "\n").filter { $0.hasPrefix("yabai -m rule") }.count, "every yabai rule is found")
let books = BookmarksFile(read(BookmarksFile.path))
expect(books.editable, "book_config.json is editable")

// MARK: skhd

let s1 = SkhdFile("""
# open terminal
cmd - return : open -a "WezTerm"

cmd + shift - a : open -a "ChatGPT"
shift + cmd - l : yabai -m window --warp east
cmd + shift - l : open "https://claude.ai"

# prose: not a shortcut
alt - n : yabai -m space --create && \\
          yabai -m space --focus last

:: default : echo hi
""")
expect(s1.shortcuts.count == 5, "modes are left alone")
expect(s1.shortcuts[0].title == "Open terminal", "a lone comment is the title")
expect(s1.shortcuts[1].title == "Open ChatGPT", "titles come from commands otherwise")
expect(s1.conflicts(with: s1.shortcuts[2].hotkey, excluding: s1.shortcuts[2].id).map(\.title) == ["Open claude.ai"], "conflicts ignore modifier order")
expect(s1.shortcuts[4].lineCount == 2, "continuation lines belong to the shortcut")
let moved = try! apply(s1.doc, s1.update(s1.shortcuts[1], hotkey: Hotkey("cmd + shift - b")))
expect(delta(s1.doc.text, moved) == (["cmd + shift - a : open -a \"ChatGPT\""], ["cmd + shift - b : open -a \"ChatGPT\""]), "changing keys touches one line")
let added = try! apply(s1.doc, s1.add(title: "", hotkey: Hotkey(mods: [.cmd, .shift], key: "x"), command: "open -a \"Notes\""))
expect(added.contains("open \"https://claude.ai\"\ncmd + shift - x : open -a \"Notes\"\n"), "launchers join the launchers")
let own = SkhdFile(try! apply(s1.doc, s1.add(title: "say hi", hotkey: Hotkey(mods: [.alt], key: "z"), command: "say hi\nsay bye")))
expect(own.shortcuts.last?.title == "Say hi" && own.shortcuts.last?.lineCount == 2, "titled shortcuts get a comment and continuations")
expect(try apply(own.doc, own.remove(own.shortcuts.last!)) == s1.doc.text, "removing undoes adding")
expect(fails { try s1.update(s1.shortcuts[0], command: "  ") }, "empty commands are refused")
expect(Hotkey("ctrl + alt + cmd - left")?.display == "⌃⌥⌘←", "glyphs follow menu order")

// MARK: Stale edits

var elsewhere = s1.doc; elsewhere.lines[3] = "# changed by vim"
expect((try? elsewhere.applying(s1.update(s1.shortcuts[1], hotkey: Hotkey("alt - b"))[0])) == nil, "edits against changed lines are refused")

// MARK: yabai

let y = YabaiFile("""
yabai -m config window_gap       8  # comfy
yabai -m rule --add app="^App Store$"       manage=off
yabai -m rule --add app="^(A|B)$" title="^x" manage=off sticky=on
f() {
    yabai -m rule --add app="$3" space="$2"
}
route_app_to_space 3 web   '^(Arc|Google Chrome)$'
""")
expect(try apply(y.doc, y.set("window_gap", "12")).hasPrefix("yabai -m config window_gap       12  # comfy\n"), "spacing and comments survive")
expect(fails { try y.set("window_gap", "8; rm x") }, "values can't smuggle commands")
expect(y.rules.count == 2 && y.rules[0].isSimpleFloat && !y.rules[1].isSimpleFloat, "simple and custom rules are told apart")
expect(try apply(y.doc, y.setRoute(y.routes[0], apps: ["Arc"])).hasSuffix("web   '^Arc$'"), "a single app loses its parentheses")
let odd = AppPattern(names: ["1Password 8.0", "C++"])
expect(AppPattern(regex: odd.regex) == odd, "app names with regex characters round-trip")
expect(AppPattern(regex: "^Foo.*$") == nil, "real regexes stay text")
let floated = YabaiFile(try! apply(y.doc, y.addFloating("C++")))
expect(floated.rules[1].isSimpleFloat && floated.doc.lines[2].contains("C\\\\+\\\\+"), "float rules escape for regex and shell")

// MARK: WezTerm

let w = WeztermFile("""
config.color_scheme = "Dracula"
config.font_size = 17.0 -- big
config.window_padding = { left = 12, right = 12 }
if work then
  config.initial_rows = 16
else
  config.initial_rows = 40
end
return config
""")
expect(w.setting("initial_rows", context: "work")?.value == "16" && w.setting("initial_rows", context: "not work")?.value == "40", "if blocks are understood")
expect(try apply(w.doc, w.set("font_size", to: WeztermFile.literal(15, like: "17.0"))).contains("font_size = 15.0 -- big"), "17.0 becomes 15.0")
expect(try apply(w.doc, w.setTable(w.setting("window_padding")!, field: "right", to: 4)).contains("{ left = 12, right = 4 }"), "table fields change alone")
expect(try apply(w.doc, w.set("enable_scroll_bar", to: "true")).contains("}\nconfig.enable_scroll_bar = true\nif work"), "new settings go above the if block")

// MARK: zsh

let z = ZshFile("""
export A=nvim
export B="$HOME/x"
path=(
  $HOME/bin
  $path
)
# Git
alias g='git'  # short
alias q="git reset \\"origin\\""
hi() {
    echo hi
}
""")
expect(z.aliases.map(\.value.text) == ["git", "git reset \\\"origin\\\""] && z.aliases[0].note == "short", "aliases keep quotes and notes")
expect(try apply(z.doc, z.update(z.aliases[0], name: "g", value: "echo 'x'")).contains("alias g='echo '\\''x'\\'''  # short"), "apostrophes are escaped")
expect(try apply(z.doc, z.update(z.exports[0], name: "A", value: "code -w")).hasPrefix("export A='code -w'"), "spaces get quotes")
expect(fails { try z.update(z.aliases[1], name: "q", value: "a \" b") }, "unbalanced quotes are refused")
expect(fails { try z.addPath("$(rm x)") } && fails { try z.addAlias(name: "g", value: "x", section: nil) }, "bad folders and duplicate aliases are refused")
expect(try apply(z.doc, z.addPath("~/go/bin")).contains("path=(\n  $HOME/go/bin\n"), "~ becomes $HOME, first in PATH")
expect(z.functions.first?.lineCount == 3, "functions span their body")

// MARK: Bookmarks

let b = BookmarksFile("{\n\t\"a\": \"https://a.com/x\",\n\t\"b\": \"https://b.com\"\n}\n")
func valid(_ s: String) -> Int? { ((try? JSONSerialization.jsonObject(with: Data(s.utf8))) as? [String: Any])?.count }
expect(try apply(b.doc, b.add(name: "say \"hi\"", url: "c.com")).contains("\t\"say \\\"hi\\\"\": \"https://c.com\"\n}"), "new bookmarks are encoded")
expect(valid(try! apply(b.doc, b.add(name: "c", url: "c.com"))) == 3, "adding keeps valid JSON")
expect(valid(try! apply(b.doc, b.remove(b.bookmarks[1]))) == 1 && valid(try! apply(b.doc, b.remove(b.bookmarks[0]))) == 1, "removing keeps valid JSON")
expect(fails { try b.add(name: "a", url: "x.com") }, "duplicate names are refused")

// MARK: Plugins and changes

let p = Plugin(script: Script(path: "xbar/uv.15m.zsh", text: ""))
expect(p.title == "Uv" && p.interval == "15m" && p.path(interval: "1h") == "xbar/uv.1h.zsh", "refresh interval lives in the name")
expect(p.path(enabled: false) == "xbar/uv.15m.zsh.off", "turning a plugin off")
expect(Plugin(script: Script(path: "xbar/s.10s.py.disabled", text: "")).path(enabled: true) == "xbar/s.10s.py", "both off suffixes are understood")
let c = SemanticChange.between(s1.facts, SkhdFile(moved).facts)
expect(c.map(\.sentence) == ["Set Open ChatGPT to ⇧⌘B"], "changes read like sentences")

print(failures == 0 ? "All app tests passed" : "\(failures) failed")
exit(failures == 0 ? 0 : 1)
