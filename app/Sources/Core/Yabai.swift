import Foundation

/// `^(Arc|Safari)$` as a list of app names, when it is that simple.
struct AppPattern: Equatable {
    var names: [String]

    init(names: [String]) { self.names = names }

    init?(regex: String) {
        guard regex.hasPrefix("^"), regex.hasSuffix("$") else { return nil }
        var body = String(regex.dropFirst().dropLast())
        if body.isEmpty { names = []; return }
        let grouped = body.hasPrefix("(") && body.hasSuffix(")")
        if grouped { body = String(body.dropFirst().dropLast()) }
        var parts = [""], escaped = false
        for ch in body {
            if escaped { parts[parts.count - 1].append(ch); escaped = false }
            else if ch == "\\" { escaped = true }
            else if ch == "|", grouped { parts.append("") }
            else if "^$()[]{}*+?|.".contains(ch) { return nil }   // a real regex: leave it as text
            else { parts[parts.count - 1].append(ch) }
        }
        guard !escaped, !parts.contains("") else { return nil }
        names = parts
    }

    var regex: String {
        let safe = names.map { n in
            n.map { "\\^$.|?*+()[]{}".contains($0) ? "\\\($0)" : String($0) }.joined()
        }
        return safe.count == 1 ? "^\(safe[0])$" : safe.isEmpty ? "^$" : "^(\(safe.joined(separator: "|")))$"
    }
}

struct YabaiSetting: Identifiable, Equatable {
    var line: Int
    var prefix, key, gap, value, suffix: String
    var id: String { "yabai:\(line)" }
}

struct YabaiRule: Identifiable, Equatable {
    var line: Int
    var args: [(String, String)]
    var raw: String
    var id: String { "yabai:\(line)" }
    subscript(key: String) -> String? { args.first { $0.0 == key }?.1 }
    var apps: [String]? { self["app"].flatMap(AppPattern.init(regex:))?.names }
    /// Just "never tile this app", as opposed to a hand-tuned rule.
    var isSimpleFloat: Bool { self["manage"] == "off" && args.allSatisfy { ["app", "manage"].contains($0.0) } && apps != nil }
    static func == (a: Self, b: Self) -> Bool { a.line == b.line && a.raw == b.raw }
}

struct SpaceRoute: Identifiable, Equatable {
    var line: Int
    var space: Int
    var prefix, label, gap, regex, suffix: String
    var id: String { "yabai:\(line)" }
    var apps: [String]? { AppPattern(regex: regex)?.names }
}

struct YabaiFile {
    static let path = "yabairc"
    var doc: TextDocument
    var settings: [YabaiSetting] = []
    var rules: [YabaiRule] = []
    var routes: [SpaceRoute] = []

    init(_ text: String) {
        doc = TextDocument(text)
        for (i, line) in doc.lines.enumerated() {
            if let m = try? #/(yabai -m config\s+)([a-z_0-9]+)(\s+)("[^"]*"|[^\s#]+)(\s*(?:#.*)?)/#.wholeMatch(in: line) {
                settings.append(.init(line: i, prefix: String(m.1), key: String(m.2), gap: String(m.3),
                                      value: String(m.4), suffix: String(m.5)))
            } else if let m = try? #/yabai -m rule --add\s+(.*)/#.wholeMatch(in: line) {
                let args = String(m.1).matches(of: #/([a-z_-]+)=(?:"((?:[^"\\]|\\.)*)"|'([^']*)'|(\S+))/#).map {
                    (String($0.1), $0.2.map { Self.shellUnquoted(String($0)) } ?? String($0.3 ?? $0.4 ?? ""))
                }
                rules.append(.init(line: i, args: args, raw: String(m.1)))
            } else if let m = try? #/(route_app_to_space\s+)(\d+)(\s+)(\S+)(\s+)'([^']*)'(.*)/#.wholeMatch(in: line),
                      let n = Int(m.2) {
                routes.append(.init(line: i, space: n, prefix: "\(m.1)\(m.2)\(m.3)", label: String(m.4),
                                    gap: String(m.5), regex: String(m.6), suffix: String(m.7)))
            }
        }
    }

    func setting(_ key: String) -> YabaiSetting? { settings.last { $0.key == key } }

    /// Changes the setting where it stands, or adds it below the last one.
    func set(_ key: String, _ value: String) throws -> [LineEdit] {
        let value = value.singleLine
        guard value.wholeMatch(of: #/[A-Za-z0-9_.,:#-]+/#) != nil else {
            throw EditError.invalid("“\(value)” isn’t a value yabai understands.")
        }
        if let s = setting(key) {
            guard s.value != value else { return [] }
            return [doc.replacing(s.line..<s.line + 1, with: [s.prefix + s.key + s.gap + value + s.suffix])]
        }
        let at = settings.last.map { $0.line + 1 } ?? doc.contentCount
        return [doc.inserting(["yabai -m config \(key) \(value)"], at: at)]
    }

    func removeLine(_ line: Int) -> [LineEdit] { [doc.replacing(line..<line + 1, with: [])] }

    func addFloating(_ app: String) -> [LineEdit] {
        let rule = "yabai -m rule --add app=\"\(shellQuoted(AppPattern(names: [app]).regex))\" manage=off"
        let at = (rules.last { $0.isSimpleFloat } ?? rules.last).map { $0.line + 1 } ?? doc.contentCount
        return [doc.inserting([rule], at: at)]
    }

    func setRoute(_ r: SpaceRoute, apps: [String]? = nil, label: String? = nil) throws -> [LineEdit] {
        let regex = apps.map { AppPattern(names: $0).regex } ?? r.regex
        guard !regex.contains("'") else { throw EditError.invalid("App names with an apostrophe need to be edited in the source.") }
        let label = label?.singleLine.replacingOccurrences(of: " ", with: "-") ?? r.label
        guard label.wholeMatch(of: #/[A-Za-z][A-Za-z0-9_-]*/#) != nil else {
            throw EditError.invalid("A space name starts with a letter and uses only letters, numbers and dashes.")
        }
        let line = "\(r.prefix)\(label)\(r.gap)'\(regex)'\(r.suffix)"
        guard line != doc.lines[r.line] else { return [] }
        return [doc.replacing(r.line..<r.line + 1, with: [line])]
    }

    func addRoute(label: String) throws -> [LineEdit] {
        guard let last = routes.last else { throw EditError.invalid("yabairc has no spaces section to add to.") }
        let n = (routes.map(\.space).max() ?? 0) + 1
        return [doc.inserting(["route_app_to_space \(n) \(label) '^$'"], at: last.line + 1)]
    }

    private func shellQuoted(_ s: String) -> String {
        // Inside double quotes the shell only touches these; "$" at the end of a regex is safe as is.
        s.replacingOccurrences(of: "\\", with: "\\\\").replacingOccurrences(of: "\"", with: "\\\"")
            .replacingOccurrences(of: "`", with: "\\`")
    }

    private static func shellUnquoted(_ s: String) -> String { s.replacing(#/\\([\\"`$])/#) { String($0.1) } }

    var facts: [Fact] {
        settings.map { Fact(id: "c:" + $0.key, label: $0.key.replacingOccurrences(of: "_", with: " "), value: $0.value) }
            + rules.map { r in
                Fact(id: "r:" + (r["app"] ?? r.raw) + (r["title"] ?? ""),
                     label: "rule for \(r.apps?.joined(separator: ", ") ?? r["app"] ?? "windows")",
                     value: r.args.filter { $0.0 != "app" }.map { "\($0.0)=\($0.1)" }.joined(separator: " "))
            }
            + routes.map { Fact(id: "s:\($0.space)", label: "space \($0.space)",
                                value: "\($0.label): \($0.apps?.joined(separator: ", ") ?? $0.regex)") }
    }
}
