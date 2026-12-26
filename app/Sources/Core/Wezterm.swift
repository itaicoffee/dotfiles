import Foundation

struct LuaSetting: Identifiable, Equatable {
    var line: Int
    var prefix, key, value, suffix: String
    var context: String?       // "work" / "not work" when inside `if work then … else`
    var id: String { "lua:\(line)" }

    var string: String? {
        guard value.count >= 2, let q = value.first, q == "\"" || q == "'", value.last == q else { return nil }
        return String(value.dropFirst().dropLast()).replacingOccurrences(of: "\\\"", with: "\"")
            .replacingOccurrences(of: "\\\\", with: "\\")
    }
    var number: Double? { Double(value) }
    var bool: Bool? { value == "true" ? true : value == "false" ? false : nil }
    /// `{ left = 12, top = 10 }`
    var table: [(String, Double)]? {
        guard value.hasPrefix("{"), value.hasSuffix("}") else { return nil }
        let pairs = value.matches(of: #/(\w+)\s*=\s*(-?[\d.]+)/#).compactMap { m in Double(m.2).map { (String(m.1), $0) } }
        return pairs.isEmpty ? nil : pairs
    }
}

struct LuaKey: Identifiable, Equatable {
    var line: Int
    var key, mods, action: String
    var comment: String?
    var id: String { "lua:\(line)" }
}

struct WeztermFile {
    static let path = "wezterm.lua"
    var doc: TextDocument
    var settings: [LuaSetting] = []
    var keys: [LuaKey] = []

    init(_ text: String) {
        doc = TextDocument(text)
        var context: String?
        for (i, line) in doc.lines.enumerated() {
            if let m = try? #/if (\w+) then/#.wholeMatch(in: line) { context = String(m.1) }
            else if line == "else", let c = context { context = "not " + c }
            else if line == "end" { context = nil }
            else if let m = try? #/(\s*config\.)(\w+)(\s*=\s*)([^{].*?|\{.*\})(\s*(?:--.*)?)/#.wholeMatch(in: line), m.2 != "keys" {
                settings.append(.init(line: i, prefix: String(m.1) + String(m.2) + String(m.3), key: String(m.2),
                                      value: String(m.4), suffix: String(m.5), context: context))
            } else if let m = try? #/\s*\{ key = "([^"]+)", mods = "([^"]+)", action = (.*?) \},?/#.wholeMatch(in: line) {
                keys.append(.init(line: i, key: String(m.1), mods: String(m.2), action: String(m.3)))
            }
        }
    }

    func setting(_ key: String, context: String? = nil) -> LuaSetting? {
        settings.last { $0.key == key && $0.context == context }
    }

    static func literal(_ s: String) -> String {
        "\"" + s.singleLine.replacingOccurrences(of: "\\", with: "\\\\").replacingOccurrences(of: "\"", with: "\\\"") + "\""
    }
    /// Keeps `17.0` looking like `17.0`, and whole numbers whole.
    static func literal(_ d: Double, like old: String?) -> String {
        let whole = d == d.rounded()
        if whole { return old?.contains(".") == true ? String(format: "%.1f", d) : String(Int(d)) }
        return String(format: "%g", (d * 100).rounded() / 100)
    }

    func set(_ key: String, context: String? = nil, to value: String) -> [LineEdit] {
        if let s = setting(key, context: context) {
            guard s.value != value else { return [] }
            return [doc.replacing(s.line..<s.line + 1, with: [s.prefix + value + s.suffix])]
        }
        let at = settings.last { $0.context == nil }.map { $0.line + 1 }
            ?? doc.lines.lastIndex { $0.hasPrefix("return config") } ?? doc.contentCount
        return [doc.inserting(["config.\(key) = \(value)"], at: at)]
    }

    func setTable(_ s: LuaSetting, field: String, to n: Double) -> [LineEdit] {
        guard let re = try? Regex("\\b(\(field)\\s*=\\s*)-?[\\d.]+"), let m = s.value.firstMatch(of: re) else { return [] }
        let head = m.output[1].substring.map(String.init) ?? ""
        let old = String(s.value[m.range].dropFirst(head.count))
        let value = s.value.replacingCharacters(in: m.range, with: head + Self.literal(n, like: old))
        guard value != s.value else { return [] }
        return [doc.replacing(s.line..<s.line + 1, with: [s.prefix + value + s.suffix])]
    }

    var facts: [Fact] {
        settings.map { Fact(id: ($0.context ?? "") + $0.key, label: "terminal " + $0.key.replacingOccurrences(of: "_", with: " "),
                            value: $0.string ?? $0.value) }
            + keys.map { Fact(id: $0.mods + $0.key, label: "terminal key \($0.mods)+\($0.key)", value: $0.action) }
    }
}
