import Foundation

/// Runs the Claude Code CLI installed on this Mac in headless mode, so the tutor uses the
/// user's existing Claude login instead of an API key.
enum ClaudeCode {
    #if os(macOS)
    static func candidatePaths() -> [String] {
        let fm = FileManager.default
        let home = fm.homeDirectoryForCurrentUser.path
        var paths = ["\(home)/.local/bin/claude", "\(home)/.claude/local/claude",
                     "/opt/homebrew/bin/claude", "/usr/local/bin/claude"]
        // Claude desktop app's bundled Claude Code (newest first)
        let desktop = "\(home)/Library/Application Support/Claude"
        for sub in ["claude-code", "claude-code-fixed"] {
            let dir = "\(desktop)/\(sub)"
            let versions = ((try? fm.contentsOfDirectory(atPath: dir)) ?? [])
                .filter { !$0.hasSuffix(".checked") }
                .sorted { $0.compare($1, options: .numeric) == .orderedDescending }
            for v in versions {
                paths += ["\(dir)/\(v)/claude.app/Contents/MacOS/claude", "\(dir)/\(v)/claude"]
            }
        }
        // VS Code / Cursor extension binaries (newest first)
        for ext in ["\(home)/.vscode/extensions", "\(home)/.vscode-insiders/extensions", "\(home)/.cursor/extensions"] {
            let dirs = ((try? fm.contentsOfDirectory(atPath: ext)) ?? [])
                .filter { $0.hasPrefix("anthropic.claude-code-") }
                .sorted { $0.compare($1, options: .numeric) == .orderedDescending }
            paths += dirs.map { "\(ext)/\($0)/resources/native-binary/claude" }
        }
        return paths
    }

    static func locate(custom: String = "") -> String? {
        let fm = FileManager.default
        let trimmed = custom.trimmingCharacters(in: .whitespaces)
        if !trimmed.isEmpty, fm.isExecutableFile(atPath: trimmed) { return trimmed }
        return candidatePaths().first { fm.isExecutableFile(atPath: $0) }
    }

    /// Working directory for tutor sessions (keeps them out of the user's projects).
    static var sessionDirectory: URL {
        let url = DiskStore.directory.appendingPathComponent("tutor", isDirectory: true)
        try? FileManager.default.createDirectory(at: url, withIntermediateDirectories: true)
        return url
    }

    enum RunError: LocalizedError {
        case notInstalled
        case failed(String)
        var errorDescription: String? {
            switch self {
            case .notInstalled: "Claude Code wasn't found on this Mac. Install it (claude.com/claude-code) or set its path in Settings."
            case .failed(let m): m
            }
        }
    }

    /// Streams one tutor turn. `resume` continues an existing session, otherwise a new one is created with `sessionID`.
    /// Returns the final answer text.
    /// `content`, when given, is sent as the user message's content blocks (e.g. images) over
    /// `--input-format stream-json` instead of the plain `prompt` argument.
    static func run(prompt: String, content: [JSONValue]? = nil, system: String, sessionID: String, resume: Bool,
                    model: String, effort: String, binary: String?,
                    onText: @escaping (String) -> Void) async throws -> String {
        guard let binary else { throw RunError.notInstalled }

        var args = content == nil ? ["-p", prompt] : ["-p", "--input-format", "stream-json"]
        args += ["--output-format", "stream-json", "--verbose", "--include-partial-messages",
                    "--tools", "", "--strict-mcp-config",
                    "--system-prompt", system,
                    "--model", model, "--effort", effort]
        args += resume ? ["--resume", sessionID] : ["--session-id", sessionID]

        let process = Process()
        process.executableURL = URL(fileURLWithPath: binary)
        process.arguments = args
        process.currentDirectoryURL = sessionDirectory
        var env = ProcessInfo.processInfo.environment
        env.removeValue(forKey: "CLAUDECODE")
        env.removeValue(forKey: "CLAUDE_CODE_ENTRYPOINT")
        env["PATH"] = (env["PATH"] ?? "/usr/bin:/bin") + ":/opt/homebrew/bin:/usr/local/bin"
        process.environment = env

        let out = Pipe()
        let errURL = FileManager.default.temporaryDirectory.appendingPathComponent("ccc-claude-\(UUID().uuidString).log")
        FileManager.default.createFile(atPath: errURL.path, contents: nil)
        let errHandle = try FileHandle(forWritingTo: errURL)
        process.standardOutput = out
        process.standardError = errHandle
        let input = content.map { _ in Pipe() }
        if let input { process.standardInput = input } else { process.standardInput = FileHandle.nullDevice }

        try process.run()
        if let input, let content {
            let message: JSONValue = ["type": "user", "message": ["role": "user", "content": .array(content)]]
            if let data = try? JSONEncoder().encode(message) {
                input.fileHandleForWriting.write(data + Data("\n".utf8))
            }
            try? input.fileHandleForWriting.close()
        }

        var text = ""
        var final: String?
        var failure: String?
        do {
            try await withTaskCancellationHandler {
                for try await line in out.fileHandleForReading.bytes.lines {
                    guard let event = JSONValue.parse(line), let type = event["type"]?.string else { continue }
                    switch type {
                    case "stream_event":
                        if event["event"]?["type"]?.string == "content_block_delta",
                           event["event"]?["delta"]?["type"]?.string == "text_delta",
                           let t = event["event"]?["delta"]?["text"]?.string {
                            text += t
                            onText(text)
                        }
                    case "assistant":
                        // Separates text from consecutive assistant messages.
                        if !text.isEmpty, !text.hasSuffix("\n") { text += "\n\n"; onText(text) }
                    case "result":
                        if event["is_error"] == .bool(true) || event["subtype"]?.string != "success" {
                            failure = event["result"]?.string ?? event["subtype"]?.string ?? "Claude Code reported an error."
                        } else {
                            final = event["result"]?.string
                        }
                    default:
                        break
                    }
                }
            } onCancel: {
                process.terminate()
            }
        } catch {
            process.terminate()
            throw error
        }
        process.waitUntilExit()
        try? errHandle.close()
        let stderr = (try? String(contentsOf: errURL, encoding: .utf8)) ?? ""
        try? FileManager.default.removeItem(at: errURL)

        if Task.isCancelled { throw CancellationError() }
        if let failure { throw RunError.failed(failure) }
        if let final { return final.isEmpty ? text : final }
        if process.terminationStatus != 0 {
            let msg = stderr.trimmingCharacters(in: .whitespacesAndNewlines)
            throw RunError.failed(msg.isEmpty ? "Claude Code exited with code \(process.terminationStatus)." : String(msg.suffix(400)))
        }
        return text
    }
    #endif
}
