import Foundation

struct Script: Identifiable, Equatable {
    var path: String            // relative to the repo
    var text: String
    var id: String { "file:" + path }
    var name: String { (path as NSString).lastPathComponent }

    var language: String {
        let first = text.prefix { $0 != "\n" }
        for (key, label) in [("python", "Python"), ("zsh", "zsh"), ("bash", "bash"), ("/sh", "sh")] where first.contains(key) { return label }
        return "text"
    }

    /// What the script says about itself right under its first line, if it does.
    var summary: String? {
        let lines = text.components(separatedBy: "\n").dropFirst().map(\.trimmed)
        guard var t = lines.first else { return nil }
        if t == "\"\"\"" { t = lines.dropFirst().first ?? "" }
        else if t.hasPrefix("\"\"\"") { t = String(t.dropFirst(3)) }
        else if t.hasPrefix("#") { t = String(t.dropFirst()).trimmed }
        else { return nil }
        if let dash = t.range(of: " — ") { t = String(t[dash.upperBound...]) }
        // "Source …" introduces the next line of code rather than the script.
        return t.isEmpty || t.hasPrefix("Source ") ? nil : t.capitalizedFirst
    }
}

/// xbar keeps a plugin's refresh interval in its file name: `weather.60s.zsh`.
struct Plugin: Identifiable, Equatable {
    var script: Script
    var id: String { script.id }
    /// xbar itself only honours `.off`; `.disabled` is this repo's older spelling.
    static let offSuffixes = [".off", ".disabled"]

    private var offSuffix: String? { Self.offSuffixes.first(where: script.name.hasSuffix) }
    var enabled: Bool { offSuffix == nil }
    private var baseName: String { String(script.name.dropLast(offSuffix?.count ?? 0)) }
    var title: String { (baseName.components(separatedBy: ".").first ?? baseName).capitalizedFirst }
    var interval: String? {
        baseName.components(separatedBy: ".").first { $0.wholeMatch(of: #/\d+(ms|s|m|h|d)/#) != nil }
    }

    func path(enabled: Bool? = nil, interval new: String? = nil) -> String {
        var name = baseName
        if let new, let old = interval {
            name = name.components(separatedBy: ".").map { $0 == old ? new : $0 }.joined(separator: ".")
        }
        if !(enabled ?? self.enabled) { name += offSuffix ?? Self.offSuffixes[0] }
        return ((script.path as NSString).deletingLastPathComponent as NSString).appendingPathComponent(name)
    }

    static func spoken(_ interval: String) -> String {
        guard let m = interval.wholeMatch(of: #/(\d+)(ms|s|m|h|d)/#), let n = Int(m.1) else { return interval }
        let unit = ["ms": "millisecond", "s": "second", "m": "minute", "h": "hour", "d": "day"][String(m.2)]!
        return n == 1 ? "Every \(unit)" : "Every \(n) \(unit)s"
    }
}
