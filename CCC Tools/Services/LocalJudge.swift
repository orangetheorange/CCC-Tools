import Foundation

struct RunResult: Identifiable, Hashable {
    enum Verdict: String { case ac = "AC", wa = "WA", rte = "RTE", tle = "TLE", ran = "OK" }
    let id: Int
    let title: String
    let verdict: Verdict
    let input: String
    let expected: String?
    let output: String
    let stderr: String
    let seconds: Double
}

enum JudgeOutcome: Hashable {
    case compileError(String)
    case results([RunResult], warnings: String)
}

/// Compiles C++ with g++ and runs it on the sample cases, on the Mac.
enum LocalJudge {
    static var isAvailable: Bool {
        #if os(macOS)
        return compiler != nil
        #else
        return false
        #endif
    }

    #if os(macOS)
    static var compiler: String? {
        let fm = FileManager.default
        for dir in ["/opt/homebrew/bin", "/usr/local/bin"] {
            for v in ["g++-16", "g++-15", "g++-14", "g++-13", "g++-12"] where fm.isExecutableFile(atPath: "\(dir)/\(v)") {
                return "\(dir)/\(v)"
            }
        }
        return fm.isExecutableFile(atPath: "/usr/bin/g++") ? "/usr/bin/g++" : nil
    }

    static var compilerName: String {
        guard let c = compiler else { return "none" }
        return c == "/usr/bin/g++" ? "g++ (Apple clang)" : URL(fileURLWithPath: c).lastPathComponent
    }

    /// Compiles `source` and runs each input. `cases` pairs input with an optional expected output.
    static func run(source: String, cases: [(title: String, input: String, expected: String?)],
                    timeLimit: Double = 3) async -> JudgeOutcome {
        guard let cxx = compiler else {
            return .compileError("No C++ compiler found. Install the Xcode Command Line Tools (xcode-select --install) or g++ via Homebrew.")
        }
        Workspace.ensureScaffold()
        let include = Workspace.includeDir.path
        return await Task.detached(priority: .userInitiated) {
            let dir = FileManager.default.temporaryDirectory.appendingPathComponent("ccc-judge-\(UUID().uuidString)")
            try? FileManager.default.createDirectory(at: dir, withIntermediateDirectories: true)
            defer { try? FileManager.default.removeItem(at: dir) }
            let src = dir.appendingPathComponent("main.cpp")
            let bin = dir.appendingPathComponent("main")
            try? Data(source.utf8).write(to: src)

            let compile = exec(cxx, ["-std=c++20", "-O2", "-Wall", "-Wextra", "-I", include, src.path, "-o", bin.path],
                               input: "", timeout: 60)
            if compile.status != 0 {
                return .compileError(cleanDiagnostics(compile.stderr, path: src.path))
            }
            var results: [RunResult] = []
            for (i, c) in cases.enumerated() {
                let r = exec(bin.path, [], input: c.input, timeout: timeLimit)
                let verdict: RunResult.Verdict
                if r.timedOut { verdict = .tle }
                else if r.status != 0 { verdict = .rte }
                else if let exp = c.expected, !exp.isEmpty { verdict = same(r.stdout, exp) ? .ac : .wa }
                else { verdict = .ran }
                results.append(RunResult(id: i, title: c.title, verdict: verdict, input: c.input, expected: c.expected,
                                         output: r.stdout, stderr: r.stderr, seconds: r.seconds))
            }
            return .results(results, warnings: cleanDiagnostics(compile.stderr, path: src.path))
        }.value
    }

    /// Token-insensitive to trailing spaces and blank lines, like most judges.
    nonisolated static func same(_ a: String, _ b: String) -> Bool {
        func norm(_ s: String) -> [String] {
            var lines = s.replacingOccurrences(of: "\r", with: "").components(separatedBy: "\n")
                .map { $0.replacing(/\s+$/, with: "") }
            while lines.last?.isEmpty == true { lines.removeLast() }
            return lines
        }
        return norm(a) == norm(b)
    }

    nonisolated private static func cleanDiagnostics(_ s: String, path: String) -> String {
        s.replacingOccurrences(of: path, with: "main.cpp").trimmingCharacters(in: .whitespacesAndNewlines)
    }

    nonisolated private static func exec(_ path: String, _ args: [String], input: String, timeout: Double)
        -> (status: Int32, stdout: String, stderr: String, seconds: Double, timedOut: Bool) {
        let p = Process()
        p.executableURL = URL(fileURLWithPath: path)
        p.arguments = args
        let tmp = FileManager.default.temporaryDirectory
        let outURL = tmp.appendingPathComponent("o-\(UUID().uuidString)")
        let errURL = tmp.appendingPathComponent("e-\(UUID().uuidString)")
        let inURL = tmp.appendingPathComponent("i-\(UUID().uuidString)")
        FileManager.default.createFile(atPath: outURL.path, contents: nil)
        FileManager.default.createFile(atPath: errURL.path, contents: nil)
        FileManager.default.createFile(atPath: inURL.path, contents: Data(input.utf8))
        defer { [outURL, errURL, inURL].forEach { try? FileManager.default.removeItem(at: $0) } }
        guard let o = try? FileHandle(forWritingTo: outURL), let e = try? FileHandle(forWritingTo: errURL),
              let i = try? FileHandle(forReadingFrom: inURL) else { return (-1, "", "I/O error", 0, false) }
        p.standardOutput = o
        p.standardError = e
        p.standardInput = i
        var env = ProcessInfo.processInfo.environment
        env["PATH"] = "/opt/homebrew/bin:/usr/local/bin:/usr/bin:/bin"
        p.environment = env

        let start = Date()
        do { try p.run() } catch { return (-1, "", error.localizedDescription, 0, false) }
        var timedOut = false
        while p.isRunning {
            if Date().timeIntervalSince(start) > timeout { timedOut = true; p.terminate(); break }
            usleep(5_000)
        }
        p.waitUntilExit()
        let secs = Date().timeIntervalSince(start)
        try? o.close(); try? e.close(); try? i.close()
        let stdout = (try? String(contentsOf: outURL, encoding: .utf8)) ?? ""
        let stderr = (try? String(contentsOf: errURL, encoding: .utf8)) ?? ""
        return (p.terminationStatus, String(stdout.prefix(200_000)), String(stderr.prefix(20_000)), secs, timedOut)
    }
    #endif
}
