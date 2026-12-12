import SwiftUI
import WebKit

/// A problem workspace: statement on the left, C++ editor + results on the right (stacked tabs on narrow screens).
struct ProblemDetailView: View {
    @Environment(AppState.self) private var app
    @Environment(\.openURL) private var openURL
    let code: String

    @State private var pane: Pane = .problem        // narrow layout
    @State private var leftPane: Pane = .problem    // wide layout, left side
    @State private var startingVoice = false
    enum Pane: String, CaseIterable { case problem = "Problem", code = "Code", board = "Whiteboard" }

    /// The voice session for this problem, if one is running.
    private var voice: VoiceTutor? { app.voice?.problemCode == code ? app.voice : nil }

    var body: some View {
        GeometryReader { geo in
            if geo.size.width >= 860 {
                HStack(spacing: 0) {
                    leftSide
                        .frame(width: max(380, geo.size.width * 0.44))
                    Divider()
                    EditorPanel(code: code)
                }
            } else {
                VStack(spacing: 0) {
                    Picker("Pane", selection: $pane.animation(.snappy)) {
                        ForEach(Pane.allCases.filter { $0 != .board || voice != nil }, id: \.self) { Text($0.rawValue).tag($0) }
                    }
                    .pickerStyle(.segmented)
                    .labelsHidden()
                    .padding(.horizontal)
                    .padding(.vertical, 8)

                    ZStack {
                        StatementView(code: code)
                            .opacity(pane == .problem ? 1 : 0)
                            .allowsHitTesting(pane == .problem)
                        EditorPanel(code: code)
                            .opacity(pane == .code ? 1 : 0)
                            .allowsHitTesting(pane == .code)
                        if let voice, pane == .board { boardPane(voice) }
                    }
                }
            }
        }
        .safeAreaInset(edge: .bottom) {
            if let voice {
                VoiceBar(session: voice) {
                    voice.end()
                    withAnimation(.snappy) {
                        app.voice = nil
                        leftPane = .problem
                        if pane == .board { pane = .problem }
                    }
                }
                .padding(.horizontal, 12)
                .padding(.bottom, 10)
                .transition(.move(edge: .bottom).combined(with: .opacity))
            }
        }
        .animation(.snappy, value: voice?.id)
        // When the tutor draws, bring the whiteboard into view.
        .onChange(of: voice?.board.lastActivity) { _, new in
            guard new != nil else { return }
            withAnimation(.snappy) {
                leftPane = .board
                if pane == .problem { pane = .board }
            }
        }
        .navigationTitle(app.problems.summary(for: code).map { "\($0.ccc?.label ?? "") · \($0.title)" } ?? code)
        .inlineTitle()
        .toolbar {
            ToolbarItemGroup(placement: .primaryAction) {
                Button {
                    guard voice == nil else { return }
                    startingVoice = true
                    Task {
                        await app.startVoice(problem: code)
                        startingVoice = false
                        withAnimation(.snappy) { leftPane = .board }
                    }
                } label: {
                    Label(voice == nil ? "Talk to tutor" : "Tutor is listening",
                          systemImage: voice == nil ? "waveform.circle" : "waveform.circle.fill")
                }
                .disabled(startingVoice || voice != nil)
                .help("Start a voice session with a shared whiteboard")

                Menu {
                    Button { askInChat("Explain", .explain,
                        "Explain what this problem is asking in simple words. What is the input, what must I output, and walk me through the sample step by step. Don't give me the solution.") } label: {
                        Label("Explain this problem", systemImage: "text.book.closed")
                    }
                    Button { askInChat("Hint", .hint,
                        "I'm stuck on this problem. Give me a first hint. Don't solve it for me.") } label: {
                        Label("Give me a hint", systemImage: "lightbulb")
                    }
                    Button { askInChat("Review", .review,
                        "Review my current code for this problem: correctness, edge cases, and whether it's fast enough.\n\n```cpp\n\(UserDefaults.standard.string(forKey: "draft.\(code)") ?? "")\n```") } label: {
                        Label("Review my code", systemImage: "checkmark.seal")
                    }
                } label: {
                    Label("Ask in chat", systemImage: "bubble.left.and.text.bubble.right")
                }
                .help("Ask the tutor about this problem in the chat")

                Button { openURL(DMOJClient.problemURL(code)) } label: { Label("Open on DMOJ", systemImage: "safari") }
                    .help("Open this problem on dmoj.ca")
            }
        }
        .onAppear { app.progress.lastProblem = code }
    }

    private func askInChat(_ kind: String, _ mode: TutorMode, _ prompt: String) {
        Task {
            let ctx = await app.problemContext(code)
            app.askTutor(title: "\(kind): \(app.problems.summary(for: code)?.title ?? code)", context: ctx,
                         prompt: prompt, mode: mode)
        }
    }

    @ViewBuilder private var leftSide: some View {
        if let voice {
            VStack(spacing: 0) {
                Picker("Left pane", selection: $leftPane.animation(.snappy)) {
                    Text("Problem").tag(Pane.problem)
                    Text("Whiteboard").tag(Pane.board)
                }
                .pickerStyle(.segmented)
                .labelsHidden()
                .padding(.horizontal)
                .padding(.vertical, 8)
                ZStack {
                    StatementView(code: code)
                        .opacity(leftPane == .problem ? 1 : 0)
                        .allowsHitTesting(leftPane == .problem)
                    if leftPane == .board { boardPane(voice).transition(.opacity) }
                }
            }
        } else {
            StatementView(code: code)
        }
    }

    private func boardPane(_ voice: VoiceTutor) -> some View {
        VStack(spacing: 0) {
            WhiteboardView(board: voice.board)
                .clipShape(.rect(cornerRadius: 16))
                .padding(10)
            Divider()
            VoiceTranscript(session: voice)
        }
    }
}

// MARK: - Statement

struct StatementView: View {
    @Environment(AppState.self) private var app
    let code: String

    @State private var statement: Statement?
    @State private var detail: ProblemDetail?
    @State private var error: String?
    @State private var loading = false
    @State private var showCheck = false

    var body: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: 14) {
                header
                if let statement {
                    MarkdownView(text: statement.markdown)
                        .textSelection(.enabled)
                        .transition(.opacity)
                } else if loading {
                    VStack(spacing: 12) {
                        ProgressView()
                        Text("Loading statement from DMOJ…").font(.subheadline).foregroundStyle(.secondary)
                    }
                    .frame(maxWidth: .infinity)
                    .padding(.vertical, 60)
                } else if let error {
                    VStack(alignment: .leading, spacing: 12) {
                        Label("Couldn't load the statement", systemImage: "exclamationmark.triangle.fill")
                            .font(.headline).foregroundStyle(Theme.coral)
                        Text(error).font(.subheadline).foregroundStyle(.secondary)
                        HStack {
                            Button("Try again") { Task { await load(force: true) } }
                                .buttonStyle(.borderedProminent)
                            Button("Pass DMOJ's browser check") { showCheck = true }
                                .buttonStyle(.bordered)
                        }
                    }
                    .card()
                }
            }
            .padding()
            .animation(.smooth, value: statement)
        }
        .task { await load(force: false) }
        .sheet(isPresented: $showCheck, onDismiss: { Task { await load(force: true) } }) {
            NavigationStack {
                StatementWebView(url: DMOJClient.problemURL(code))
                    .navigationTitle("DMOJ browser check")
                    .inlineTitle()
                    .toolbar { ToolbarItem(placement: .confirmationAction) { Button("Done") { showCheck = false } } }
            }
            .frame(minWidth: 520, minHeight: 600)
        }
    }

    private var header: some View {
        let summary = app.problems.summary(for: code)
        let info = CCCInfo(code: code)
        return VStack(alignment: .leading, spacing: 8) {
            if let info {
                Text("CCC \(String(info.year)) · Senior \(info.number)")
                    .font(.subheadline.weight(.semibold)).foregroundStyle(.secondary)
            }
            Text(summary?.title ?? detail?.name ?? code).font(.title.bold())
            FlowPills(items: pills(info: info))
        }
    }

    private func pills(info: CCCInfo?) -> [(String, String, Color)] {
        var out: [(String, String, Color)] = []
        if app.problems.solved.contains(code) { out.append(("Solved", "checkmark.circle.fill", Theme.mint)) }
        if let n = info?.number, n <= 4 {
            out.append((n <= 3 ? "Goal: full marks" : "Goal: partial marks", "target", n <= 3 ? Theme.indigo : Theme.amber))
        }
        if let d = detail {
            out.append(("\(d.timeLimit.formatted())s", "clock", Theme.sky))
            out.append(("\(d.memoryLimit / 1024) MB", "memorychip", .purple))
            if d.partial { out.append(("Partial points", "chart.bar", .secondary)) }
        }
        return out
    }

    private func load(force: Bool) async {
        if detail == nil { detail = try? await DMOJClient.shared.problem(code) }
        if !force, let s = app.statements.cached(code) { statement = s; return }
        loading = true
        error = nil
        do {
            statement = try await app.statements.load(code, force: force)
        } catch {
            self.error = error.localizedDescription
        }
        loading = false
    }
}

private struct FlowPills: View {
    let items: [(String, String, Color)]
    var body: some View {
        ScrollView(.horizontal, showsIndicators: false) {
            HStack(spacing: 6) {
                ForEach(items, id: \.0) { Pill(text: $0.0, icon: $0.1, color: $0.2) }
            }
        }
    }
}

/// A visible web page (used for DMOJ sign-in and its browser check).
struct StatementWebView: View {
    let url: URL
    @State private var page = WebPage(configuration: DMOJWebBridge.configuration)

    var body: some View {
        WebView(page)
            .overlay {
                if page.isLoading && page.estimatedProgress < 0.5 { ProgressView().controlSize(.large) }
            }
            .onAppear { if page.url == nil { page.load(URLRequest(url: url)) } }
    }
}
