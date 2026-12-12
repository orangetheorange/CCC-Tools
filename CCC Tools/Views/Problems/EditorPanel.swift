import SwiftUI

/// The C++ side of a problem workspace: editor, Run (g++ on the samples), Submit to DMOJ,
/// VS Code sync, and a console with results, custom input and past submissions.
struct EditorPanel: View {
    @Environment(AppState.self) private var app
    let code: String

    @State private var source = ""
    @State private var loaded = false
    @State private var console: ConsoleTab = .results
    @State private var showConsole = true
    @State private var outcome: JudgeOutcome?
    @State private var running = false
    @State private var customInput = ""
    @State private var customOutcome: JudgeOutcome?
    @State private var submitting = false
    @State private var submitError: String?
    @State private var submission: SubmissionRecord?
    @State private var syncing = false          // VS Code file sync active
    @State private var fileModified: Date?
    @State private var confirmReset = false

    enum ConsoleTab: String, CaseIterable { case results = "Samples", custom = "Custom input", history = "My submissions" }

    private var draftKey: String { "draft.\(code)" }

    var body: some View {
        VStack(spacing: 0) {
            actionBar
            Divider()
            CodeEditor(text: $source)
                .padding(8)
                .frame(minHeight: 220)
            if showConsole {
                Divider()
                consolePanel
                    .frame(height: 280)
                    .transition(.move(edge: .bottom).combined(with: .opacity))
            }
        }
        .animation(.snappy, value: showConsole)
        .onAppear(perform: loadDraft)
        .onChange(of: source) { _, new in
            guard loaded else { return }
            UserDefaults.standard.set(new, forKey: draftKey)
            #if os(macOS)
            if syncing { writeFile() }
            #endif
        }
        #if os(macOS)
        .task(id: syncing) { await watchFile() }
        #endif
        .sheet(item: $submission) { rec in
            SubmissionResultView(submissionID: rec.id, problem: code, languageKey: rec.language, source: source)
        }
        .alert("Couldn't submit", isPresented: .constant(submitError != nil)) {
            Button("Open Settings") { submitError = nil; app.showSettings = true }
            Button("OK", role: .cancel) { submitError = nil }
        } message: { Text(submitError ?? "") }
        .confirmationDialog("Replace your code with the blank template?", isPresented: $confirmReset) {
            Button("Reset code", role: .destructive) { source = Workspace.starter }
        }
    }

    // MARK: Action bar

    private var actionBar: some View {
        HStack(spacing: 8) {
            #if os(macOS)
            Button { Task { await runSamples() } } label: {
                Label(running ? "Running…" : "Run samples", systemImage: running ? "hourglass" : "play.fill")
            }
            .buttonStyle(.borderedProminent)
            .tint(Theme.mint)
            .keyboardShortcut("b", modifiers: .command)
            .disabled(running)
            .help("Compile with \(LocalJudge.compilerName) and run the sample cases (⌘B)")
            #endif

            Button { Task { await submit() } } label: {
                Label(submitting ? "Submitting…" : "Submit", systemImage: "paperplane.fill")
            }
            .buttonStyle(.borderedProminent)
            .tint(Theme.indigo)
            .keyboardShortcut(.return, modifiers: .command)
            .disabled(submitting)
            .help("Submit to DMOJ as C++20 (⌘↩)")

            Spacer(minLength: 0)

            #if os(macOS)
            if syncing {
                Label("Synced with VS Code", systemImage: "arrow.triangle.2.circlepath")
                    .font(.caption).foregroundStyle(.secondary)
                    .labelStyle(.titleAndIcon)
            }
            #endif

            Button { showConsole.toggle() } label: {
                Image(systemName: showConsole ? "rectangle.bottomhalf.filled" : "rectangle.bottomhalf.inset.filled")
            }
            .help(showConsole ? "Hide console" : "Show console")
            .keyboardShortcut("j", modifiers: .command)

            Menu {
                #if os(macOS)
                Button { Task { await openInVSCode() } } label: { Label("Open in VS Code", systemImage: "arrow.up.forward.app") }
                Button { Workspace.reveal(Workspace.fileURL(problem: code)) } label: { Label("Show file in Finder", systemImage: "folder") }
                    .disabled(!FileManager.default.fileExists(atPath: Workspace.fileURL(problem: code).path))
                Divider()
                #endif
                Button { Clipboard.copy(source) } label: { Label("Copy code", systemImage: "doc.on.doc") }
                Button(role: .destructive) { confirmReset = true } label: { Label("Reset to template", systemImage: "arrow.counterclockwise") }
            } label: {
                Image(systemName: "ellipsis.circle")
            }
            .menuIndicator(.hidden)
            .fixedSize()
        }
        .controlSize(.regular)
        .padding(.horizontal, 12)
        .padding(.vertical, 8)
    }

    // MARK: Console

    private var consolePanel: some View {
        VStack(spacing: 0) {
            Picker("Console", selection: $console.animation(.snappy)) {
                ForEach(ConsoleTab.allCases, id: \.self) { Text($0.rawValue).tag($0) }
            }
            .pickerStyle(.segmented)
            .labelsHidden()
            .padding(.horizontal, 12)
            .padding(.vertical, 8)

            switch console {
            case .results:
                ScrollView {
                    Group {
                        if let outcome {
                            RunOutcomeView(outcome: outcome)
                        } else {
                            hintText
                        }
                    }
                    .frame(maxWidth: .infinity, alignment: .leading)
                    .padding(12)
                }
            case .custom:
                customPanel
            case .history:
                PastSubmissionsView(code: code) { old in source = old }
            }
        }
    }

    @ViewBuilder private var hintText: some View {
        #if os(macOS)
        VStack(alignment: .leading, spacing: 6) {
            Text("Press ⌘B to compile and check your code against the samples.")
            Text("⌘↩ submits to DMOJ. ⌘/ comments a line. Tab indents.")
        }
        .font(.callout).foregroundStyle(.secondary)
        #else
        Text("Running code needs the Mac app. Submit with ⌘↩ or the Submit button to judge on DMOJ.")
            .font(.callout).foregroundStyle(.secondary)
        #endif
    }

    private var customPanel: some View {
        HStack(alignment: .top, spacing: 10) {
            VStack(alignment: .leading, spacing: 6) {
                Text("Input").font(.caption.weight(.semibold)).foregroundStyle(.secondary)
                TextEditor(text: $customInput)
                    .font(.system(.callout, design: .monospaced))
                    .scrollContentBackground(.hidden)
                    .padding(6)
                    .background(.quaternary.opacity(0.5), in: .rect(cornerRadius: 8))
                #if os(macOS)
                Button { Task { await runCustom() } } label: { Label("Run with this input", systemImage: "play") }
                    .disabled(running)
                    .keyboardShortcut("b", modifiers: [.command, .shift])
                    .help("⇧⌘B")
                #endif
            }
            ScrollView {
                Group {
                    if let customOutcome { RunOutcomeView(outcome: customOutcome) }
                    else { Text("Output appears here.").font(.callout).foregroundStyle(.secondary) }
                }
                .frame(maxWidth: .infinity, alignment: .leading)
            }
        }
        .padding(.horizontal, 12)
        .padding(.bottom, 12)
    }

    // MARK: Actions

    private func loadDraft() {
        guard !loaded else { return }
        #if os(macOS)
        let url = Workspace.fileURL(problem: code)
        if let file = Workspace.read(url) {
            // A VS Code file exists for this problem: it wins, and we keep syncing with it.
            source = file.text
            fileModified = file.modified
            syncing = true
        } else {
            source = UserDefaults.standard.string(forKey: draftKey) ?? Workspace.starter
        }
        #else
        source = UserDefaults.standard.string(forKey: draftKey) ?? Workspace.starter
        #endif
        loaded = true
        app.progress.lastProblem = code
    }

    private func samples() async -> [SampleCase] {
        if let s = app.statements.cached(code) { return s.samples }
        return (try? await app.statements.load(code))?.samples ?? []
    }

    #if os(macOS)
    private func runSamples() async {
        running = true
        defer { running = false }
        console = .results
        showConsole = true
        let cases = await samples()
        if cases.isEmpty {
            outcome = await LocalJudge.run(source: source, cases: [("No samples found: ran with empty input", "", nil)])
            return
        }
        let detail = try? await DMOJClient.shared.problem(code)
        let result = await LocalJudge.run(
            source: source,
            cases: cases.enumerated().map { ("Sample \($0.offset + 1)", $0.element.input, $0.element.output) },
            timeLimit: max(2, (detail?.timeLimit ?? 2) * 1.5))
        withAnimation(.snappy) { outcome = result }
        app.progress.markActiveToday()
    }

    private func runCustom() async {
        running = true
        defer { running = false }
        let result = await LocalJudge.run(source: source, cases: [("Custom input", customInput, nil)], timeLimit: 5)
        withAnimation(.snappy) { customOutcome = result }
    }

    private func openInVSCode() async {
        Workspace.ensureScaffold()
        writeFile()
        Workspace.writeSamples(problem: code, samples: await samples())
        syncing = true
        _ = await Workspace.openInVSCode(file: Workspace.fileURL(problem: code))
    }

    private func writeFile() {
        let url = Workspace.fileURL(problem: code)
        Workspace.write(source, to: url)
        fileModified = Workspace.read(url)?.modified
    }

    /// Picks up edits saved in VS Code while this problem is open.
    private func watchFile() async {
        guard syncing else { return }
        let url = Workspace.fileURL(problem: code)
        while !Task.isCancelled {
            try? await Task.sleep(for: .seconds(1))
            guard let file = Workspace.read(url) else { continue }
            if let known = fileModified, file.modified <= known { continue }
            fileModified = file.modified
            if file.text != source { source = file.text }
        }
    }
    #endif

    private func submit() async {
        submitting = true
        defer { submitting = false }
        await app.problems.loadLanguages()
        let lang = app.problems.languages.first { $0.key == "CPP20" }
            ?? app.problems.languages.first { $0.key == "CPP17" }
        let langID = lang?.id ?? 80
        let key = lang?.key ?? "CPP20"
        do {
            let id = try await DMOJClient.shared.submit(problem: code, languageID: langID, source: source)
            let rec = SubmissionRecord(id: id, problem: code, language: key, date: .now)
            app.problems.record(rec)
            app.progress.markActiveToday()
            submission = rec
        } catch {
            submitError = error.localizedDescription
        }
    }
}
