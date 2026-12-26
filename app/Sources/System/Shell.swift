import Foundation

enum Shell {
    struct Result { var status: Int32; var out: String; var err: String; var ok: Bool { status == 0 } }

    /// Apps launched from Finder get a bare PATH; this matches what zshrc sets up.
    static let environment: [String: String] = {
        var env = ProcessInfo.processInfo.environment
        let home = NSHomeDirectory()
        let extra = ["\(home)/.local/bin", "/opt/homebrew/bin", "/usr/local/bin", "/usr/bin", "/bin", "/usr/sbin", "/sbin"]
        env["PATH"] = (extra + (env["PATH"] ?? "").components(separatedBy: ":")).filter { !$0.isEmpty }.joined(separator: ":")
        env["GIT_OPTIONAL_LOCKS"] = "0"      // reading status must not touch .git, or watching it would loop
        env["GIT_TERMINAL_PROMPT"] = "0"
        env["GIT_LITERAL_PATHSPECS"] = "1"
        return env
    }()

    static func find(_ tool: String) -> String? {
        environment["PATH"]!.components(separatedBy: ":").map { $0 + "/" + tool }
            .first { FileManager.default.isExecutableFile(atPath: $0) }
    }

    static func run(_ args: [String], in dir: URL? = nil, env: [String: String] = [:],
                    onOutput: (@Sendable (String) -> Void)? = nil) async -> Result {
        await withCheckedContinuation { done in
            DispatchQueue.global(qos: .userInitiated).async {
                let p = Process(), out = Pipe(), err = Pipe()
                p.executableURL = URL(fileURLWithPath: "/usr/bin/env")
                p.arguments = args
                p.currentDirectoryURL = dir
                p.environment = environment.merging(env) { $1 }
                p.standardInput = FileHandle.nullDevice
                p.standardOutput = out
                p.standardError = err
                do { try p.run() } catch {
                    return done.resume(returning: Result(status: 127, out: "", err: error.localizedDescription))
                }
                // Drain both pipes at once so neither can fill up and stall the process.
                var o = Data(), e = Data()
                let group = DispatchGroup()
                DispatchQueue.global().async(group: group) { o = drain(out, onOutput) }
                DispatchQueue.global().async(group: group) { e = drain(err, onOutput) }
                group.wait()
                p.waitUntilExit()
                done.resume(returning: Result(status: p.terminationStatus, out: String(decoding: o, as: UTF8.self),
                                              err: String(decoding: e, as: UTF8.self)))
            }
        }
    }

    private static func drain(_ pipe: Pipe, _ onOutput: (@Sendable (String) -> Void)?) -> Data {
        var all = Data()
        while case let chunk = pipe.fileHandleForReading.availableData, !chunk.isEmpty {
            all.append(chunk)
            onOutput?(String(decoding: chunk, as: UTF8.self))
        }
        return all
    }
}
