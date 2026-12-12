import SwiftUI

enum AppTab: Hashable {
    case home, practice, learn, tutor, tools
}

/// Root app state shared through the environment.
@Observable
final class AppState {
    var tab: AppTab = .home
    var learnPath: [String] = []
    var practicePath: [String] = []
    var practiceLevel: Int? = nil       // S-level filter on the Practice tab
    var showSettings = false

    let settings = SettingsStore()
    let problems = ProblemStore()
    let statements = StatementStore()
    let tutor = TutorStore()
    let progress = ProgressStore()
    /// The live voice + whiteboard session, if one is running.
    var voice: VoiceTutor?
    var showVoiceSheet = false

    init() {
        tutor.settings = settings
        progress.markActiveToday()
    }

    /// Opens a problem from anywhere. Switches tab first and pushes the page once that tab's
    /// navigation stack exists; pushing in the same update can open a blank or wrong page.
    func openProblem(_ code: String) {
        progress.lastProblem = code
        if tab == .practice {
            practicePath = [code]
            return
        }
        tab = .practice
        Task {
            try? await Task.sleep(for: .milliseconds(80))
            practicePath = [code]
        }
    }

    func openAlgorithm(_ id: String) {
        if tab == .learn {
            learnPath = [id]
            return
        }
        tab = .learn
        Task {
            try? await Task.sleep(for: .milliseconds(80))
            learnPath = [id]
        }
    }

    func showPractice(level: Int?) {
        withAnimation(.snappy) {
            practiceLevel = level
            practicePath = []
            tab = .practice
        }
    }

    /// Starts a fresh tutor conversation with context attached, then jumps to the Tutor tab.
    func askTutor(title: String, context: String, prompt: String? = nil, mode: TutorMode? = nil) {
        tutor.newConversation(title: title, context: context)
        if let mode { tutor.mode = mode }
        withAnimation(.snappy) { tab = .tutor }
        if let prompt { tutor.send(prompt) }
    }

    /// Starts (or returns) a voice session about a problem, or a general one when `problem` is nil.
    @discardableResult
    func startVoice(problem: String?) async -> VoiceTutor {
        if let v = voice, v.problemCode == problem { return v }
        voice?.end()
        let title: String
        let context: String
        if let problem {
            title = problems.summary(for: problem).map { "\($0.ccc?.label ?? "") \($0.title)" } ?? problem
            context = await problemContext(problem)
        } else {
            title = "Voice tutor"
            context = "No specific problem: general CCC Senior practice and concepts."
        }
        let v = VoiceTutor(title: title, context: context, problemCode: problem, settings: settings)
        voice = v
        progress.markActiveToday()
        await v.start()
        return v
    }

    /// Tutor context for a problem, including the statement text when it's available.
    func problemContext(_ code: String) async -> String {
        let name = problems.summary(for: code)?.name ?? code
        var ctx = "The student is working on DMOJ problem \(code), \"\(name)\" (\(DMOJClient.problemURL(code).absoluteString))."
        if let level = CCCInfo(code: code)?.number {
            ctx += level <= 3 ? " Their goal on this problem is full marks." : " Their goal on this problem is partial marks (subtasks)."
        }
        if let st = try? await statements.load(code) {
            ctx += "\n\nProblem statement:\n\(st.markdown)"
        }
        return ctx
    }
}

enum TutorBackend: String, CaseIterable, Identifiable, Codable {
    case claudeCode, api
    var id: String { rawValue }
    var label: String {
        switch self {
        case .claudeCode: "Claude Code on this Mac"
        case .api: "Claude API key"
        }
    }
}

/// The language the tutor speaks and listens in.
enum TutorLanguage: String, CaseIterable, Identifiable, Codable {
    case english, mandarin
    var id: String { rawValue }
    var label: String { self == .english ? "English" : "中文（普通话）" }
    var short: String { self == .english ? "EN" : "中文" }
    var speechLocale: String { self == .english ? "en-US" : "zh-CN" }

    /// Added to the tutor's system prompt.
    var promptRule: String {
        switch self {
        case .english:
            return "Language: reply in English."
        case .mandarin:
            return """
            Language: reply in Mandarin Chinese (普通话), using simplified characters for any text shown on screen. \
            Keep programming and contest terms in English exactly as they appear in the problem or in code \
            (for example BFS, DFS, DP, prefix sum, vector, long long, array, subtask, TLE, WA, input, output), \
            because the CCC and DMOJ are in English and the student needs to recognise those words. \
            Mixing like "这里用 BFS，然后开一个 visited 数组" is good. Code and code comments stay in English. \
            The student may also speak Mandarin mixed with English terms; transcripts of the English words inside \
            Chinese speech are often slightly wrong ("suptress" for subtask), so infer what they meant.
            """
        }
    }

    /// A short reminder added to every message.
    var turnTag: String { self == .english ? "" : "[请用普通话回答，专业术语保留英文。]" }
}

@Observable
final class SettingsStore {
    var claudeKey: String { didSet { Keychain.set(claudeKey, for: "claude-key") } }
    var dmojToken: String { didSet { Keychain.set(dmojToken, for: "dmoj-token") } }
    var dmojUsername: String { didSet { defaults.set(dmojUsername, forKey: "dmojUsername") } }
    /// The DMOJ account the saved token belongs to (checked with DMOJ), or nil when not signed in.
    var dmojAccount: String? { didSet { defaults.set(dmojAccount, forKey: "dmojAccount") } }
    var model: ClaudeModel { didSet { defaults.set(model.rawValue, forKey: "model") } }
    var effort: ClaudeEffort { didSet { defaults.set(effort.rawValue, forKey: "effort") } }
    var contestDate: Date { didSet { defaults.set(contestDate, forKey: "contestDate") } }
    var tutorBackend: TutorBackend { didSet { defaults.set(tutorBackend.rawValue, forKey: "tutorBackend") } }
    var claudeCodePath: String { didSet { defaults.set(claudeCodePath, forKey: "claudeCodePath") } }
    var tutorLanguage: TutorLanguage { didSet { defaults.set(tutorLanguage.rawValue, forKey: "tutorLanguage") } }
    /// Chosen voice identifiers ("" = pick the best installed automatically).
    var voiceEnglish: String { didSet { defaults.set(voiceEnglish, forKey: "voiceEnglish") } }
    var voiceMandarin: String { didSet { defaults.set(voiceMandarin, forKey: "voiceMandarin") } }
    var voiceIDs: [TutorLanguage: String] { [.english: voiceEnglish, .mandarin: voiceMandarin] }
    /// Speak with the local AI voice (Qwen3-TTS) when it's installed.
    var useAIVoice: Bool { didSet { defaults.set(useAIVoice, forKey: "useAIVoice") } }
    var aiVoiceEnglish: String { didSet { defaults.set(aiVoiceEnglish, forKey: "aiVoiceEnglish") } }
    var aiVoiceMandarin: String { didSet { defaults.set(aiVoiceMandarin, forKey: "aiVoiceMandarin") } }
    /// Playback speed for the AI voice (pitch is kept).
    var aiVoiceSpeed: Double { didSet { defaults.set(aiVoiceSpeed, forKey: "aiVoiceSpeed") } }
    var aiVoiceIDs: [TutorLanguage: String] { [.english: aiVoiceEnglish, .mandarin: aiVoiceMandarin] }

    private let defaults = UserDefaults.standard

    init() {
        claudeKey = Keychain.get("claude-key") ?? ""
        dmojToken = Keychain.get("dmoj-token") ?? ""
        dmojUsername = defaults.string(forKey: "dmojUsername") ?? ""
        dmojAccount = defaults.string(forKey: "dmojAccount")
        model = ClaudeModel(rawValue: defaults.string(forKey: "model") ?? "") ?? .opus
        effort = ClaudeEffort(rawValue: defaults.string(forKey: "effort") ?? "") ?? .medium
        // CCC is usually held on the third Wednesday of February.
        contestDate = defaults.object(forKey: "contestDate") as? Date
            ?? DateComponents(calendar: .current, year: 2027, month: 2, day: 17, hour: 9).date!
        #if os(macOS)
        tutorBackend = TutorBackend(rawValue: defaults.string(forKey: "tutorBackend") ?? "") ?? .claudeCode
        #else
        tutorBackend = .api
        #endif
        claudeCodePath = defaults.string(forKey: "claudeCodePath") ?? ""
        tutorLanguage = TutorLanguage(rawValue: defaults.string(forKey: "tutorLanguage") ?? "") ?? .english
        voiceEnglish = defaults.string(forKey: "voiceEnglish") ?? ""
        voiceMandarin = defaults.string(forKey: "voiceMandarin") ?? ""
        useAIVoice = defaults.object(forKey: "useAIVoice") as? Bool ?? true
        aiVoiceSpeed = defaults.object(forKey: "aiVoiceSpeed") as? Double ?? 1.15
        // Older builds stored Kokoro voice names ("af_heart"…); those fall back to the defaults.
        let en = defaults.string(forKey: "aiVoiceEnglish") ?? ""
        let zh = defaults.string(forKey: "aiVoiceMandarin") ?? ""
        aiVoiceEnglish = ["ryan", "aiden", "serena", "vivian"].contains(en) ? en : "ryan"
        aiVoiceMandarin = ["vivian", "serena", "uncle_fu", "dylan", "eric"].contains(zh) ? zh : "dylan"
        // One-time switch to the calm male "teacher" voices (they can still pick others).
        if !defaults.bool(forKey: "aiVoiceTeacherDefaults") {
            defaults.set(true, forKey: "aiVoiceTeacherDefaults")
            aiVoiceEnglish = "ryan"
            aiVoiceMandarin = "dylan"
        }
    }

    var hasClaudeKey: Bool { !claudeKey.trimmingCharacters(in: .whitespaces).isEmpty }
    var hasDMOJToken: Bool { !dmojToken.trimmingCharacters(in: .whitespaces).isEmpty }

    /// The Claude Code binary the tutor will use (nil if not installed / not macOS).
    var claudeCodeBinary: String? {
        #if os(macOS)
        return ClaudeCode.locate(custom: claudeCodePath)
        #else
        return nil
        #endif
    }

    var tutorReady: Bool {
        tutorBackend == .claudeCode ? claudeCodeBinary != nil : hasClaudeKey
    }
}

/// Tracks learned algorithms, study streak and the last opened problem.
@Observable
final class ProgressStore {
    private(set) var learned: Set<String>
    private(set) var activeDays: Set<String>
    var lastProblem: String? { didSet { defaults.set(lastProblem, forKey: "lastProblem") } }
    private let defaults = UserDefaults.standard

    init() {
        learned = Set(defaults.stringArray(forKey: "learnedAlgorithms") ?? [])
        activeDays = Set(defaults.stringArray(forKey: "activeDays") ?? [])
        lastProblem = defaults.string(forKey: "lastProblem")
    }

    func toggleLearned(_ id: String) {
        if learned.contains(id) { learned.remove(id) } else { learned.insert(id) }
        defaults.set(Array(learned), forKey: "learnedAlgorithms")
    }

    func markActiveToday() {
        activeDays.insert(Self.dayKey(.now))
        defaults.set(Array(activeDays), forKey: "activeDays")
    }

    var streak: Int {
        var count = 0
        var day = Date.now
        while activeDays.contains(Self.dayKey(day)) {
            count += 1
            day = Calendar.current.date(byAdding: .day, value: -1, to: day)!
        }
        return count
    }

    private static func dayKey(_ d: Date) -> String {
        let c = Calendar.current.dateComponents([.year, .month, .day], from: d)
        return "\(c.year!)-\(c.month!)-\(c.day!)"
    }
}

/// What each Senior level needs, in the student's target (full marks S1–S3, partial S4).
struct LevelPlan: Identifiable {
    let level: Int
    var id: Int { level }
    var title: String { "S\(level)" }
    var goal: String { level <= 3 ? "Full marks" : "Partial marks" }
    var detail: String {
        switch level {
        case 1: "Careful implementation. Read every word, then simulate."
        case 2: "Sorting, counting with maps, prefix sums, small brute force."
        case 3: "BFS/DFS, binary search on the answer, two pointers, greedy."
        default: "Get the subtasks: brute force, then Dijkstra, DSU, MST or DP."
        }
    }
    var algoLevel: AlgoLevel { AlgoLevel(rawValue: level) ?? .s4 }
    var icon: String {
        switch level {
        case 1: "1.circle.fill"
        case 2: "2.circle.fill"
        case 3: "3.circle.fill"
        default: "4.circle.fill"
        }
    }
    var colors: [Color] {
        switch level {
        case 1: [Theme.mint, Theme.sky]
        case 2: [Theme.sky, Theme.indigo]
        case 3: [Theme.indigo, .purple]
        default: [Theme.amber, Theme.coral]
        }
    }

    static let all = (1...4).map(LevelPlan.init(level:))
}
