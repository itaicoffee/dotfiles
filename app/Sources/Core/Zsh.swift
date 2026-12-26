import Foundation

/// A shell word that remembers how it was quoted.
struct ShellValue: Equatable {
    enum Quote: String { case none = "", single = "'", double = "\"" }
    var quote: Quote
    var text: String

    /// Parses `'…'`, `"…"` or a bare word that spans all of `raw`.
    init?(raw: String) {
        if let m = try? #/'([^']*)'/#.wholeMatch(in: raw) { quote = .single; text = String(m.1) }
        else if let m = try? #/"((?:[^"\\]|\\.)*)"/#.wholeMatch(in: raw) { quote = .double; text = String(m.1) }
        else if raw.wholeMatch(of: #/[^\s'"#;&|`]*/#) != nil { quote = .none; text = raw }
        else { return nil }
    }

    /// `new` as shell source, keeping the original quoting whenever it still works.
    func rendering(_ new: String) throws -> String {
        let new = new.singleLine
        switch quote {
        case .none where new.wholeMatch(of: #/[A-Za-z0-9_.:\/@%+=~,$-]+/#) != nil: return new
        case .single, .none:
            if quote == .none, new.contains("$"), !new.contains("\"") { return "\"\(new)\"" }
            return "'" + new.replacingOccurrences(of: "'", with: "'\\''") + "'"
        case .double:
            guard "\"\(new)\"".wholeMatch(of: #/"((?:[^"\\]|\\.)*)"/#) != nil else {
                throw EditError.invalid("Put a backslash before double quotes here: \\\"")
            }
            return "\"\(new)\""
        }
    }
}

struct ShellAssignment: Identifiable, Equatable {
    var line: Int
    var prefix, name: String
    var value: ShellValue
    var suffix: String
    var section: String?
    var id: String { "zsh:\(line)" }
    var note: String? {
        let t = suffix.trimmed
        return t.hasPrefix("#") ? t.dropFirst().description.trimmed : nil
    }
}

struct ShellFunction: Identifiable, Equatable {
    var line: Int
    var lineCount: Int
    var name: String
    var note: String?
    var body: String
    var id: String { "zsh:\(line)" }
}

struct PathEntry: Identifiable, Equatable {
    var line: Int
    var indent, value: String
    var id: String { "zsh:\(line)" }
}

struct ZshFile {
    static let path = "zshrc"
    var doc: TextDocument
    var aliases: [ShellAssignment] = []
    var exports: [ShellAssignment] = []
    var functions: [ShellFunction] = []
    var paths: [PathEntry] = []

    init(_ text: String) {
        doc = TextDocument(text)
        let lines = doc.lines
        var heading: String?
        var i = 0
        while i < lines.count {
            let line = lines[i]
            if line.hasPrefix("#") {
                let t = line.drop { $0 == "#" }.description.trimmed
                heading = t.hasPrefix("===") ? nil : t
            } else if line.trimmed.isEmpty {
                heading = nil
            } else if let a = Self.assignment(line, i, keyword: "alias", section: heading) {
                aliases.append(a)
            } else if let e = Self.assignment(line, i, keyword: "export", section: heading) {
                exports.append(e)
            } else if line == "path=(" {
                var j = i + 1
                while j < lines.count, lines[j].trimmed != ")" {
                    let t = lines[j].trimmed
                    if !t.isEmpty, !t.hasPrefix("#") {
                        paths.append(.init(line: j, indent: String(lines[j].prefix { $0 == " " || $0 == "\t" }), value: t))
                    }
                    j += 1
                }
                i = j
            } else if let m = try? #/([A-Za-z_][\w-]*)\(\)\s*\{\s*/#.wholeMatch(in: line),
                      let end = lines[i...].firstIndex(of: "}") {
                functions.append(.init(line: i, lineCount: end - i + 1, name: String(m.1), note: heading,
                                       body: lines[i...end].joined(separator: "\n")))
                i = end
            }
            i += 1
        }
    }

    private static func assignment(_ line: String, _ i: Int, keyword: String, section: String?) -> ShellAssignment? {
        guard line.hasPrefix(keyword + " "),
              let m = try? #/(\w+ )([A-Za-z_][\w.-]*)=('[^']*'|"(?:[^"\\]|\\.)*"|[^\s'"#;&|`]*)(\s*(?:#.*)?)/#.wholeMatch(in: line),
              let v = ShellValue(raw: String(m.3)) else { return nil }
        return .init(line: i, prefix: String(m.1), name: String(m.2), value: v, suffix: String(m.4), section: section)
    }

    func update(_ a: ShellAssignment, name: String, value: String) throws -> [LineEdit] {
        let name = try Self.validName(name, export: a.prefix.hasPrefix("export"))
        let raw = value == a.value.text ? a.value.quote.rawValue + value + a.value.quote.rawValue : try a.value.rendering(value)
        let line = a.prefix + name + "=" + raw + a.suffix
        return line == doc.lines[a.line] ? [] : [doc.replacing(a.line..<a.line + 1, with: [line])]
    }

    func addAlias(name: String, value: String, section: String?) throws -> [LineEdit] {
        let name = try Self.validName(name, export: false)
        guard !value.trimmed.isEmpty else { throw EditError.invalid("An alias needs a command.") }
        guard !aliases.contains(where: { $0.name == name }) else { throw EditError.invalid("There’s already an alias called “\(name)”.") }
        let line = "alias \(name)=" + (try ShellValue(raw: "''")!.rendering(value))
        let at = (aliases.last { $0.section == section } ?? aliases.last).map { $0.line + 1 } ?? doc.contentCount
        return [doc.inserting([line], at: at)]
    }

    func addExport(name: String, value: String) throws -> [LineEdit] {
        let name = try Self.validName(name, export: true)
        guard !exports.contains(where: { $0.name == name }) else { throw EditError.invalid("\(name) is already set.") }
        let line = "export \(name)=" + (try ShellValue(raw: "")!.rendering(value))
        return [doc.inserting([line], at: exports.last.map { $0.line + 1 } ?? doc.contentCount)]
    }

    func setPath(_ p: PathEntry, to value: String) throws -> [LineEdit] {
        let v = try Self.validPath(value)
        return v == p.value ? [] : [doc.replacing(p.line..<p.line + 1, with: [p.indent + v])]
    }

    /// New folders go first, where they win.
    func addPath(_ value: String) throws -> [LineEdit] {
        guard let first = paths.first else { throw EditError.invalid("zshrc has no path=( … ) list to add to.") }
        return [doc.inserting([first.indent + (try Self.validPath(value))], at: first.line)]
    }

    func remove(_ range: Range<Int>) -> [LineEdit] { [doc.replacing(range, with: [])] }

    private static func validPath(_ value: String) throws -> String {
        var v = value.singleLine
        if v.hasPrefix("~/") { v = "$HOME" + v.dropFirst() }
        guard v.wholeMatch(of: #/(?:[^\s'"()#;&|`]+|"[^"]+")/#) != nil else {
            throw EditError.invalid("Put quotes around folders with spaces.")
        }
        return v
    }

    private static func validName(_ name: String, export: Bool) throws -> String {
        let name = name.trimmed
        let ok = export ? name.wholeMatch(of: #/[A-Za-z_]\w*/#) != nil : name.wholeMatch(of: #/[A-Za-z_][\w.-]*/#) != nil
        guard ok else { throw EditError.invalid(name.isEmpty ? "Give it a name first." : "“\(name)” can’t be used as a name.") }
        return name
    }

    var facts: [Fact] {
        aliases.map { Fact(id: "a:" + $0.name, label: "alias \($0.name)", value: $0.value.text) }
            + exports.map { Fact(id: "e:" + $0.name, label: $0.name, value: $0.value.text) }
            + paths.map { Fact(id: "p:" + $0.value, label: "PATH \($0.value)", value: $0.value) }
            + functions.map { Fact(id: "f:" + $0.name, label: "function \($0.name)", value: $0.body) }
    }
}
