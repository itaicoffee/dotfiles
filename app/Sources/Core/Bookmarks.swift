import Foundation

struct Bookmark: Identifiable, Equatable {
    var line: Int
    var indent, name, gap, url: String
    var comma: Bool
    var id: String { "book:\(line)" }
}

struct BookmarksFile {
    static let path = "book_config.json"
    var doc: TextDocument
    var bookmarks: [Bookmark] = []
    /// False when the JSON isn't one bookmark per line; the app then offers only the source view.
    var editable = true

    init(_ text: String) {
        doc = TextDocument(text)
        for (i, line) in doc.lines.enumerated() {
            guard let m = try? #/(\s*)("(?:[^"\\]|\\.)*")(\s*:\s*)("(?:[^"\\]|\\.)*")(\s*,?\s*)/#.wholeMatch(in: line),
                  let name = Self.decode(String(m.2)), let url = Self.decode(String(m.4)) else { continue }
            bookmarks.append(.init(line: i, indent: String(m.1), name: name, gap: String(m.3), url: url, comma: m.5.contains(",")))
        }
        let whole = (try? JSONSerialization.jsonObject(with: Data(text.utf8))) as? [String: Any]
        editable = whole?.count == bookmarks.count
    }

    private static func decode(_ s: String) -> String? {
        try? JSONSerialization.jsonObject(with: Data(s.utf8), options: .fragmentsAllowed) as? String
    }
    private static func encode(_ s: String) -> String {
        let d = try? JSONSerialization.data(withJSONObject: s, options: [.fragmentsAllowed, .withoutEscapingSlashes])
        return d.flatMap { String(data: $0, encoding: .utf8) } ?? "\"\""
    }
    private func check(_ name: String, _ url: String, except: String?) throws -> (String, String) {
        let name = name.singleLine, url = url.singleLine
        guard !name.isEmpty, !url.isEmpty else { throw EditError.invalid("A bookmark needs a name and an address.") }
        guard !bookmarks.contains(where: { $0.name == name && $0.id != except }) else {
            throw EditError.invalid("There’s already a bookmark called “\(name)”.")
        }
        return (name, url.contains("://") ? url : "https://" + url)
    }

    func update(_ b: Bookmark, name: String, url: String) throws -> [LineEdit] {
        guard name != b.name || url != b.url else { return [] }
        let (name, url) = try check(name, url, except: b.id)
        let line = b.indent + Self.encode(name) + b.gap + Self.encode(url) + (b.comma ? "," : "")
        return [doc.replacing(b.line..<b.line + 1, with: [line])]
    }

    func add(name: String, url: String) throws -> [LineEdit] {
        let (name, url) = try check(name, url, except: nil)
        let entry = (bookmarks.last?.indent ?? "\t") + Self.encode(name) + (bookmarks.last?.gap ?? ": ") + Self.encode(url)
        guard let last = bookmarks.last else {
            guard let open = doc.lines.firstIndex(where: { $0.trimmed == "{" }) else {
                throw EditError.invalid("book_config.json needs its braces on separate lines.")
            }
            return [doc.inserting([entry], at: open + 1)]
        }
        return [doc.replacing(last.line..<last.line + 1, with: [doc.lines[last.line] + ",", entry])]
    }

    func remove(_ b: Bookmark) -> [LineEdit] {
        // JSON allows no trailing comma, so the new last entry has to lose its own.
        if !b.comma, let i = bookmarks.firstIndex(of: b), i > 0 {
            let p = bookmarks[i - 1]
            var line = doc.lines[p.line]
            if let c = line.lastIndex(of: ",") { line.remove(at: c) }
            return [doc.replacing(p.line..<b.line + 1, with: [line] + doc.lines[(p.line + 1)..<b.line])]
        }
        return [doc.replacing(b.line..<b.line + 1, with: [])]
    }

    var facts: [Fact] { bookmarks.map { Fact(id: $0.name, label: "bookmark “\($0.name)”", value: $0.url) } }
}
