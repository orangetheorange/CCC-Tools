import SwiftUI
import AVFoundation

struct SettingsView: View {
    @Environment(AppState.self) private var app
    @Environment(\.dismiss) private var dismiss
    @Environment(\.openURL) private var openURL
    @State private var checking = false
    @State private var openedBrowser = false
    @State private var verifying = false
    @State private var signInError: String?
    @State private var manualToken = ""
    @State private var voicesVersion = 0

    var body: some View {
        @Bindable var settings = app.settings
        NavigationStack {
            Form {
                Section {
                    if let account = settings.dmojAccount, settings.hasDMOJToken {
                        LabeledContent("Signed in") {
                            Label(account, systemImage: "checkmark.seal.fill")
                                .foregroundStyle(Theme.mint)
                                .fontWeight(.semibold)
                        }
                        Button("Sign out", role: .destructive) {
                            settings.dmojToken = ""
                            settings.dmojAccount = nil
                            signInError = nil
                        }
                    } else {
                        signInSteps
                    }
                } header: {
                    Label("DMOJ account", systemImage: "person.crop.circle")
                } footer: {
                    Text("Signing in lets the app submit for you. Your sign-in token is stored in your Keychain and only sent to dmoj.ca. Signing out here doesn't sign you out of DMOJ in your browser.")
                }

                Section {
                    TextField("DMOJ username", text: $settings.dmojUsername)
                        .codeInput()
                    Button {
                        checking = true
                        Task {
                            await app.problems.refreshUser(settings.dmojUsername)
                            checking = false
                        }
                    } label: {
                        HStack {
                            Text("Sync solved problems")
                            Spacer()
                            if checking { ProgressView().controlSize(.small) }
                            else if let u = app.problems.user, u.username.lowercased() == settings.dmojUsername.lowercased() {
                                Label("\(u.solvedProblems.count) solved", systemImage: "checkmark.circle.fill")
                                    .foregroundStyle(Theme.mint)
                            }
                        }
                    }
                    .disabled(settings.dmojUsername.isEmpty)
                } header: {
                    Label("Progress", systemImage: "chart.bar")
                } footer: {
                    Text("Filled in automatically when you sign in. Used to mark the problems you've solved.")
                }

                Section {
                    #if os(macOS)
                    Picker("Tutor runs on", selection: $settings.tutorBackend) {
                        ForEach(TutorBackend.allCases) { Text($0.label).tag($0) }
                    }
                    #endif
                    if settings.tutorBackend == .claudeCode {
                        #if os(macOS)
                        LabeledContent("Claude Code") {
                            if let bin = settings.claudeCodeBinary {
                                Label(bin.replacingOccurrences(of: NSHomeDirectory(), with: "~"), systemImage: "checkmark.circle.fill")
                                    .foregroundStyle(Theme.mint)
                                    .lineLimit(1).truncationMode(.middle)
                                    .help(bin)
                            } else {
                                Label("Not found", systemImage: "xmark.circle").foregroundStyle(Theme.coral)
                            }
                        }
                        TextField("Custom path (optional)", text: $settings.claudeCodePath, prompt: Text("/path/to/claude"))
                            .codeInput()
                        #endif
                    } else {
                        SecureField("Claude API key", text: $settings.claudeKey)
                    }
                    Picker("Model", selection: $settings.model) {
                        ForEach(ClaudeModel.allCases) { Text($0.label).tag($0) }
                    }
                    Picker("Effort", selection: $settings.effort) {
                        ForEach(ClaudeEffort.allCases) { Text($0.label).tag($0) }
                    }
                    Picker("Tutor language", selection: $settings.tutorLanguage) {
                        ForEach(TutorLanguage.allCases) { Text($0.label).tag($0) }
                    }
                } header: {
                    Label("AI Tutor", systemImage: "graduationcap")
                } footer: {
                    if settings.tutorBackend == .claudeCode {
                        Text("Uses the Claude Code you're already signed in to (from the Claude desktop app, VS Code, or the terminal), so no API key is needed. It runs with no tools: it only chats.")
                    } else {
                        Text("Get a key at platform.claude.com. The key is stored in your Keychain and only sent to api.anthropic.com. Higher effort means the tutor thinks longer.")
                    }
                }

                #if os(macOS)
                AIVoiceSection(settings: settings)
                #endif

                Section {
                    voicePicker(.english, selection: $settings.voiceEnglish)
                    voicePicker(.mandarin, selection: $settings.voiceMandarin)
                    DisclosureGroup("Get more natural voices") {
                        VStack(alignment: .leading, spacing: 6) {
                            #if os(macOS)
                            Text("1. Open System Settings → Accessibility → Spoken Content.")
                            Text("2. Click the ⓘ next to System Voice, then Manage Voices.")
                            #else
                            Text("1. Open Settings → Accessibility → Spoken Content → Voices.")
                            #endif
                            Text("3. Under **English**, download a voice marked **Premium** (for example Ava or Zoe).")
                            Text("4. Under **Chinese (China mainland)**, download the highest-quality voice offered.")
                            Text("New voices appear here as soon as they finish downloading.")
                                .foregroundStyle(.secondary)
                            #if os(macOS)
                            Button("Open Spoken Content settings") {
                                if let url = URL(string: "x-apple.systempreferences:com.apple.Accessibility-Settings.extension?SpokenContent") {
                                    NSWorkspace.shared.open(url)
                                }
                            }
                            .padding(.top, 4)
                            #endif
                        }
                        .font(.callout)
                        .padding(.vertical, 4)
                    }
                } header: {
                    Label("Apple voice", systemImage: "speaker.wave.2")
                } footer: {
                    Text("Used when the AI voice is off or not installed. Premium voices sound far more natural than the Basic ones. Automatic picks the best voice you have.")
                }
                .id(voicesVersion)
                .onReceive(NotificationCenter.default.publisher(for: AVSpeechSynthesizer.availableVoicesDidChangeNotification)) { _ in
                    voicesVersion += 1
                }

                Section {
                    DatePicker("CCC date", selection: $settings.contestDate, displayedComponents: [.date, .hourAndMinute])
                } header: {
                    Label("Contest", systemImage: "calendar")
                } footer: {
                    Text("Used for the countdown on Home. Check cemc.uwaterloo.ca for the official date.")
                }

                Section {
                    Button("Reload DMOJ problem list") {
                        Task { await app.problems.refresh() }
                    }
                    if let date = app.problems.lastRefresh {
                        LabeledContent("Last updated", value: date.formatted(.relative(presentation: .named)))
                    }
                    LabeledContent("Problems cached", value: "\(app.problems.all.count)")
                }
            }
            .formStyle(.grouped)
            .navigationTitle("Settings")
            .toolbar {
                ToolbarItem(placement: .confirmationAction) {
                    Button("Done") {
                        Task { await app.problems.refreshUser(settings.dmojUsername) }
                        dismiss()
                    }
                }
            }
        }
        .frame(minWidth: 460, minHeight: 560)
    }

    /// Step-by-step sign-in through the user's own browser.
    @ViewBuilder private var signInSteps: some View {
        VStack(alignment: .leading, spacing: 12) {
            step(1, "Sign in to DMOJ in your browser.")
            Button {
                openURL(URL(string: "https://dmoj.ca/accounts/login/?next=/edit/profile/")!)
                openedBrowser = true
            } label: {
                Label("Sign in with browser", systemImage: "safari")
                    .frame(maxWidth: .infinity)
            }
            .buttonStyle(.borderedProminent)
            .controlSize(.large)

            step(2, "On the profile page that opens, find **API Token**, press **Generate**, and copy the token.")
            step(3, "Come back here and paste it.")
            HStack {
                PasteButton(payloadType: String.self) { strings in
                    guard let token = strings.first else { return }
                    Task { await signIn(with: token) }
                }
                .labelStyle(.titleAndIcon)
                .disabled(verifying)
                if verifying {
                    ProgressView().controlSize(.small)
                    Text("Checking with DMOJ…").font(.caption).foregroundStyle(.secondary)
                }
            }
            if let signInError {
                Label(signInError, systemImage: "exclamationmark.triangle.fill")
                    .font(.caption).foregroundStyle(Theme.coral)
            }
            DisclosureGroup("Type the token instead") {
                HStack {
                    SecureField("API token", text: $manualToken)
                        .codeInput()
                        .onSubmit { Task { await signIn(with: manualToken) } }
                    Button("Sign in") { Task { await signIn(with: manualToken) } }
                        .disabled(manualToken.isEmpty || verifying)
                }
            }
            .font(.callout)
        }
        .padding(.vertical, 4)
        .animation(.snappy, value: signInError)
        .animation(.snappy, value: verifying)
    }

    private func step(_ n: Int, _ text: LocalizedStringKey) -> some View {
        HStack(alignment: .firstTextBaseline, spacing: 8) {
            Text("\(n)")
                .font(.caption.weight(.bold)).foregroundStyle(.white)
                .frame(width: 20, height: 20)
                .background(Theme.indigo.gradient, in: .circle)
            Text(text).font(.callout)
        }
    }

    private func signIn(with raw: String) async {
        verifying = true
        signInError = nil
        defer { verifying = false }
        let token = raw.trimmingCharacters(in: .whitespacesAndNewlines)
        do {
            let name = try await DMOJWebBridge.shared.account(forToken: token)
            app.settings.dmojToken = token
            withAnimation(.snappy) { app.settings.dmojAccount = name }
            manualToken = ""
            if app.settings.dmojUsername.lowercased() != name.lowercased() {
                app.settings.dmojUsername = name
            }
            await app.problems.refreshUser(name)
        } catch {
            signInError = error.localizedDescription
        }
    }
    private func voicePicker(_ language: TutorLanguage, selection: Binding<String>) -> some View {
        let voices = Speaker.voices(for: language)
        let best = voices.first
        return HStack {
            Picker(language == .english ? "English voice" : "中文 voice", selection: selection) {
                Text("Automatic" + (best.map { " (\($0.name), \(Speaker.qualityLabel($0)))" } ?? "")).tag("")
                ForEach(voices, id: \.identifier) { v in
                    Text("\(v.name) · \(Speaker.qualityLabel(v))" + (language == .english ? " · \(v.language)" : ""))
                        .tag(v.identifier)
                }
            }
            Button {
                if let v = Speaker.bestVoice(for: language, preferred: selection.wrappedValue) {
                    Speaker.preview(v, language: language)
                }
            } label: { Image(systemName: "play.circle.fill") }
            .buttonStyle(.borderless)
            .help("Preview this voice")
        }
    }
}

#if os(macOS)
/// Install and choose the local AI voice (Qwen3-TTS).
private struct AIVoiceSection: View {
    @Bindable var settings: SettingsStore
    @State private var confirmRemove = false
    @State private var previewing = false
    private var engine: NeuralVoice { NeuralVoice.shared }

    var body: some View {
        Section {
            switch engine.status {
            case .notInstalled, .failed:
                VStack(alignment: .leading, spacing: 8) {
                    Text("A natural-sounding neural voice that runs on this Mac: free, offline, and no account needed.")
                    Text("Installing downloads a private copy of Python, the Qwen3-TTS voice engine and its model (about 2 GB in total) into the app's support folder. Nothing else on your Mac is changed.")
                        .font(.callout).foregroundStyle(.secondary)
                    if case .failed(let message) = engine.status {
                        Text(message).font(.caption.monospaced()).foregroundStyle(.red).textSelection(.enabled)
                    }
                    Button {
                        Task { await engine.install() }
                    } label: {
                        Label(engine.status == .notInstalled ? "Install AI voice" : "Try again", systemImage: "arrow.down.circle")
                    }
                    .buttonStyle(.borderedProminent)
                }
                .padding(.vertical, 4)
            case .installing(let step):
                HStack(spacing: 10) {
                    ProgressView().controlSize(.small)
                    Text(step)
                }
                Text("This takes a few minutes on the first install. You can keep using the app.")
                    .font(.caption).foregroundStyle(.secondary)
            case .installed, .starting, .ready:
                Toggle("Use the AI voice for the tutor", isOn: $settings.useAIVoice)
                voiceRow(.english, NeuralVoice.englishVoices, selection: $settings.aiVoiceEnglish)
                voiceRow(.mandarin, NeuralVoice.mandarinVoices, selection: $settings.aiVoiceMandarin)
                LabeledContent("Speed") {
                    HStack {
                        Slider(value: $settings.aiVoiceSpeed, in: 0.9...1.5, step: 0.05)
                            .frame(maxWidth: 220)
                        Text(settings.aiVoiceSpeed.formatted(.number.precision(.fractionLength(2))) + "×")
                            .monospacedDigit()
                            .foregroundStyle(.secondary)
                            .frame(width: 48, alignment: .trailing)
                    }
                }
                Button("Remove AI voice…", role: .destructive) { confirmRemove = true }
                    .buttonStyle(.borderless)
            }
        } header: {
            Label("AI voice", systemImage: "waveform")
        } footer: {
            if NeuralVoice.isInstalled {
                Text("Uses Qwen3-TTS, which speaks both English and 普通话 naturally. If the AI voice ever fails, the tutor falls back to the Apple voice. The first sentence of a session can take a second while the engine starts.")
            }
        }
        .confirmationDialog("Remove the AI voice?", isPresented: $confirmRemove) {
            Button("Remove", role: .destructive) { engine.uninstall() }
        } message: {
            Text("This deletes the voice engine and model. You can install it again later.")
        }
    }

    private func voiceRow(_ language: TutorLanguage, _ voices: [(id: String, name: String)], selection: Binding<String>) -> some View {
        HStack {
            Picker(language == .english ? "English voice" : "中文 voice", selection: selection) {
                ForEach(voices, id: \.id) { Text($0.name).tag($0.id) }
            }
            Button {
                previewing = true
                Task {
                    await engine.preview(voice: selection.wrappedValue, language: language, speed: settings.aiVoiceSpeed)
                    previewing = false
                }
            } label: { Image(systemName: "play.circle.fill") }
            .buttonStyle(.borderless)
            .disabled(previewing)
            .help("Preview this voice")
        }
    }
}
#endif
