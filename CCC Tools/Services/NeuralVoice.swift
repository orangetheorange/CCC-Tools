#if os(macOS)
import Foundation
import AVFoundation

/// A natural-sounding AI voice (Qwen3-TTS, Alibaba's open text-to-speech model) that runs locally on this Mac
/// through Apple's MLX. Installed on request into the app's own support folder: a private Python, the engine,
/// and the model (about 1.7 GB).
@Observable
final class NeuralVoice {
    static let shared = NeuralVoice()

    enum Status: Equatable {
        case notInstalled
        case installing(String)
        case installed
        case starting
        case ready
        case failed(String)
    }

    private(set) var status: Status

    static let folder = URL.applicationSupportDirectory.appending(path: "CCCTools/tts", directoryHint: .isDirectory)
    static var isInstalled: Bool {
        FileManager.default.fileExists(atPath: folder.appending(path: ".qwen-ready").path)
    }
    static let model = "mlx-community/Qwen3-TTS-12Hz-1.7B-CustomVoice-6bit"

    static let englishVoices: [(id: String, name: String)] = [
        ("ryan", "Ryan · male"), ("aiden", "Aiden · male"),
        ("serena", "Serena · female (Chinese accent)"), ("vivian", "Vivian · female (Chinese accent)"),
    ]
    static let mandarinVoices: [(id: String, name: String)] = [
        ("dylan", "Dylan · 男声，年轻，北京口音"), ("uncle_fu", "Uncle Fu · 男声，低沉稳重"),
        ("eric", "Eric · 男声，四川口音"), ("vivian", "Vivian · 女声"), ("serena", "Serena · 女声"),
    ]
    static func defaultVoice(for language: TutorLanguage) -> String {
        language == .english ? "ryan" : "dylan"
    }
    static func lang(for language: TutorLanguage, voice: String) -> String {
        language == .english ? "english" : "chinese"
    }

    private var server: TTSServer?
    private var startTask: Task<TTSServer, Error>?

    private init() {
        status = Self.isInstalled ? .installed : .notInstalled
    }

    var isInstalling: Bool { if case .installing = status { true } else { false } }

    // MARK: Install

    /// Downloads and sets everything up. Runs only when the user asks for it in Settings.
    func install() async {
        guard !isInstalling else { return }
        status = .installing("Getting ready…")
        let folder = Self.folder
        do {
            try FileManager.default.createDirectory(at: folder, withIntermediateDirectories: true)
            let script = folder.appending(path: "install.sh")
            try Self.installScript.write(to: script, atomically: true, encoding: .utf8)
            try Self.serverScript.write(to: folder.appending(path: "server.py"), atomically: true, encoding: .utf8)
            var tail: [String] = []
            let code = try await Shell.run("/bin/zsh", [script.path, folder.path]) { [weak self] line in
                tail.append(line)
                if tail.count > 12 { tail.removeFirst() }
                if line.hasPrefix("## ") { self?.status = .installing(String(line.dropFirst(3))) }
            }
            if code == 0 && Self.isInstalled {
                status = .installed
                _ = try? await ensureServer()
            } else {
                status = .failed(tail.filter { !$0.hasPrefix("## ") }.suffix(4).joined(separator: "\n"))
            }
        } catch {
            status = .failed(error.localizedDescription)
        }
    }

    /// Deletes the engine and model.
    func uninstall() {
        server?.terminate()
        server = nil
        startTask = nil
        try? FileManager.default.removeItem(at: Self.folder)
        status = .notInstalled
    }

    // MARK: Speaking

    /// Starts the engine in the background so the first sentence isn't slow.
    func warmUp() {
        guard Self.isInstalled else { return }
        Task { _ = try? await ensureServer() }
    }

    /// Turns text into a WAV file and returns its location.
    func synthesize(_ text: String, voice: String, lang: String, speed: Double = 1.0) async throws -> URL {
        let server = try await ensureServer()
        return try await server.synthesize(text: text, voice: voice, lang: lang, speed: speed)
    }

    private func ensureServer() async throws -> TTSServer {
        if let server, server.isRunning { return server }
        if let startTask { return try await startTask.value }
        guard Self.isInstalled else { throw NeuralVoiceError.notInstalled }
        status = .starting
        let task = Task { () throws -> TTSServer in
            // Always refresh the script so app updates take effect.
            try Self.serverScript.write(to: Self.folder.appending(path: "server.py"), atomically: true, encoding: .utf8)
            let s = TTSServer(folder: Self.folder)
            try await s.start()
            return s
        }
        startTask = task
        defer { startTask = nil }
        do {
            let s = try await task.value
            server = s
            status = .ready
            return s
        } catch {
            status = .failed("The AI voice couldn't start: \(error.localizedDescription)")
            throw error
        }
    }

    // MARK: Preview (Settings)

    private var previewPlayer: AVAudioPlayer?

    func preview(voice: String, language: TutorLanguage, speed: Double) async {
        let text = language == .english
            ? "Hi! Let's look at the sample together. What do you think we should output here?"
            : "你好！我们一起来看一下样例。你觉得这里应该输出什么？"
        guard let url = try? await synthesize(text, voice: voice, lang: Self.lang(for: language, voice: voice)) else { return }
        previewPlayer?.stop()
        previewPlayer = try? AVAudioPlayer(contentsOf: url)
        previewPlayer?.enableRate = true
        previewPlayer?.rate = Float(speed)
        previewPlayer?.play()
    }

    // MARK: Scripts

    private static let installScript = #"""
    set -e
    set -o pipefail
    T="$1"
    cd "$T"
    export UV_PYTHON_INSTALL_DIR="$T/python" UV_CACHE_DIR="$T/cache" HF_HOME="$T/hf"
    ARCH=$(uname -m); [ "$ARCH" = "arm64" ] && ARCH=aarch64
    if [ ! -x ./uv ]; then
      echo "## Downloading the Python installer…"
      curl -fsSL "https://github.com/astral-sh/uv/releases/latest/download/uv-$ARCH-apple-darwin.tar.gz" -o uv.tgz
      tar xzf uv.tgz && mv "uv-$ARCH-apple-darwin/uv" . && rm -rf "uv-$ARCH-apple-darwin" uv.tgz
    fi
    if [ ! -x qwen/bin/python ]; then
      echo "## Setting up a private Python 3.12…"
      ./uv venv --python 3.12 qwen 2>&1
    fi
    echo "## Installing the voice engine…"
    ./uv pip install --python qwen/bin/python mlx-audio soundfile 2>&1
    echo "## Downloading the voice model (about 1.7 GB)…"
    qwen/bin/python -I -c "from huggingface_hub import snapshot_download; snapshot_download('\#(model)')" 2>&1
    echo "## Checking the engine…"
    qwen/bin/python -I -c "import mlx_audio.tts.utils, soundfile" 2>&1
    # The older Kokoro voice is no longer used.
    rm -rf venv kokoro-v1.0.onnx voices-v1.0.bin .ready "$T/cache"
    touch .qwen-ready
    echo "## Done"
    """#

    /// Long-running engine: one JSON request per line on stdin, one JSON reply per line on stdout.
    private static let serverScript = #"""
    import sys, os, json
    here = os.path.dirname(os.path.abspath(__file__))
    os.environ["HF_HOME"] = os.path.join(here, "hf")
    os.environ["HF_HUB_OFFLINE"] = "1"
    # Replies get their own copy of stdout; anything the libraries print goes to stderr.
    reply = os.fdopen(os.dup(1), "w")
    os.dup2(2, 1)
    def send(obj):
        reply.write(json.dumps(obj) + "\n")
        reply.flush()
    out = os.path.join(here, "out")
    os.makedirs(out, exist_ok=True)
    for f in os.listdir(out):
        try: os.remove(os.path.join(out, f))
        except OSError: pass
    import numpy as np
    import soundfile as sf
    from mlx_audio.tts.utils import load_model
    model = load_model("\#(model)")
    STYLE = {
        "english": "Calm, steady male teacher explaining clearly. Even tone, matter-of-fact, no excitement.",
        "chinese": "用平稳、冷静、清晰的语气讲解，像一位沉稳的男老师，不要夸张的情绪。",
    }
    def speak(text, voice, lang):
        parts = list(model.generate_custom_voice(text=text, speaker=voice, language=lang, instruct=STYLE.get(lang)))
        return np.concatenate([np.array(p.audio) for p in parts]), parts[0].sample_rate
    speak("Hi.", "ryan", "english")   # warm up so the first real sentence is fast
    send({"ready": True})
    for line in sys.stdin:
        r = None
        try:
            r = json.loads(line)
            audio, rate = speak(r["text"], r["voice"], r.get("lang", "english"))
            p = os.path.join(out, "%d.wav" % r["id"])
            sf.write(p, audio, rate)
            send({"id": r["id"], "path": p})
        except Exception as e:
            rid = r.get("id") if isinstance(r, dict) else None
            send({"id": rid, "error": str(e)})
    """#
}

enum NeuralVoiceError: LocalizedError {
    case notInstalled, stopped, failed(String)
    var errorDescription: String? {
        switch self {
        case .notInstalled: "The AI voice isn't installed."
        case .stopped: "The AI voice engine stopped."
        case .failed(let m): m
        }
    }
}

// MARK: - Engine process

/// Talks to the Python engine. Replies can arrive on any thread, so state is behind a lock.
nonisolated final class TTSServer: @unchecked Sendable {
    private let folder: URL
    private let process = Process()
    private let input = Pipe()
    private let output = Pipe()
    private let lock = NSLock()
    private var buffer = Data()
    private var nextID = 1
    private var waiting: [Int: CheckedContinuation<URL, Error>] = [:]
    private var ready: CheckedContinuation<Void, Error>?
    private var errorTail = ""

    init(folder: URL) { self.folder = folder }

    var isRunning: Bool { process.isRunning }

    func start() async throws {
        process.executableURL = folder.appending(path: "qwen/bin/python")
        process.arguments = ["-I", folder.appending(path: "server.py").path]
        process.currentDirectoryURL = folder
        process.standardInput = input
        process.standardOutput = output
        let errPipe = Pipe()
        process.standardError = errPipe
        errPipe.fileHandleForReading.readabilityHandler = { [weak self] h in
            let d = h.availableData
            guard let self, !d.isEmpty, let s = String(data: d, encoding: .utf8) else { return }
            self.lock.withLock { self.errorTail = String((self.errorTail + s).suffix(400)) }
        }
        output.fileHandleForReading.readabilityHandler = { [weak self] h in
            let d = h.availableData
            if d.isEmpty { self?.failAll(NeuralVoiceError.stopped) } else { self?.received(d) }
        }
        process.terminationHandler = { [weak self] _ in self?.failAll(NeuralVoiceError.stopped) }
        try await withCheckedThrowingContinuation { (c: CheckedContinuation<Void, Error>) in
            lock.withLock { ready = c }
            do { try process.run() } catch {
                lock.withLock { ready = nil }
                c.resume(throwing: error)
            }
        }
    }

    func synthesize(text: String, voice: String, lang: String, speed: Double) async throws -> URL {
        guard process.isRunning else { throw NeuralVoiceError.stopped }
        return try await withCheckedThrowingContinuation { c in
            let id: Int = lock.withLock {
                let id = nextID
                nextID += 1
                waiting[id] = c
                return id
            }
            let request: [String: Any] = ["id": id, "text": text, "voice": voice, "lang": lang, "speed": speed]
            guard var line = try? JSONSerialization.data(withJSONObject: request) else {
                fail(id, NeuralVoiceError.failed("Bad request"))
                return
            }
            line.append(0x0A)
            do { try input.fileHandleForWriting.write(contentsOf: line) } catch { fail(id, error) }
        }
    }

    func terminate() {
        if process.isRunning { process.terminate() }
    }

    private func received(_ data: Data) {
        var lines: [Data] = []
        lock.withLock {
            buffer.append(data)
            while let nl = buffer.firstIndex(of: 0x0A) {
                lines.append(buffer[buffer.startIndex..<nl])
                buffer.removeSubrange(buffer.startIndex...nl)
            }
        }
        for line in lines {
            guard let obj = try? JSONSerialization.jsonObject(with: line) as? [String: Any] else { continue }
            if obj["ready"] != nil {
                let c = lock.withLock { () -> CheckedContinuation<Void, Error>? in defer { ready = nil }; return ready }
                c?.resume()
            } else if let id = obj["id"] as? Int {
                let c = lock.withLock { waiting.removeValue(forKey: id) }
                if let path = obj["path"] as? String {
                    c?.resume(returning: URL(filePath: path))
                } else {
                    c?.resume(throwing: NeuralVoiceError.failed(obj["error"] as? String ?? "Synthesis failed"))
                }
            }
        }
    }

    private func fail(_ id: Int, _ error: Error) {
        let c = lock.withLock { waiting.removeValue(forKey: id) }
        c?.resume(throwing: error)
    }

    private func failAll(_ error: Error) {
        let (r, w, tail) = lock.withLock { () -> (CheckedContinuation<Void, Error>?, [CheckedContinuation<URL, Error>], String) in
            defer { ready = nil; waiting = [:] }
            return (ready, Array(waiting.values), errorTail)
        }
        let err: Error = tail.isEmpty ? error : NeuralVoiceError.failed(tail.split(separator: "\n").last.map(String.init) ?? tail)
        r?.resume(throwing: err)
        w.forEach { $0.resume(throwing: err) }
    }
}

// MARK: - Running the installer

enum Shell {
    /// Runs a program, reporting each output line on the main actor, and returns its exit code.
    static func run(_ path: String, _ args: [String], onLine: @escaping @MainActor (String) -> Void) async throws -> Int32 {
        let p = Process()
        p.executableURL = URL(filePath: path)
        p.arguments = args
        let pipe = Pipe()
        p.standardOutput = pipe
        p.standardError = pipe
        let lines = LineSplitter { line in Task { @MainActor in onLine(line) } }
        pipe.fileHandleForReading.readabilityHandler = { h in lines.feed(h.availableData) }
        return try await withCheckedThrowingContinuation { c in
            p.terminationHandler = { proc in
                pipe.fileHandleForReading.readabilityHandler = nil
                lines.feed(pipe.fileHandleForReading.readDataToEndOfFile())
                lines.flush()
                c.resume(returning: proc.terminationStatus)
            }
            do { try p.run() } catch { c.resume(throwing: error) }
        }
    }
}

nonisolated private final class LineSplitter: @unchecked Sendable {
    private let lock = NSLock()
    private var buffer = Data()
    private let emit: @Sendable (String) -> Void
    init(emit: @escaping @Sendable (String) -> Void) { self.emit = emit }

    func feed(_ d: Data) {
        guard !d.isEmpty else { return }
        var out: [String] = []
        lock.withLock {
            buffer.append(d)
            while let nl = buffer.firstIndex(where: { $0 == 0x0A || $0 == 0x0D }) {
                let s = String(decoding: buffer[buffer.startIndex..<nl], as: UTF8.self)
                buffer.removeSubrange(buffer.startIndex...nl)
                if !s.trimmingCharacters(in: .whitespaces).isEmpty { out.append(s) }
            }
        }
        out.forEach(emit)
    }

    func flush() {
        let s = lock.withLock { () -> String in defer { buffer = Data() }; return String(decoding: buffer, as: UTF8.self) }
        if !s.trimmingCharacters(in: .whitespaces).isEmpty { emit(s) }
    }
}
#endif
