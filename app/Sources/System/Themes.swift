import Foundation

struct TerminalTheme: Identifiable, Equatable {
    var name: String
    var background: String
    var foreground: String
    var ansi: [String]
    var id: String { name }

    static let fallback = TerminalTheme(name: "Dracula", background: "#1e1f29", foreground: "#f8f8f2",
                                        ansi: ["#000000", "#ff5555", "#50fa7b", "#f1fa8c", "#bd93f9", "#ff79c6", "#8be9fd", "#bbbbbb"])

    /// Asks the installed WezTerm for its built-in themes, so names and colors always match.
    static func load() async -> [TerminalTheme] {
        let app = "/Applications/WezTerm.app/Contents/MacOS/wezterm"
        guard let tool = Shell.find("wezterm") ?? (FileManager.default.isExecutableFile(atPath: app) ? app : nil) else { return [] }
        let dir = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString)
        try? FileManager.default.createDirectory(at: dir, withIntermediateDirectories: true)
        defer { try? FileManager.default.removeItem(at: dir) }
        let lua = dir.appendingPathComponent("themes.lua"), out = dir.appendingPathComponent("themes.tsv")
        try? """
        local wezterm = require("wezterm")
        local f = io.open(os.getenv("THEMES_OUT"), "w")
        for name, s in pairs(wezterm.color.get_builtin_schemes()) do
          local row = { name, tostring(s.background), tostring(s.foreground) }
          for _, c in ipairs(s.ansi or {}) do row[#row + 1] = tostring(c) end
          f:write(table.concat(row, "\\t"), "\\n")
        end
        f:close()
        return {}
        """.write(to: lua, atomically: true, encoding: .utf8)
        _ = await Shell.run([tool, "--config-file", lua.path, "show-keys"], env: ["THEMES_OUT": out.path])
        guard let text = try? String(contentsOf: out, encoding: .utf8) else { return [] }
        return text.components(separatedBy: "\n").compactMap { line in
            let f = line.components(separatedBy: "\t")
            guard f.count >= 11, f[1].hasPrefix("#"), f[2].hasPrefix("#") else { return nil }
            return TerminalTheme(name: f[0], background: f[1], foreground: f[2], ansi: Array(f[3...]))
        }.sorted { $0.name.localizedCaseInsensitiveCompare($1.name) == .orderedAscending }
    }
}
