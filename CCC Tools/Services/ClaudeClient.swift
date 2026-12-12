import Foundation

enum ClaudeModel: String, CaseIterable, Identifiable, Codable {
    case opus = "claude-opus-5-5"
    case sonnet = "claude-sonnet-5-5"
    case haiku = "claude-haiku-5-5"

    var id: String { rawValue }
    var label: String {
        switch self {
        case .opus: "Opus 5.5 (smartest)"
        case .sonnet: "Sonnet 5.5 (balanced)"
        case .haiku: "Haiku 5.5 (fastest)"
        }
    }
    /// Server-side refusal fallbacks exist for Opus / Sonnet, not Haiku.
    var supportsFallbacks: Bool { self != .haiku }
}

enum ClaudeEffort: String, CaseIterable, Identifiable, Codable {
    case low, medium, high
    var id: String { rawValue }
    var label: String { rawValue.capitalized }
}

enum ClaudeError: LocalizedError {
    case missingKey
    case http(Int, String)
    case stream(String)

    var errorDescription: String? {
        switch self {
        case .missingKey: "Add your Claude API key in Settings to use the tutor."
        case .http(let code, let msg): "Claude API error \(code): \(msg)"
        case .stream(let msg): "Stream error: \(msg)"
        }
    }
}

/// Result of one full assistant turn.
struct ClaudeTurn {
    var blocks: [JSONValue]
    var stopReason: String?
}

/// Raw-HTTP client for the Claude Messages API with SSE streaming.
/// Swift has no official Anthropic SDK, so this talks to the REST API directly.
final class ClaudeClient {
    static let endpoint = URL(string: "https://api.anthropic.com/v1/messages")!

    var apiKey: String
    var model: ClaudeModel
    var effort: ClaudeEffort

    init(apiKey: String, model: ClaudeModel, effort: ClaudeEffort) {
        self.apiKey = apiKey
        self.model = model
        self.effort = effort
    }

    /// Streams one assistant turn. `onUpdate` receives the content blocks accumulated so far.
    /// Handles `pause_turn` (server tools hitting their iteration limit) by continuing automatically.
    func streamTurn(system: String,
                    messages: [JSONValue],
                    onUpdate: @escaping ([JSONValue]) -> Void) async throws -> ClaudeTurn {
        guard !apiKey.isEmpty else { throw ClaudeError.missingKey }

        var convo = messages
        var allBlocks: [JSONValue] = []
        var stop: String?

        for _ in 0..<4 {
            let prefix = allBlocks
            let turn = try await streamOnce(system: system, messages: convo) { partial in
                onUpdate(prefix + partial)
            }
            allBlocks += turn.blocks
            stop = turn.stopReason
            guard stop == "pause_turn" else { break }
            // Continue the paused turn: send the partial assistant content back as-is.
            convo = messages + [["role": "assistant", "content": .array(allBlocks)]]
        }
        return ClaudeTurn(blocks: allBlocks, stopReason: stop)
    }

    private func streamOnce(system: String,
                            messages: [JSONValue],
                            onUpdate: @escaping ([JSONValue]) -> Void) async throws -> ClaudeTurn {
        var body: JSONValue = [
            "model": .string(model.rawValue),
            "max_tokens": 64000,
            "stream": true,
            "system": .string(system),
            "thinking": ["type": "adaptive"],
            "output_config": ["effort": .string(effort.rawValue)],
            "cache_control": ["type": "ephemeral"],
            "tools": [[
                "type": "web_fetch_20260318",
                "name": "web_fetch",
                "max_uses": 3,
                "allowed_domains": ["dmoj.ca"],
            ]],
            "messages": .array(messages),
        ]

        var request = URLRequest(url: Self.endpoint)
        request.httpMethod = "POST"
        request.timeoutInterval = 600
        request.setValue("application/json", forHTTPHeaderField: "content-type")
        request.setValue(apiKey, forHTTPHeaderField: "x-api-key")
        request.setValue("2026-10-21", forHTTPHeaderField: "anthropic-version")
        if model.supportsFallbacks {
            // If a safety classifier declines, the API re-runs the turn on a fallback model.
            body["fallbacks"] = "default"
            request.setValue("server-side-fallback-2026-07-01", forHTTPHeaderField: "anthropic-beta")
        }
        request.httpBody = try JSONEncoder().encode(body)

        let (bytes, response) = try await URLSession.shared.bytes(for: request)
        let status = (response as? HTTPURLResponse)?.statusCode ?? 0
        guard status == 200 else {
            var raw = ""
            for try await line in bytes.lines { raw += line }
            let message = JSONValue.parse(raw)?["error"]?["message"]?.string ?? raw
            throw ClaudeError.http(status, message)
        }

        var blocks: [JSONValue] = []
        var partialJSON: [Int: String] = [:]
        var stopReason: String?

        for try await line in bytes.lines {
            guard line.hasPrefix("data:") else { continue }
            let payload = line.dropFirst(5).trimmingCharacters(in: .whitespaces)
            guard let event = JSONValue.parse(payload), let type = event["type"]?.string else { continue }

            switch type {
            case "content_block_start":
                guard let index = event["index"]?.int, let block = event["content_block"] else { continue }
                while blocks.count <= index { blocks.append(.null) }
                blocks[index] = block
                onUpdate(blocks)

            case "content_block_delta":
                guard let index = event["index"]?.int, index < blocks.count,
                      let delta = event["delta"], let dtype = delta["type"]?.string else { continue }
                switch dtype {
                case "text_delta":
                    blocks[index]["text"] = .string((blocks[index]["text"]?.string ?? "") + (delta["text"]?.string ?? ""))
                case "thinking_delta":
                    blocks[index]["thinking"] = .string((blocks[index]["thinking"]?.string ?? "") + (delta["thinking"]?.string ?? ""))
                case "signature_delta":
                    blocks[index]["signature"] = delta["signature"]
                case "input_json_delta":
                    partialJSON[index, default: ""] += delta["partial_json"]?.string ?? ""
                default:
                    break
                }
                onUpdate(blocks)

            case "content_block_stop":
                if let index = event["index"]?.int, let json = partialJSON.removeValue(forKey: index),
                   index < blocks.count {
                    blocks[index]["input"] = json.isEmpty ? .object([:]) : (JSONValue.parse(json) ?? .object([:]))
                    onUpdate(blocks)
                }

            case "message_delta":
                if let reason = event["delta"]?["stop_reason"]?.string { stopReason = reason }

            case "error":
                throw ClaudeError.stream(event["error"]?["message"]?.string ?? "unknown error")

            default:
                break
            }
        }
        return ClaudeTurn(blocks: blocks.filter { $0 != .null }, stopReason: stopReason)
    }

    /// Visible answer text from a list of content blocks.
    static func visibleText(_ blocks: [JSONValue]) -> String {
        blocks.compactMap { $0["type"]?.string == "text" ? $0["text"]?.string : nil }.joined()
    }

    /// A human-readable status for in-progress server tool calls.
    static func activity(_ blocks: [JSONValue]) -> String? {
        guard let last = blocks.last, let type = last["type"]?.string else { return nil }
        switch type {
        case "server_tool_use":
            if last["name"]?.string == "web_fetch" { return "Reading the problem on DMOJ…" }
            return "Working…"
        case "thinking": return "Thinking…"
        default: return nil
        }
    }
}
