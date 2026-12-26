import Foundation

struct Hotkey: Equatable, Hashable {
    enum Mod: String, CaseIterable { case ctrl, alt, shift, cmd, fn }
    var mods: Set<Mod>
    var key: String

    static let canonical: [Mod] = [.fn, .ctrl, .shift, .alt, .cmd]

    init(mods: Set<Mod>, key: String) { self.mods = mods; self.key = key }

    init?(_ text: String) {
        let parts = text.components(separatedBy: "-").map(\.trimmed)
        guard let key = parts.last, !key.isEmpty, parts.count <= 2 else { return nil }
        var mods = Set<Mod>()
        if parts.count == 2 {
            for name in parts[0].components(separatedBy: "+").map(\.trimmed) {
                guard let m = Mod(rawValue: name) else { return nil }   // lcmd, hyper… stay text-only
                mods.insert(m)
            }
        }
        self.init(mods: mods, key: key)
    }

    /// `cmd + shift - a`, the way skhd reads it.
    var source: String {
        var ordered = Self.canonical.filter(mods.contains)
        if mods == [.cmd, .shift] { ordered = [.cmd, .shift] }
        return ordered.isEmpty ? key : ordered.map(\.rawValue).joined(separator: " + ") + " - " + key
    }

    static let keyGlyphs = ["return": "↩", "left": "←", "right": "→", "up": "↑", "down": "↓", "space": "Space",
                            "tab": "⇥", "escape": "⎋", "backspace": "⌫", "delete": "⌦", "home": "↖", "end": "↘",
                            "pageup": "⇞", "pagedown": "⇟", "0x2B": ",", "0x2F": ".", "0x2C": "/", "0x29": ";",
                            "0x27": "'", "0x21": "[", "0x1E": "]", "0x2A": "\\", "0x32": "`", "0x1B": "-", "0x18": "="]

    /// macOS menu order: ⌃⌥⇧⌘
    var glyphs: [String] {
        let table: [(Mod, String)] = [(.fn, "fn"), (.ctrl, "⌃"), (.alt, "⌥"), (.shift, "⇧"), (.cmd, "⌘")]
        return table.filter { mods.contains($0.0) }.map(\.1) + [Self.keyGlyphs[key] ?? key.uppercased()]
    }
    var display: String { glyphs.joined() }
}

struct Shortcut: Identifiable, Equatable {
    enum Category: String, CaseIterable {
        case apps = "Apps & Links", focus = "Focus", spaces = "Spaces", arrange = "Move Windows"
        case resize = "Resize", layout = "Layout", other = "Other"
    }
    var line: Int
    var lineCount: Int
    var indent: String
    var hotkeyText: String
    var hotkey: Hotkey
    var separator: String
    var command: String          // continuation lines included, exactly as written
    var enabled: Bool
    var comment: String?         // heading comment above the group
    var commentLine: Int?
    var alone: Bool              // the comment describes just this shortcut

    var id: String { "skhd:\(line)" }
    var range: Range<Int> { line..<(line + lineCount) }
    var title: String {
        if alone, let c = comment { return c.capitalizedFirst }
        return CommandNamer.name(command) ?? comment?.capitalizedFirst ?? command
    }
    var category: Category { CommandNamer.category(command) }
}

struct SkhdFile {
    static let path = "skhdrc"
    var doc: TextDocument
    var shortcuts: [Shortcut] = []

    private static let pattern =
        #/^(\s*)((?:[a-z]+(?:\s*\+\s*[a-z]+)*\s*-\s*)?(?:0x[0-9A-Fa-f]+|[a-z0-9_]+))(\s*:\s*)([^:\s].*)$/#
    private static let commented = #/^#\s?(.*)$/#

    init(_ text: String) {
        doc = TextDocument(text)
        parse()
    }

    private struct Head { var indent, hotkeyText: String; var hotkey: Hotkey; var sep, command: String }

    private static func head(_ line: String) -> Head? {
        guard let m = try? pattern.wholeMatch(in: line), let hk = Hotkey(String(m.2)) else { return nil }
        return Head(indent: String(m.1), hotkeyText: String(m.2), hotkey: hk, sep: String(m.3), command: String(m.4))
    }

    private static func uncomment(_ line: String) -> String? {
        (try? commented.wholeMatch(in: line)).map { String($0.1) }
    }

    /// A commented-out shortcut must have modifiers, so prose such as "note: …" stays prose.
    private static func disabledHead(_ line: String) -> Head? {
        uncomment(line).flatMap(head).flatMap { $0.hotkey.mods.isEmpty ? nil : $0 }
    }

    private mutating func parse() {
        let lines = doc.lines
        var i = 0
        var comments: [(Int, String)] = []
        var group: [Int] = []
        func closeGroup(_ s: inout [Shortcut]) {
            for g in group { s[g].alone = group.count == 1 && s[g].commentLine != nil }
        }
        while i < lines.count {
            let line = lines[i]
            let on = Self.head(line), off = on == nil ? Self.disabledHead(line) : nil
            if let h = on ?? off {
                var parts = [h.command]
                var n = 1
                while parts.last!.hasSuffix("\\"), i + n < lines.count {
                    let next = lines[i + n]
                    if on != nil { parts.append(next) }
                    else if let u = Self.uncomment(next) { parts.append(u) }
                    else { break }
                    n += 1
                }
                group.append(shortcuts.count)
                shortcuts.append(Shortcut(line: i, lineCount: n, indent: h.indent, hotkeyText: h.hotkeyText,
                                          hotkey: h.hotkey, separator: h.sep, command: parts.joined(separator: "\n"),
                                          enabled: on != nil, comment: comments.last?.1,
                                          commentLine: comments.last?.0, alone: false))
                i += n
                continue
            }
            if let c = Self.uncomment(line) {
                if !group.isEmpty { closeGroup(&shortcuts); group = []; comments = [] }
                comments.append((i, c.trimmed))
            } else {
                closeGroup(&shortcuts); group = []; comments = []
            }
            i += 1
        }
        closeGroup(&shortcuts)
    }

    static func render(indent: String = "", hotkeyText: String, separator: String = " : ",
                       command: String, enabled: Bool) -> [String] {
        var body = command.components(separatedBy: "\n")
        while body.count > 1, body.last!.trimmed.isEmpty { body.removeLast() }
        for i in body.indices.dropLast() where !body[i].hasSuffix("\\") { body[i] += " \\" }
        if let last = body.last, last.hasSuffix("\\") { body[body.count - 1] = String(last.dropLast()) }
        var out = [indent + hotkeyText + separator + body[0]] + body.dropFirst()
        if !enabled { out = out.map { "# " + $0 } }
        return out
    }

    func update(_ s: Shortcut, title: String? = nil, hotkey: Hotkey? = nil, command: String? = nil,
                enabled: Bool? = nil) throws -> [LineEdit] {
        let cmd = command ?? s.command
        guard !cmd.trimmed.isEmpty else { throw EditError.invalid("A shortcut needs a command to run.") }
        let hk = hotkey ?? s.hotkey
        var edits: [LineEdit] = []
        let new = Self.render(indent: s.indent, hotkeyText: hk == s.hotkey ? s.hotkeyText : hk.source,
                              separator: s.separator, command: cmd, enabled: enabled ?? s.enabled)
        if new != Array(doc.lines[s.range]) { edits.append(doc.replacing(s.range, with: new)) }
        if s.alone, let title = title?.singleLine, !title.isEmpty, title != s.title, let at = s.commentLine {
            edits.append(doc.replacing(at..<at + 1, with: ["# " + title]))
        }
        return edits
    }

    func add(title: String, hotkey: Hotkey, command: String) throws -> [LineEdit] {
        guard !command.trimmed.isEmpty else { throw EditError.invalid("A shortcut needs a command to run.") }
        let lines = Self.render(hotkeyText: hotkey.source, command: command, enabled: true)
        let name = title.singleLine
        // "Open something" joins the other launchers; anything else goes last under its own comment.
        if name.isEmpty || name == CommandNamer.name(command),
           let last = shortcuts.last(where: { $0.command.hasPrefix("open ") && !$0.alone }) {
            return [doc.inserting(lines, at: last.range.upperBound)]
        }
        let title = name.isEmpty ? (CommandNamer.name(command) ?? "custom shortcut") : name
        return [doc.inserting(["", "# " + title] + lines, at: doc.contentCount)]
    }

    func remove(_ s: Shortcut) -> [LineEdit] {
        var range = s.range
        if s.alone, let c = s.commentLine {
            range = c..<range.upperBound
            if c > 0, doc.lines[c - 1].isEmpty { range = (c - 1)..<range.upperBound }
        }
        return [doc.replacing(range, with: [])]
    }

    /// Other enabled shortcuts on the same keys.
    func conflicts(with hotkey: Hotkey, excluding id: String? = nil) -> [Shortcut] {
        shortcuts.filter { $0.enabled && $0.hotkey == hotkey && $0.id != id }
    }

    var facts: [Fact] {
        shortcuts.map { Fact(id: $0.command, label: $0.title, value: $0.hotkey.display + ($0.enabled ? "" : " (off)")) }
    }
}

/// Turns shell commands into the words you'd use for them.
enum CommandNamer {
    private static let directions = ["west": "Left", "east": "Right", "north": "Up", "south": "Down"]

    static func appName(_ command: String) -> String? {
        if let m = command.firstMatch(of: #/open -a "?([^";]+?)"?\s*(?:;|$)/#) {
            let raw = String(m.1)
            let base = (raw as NSString).lastPathComponent
            return base.hasSuffix(".app") ? String(base.dropLast(4)) : base
        }
        return nil
    }

    static func url(_ command: String) -> URL? {
        guard let m = command.firstMatch(of: #/open "?(https?:\/\/[^"\s;]+)/#) else { return nil }
        return URL(string: String(m.1))
    }

    /// Name of the bin/ script a command runs, if any.
    static func script(_ command: String) -> String? {
        command.firstMatch(of: #/(?:dotfiles\/bin|\.local\/bin)\/([A-Za-z0-9_.-]+)/#).map { String($0.1) }
    }

    static func name(_ command: String) -> String? {
        let c = command
        if let app = appName(c) { return "Open \(app)" }
        if let u = url(c) { return "Open \((u.host ?? u.absoluteString).replacingOccurrences(of: "www.", with: ""))" }
        if c.trimmed == "open ~" { return "Open Home Folder" }
        if let s = script(c) { return "Run \(s)" }
        if c.contains("wezterm start"), let m = c.firstMatch(of: #/--\s+(\S+)/#) {
            return "Open \((String(m.1) as NSString).lastPathComponent) in Terminal"
        }
        if let m = c.firstMatch(of: #/window --focus (west|east|north|south)/#) { return "Focus \(directions[String(m.1)]!)" }
        if let m = c.firstMatch(of: #/window --swap (west|east|north|south)/#) { return "Swap \(directions[String(m.1)]!)" }
        if let m = c.firstMatch(of: #/window --warp (west|east|north|south)/#) { return "Move \(directions[String(m.1)]!)" }
        if let m = c.firstMatch(of: #/window --space (\d+)/#) { return "Send Window to Space \(m.1)" }
        if let m = c.firstMatch(of: #/space --focus (\d+)/#) { return "Go to Space \(m.1)" }
        if let m = c.firstMatch(of: #/--resize (left|right|top|bottom):(-?\d+):(-?\d+)/#) {
            let dx = Int(m.2)!, dy = Int(m.3)!
            let edge = String(m.1)
            let grows = (edge == "left" && dx < 0) || (edge == "right" && dx > 0)
                || (edge == "top" && dy < 0) || (edge == "bottom" && dy > 0)
            return "\(grows ? "Grow" : "Shrink") \(edge.capitalizedFirst) Edge"
        }
        if let m = c.firstMatch(of: #/space --layout (\w+)/#) {
            return ["bsp": "Tile Windows", "float": "Float All Windows", "stack": "Stack Windows"][String(m.1)] ?? "Layout \(m.1)"
        }
        if let m = c.firstMatch(of: #/--gap rel:(-?)\d+/#) { return m.1.isEmpty ? "Increase Gap" : "Decrease Gap" }
        return nil
    }

    static func category(_ c: String) -> Shortcut.Category {
        if c.contains("space --create") { return .spaces }
        if c.contains("--resize") { return .resize }
        if c.contains("--swap") || c.contains("--warp") || c.contains("window --space") { return .arrange }
        if c.contains("window --focus"), c.contains("mouse") == false { return .focus }
        if c.contains("space --focus") || c.contains("space --destroy") { return .spaces }
        if c.contains("yabai -m") { return .layout }
        if appName(c) != nil || url(c) != nil || script(c) != nil || c.hasPrefix("open ") || c.contains("wezterm") { return .apps }
        return .other
    }
}
