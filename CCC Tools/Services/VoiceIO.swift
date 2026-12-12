import Foundation
import AVFoundation
import Speech

// MARK: - Listening

/// Continuous speech-to-text. Delivers one utterance at a time: after the student stops talking for
/// a moment, `onUtterance` fires with what they said. Listening is paused while the tutor speaks.
///
/// Uses Apple's SpeechAnalyzer + SpeechTranscriber (the newer, much more accurate on-device model),
/// primed with contest vocabulary. Falls back to SFSpeechRecognizer where that isn't available.
@Observable
final class SpeechListener {
    enum State: Equatable { case off, preparing(String), listening, paused, denied(String) }

    private(set) var state: State = .off
    /// Live transcript of what the student is saying right now.
    private(set) var partial = ""
    /// Microphone level 0…1, for the UI.
    private(set) var level: Float = 0
    /// Which recognizer is in use (shown in the UI).
    private(set) var engineName = ""

    var onUtterance: ((String) -> Void)?
    /// Seconds of silence that end an utterance.
    var endOfTurnDelay: Double = 1.8
    /// Extra words to recognise well (problem title, names…).
    var vocabulary: [String] = []
    /// Speech locale, e.g. "en-US" or "zh-CN". Takes effect on the next start().
    var localeID = "en-US"

    private let engine = AVAudioEngine()
    private let feed = AudioFeed()
    private var lastChange = Date.distantPast
    private var watchdog: Task<Void, Never>?
    private var finishing = false

    // SpeechAnalyzer path
    private var analyzer: SpeechAnalyzer?
    private var resultsTask: Task<Void, Never>?
    private var finalized = ""
    private var volatile = ""
    private var utteranceStart: Double = 0

    // SFSpeechRecognizer fallback path
    private var recognizer: SFSpeechRecognizer?
    private var sfTask: SFSpeechRecognitionTask?
    private var generation = 0

    static let baseVocabulary = ["DFS", "BFS", "Dijkstra", "Kruskal", "Bellman-Ford", "Floyd-Warshall", "prefix sum",
                                 "prefix sums", "binary search", "DP", "dynamic programming", "union find", "DSU",
                                 "segment tree", "Fenwick tree", "two pointers", "greedy", "memoization", "knapsack",
                                 "adjacency list", "vector", "long long", "int", "cin", "cout", "struct", "pair",
                                 "priority queue", "deque", "unordered map", "CCC", "DMOJ", "subtask", "TLE", "WA",
                                 "time complexity", "O of n", "n log n", "n squared", "modulo", "array", "index",
                                 "grid", "graph", "node", "edge", "tree", "BFS queue", "visited array", "recursion"]

    var usesNewModel: Bool { analyzer != nil }

    /// Asks for permission, loads the speech model if needed, and starts listening.
    func start() async {
        guard state == .off || state.isDenied else { return }
        state = .preparing("Starting microphone…")
        guard await AVAudioApplication.requestRecordPermission() else {
            state = .denied("Microphone access is off. Turn it on in System Settings → Privacy & Security → Microphone.")
            return
        }
        do {
            #if os(iOS) || os(visionOS)
            let session = AVAudioSession.sharedInstance()
            try session.setCategory(.playAndRecord, mode: .voiceChat, options: [.defaultToSpeaker, .allowBluetoothHFP])
            try session.setActive(true)
            #endif
            let inputFormat = engine.inputNode.outputFormat(forBus: 0)
            if await !startAnalyzer(inputFormat: inputFormat) {
                guard await startFallback() else { return }
            }
            AudioFeed.installTap(on: engine.inputNode, format: inputFormat, feed: feed) { [weak self] lvl in
                Task { @MainActor in self?.level = lvl }
            }
            engine.prepare()
            try engine.start()
        } catch {
            state = .denied("Couldn't start the microphone: \(error.localizedDescription)")
            return
        }
        beginUtterance()
        watchdog = Task { [weak self] in
            while !Task.isCancelled {
                try? await Task.sleep(for: .milliseconds(150))
                self?.checkEndOfTurn()
            }
        }
    }

    func stop() {
        watchdog?.cancel()
        watchdog = nil
        feed.feeding = false
        endFallbackRecognition()
        engine.inputNode.removeTap(onBus: 0)
        engine.stop()
        feed.finishStream()
        resultsTask?.cancel()
        if let analyzer { Task { await analyzer.cancelAndFinishNow() } }
        analyzer = nil
        partial = ""
        level = 0
        state = .off
    }

    /// Stops listening (e.g. while the tutor speaks or thinks).
    func pause() {
        guard state == .listening else { return }
        feed.feeding = false
        endFallbackRecognition()
        partial = ""
        state = .paused
    }

    func resume() {
        guard state == .paused else { return }
        beginUtterance()
    }

    /// Sends what has been heard so far (after letting the recognizer finish the last words).
    func finishNow() {
        guard state == .listening, !finishing else { return }
        guard !partial.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty else { return }
        finishing = true
        feed.feeding = false
        Task {
            if let analyzer {
                // Turn the in-progress guess into the final, more accurate transcript.
                try? await analyzer.finalize(through: nil)
                for _ in 0..<12 where !volatile.isEmpty { try? await Task.sleep(for: .milliseconds(60)) }
            }
            let text = (analyzer != nil ? finalized + volatile : partial).trimmingCharacters(in: .whitespacesAndNewlines)
            endFallbackRecognition()
            finishing = false
            partial = ""
            state = .paused
            if !text.isEmpty { onUtterance?(text) }
        }
    }

    // MARK: SpeechAnalyzer

    private func startAnalyzer(inputFormat: AVAudioFormat) async -> Bool {
        guard SpeechTranscriber.isAvailable,
              let locale = await SpeechTranscriber.supportedLocale(equivalentTo: Locale(identifier: localeID)) else { return false }
        let transcriber = SpeechTranscriber(locale: locale, transcriptionOptions: [],
                                            reportingOptions: [.volatileResults], attributeOptions: [.audioTimeRange])
        do {
            if let request = try await AssetInventory.assetInstallationRequest(supporting: [transcriber]) {
                state = .preparing("Downloading the speech model (one time)…")
                try await request.downloadAndInstall()
            }
            guard let format = await SpeechAnalyzer.bestAvailableAudioFormat(compatibleWith: [transcriber],
                                                                              considering: inputFormat) else { return false }
            let analyzer = SpeechAnalyzer(modules: [transcriber])
            let context = AnalysisContext()
            context.contextualStrings[.general] = Array(Set(Self.baseVocabulary + vocabulary)).prefix(100).map { $0 }
            try? await analyzer.setContext(context)
            try await analyzer.prepareToAnalyze(in: format)
            let stream = feed.makeStream(from: inputFormat, to: format)
            try await analyzer.start(inputSequence: stream)
            self.analyzer = analyzer
            engineName = "Apple speech model"
            resultsTask = Task { [weak self] in
                do {
                    for try await result in transcriber.results {
                        self?.handle(result)
                    }
                } catch {}
            }
            return true
        } catch {
            return false
        }
    }

    private func handle(_ result: SpeechTranscriber.Result) {
        guard state == .listening else { return }
        // Ignore audio from before this utterance (e.g. the tutor's own voice).
        if result.range.start.seconds < utteranceStart - 0.25 { return }
        let text = String(result.text.characters)
        if result.isFinal {
            finalized += text
            volatile = ""
        } else {
            volatile = text
        }
        let combined = (finalized + volatile).trimmingCharacters(in: .whitespacesAndNewlines)
        if combined != partial {
            partial = combined
            lastChange = .now
        }
    }

    // MARK: SFSpeechRecognizer fallback

    private func startFallback() async -> Bool {
        let ok = await withCheckedContinuation { (c: CheckedContinuation<Bool, Never>) in
            SFSpeechRecognizer.requestAuthorization { c.resume(returning: $0 == .authorized) }
        }
        guard ok else {
            state = .denied("Speech recognition is off. Turn it on in System Settings → Privacy & Security → Speech Recognition.")
            return false
        }
        recognizer = SFSpeechRecognizer(locale: Locale(identifier: localeID)) ?? SFSpeechRecognizer()
        guard let recognizer, recognizer.isAvailable else {
            state = .denied("Speech recognition isn't available right now.")
            return false
        }
        engineName = "Apple dictation"
        return true
    }

    private func beginFallbackRecognition() {
        guard let recognizer else { return }
        endFallbackRecognition()
        let request = SFSpeechAudioBufferRecognitionRequest()
        request.shouldReportPartialResults = true
        request.addsPunctuation = true
        request.taskHint = .dictation
        // Server recognition is noticeably more accurate than the on-device one.
        request.requiresOnDeviceRecognition = false
        request.contextualStrings = Array(Set(Self.baseVocabulary + vocabulary)).prefix(100).map { $0 }
        feed.request = request
        generation += 1
        let gen = generation
        sfTask = recognizer.recognitionTask(with: request) { [weak self] result, error in
            let text = result?.bestTranscription.formattedString
            let failed = error != nil
            Task { @MainActor in
                guard let self, self.generation == gen, self.state == .listening, !self.finishing else { return }
                if let text, text != self.partial {
                    self.partial = text
                    self.lastChange = .now
                }
                if failed, self.partial.isEmpty { self.beginUtterance() }
            }
        }
    }

    private func endFallbackRecognition() {
        feed.request?.endAudio()
        feed.request = nil
        sfTask?.cancel()
        sfTask = nil
    }

    // MARK: Shared

    private func beginUtterance() {
        partial = ""
        finalized = ""
        volatile = ""
        lastChange = .now
        utteranceStart = feed.currentSeconds
        state = .listening
        if analyzer != nil {
            feed.feeding = true
        } else {
            beginFallbackRecognition()
        }
    }

    private func checkEndOfTurn() {
        guard state == .listening, !finishing else { return }
        let text = partial.trimmingCharacters(in: .whitespacesAndNewlines)
        if !text.isEmpty, Date.now.timeIntervalSince(lastChange) > endOfTurnDelay {
            finishNow()
        } else if text.isEmpty, analyzer == nil, Date.now.timeIntervalSince(lastChange) > 50 {
            beginUtterance()   // old recognizers time out after about a minute
        }
    }
}

extension SpeechListener.State {
    var isDenied: Bool { if case .denied = self { return true }; return false }
    var preparingMessage: String? { if case .preparing(let m) = self { return m }; return nil }
}

/// Moves audio from the real-time audio thread to the recognizer (converting it to the model's format).
nonisolated final class AudioFeed: @unchecked Sendable {
    private let lock = NSLock()
    private var _request: SFSpeechAudioBufferRecognitionRequest?
    private var _feeding = false
    private var continuation: AsyncStream<AnalyzerInput>.Continuation?
    private var converter: AVAudioConverter?
    private var target: AVAudioFormat?
    private var framesSoFar: Int64 = 0      // in the target sample rate
    private var lastLevelSent = Date.distantPast

    var request: SFSpeechAudioBufferRecognitionRequest? {
        get { lock.withLock { _request } }
        set { lock.withLock { _request = newValue } }
    }
    var feeding: Bool {
        get { lock.withLock { _feeding } }
        set { lock.withLock { _feeding = newValue } }
    }
    /// Audio time (seconds since the stream started) of the latest buffer.
    var currentSeconds: Double {
        lock.withLock { target.map { Double(framesSoFar) / $0.sampleRate } ?? 0 }
    }

    func makeStream(from input: AVAudioFormat, to output: AVAudioFormat) -> AsyncStream<AnalyzerInput> {
        let (stream, cont) = AsyncStream<AnalyzerInput>.makeStream(bufferingPolicy: .unbounded)
        lock.withLock {
            continuation = cont
            target = output
            converter = input == output ? nil : AVAudioConverter(from: input, to: output)
            framesSoFar = 0
        }
        return stream
    }

    func finishStream() {
        lock.withLock {
            continuation?.finish()
            continuation = nil
        }
    }

    static func installTap(on node: AVAudioInputNode, format: AVAudioFormat, feed: AudioFeed,
                           level: @escaping @Sendable (Float) -> Void) {
        node.installTap(onBus: 0, bufferSize: 2048, format: format) { buffer, _ in
            feed.handle(buffer)
            feed.reportLevel(buffer, level)
        }
    }

    private final class Once: @unchecked Sendable { var done = false }

    func handle(_ buffer: AVAudioPCMBuffer) {
        request?.append(buffer)
        lock.lock()
        defer { lock.unlock() }
        guard let target, let continuation else { return }
        let ratio = target.sampleRate / buffer.format.sampleRate
        guard _feeding else {
            framesSoFar += Int64(Double(buffer.frameLength) * ratio)   // keep the clock running
            return
        }
        // The engine reuses its tap buffer, so always hand the recognizer its own copy.
        guard var out = AVAudioPCMBuffer(pcmFormat: buffer.format, frameCapacity: buffer.frameLength) else { return }
        out.frameLength = buffer.frameLength
        if let src = buffer.floatChannelData, let dst = out.floatChannelData {
            for ch in 0..<Int(buffer.format.channelCount) { dst[ch].update(from: src[ch], count: Int(buffer.frameLength)) }
        } else if converter == nil {
            return
        }
        if let converter {
            let capacity = AVAudioFrameCount(Double(buffer.frameLength) * ratio + 64)
            guard let converted = AVAudioPCMBuffer(pcmFormat: target, frameCapacity: capacity) else { return }
            let once = Once()
            var error: NSError?
            converter.convert(to: converted, error: &error) { _, status in
                if once.done { status.pointee = .noDataNow; return nil }
                once.done = true
                status.pointee = .haveData
                return buffer
            }
            if error != nil { return }
            out = converted
        }
        let start = CMTime(value: framesSoFar, timescale: CMTimeScale(target.sampleRate))
        framesSoFar += Int64(out.frameLength)
        continuation.yield(AnalyzerInput(buffer: out, bufferStartTime: start))
    }

    fileprivate func reportLevel(_ buffer: AVAudioPCMBuffer, _ send: @Sendable (Float) -> Void) {
        let now = Date.now
        guard now.timeIntervalSince(lastLevelSent) > 0.05, let ch = buffer.floatChannelData?[0] else { return }
        lastLevelSent = now
        let n = Int(buffer.frameLength)
        guard n > 0 else { return }
        var sum: Float = 0
        for i in 0..<n { sum += ch[i] * ch[i] }
        let rms = sqrt(sum / Float(n))
        let db = 20 * log10(max(rms, 1e-6))
        send(max(0, min(1, (db + 55) / 45)))
    }
}

// MARK: - Speaking

/// Text-to-speech with a queue of sentences, so speech starts before the whole answer arrives.
@Observable
final class Speaker {
    private(set) var isSpeaking = false
    /// The sentence being spoken now (for captions).
    private(set) var currentSentence = ""
    var onFinishedAll: (() -> Void)?
    /// Apple's default rate; Premium/Enhanced voices sound most natural here.
    var rate: Float = AVSpeechUtteranceDefaultSpeechRate

    private let synth = AVSpeechSynthesizer()
    private let delegate = SpeakerDelegate()
    private var pending = 0
    private var voice: AVSpeechSynthesisVoice?
    private var voiceObserver: NSObjectProtocol?
    var language: TutorLanguage = .english { didSet { refreshVoice() } }
    /// Voice the user picked per language (identifier); empty means automatic.
    var preferredVoiceIDs: [TutorLanguage: String] = [:] { didSet { refreshVoice() } }
    /// Use the local AI voice (Qwen3-TTS) when it's installed; Apple's voice is the fallback.
    var useNeural = false
    /// AI voice (speaker name) per language.
    var neuralVoiceIDs: [TutorLanguage: String] = [:]
    /// AI voice playback speed (1 = as generated; pitch is preserved).
    var neuralRate: Float = 1.15
    var usingNeural: Bool {
        #if os(macOS)
        return useNeural && NeuralVoice.isInstalled
        #else
        return false
        #endif
    }

    /// Queue for the AI voice: sentences are synthesized in order while earlier ones play.
    private enum Clip { case file(URL, String), apple(String) }
    private var clips: [Clip] = []
    private var busy = false
    private var generation = 0
    private var synthChain: Task<Void, Never>?
    private var player: AVAudioPlayer?
    private let playerDelegate = PlayerDelegate()

    /// Robotic novelty / Eloquence voices that never sound natural.
    static func isNovelty(_ v: AVSpeechSynthesisVoice) -> Bool {
        v.identifier.contains("speech.synthesis.voice") || v.identifier.contains("eloquence")
            || v.voiceTraits.contains(.isNoveltyVoice)
    }

    /// Installed voices for a language, best first.
    static func voices(for language: TutorLanguage) -> [AVSpeechSynthesisVoice] {
        let all = AVSpeechSynthesisVoice.speechVoices().filter { !isNovelty($0) }
        let matching: [AVSpeechSynthesisVoice]
        switch language {
        case .english: matching = all.filter { $0.language.hasPrefix("en") }
        case .mandarin: matching = all.filter { $0.language == "zh-CN" }
        }
        func rank(_ v: AVSpeechSynthesisVoice) -> Int {
            var r = v.quality.rawValue * 10
            if language == .english, v.language == "en-US" || v.language == "en-CA" { r += 2 }
            if language == .mandarin, v.name.hasPrefix("Tingting") { r += 1 }
            return r
        }
        return matching.sorted { rank($0) != rank($1) ? rank($0) > rank($1) : $0.name < $1.name }
    }

    static func bestVoice(for language: TutorLanguage, preferred id: String? = nil) -> AVSpeechSynthesisVoice? {
        if let id, !id.isEmpty, let v = AVSpeechSynthesisVoice(identifier: id) { return v }
        return voices(for: language).first ?? AVSpeechSynthesisVoice(language: language.speechLocale)
    }

    static func qualityLabel(_ v: AVSpeechSynthesisVoice) -> String {
        switch v.quality {
        case .premium: "Premium"
        case .enhanced: "Enhanced"
        default: "Basic"
        }
    }

    init() {
        voice = Self.bestVoice(for: .english)
        synth.delegate = delegate
        delegate.onStart = { [weak self] text in self?.currentSentence = text }
        delegate.onFinish = { [weak self] in self?.busy = false; self?.utteranceDone() }
        playerDelegate.onFinish = { [weak self] in
            guard let self else { return }
            if let url = self.player?.url { try? FileManager.default.removeItem(at: url) }
            self.player = nil
            self.busy = false
            self.utteranceDone()
        }
        // Pick up voices downloaded in System Settings without restarting.
        voiceObserver = NotificationCenter.default.addObserver(
            forName: AVSpeechSynthesizer.availableVoicesDidChangeNotification, object: nil, queue: .main) { [weak self] _ in
            Task { @MainActor in self?.refreshVoice() }
        }
    }

    private func refreshVoice() {
        voice = Self.bestVoice(for: language, preferred: preferredVoiceIDs[language])
    }

    var voiceName: String { voice?.name ?? "System voice" }

    func speak(_ sentence: String) {
        let text = Self.speakable(sentence, language: language)
        guard !text.isEmpty else { return }
        #if os(macOS)
        if usingNeural {
            // One sentence per clip, so the first one is ready (and playing) as soon as possible.
            let parts = VoiceTutor.sentences(in: text, final: true).map(\.text).filter { !$0.isEmpty }
            for part in parts.isEmpty ? [text] : parts { speakNeural(part) }
            return
        }
        #endif
        let u = appleUtterance(text)
        pending += 1
        isSpeaking = true
        synth.speak(u)
    }

    private func appleUtterance(_ text: String) -> AVSpeechUtterance {
        let u = AVSpeechUtterance(string: text)
        u.voice = voice
        u.rate = rate
        u.postUtteranceDelay = 0.08
        return u
    }

    #if os(macOS)
    private func speakNeural(_ text: String) {
        pending += 1
        isSpeaking = true
        let gen = generation
        let previous = synthChain
        let lang = language
        let voiceID = neuralVoiceIDs[lang].flatMap { $0.isEmpty ? nil : $0 } ?? NeuralVoice.defaultVoice(for: lang)
        synthChain = Task { [weak self] in
            await previous?.value   // keep sentences in order
            guard let self, gen == self.generation else { return }
            let clip: Clip
            do {
                let url = try await NeuralVoice.shared.synthesize(text, voice: voiceID, lang: NeuralVoice.lang(for: lang, voice: voiceID))
                clip = .file(url, text)
            } catch {
                clip = .apple(text)   // never go silent: say it with Apple's voice instead
            }
            guard gen == self.generation else { return }
            self.clips.append(clip)
            self.playNext()
        }
    }
    #endif

    private func playNext() {
        guard !busy, !clips.isEmpty else { return }
        busy = true
        switch clips.removeFirst() {
        case .file(let url, let text):
            if let p = try? AVAudioPlayer(contentsOf: url) {
                player = p
                p.delegate = playerDelegate
                p.enableRate = true
                p.rate = neuralRate
                currentSentence = text
                p.play()
            } else {
                synth.speak(appleUtterance(text))
            }
        case .apple(let text):
            synth.speak(appleUtterance(text))
        }
    }

    /// Plays a short sample with a specific voice (for Settings).
    static func preview(_ voice: AVSpeechSynthesisVoice, language: TutorLanguage) {
        let u = AVSpeechUtterance(string: language == .english
            ? "Hi! Let's look at the sample together. What do you think we should output here?"
            : "你好！我们一起来看一下样例。你觉得这里应该输出什么？")
        u.voice = voice
        u.rate = AVSpeechUtteranceDefaultSpeechRate
        previewSynth.stopSpeaking(at: .immediate)
        previewSynth.speak(u)
    }
    private static let previewSynth = AVSpeechSynthesizer()

    func stop() {
        generation += 1
        synthChain?.cancel()
        synthChain = nil
        clips = []
        player?.stop()
        player = nil
        busy = false
        pending = 0
        synth.stopSpeaking(at: .immediate)
        isSpeaking = false
        currentSentence = ""
    }

    private func utteranceDone() {
        pending = max(0, pending - 1)
        if pending == 0 {
            isSpeaking = false
            currentSentence = ""
            onFinishedAll?()
        } else {
            playNext()
        }
    }

    /// Strips Markdown and spells out symbols so the voice reads naturally.
    static func speakable(_ s: String, language: TutorLanguage = .english) -> String {
        var t = s
        if language == .mandarin {
            for (a, b) in [("≤", "小于等于"), ("≥", "大于等于"), ("≠", "不等于"), ("×", "乘"), ("<=", "小于等于"),
                           (">=", "大于等于"), ("!=", "不等于"), ("→", "到")] { t = t.replacingOccurrences(of: a, with: b) }
        }
        t = t.replacingOccurrences(of: "`", with: "")
        t = t.replacingOccurrences(of: "**", with: "")
        t = t.replacingOccurrences(of: "__", with: "")
        t = t.replacing(/^\s*#+\s*/, with: "")
        t = t.replacing(/^\s*[-*•]\s+/, with: "")
        let map: [(String, String)] = [("≤", " at most "), ("≥", " at least "), ("≠", " not equal to "), ("→", " to "),
                                       ("×", " times "), ("·", " times "), ("10^5", "10 to the 5"), ("10^9", "10 to the 9"),
                                       ("^2", " squared"), ("<=", " at most "), (">=", " at least "), ("!=", " not equal to "),
                                       ("==", " equals "), ("&&", " and "), ("||", " or "), ("++", " plus plus ")]
        for (a, b) in map { t = t.replacingOccurrences(of: a, with: b) }
        t = t.replacing(/\*(\S[^*]*)\*/) { String($0.output.1) }
        return t.trimmingCharacters(in: .whitespacesAndNewlines)
    }
}

private final class SpeakerDelegate: NSObject, AVSpeechSynthesizerDelegate {
    var onStart: ((String) -> Void)?
    var onFinish: (() -> Void)?

    nonisolated func speechSynthesizer(_ synthesizer: AVSpeechSynthesizer, didStart utterance: AVSpeechUtterance) {
        let text = utterance.speechString
        Task { @MainActor in self.onStart?(text) }
    }

    nonisolated func speechSynthesizer(_ synthesizer: AVSpeechSynthesizer, didFinish utterance: AVSpeechUtterance) {
        Task { @MainActor in self.onFinish?() }
    }

    nonisolated func speechSynthesizer(_ synthesizer: AVSpeechSynthesizer, didCancel utterance: AVSpeechUtterance) {
        // stop() already reset the queue.
    }
}

private final class PlayerDelegate: NSObject, AVAudioPlayerDelegate {
    var onFinish: (() -> Void)?

    nonisolated func audioPlayerDidFinishPlaying(_ player: AVAudioPlayer, successfully flag: Bool) {
        Task { @MainActor in self.onFinish?() }
    }

    nonisolated func audioPlayerDecodeErrorDidOccur(_ player: AVAudioPlayer, error: Error?) {
        Task { @MainActor in self.onFinish?() }
    }
}
