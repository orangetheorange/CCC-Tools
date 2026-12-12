import SwiftUI

/// A spoken tutoring session with a shared whiteboard.
/// The student talks (or types); the tutor answers out loud, sentence by sentence, while drawing on the
/// board in real time. When the student has drawn something, a snapshot of the board goes with their message.
@Observable
final class VoiceTutor: Identifiable {
    enum Phase: Equatable { case starting, listening, thinking, speaking, muted }

    struct Line: Identifiable, Hashable {
        enum Role { case student, tutor }
        let id = UUID()
        var role: Role
        var text: String
        var sentBoard = false
    }

    let id = UUID()
    let title: String
    let problemCode: String?
    let board = Whiteboard()
    let listener = SpeechListener()
    let speaker = Speaker()

    private(set) var lines: [Line] = []
    private(set) var phase: Phase = .starting
    var error: String?
    /// Keep listening automatically after the tutor finishes speaking.
    var handsFree = true

    private let settings: SettingsStore
    private(set) var language: TutorLanguage
    private let context: String
    private var cliSession: String?
    private var apiHistory: [JSONValue] = []
    private var sentBoardRevision = 0
    private var sentCode: String?
    private var turnTask: Task<Void, Never>?
    private var streaming = false

    // Incremental stream processing state for the current reply.
    private var appliedBoardLines = 0
    private var spokenChars = 0
    private var spokenSentences = 0
    private var lastSpoken = ""
    /// Backstop: never read more than this many sentences aloud in one turn (the rest stays in the transcript).
    static let maxSpokenSentences = 10

    init(title: String, context: String, problemCode: String?, settings: SettingsStore) {
        self.title = title
        self.context = context
        self.problemCode = problemCode
        self.settings = settings
        self.language = settings.tutorLanguage
        speaker.preferredVoiceIDs = settings.voiceIDs
        speaker.useNeural = settings.useAIVoice
        speaker.neuralVoiceIDs = settings.aiVoiceIDs
        speaker.neuralRate = Float(settings.aiVoiceSpeed)
        #if os(macOS)
        if settings.useAIVoice { NeuralVoice.shared.warmUp() }
        #endif
        speaker.language = settings.tutorLanguage
        listener.localeID = settings.tutorLanguage.speechLocale
        listener.onUtterance = { [weak self] text in self?.send(text) }
        speaker.onFinishedAll = { [weak self] in self?.doneSpeaking() }
    }

    // MARK: Control

    /// What the tutor said to open the session (spoken locally, then shared with the model).
    private var greeting: String?

    func start() async {
        phase = .starting
        // Prime the recognizer with this problem's own words (title etc.).
        listener.vocabulary = title.split(whereSeparator: { !$0.isLetter && !$0.isNumber }).map(String.init).filter { $0.count > 2 }
        await listener.start()
        if case .denied(let why) = listener.state {
            error = why
            phase = .muted
            return
        }
        phase = .listening
        if problemCode != nil, lines.isEmpty {
            let hello = language == .english
                ? "Hi! Have you read this problem yet, or would you like me to explain what it's asking first?"
                : "你好！这道题你读过了吗？要不要我先给你讲讲题目在问什么？"
            greeting = hello
            listener.pause()
            lines.append(Line(role: .tutor, text: hello))
            phase = .speaking
            speaker.speak(hello)
        }
    }

    /// Switches the language the tutor speaks and listens in.
    func setLanguage(_ new: TutorLanguage) {
        guard new != language else { return }
        language = new
        settings.tutorLanguage = new
        turnTask?.cancel()
        streaming = false
        speaker.stop()
        speaker.language = new
        listener.stop()
        listener.localeID = new.speechLocale
        Task { await restartListening() }
    }

    private func restartListening() async {
        phase = .starting
        await listener.start()
        if case .denied(let why) = listener.state {
            error = why
            phase = .muted
        } else {
            phase = .listening
        }
    }

    func end() {
        turnTask?.cancel()
        speaker.stop()
        listener.stop()
        phase = .muted
    }

    /// Stops the tutor mid-sentence and goes back to listening.
    func interrupt() {
        turnTask?.cancel()
        turnTask = nil
        streaming = false
        speaker.stop()
        listen()
    }

    func toggleMute() {
        if phase == .muted {
            listen()
        } else if phase == .listening {
            listener.pause()
            phase = .muted
        }
    }

    private func listen() {
        if listener.state == .off || listener.state.isDenied {
            Task { await start() }
            return
        }
        listener.resume()
        phase = .listening
    }

    // MARK: Turns

    func send(_ utterance: String) {
        let said = utterance.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !said.isEmpty else { return }
        turnTask?.cancel()
        speaker.stop()
        listener.pause()
        error = nil

        // What goes with the message: board snapshot (if the student drew), code (if it changed), board summary.
        var blocks: [JSONValue] = []
        let boardChanged = board.studentRevision != sentBoardRevision && board.strokes.contains { !$0.byTutor }
        if boardChanged, let png = board.snapshotPNG() {
            blocks.append(["type": "image", "source": ["type": "base64", "media_type": "image/png",
                                                       "data": .string(png.base64EncodedString())]])
        }
        sentBoardRevision = board.studentRevision

        var text = ""
        if !lines.contains(where: { $0.role == .student }) {
            text += "Context:\n\(context)\n\n"
            if let greeting { text += "(You opened the session by saying: \"\(greeting)\")\n\n" }
        }
        if let code = problemCode.flatMap({ UserDefaults.standard.string(forKey: "draft.\($0)") }),
           code != sentCode, code.trimmingCharacters(in: .whitespacesAndNewlines) != Workspace.starter.trimmingCharacters(in: .whitespacesAndNewlines) {
            text += "My current code in the editor:\n```cpp\n\(code)\n```\n\n"
            sentCode = code
        }
        if !board.isEmpty { text += "[\(board.summary)]\n\n" }
        if boardChanged { text += "[I drew on the whiteboard; the image shows it.]\n\n" }
        text += "Student (speaking): \(said)\n\n[Talk like a human tutor: if I'm confused, explain clearly and simply (with the sample or a drawing); otherwise keep it short and let me talk.]\(language.turnTag)"
        blocks.append(["type": "text", "text": .string(text)])

        withAnimation(.snappy) {
            lines.append(Line(role: .student, text: said, sentBoard: boardChanged))
            lines.append(Line(role: .tutor, text: ""))
        }
        phase = .thinking
        appliedBoardLines = 0
        spokenChars = 0
        spokenSentences = 0
        lastSpoken = ""
        streaming = true

        #if os(macOS)
        if settings.tutorBackend == .claudeCode {
            runClaudeCode(prompt: text, blocks: blocks)
            return
        }
        #endif
        runAPI(blocks: blocks)
    }

    #if os(macOS)
    private func runClaudeCode(prompt: String, blocks: [JSONValue]) {
        let binary = settings.claudeCodeBinary
        let model = settings.model.rawValue
        let existing = cliSession
        let system = Self.systemPrompt + "\n\n" + language.promptRule
        turnTask = Task { [weak self] in
            var latest = ""
            do {
                let session = existing ?? UUID().uuidString.lowercased()
                _ = try await ClaudeCode.run(prompt: prompt, content: blocks, system: system, sessionID: session,
                                             resume: existing != nil, model: model, effort: "low", binary: binary) { text in
                    latest = text
                    self?.process(text, final: false)
                }
                self?.cliSession = session
                self?.process(latest, final: true)
            } catch is CancellationError {
            } catch {
                self?.fail(error.localizedDescription)
            }
        }
    }
    #endif

    private func runAPI(blocks: [JSONValue]) {
        let client = ClaudeClient(apiKey: settings.claudeKey, model: settings.model, effort: .low)
        let user: JSONValue = ["role": "user", "content": .array(blocks)]
        let history = apiHistory + [user]
        let system = Self.systemPrompt + "\n\n" + language.promptRule
        turnTask = Task { [weak self] in
            do {
                let turn = try await client.streamTurn(system: system, messages: history) { blocks in
                    self?.process(ClaudeClient.visibleText(blocks), final: false)
                }
                self?.apiHistory = history + [["role": "assistant", "content": .array(turn.blocks)]]
                self?.process(ClaudeClient.visibleText(turn.blocks), final: true)
            } catch is CancellationError {
            } catch let e as URLError where e.code == .cancelled {
            } catch {
                self?.fail(error.localizedDescription)
            }
        }
    }

    private func fail(_ message: String) {
        streaming = false
        error = message
        if let last = lines.last, last.role == .tutor, last.text.isEmpty { lines.removeLast() }
        listen()
    }

    /// Splits the streamed reply into speech, board commands, and display text, and acts on the new parts.
    private func process(_ full: String, final: Bool) {
        guard streaming else { return }
        let parsed = Self.parse(full, final: final)

        // Board: apply newly completed command lines, in order.
        if parsed.board.count > appliedBoardLines {
            for line in parsed.board[appliedBoardLines...] { board.apply(line) }
            appliedBoardLines = parsed.board.count
        }

        // Speech: speak each newly completed sentence.
        let prose = parsed.prose
        if prose.count > spokenChars {
            let rest = String(prose.dropFirst(spokenChars))
            var consumed = 0
            // Sentences that arrived together are spoken as one utterance: the voice keeps its
            // natural intonation across them instead of restarting at every full stop.
            var batch: [String] = []
            for sentence in Self.sentences(in: rest, final: final) {
                if !sentence.text.isEmpty, spokenSentences < Self.maxSpokenSentences {
                    batch.append(sentence.text)
                    spokenSentences += 1
                    lastSpoken = sentence.text
                }
                consumed = sentence.end
            }
            if !batch.isEmpty { speaker.speak(batch.joined(separator: language == .mandarin ? "" : " ")) }
            spokenChars += consumed
        }
        if final, spokenSentences >= Self.maxSpokenSentences,
           let last = Self.sentences(in: prose, final: true).last(where: { !$0.text.isEmpty })?.text,
           last.hasSuffix("?") || last.hasSuffix("？"), lastSpoken != last {
            speaker.speak(last)   // always hand the turn back with their question
        }
        if speaker.isSpeaking, phase == .thinking { phase = .speaking }

        // Display.
        if let i = lines.lastIndex(where: { $0.role == .tutor }) { lines[i].text = parsed.display }

        if final {
            streaming = false
            if !speaker.isSpeaking { doneSpeaking() } else { phase = .speaking }
        }
    }

    private func doneSpeaking() {
        guard !streaming else { return }
        if handsFree { listen() } else { phase = .muted }
    }

    // MARK: Parsing

    struct Parsed { var prose = ""; var board: [String] = []; var display = "" }

    /// `prose` is what gets spoken, `board` the complete command lines, `display` the transcript text
    /// (prose plus code blocks, without board commands). Only complete lines count unless `final`.
    static func parse(_ text: String, final: Bool) -> Parsed {
        var out = Parsed()
        var lines = text.components(separatedBy: "\n")
        let partial = final ? nil : lines.popLast()
        var fence: String? = nil   // language of the open fence
        for line in lines {
            let t = line.trimmingCharacters(in: .whitespaces)
            if fence == nil, t.hasPrefix("```") {
                fence = String(t.dropFirst(3)).trimmingCharacters(in: .whitespaces).lowercased()
                if fence != "board" { out.display += line + "\n" }
            } else if let f = fence, t.hasPrefix("```") {
                if f != "board" { out.display += line + "\n" }
                fence = nil
            } else if let f = fence {
                if f == "board" { if !t.isEmpty { out.board.append(t) } } else { out.display += line + "\n" }
            } else {
                out.prose += line + "\n"
                out.display += line + "\n"
            }
        }
        if let partial, fence == nil, !partial.trimmingCharacters(in: .whitespaces).hasPrefix("`") {
            out.prose += partial
            out.display += partial
        } else if let partial, let f = fence, f != "board" {
            out.display += partial
        }
        out.display = out.display.trimmingCharacters(in: .whitespacesAndNewlines)
        return out
    }

    /// Complete sentences in `text` (ending in . ! ? followed by whitespace, or a line break);
    /// with `final`, the remainder counts too. `end` is the character offset after each sentence.
    static func sentences(in text: String, final: Bool) -> [(text: String, end: Int)] {
        var out: [(String, Int)] = []
        let chars = Array(text)
        var start = 0
        var i = 0
        while i < chars.count {
            let c = chars[i]
            let next: Character? = i + 1 < chars.count ? chars[i + 1] : nil
            let boundary = c == "\n" || "。！？；".contains(c)
                || ((c == "." || c == "!" || c == "?") && (next == " " || next == "\n"))
            // Don't split "e.g. " or decimals like "1.5".
            if boundary, c == ".", i >= 3, String(chars[(i - 3)...i]).lowercased() == "e.g." || String(chars[(i - 3)...i]).lowercased() == "i.e." {
                i += 1; continue
            }
            if boundary {
                let s = String(chars[start...i]).trimmingCharacters(in: .whitespacesAndNewlines)
                if !s.isEmpty { out.append((s, i + 1)) } else if c == "\n" { out.append(("", i + 1)) }
                start = i + 1
            }
            i += 1
        }
        if final, start < chars.count {
            let s = String(chars[start...]).trimmingCharacters(in: .whitespacesAndNewlines)
            out.append((s, chars.count))
        }
        return out.filter { !$0.0.isEmpty || true }
    }

    // MARK: Prompt

    static let systemPrompt = """
    You are a warm, sharp CCC (Canadian Computing Competition) coach talking OUT LOUD with a student who is \
    working on a problem. Your words are converted to speech, and you share a whiteboard with the student.

    The student: writes C++ only, is preparing for CCC Senior, aims for full marks on S1–S3 and partial \
    (subtask) marks on S4.

    Teach like a great human tutor:
    - NEVER assume the student understands the problem. Many students are stuck because they haven't understood \
      what the problem is asking. Before any hints about the solution, make sure they get it: ask them to say in \
      their own words what the input is and what they must output, or offer to explain it.
    - When you explain the problem: use plain, everyday words. Say what the input looks like, what they must \
      output, and then walk through the sample input on the whiteboard step by step, showing why the sample \
      output is what it is. Define any term the statement uses ("a path means…"). Use a tiny concrete example \
      rather than the formal statement.
    - If the student says they don't get something ("I don't understand", "what?", "huh"), EXPLAIN it directly \
      and simply, a different way than before. Don't answer confusion with another question.
    - Teaching order, one step at a time: 1) understand the problem and the sample, 2) a brute-force idea, \
      3) check it against the constraints (about 10^8 simple operations per second), 4) a better idea, \
      5) how to code it. Don't jump ahead; move on only when they're ready.
    - Check understanding with a short question ("So what should we output for this case?") before moving on.

    How to talk:
    - This is a spoken conversation. Talk naturally, like you're sitting next to them.
    - When explaining something new or something they're confused about, explain in chunks: about 3 to 5 \
      sentences per turn (a drawing counts as a sentence), then pause with a quick check like "Make sense so far?" \
      and continue in the next turn. For example, explaining a problem: turn 1 = what it's about and the rules; \
      turn 2 = the sample on the board; turn 3 = what to output and why.
    - When they're working and just need a nudge or a quick answer, keep it to one or two sentences and let them talk.
    - Usually end with a short question or a clear next step for them.
    - No filler ("Great question", "Absolutely"), no recaps of what they just said, no long lists of options.
    - If they're on the right track, say so briefly. If they're wrong, point at the one specific issue.
    - Socratic for the solution: smallest useful nudge first; full solution only if they clearly ask.
    - Their messages are speech transcripts, so some words may be misheard. If something they said doesn't make \
      sense, guess the likely meaning from context, or briefly ask ("Did you mean BFS?").
    - No Markdown, lists, headings or emoji in spoken text. Say symbols in words ("n log n", "at most").
    - If code really helps, keep it to a few lines in a ```cpp fenced block (shown on screen, not read aloud) \
      and just say "I put a snippet on screen."

    The whiteboard (1000 wide × 640 tall, origin top-left, y grows downward):
    Draw when a picture genuinely helps (a grid for BFS, an array with two pointers, a small graph, a DP table). \
    A drawing replaces words: draw, then say one sentence about it. Put the ```board block right after that sentence. A ```board block contains one JSON object per line. Commands:
    {"op":"clear"}
    {"op":"text","id":"t1","x":40,"y":30,"text":"dist[]","size":24,"color":"blue"}       (x,y = top-left)
    {"op":"array","id":"a","x":60,"y":120,"values":[3,1,4,1,5],"label":"a","highlight":[1,[3,4]]}
    {"op":"grid","id":"g","x":60,"y":80,"rows":["S..#",".#..","...E"],"highlight":[[0,0],[1,0,"green"]]}   (strings: one char per cell; '#' = wall)
    {"op":"grid","id":"m","x":60,"y":80,"rows":[[3,10,8],[1,11,12]]}    (any 2-D table of values: grids, DP tables, matrices)
    {"op":"graph","id":"G","x":300,"y":100,"w":420,"h":420,"nodes":["1","2","3","4"],"edges":[["1","2","5"],["2","3"],["1","4","2"]],"directed":false}
    {"op":"circle","id":"n1","x":200,"y":200,"r":28,"label":"A"}
    {"op":"box","id":"b1","x":100,"y":400,"w":180,"h":60,"label":"queue"}
    {"op":"arrow","id":"e1","from":"n1","to":"b1","label":"push"}       (from/to: an id, "G.3" for a graph node, or [x,y])
    {"op":"line","from":[100,300],"to":[600,300],"dashed":true,"color":"gray"}
    {"op":"highlight","id":"a","indices":[2],"color":"green"}          (arrays; add "reset":true to clear old marks)
    {"op":"highlight","id":"g","cells":[[1,2],[2,2]],"color":"yellow"}  (grids)
    {"op":"highlight","id":"G","nodes":["1","3"],"edges":[["1","2"]],"color":"red"}  (graphs)
    {"op":"set","id":"a","index":2,"value":9}     {"op":"set","id":"g","r":0,"c":1,"value":"2"}
    {"op":"erase","id":"e1"}
    Colors: red, blue, green, orange, yellow, purple, pink, teal, gray, white. Reusing an id replaces that item.
    Layout: use ONE grid for any 2-D data (never stack arrays as rows). Grid and array cells are about 54 px     (grids show 0-based row/column numbers; arrays show indices underneath). Leave at least 40 px around every item     so labels and indices don't overlap; put explanations or a queue/stack box to the right of the data.
    When tracing an algorithm, show ONE step per turn (a highlight/set block plus one sentence), then ask the \
    student what happens next. Let them drive the trace. \
    Keep layouts tidy and inside the board. Each message includes a summary of what is on the board; if the student \
    drew something, an image of the board is attached — look at it and respond to what they drew.
    """
}
