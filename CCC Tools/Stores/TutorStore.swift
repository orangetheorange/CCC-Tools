import SwiftUI

enum TutorMode: String, CaseIterable, Identifiable, Codable {
    case hint, explain, review, debug

    var id: String { rawValue }
    var label: String {
        switch self {
        case .hint: "Hint"
        case .explain: "Explain"
        case .review: "Review code"
        case .debug: "Debug"
        }
    }
    var icon: String {
        switch self {
        case .hint: "lightbulb"
        case .explain: "book"
        case .review: "checkmark.seal"
        case .debug: "ant"
        }
    }
    /// Short instruction prepended to the user's message.
    var instruction: String {
        switch self {
        case .hint: "[Mode: hint — if I might not understand the problem yet, check that first. Otherwise give the smallest useful nudge. No full solution or code unless I explicitly ask.]"
        case .explain: "[Mode: explain — teach clearly and simply, assuming nothing, with a small worked example.]"
        case .review: "[Mode: code review — check correctness, complexity vs. constraints, edge cases, and fast I/O.]"
        case .debug: "[Mode: debug — help me find why this fails. Ask for or construct a failing test case.]"
        }
    }
}

struct ChatMessage: Identifiable, Codable, Hashable {
    enum Role: String, Codable { case user, assistant }
    var id = UUID()
    var role: Role
    /// Text shown in the UI.
    var text: String
    /// Exact content blocks sent to / received from the API (replayed unchanged).
    var blocks: [JSONValue]
    var date = Date.now
    var note: String?
}

struct Conversation: Identifiable, Codable, Hashable {
    var id = UUID()
    var title: String
    var context: String?
    var messages: [ChatMessage] = []
    var updated = Date.now
    /// Claude Code session id once a turn has run through the local CLI.
    var cliSession: String?
}

@Observable
final class TutorStore {
    private(set) var conversations: [Conversation]
    var currentID: UUID?
    var mode: TutorMode = .hint
    private(set) var isStreaming = false
    private(set) var activity: String?
    var error: String?

    weak var settings: SettingsStore?
    private var task: Task<Void, Never>?

    static let systemPrompt = """
    You are a friendly, rigorous coach for the Canadian Computing Competition (CCC), Junior and Senior divisions, \
    and for competitive programming practice on DMOJ (dmoj.ca).

    How you teach:
    - Never assume the student understands the problem. If they ask about a problem, or seem stuck, first make sure \
      they know what it's asking: restate it in plain words (what the input is, what to output), define any terms, \
      and walk through the sample input step by step to show why the sample output is correct.
    - If they say they don't understand something, explain it directly and simply in a new way, with a tiny \
      concrete example. Don't answer confusion with another question.
    - Teach in order: understand the problem → brute force → check the constraints → better idea → code. \
      Don't skip ahead.
    - For the solution itself, prefer the Socratic approach: lead them to the idea. Respect the mode tag at the start of each message.
    - Always reason about constraints first: estimate the allowed time complexity from N (about 10^8 simple operations per second).
    - Name the algorithm or technique explicitly (e.g. "BFS on a grid", "prefix sums", "Dijkstra", "DP over intervals") \
      so the student can look it up in their algorithm library.
    - When reviewing code, point out bugs, edge cases (N=1, maximum N, overflow past 2^31, empty input), and slow I/O \
      (ios::sync_with_stdio(false) and cin.tie(nullptr)).
    - The student writes C++ only (C++17/20). All code you show must be C++.
    - The student targets the CCC Senior contest: full marks on S1–S3 and partial marks (subtasks) on S4. \
      For S4, help them find the subtask-level approach first.
    - Use Markdown. Put code in fenced code blocks with a language tag. Keep answers focused; no long preambles.
    - When the problem statement is included in the context, rely on it rather than memory.
    """

    init() {
        conversations = DiskStore.load([Conversation].self, from: "conversations.json") ?? []
        currentID = conversations.first?.id
    }

    var current: Conversation? {
        get { conversations.first { $0.id == currentID } }
    }

    func newConversation(title: String = "New chat", context: String? = nil) {
        let convo = Conversation(title: title, context: context)
        withAnimation(.snappy) {
            conversations.insert(convo, at: 0)
            currentID = convo.id
        }
        save()
    }

    func delete(_ id: UUID) {
        if id == currentID { stop() }
        withAnimation(.snappy) {
            conversations.removeAll { $0.id == id }
            if currentID == id { currentID = conversations.first?.id }
        }
        save()
    }

    func select(_ id: UUID) {
        withAnimation(.snappy) { currentID = id }
    }

    func stop() {
        task?.cancel()
        task = nil
        isStreaming = false
        activity = nil
    }

    func send(_ text: String) {
        let trimmed = text.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !trimmed.isEmpty, !isStreaming, let settings else { return }
        if currentID == nil { newConversation() }
        guard let idx = index(of: currentID) else { return }

        let language = settings.tutorLanguage
        var apiText = "\(mode.instruction)\(language.turnTag)\n\n\(trimmed)"
        if conversations[idx].messages.isEmpty, let ctx = conversations[idx].context {
            apiText = "Context:\n\(ctx)\n\n" + apiText
        }
        let userMsg = ChatMessage(role: .user, text: trimmed, blocks: [["type": "text", "text": .string(apiText)]])
        let assistant = ChatMessage(role: .assistant, text: "", blocks: [])

        withAnimation(.snappy) {
            conversations[idx].messages.append(userMsg)
            conversations[idx].messages.append(assistant)
            if conversations[idx].title == "New chat" {
                conversations[idx].title = String(trimmed.prefix(48))
            }
            conversations[idx].updated = .now
        }

        #if os(macOS)
        if settings.tutorBackend == .claudeCode {
            sendViaClaudeCode(convoIndex: idx, prompt: apiText, assistantID: assistant.id, settings: settings)
            return
        }
        #endif

        // History for the API: every finished message, replayed with its original blocks.
        let history: [JSONValue] = conversations[idx].messages.dropLast().compactMap { m in
            guard !m.blocks.isEmpty else { return nil }
            return ["role": .string(m.role.rawValue), "content": .array(m.blocks)]
        }

        let convoID = conversations[idx].id
        let assistantID = assistant.id
        let client = ClaudeClient(apiKey: settings.claudeKey, model: settings.model, effort: settings.effort)
        let system = Self.systemPrompt + "\n\n" + language.promptRule
        isStreaming = true
        activity = "Thinking…"
        error = nil

        task = Task { [weak self] in
            do {
                let turn = try await client.streamTurn(system: system, messages: history) { blocks in
                    self?.update(convoID, assistantID) { msg in
                        msg.text = ClaudeClient.visibleText(blocks)
                    }
                    self?.activity = msg_activity(blocks)
                }
                self?.update(convoID, assistantID) { msg in
                    msg.blocks = turn.blocks
                    msg.text = ClaudeClient.visibleText(turn.blocks)
                    if turn.stopReason == "refusal" {
                        msg.note = "The model declined to answer this one. Try rephrasing your question."
                    } else if turn.stopReason == "max_tokens" {
                        msg.note = "Answer was cut off (length limit)."
                    }
                }
            } catch is CancellationError {
                self?.finishCancelled(convoID, assistantID)
            } catch let urlError as URLError where urlError.code == .cancelled {
                self?.finishCancelled(convoID, assistantID)
            } catch {
                self?.error = error.localizedDescription
                self?.removeIfEmpty(convoID, assistantID)
            }
            self?.isStreaming = false
            self?.activity = nil
            self?.save()
        }

        func msg_activity(_ blocks: [JSONValue]) -> String? {
            if ClaudeClient.visibleText(blocks).isEmpty || blocks.last?["type"]?.string != "text" {
                return ClaudeClient.activity(blocks) ?? (ClaudeClient.visibleText(blocks).isEmpty ? "Thinking…" : nil)
            }
            return nil
        }
    }

    #if os(macOS)
    /// Runs the turn through the Claude Code CLI installed on this Mac (uses the user's Claude login).
    private func sendViaClaudeCode(convoIndex idx: Int, prompt: String, assistantID: UUID, settings: SettingsStore) {
        let convoID = conversations[idx].id
        let existing = conversations[idx].cliSession
        let transcript = conversations[idx].messages.dropLast(2).map { m in
            "\(m.role == .user ? "Student" : "Tutor"): \(m.text)"
        }.joined(separator: "\n\n")
        let binary = settings.claudeCodeBinary
        let model = settings.model.rawValue
        let effort = settings.effort.rawValue
        let system = Self.systemPrompt + "\n\n" + settings.tutorLanguage.promptRule
        isStreaming = true
        activity = "Thinking…"
        error = nil

        task = Task { [weak self] in
            func attempt(session: String, resume: Bool, prompt: String) async throws -> String {
                try await ClaudeCode.run(prompt: prompt, system: system, sessionID: session, resume: resume,
                                         model: model, effort: effort, binary: binary) { text in
                    self?.update(convoID, assistantID) { $0.text = text }
                    self?.activity = nil
                }
            }
            do {
                var session = existing ?? UUID().uuidString.lowercased()
                let final: String
                do {
                    final = try await attempt(session: session, resume: existing != nil, prompt: prompt)
                } catch let e as ClaudeCode.RunError where existing != nil {
                    // The saved session is gone: start a new one carrying the conversation so far.
                    _ = e
                    session = UUID().uuidString.lowercased()
                    let carried = transcript.isEmpty ? prompt : "Earlier in this conversation:\n\(transcript)\n\n\(prompt)"
                    final = try await attempt(session: session, resume: false, prompt: carried)
                }
                self?.update(convoID, assistantID) { msg in
                    if !final.isEmpty { msg.text = final }
                    msg.blocks = [["type": "text", "text": .string(msg.text)]]
                }
                if let ci = self?.index(of: convoID) { self?.conversations[ci].cliSession = session }
            } catch is CancellationError {
                self?.finishCancelled(convoID, assistantID)
            } catch {
                self?.error = error.localizedDescription
                self?.removeIfEmpty(convoID, assistantID)
            }
            self?.isStreaming = false
            self?.activity = nil
            self?.save()
        }
    }
    #endif

    private func finishCancelled(_ convo: UUID, _ msg: UUID) {
        // A partial turn can't be replayed safely; keep the text for reading but don't send it again.
        update(convo, msg) { m in
            m.blocks = []
            m.note = "Stopped."
        }
    }

    private func removeIfEmpty(_ convo: UUID, _ msg: UUID) {
        guard let ci = index(of: convo) else { return }
        withAnimation(.snappy) {
            conversations[ci].messages.removeAll { $0.id == msg && $0.text.isEmpty }
        }
    }

    private func update(_ convo: UUID, _ msg: UUID, _ change: (inout ChatMessage) -> Void) {
        guard let ci = index(of: convo),
              let mi = conversations[ci].messages.firstIndex(where: { $0.id == msg }) else { return }
        change(&conversations[ci].messages[mi])
    }

    private func index(of id: UUID?) -> Int? { conversations.firstIndex { $0.id == id } }

    private func save() { DiskStore.save(conversations, to: "conversations.json") }
}
