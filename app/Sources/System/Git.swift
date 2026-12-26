import Foundation

struct FileChange: Identifiable, Equatable {
    var path: String
    var oldPath: String?
    var untracked: Bool
    var deleted: Bool
    var id: String { path }
    var changes: [SemanticChange] = []
    var allPaths: [String] { [path] + (oldPath.map { [$0] } ?? []) }
}

struct Commit: Identifiable, Equatable {
    var id: String
    var short: String
    var subject: String
    var date: Date
}

struct Git {
    var root: URL

    private func git(_ args: [String]) async -> Shell.Result { await Shell.run(["git"] + args, in: root) }

    func status() async -> [FileChange] {
        let r = await git(["status", "--porcelain=v1", "-z", "-uall"])
        var out: [FileChange] = []
        var parts = r.out.components(separatedBy: "\0").makeIterator()
        while let entry = parts.next() {
            guard entry.count > 3 else { continue }
            let code = entry.prefix(2), path = String(entry.dropFirst(3))
            let old = code.contains("R") ? parts.next() : nil
            out.append(FileChange(path: path, oldPath: old, untracked: code == "??", deleted: code.contains("D")))
        }
        return out
    }

    func committed(_ path: String) async -> String? {
        let r = await git(["show", "HEAD:" + path])
        return r.ok ? r.out : nil
    }

    func diff(_ path: String) async -> String { await git(["diff", "HEAD", "--", path]).out }

    func log(limit: Int = 300) async -> [Commit] {
        await git(["log", "-n", "\(limit)", "--format=%H%x1f%h%x1f%s%x1f%ct"]).out
            .components(separatedBy: "\n").compactMap { line in
                let f = line.components(separatedBy: "\u{1f}")
                guard f.count == 4, let t = TimeInterval(f[3]) else { return nil }
                return Commit(id: f[0], short: f[1], subject: f[2], date: Date(timeIntervalSince1970: t))
            }
    }

    func show(_ hash: String) async -> String { await git(["show", "--stat", "--patch", "--format=", hash]).out }

    func branch() async -> String { await git(["branch", "--show-current"]).out.trimmed }

    /// Commits not yet pushed; nil without an upstream.
    func ahead() async -> Int? {
        let r = await git(["rev-list", "--count", "@{u}..HEAD"])
        return r.ok ? Int(r.out.trimmed) : nil
    }

    /// Commits exactly these files and leaves anything else staged alone.
    func commit(_ changes: [FileChange], message: String) async -> Shell.Result {
        let new = changes.filter { $0.untracked }.map(\.path)
        if !new.isEmpty {
            let r = await git(["add", "--"] + new)
            guard r.ok else { return r }
        }
        return await git(["commit", "-m", message, "--only", "--"] + changes.flatMap(\.allPaths))
    }

    func push() async -> Shell.Result { await git(["push"]) }
}
