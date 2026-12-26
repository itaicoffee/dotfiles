import Foundation

/// A config file as plain lines. Parsing never normalises anything: joining the
/// lines back together reproduces the file byte for byte.
struct TextDocument: Equatable {
    var lines: [String]

    init(_ text: String) { lines = text.components(separatedBy: "\n") }
    var text: String { lines.joined(separator: "\n") }

    /// Number of lines that hold content (a trailing newline yields one empty last element).
    var contentCount: Int { lines.last == "" ? lines.count - 1 : lines.count }

    func applying(_ edit: LineEdit) throws -> TextDocument {
        guard edit.range.upperBound <= lines.count,
              Array(lines[edit.range]) == edit.expected else { throw EditError.stale }
        var copy = self
        copy.lines.replaceSubrange(edit.range, with: edit.replacement)
        return copy
    }

    func replacing(_ range: Range<Int>, with new: [String]) -> LineEdit {
        LineEdit(range: range, expected: Array(lines[range]), replacement: new)
    }

    func inserting(_ new: [String], at line: Int) -> LineEdit {
        LineEdit(range: line..<line, expected: [], replacement: new)
    }
}

/// The only way the app changes a file: swap a few known lines for others. If the
/// lines on disk are no longer the ones we parsed, the edit is refused.
struct LineEdit: Equatable {
    var range: Range<Int>
    var expected: [String]
    var replacement: [String]
}

enum EditError: LocalizedError, Equatable {
    case stale
    case invalid(String)

    var errorDescription: String? {
        switch self {
        case .stale: return "The file changed on disk, so this edit wasn’t applied. Showing the latest version."
        case .invalid(let why): return why
        }
    }
}

/// One human-readable setting, used to describe changes against the last commit.
struct Fact: Equatable {
    var id: String
    var label: String
    var value: String
}

struct SemanticChange: Equatable, Identifiable {
    enum Kind { case added, removed, changed }
    var kind: Kind
    var label: String
    var old: String?
    var new: String?
    var id: String { "\(kind)|\(label)|\(old ?? "")|\(new ?? "")" }

    var sentence: String {
        switch kind {
        case .added: return "Add \(label)"
        case .removed: return "Remove \(label)"
        case .changed: return "Set \(label) to \(new ?? "")"
        }
    }

    static func between(_ old: [Fact], _ new: [Fact]) -> [SemanticChange] {
        // Repeated ids (two shortcuts running the same command) are told apart by order.
        func keyed(_ facts: [Fact]) -> [(String, Fact)] {
            var seen: [String: Int] = [:]
            return facts.map { f in
                seen[f.id, default: 0] += 1
                return ("\(f.id)#\(seen[f.id]!)", f)
            }
        }
        let a = keyed(old), b = keyed(new)
        let before = Dictionary(uniqueKeysWithValues: a), after = Dictionary(uniqueKeysWithValues: b)
        var out: [SemanticChange] = []
        for (k, f) in b {
            if let o = before[k] {
                if o.value != f.value {
                    out.append(.init(kind: .changed, label: f.label, old: o.value, new: f.value))
                }
            } else {
                out.append(.init(kind: .added, label: f.label, old: nil, new: f.value))
            }
        }
        for (k, f) in a where after[k] == nil {
            out.append(.init(kind: .removed, label: f.label, old: f.value, new: nil))
        }
        return out
    }
}

extension String {
    var trimmed: String { trimmingCharacters(in: .whitespacesAndNewlines) }

    var capitalizedFirst: String {
        guard let f = first else { return self }
        return f.uppercased() + dropFirst()
    }

    /// Settings live on one line each; pasted newlines must not break out of it.
    var singleLine: String { components(separatedBy: .newlines).joined(separator: " ").trimmed }
}
