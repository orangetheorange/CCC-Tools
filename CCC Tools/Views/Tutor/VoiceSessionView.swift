import SwiftUI

/// Full voice session: whiteboard + transcript + controls. Used from the Tutor tab.
struct VoiceSessionView: View {
    @Environment(AppState.self) private var app
    @Environment(\.dismiss) private var dismiss
    let session: VoiceTutor

    var body: some View {
        NavigationStack {
            GeometryReader { geo in
                if geo.size.width > 900 {
                    HStack(spacing: 0) {
                        WhiteboardView(board: session.board)
                            .clipShape(.rect(cornerRadius: 18))
                            .padding()
                            .frame(maxWidth: .infinity, maxHeight: .infinity)
                        Divider()
                        VoiceTranscript(session: session).frame(width: 340)
                    }
                } else {
                    VStack(spacing: 0) {
                        WhiteboardView(board: session.board)
                            .clipShape(.rect(cornerRadius: 18))
                            .padding()
                        Divider()
                        VoiceTranscript(session: session)
                    }
                }
            }
            .safeAreaInset(edge: .bottom) { VoiceBar(session: session).padding() }
            .navigationTitle(session.title)
            .inlineTitle()
            .toolbar {
                ToolbarItem(placement: .confirmationAction) {
                    Button("End session") {
                        session.end()
                        app.voice = nil
                        dismiss()
                    }
                }
            }
        }
        .frame(minWidth: 820, minHeight: 620)
    }
}

/// The voice control strip: status orb, live captions, and buttons.
struct VoiceBar: View {
    @Environment(AppState.self) private var app
    let session: VoiceTutor
    var onEnd: (() -> Void)? = nil
    @State private var typing = false
    @State private var typed = ""
    @FocusState private var focused: Bool

    var body: some View {
        VStack(spacing: 8) {
            if session.phase == .listening || session.phase == .muted {
                ScrollView(.horizontal, showsIndicators: false) {
                    HStack(spacing: 6) {
                        ForEach(quickAsks, id: \.0) { item in
                            Button { session.send(item.1) } label: {
                                Text(item.0).font(.caption.weight(.semibold))
                                    .padding(.horizontal, 10).padding(.vertical, 5)
                                    .background(Theme.indigo.opacity(0.15), in: .capsule)
                            }
                            .buttonStyle(.plain)
                        }
                    }
                }
                .transition(.opacity)
            }
            if let error = session.error {
                Label(error, systemImage: "exclamationmark.triangle.fill")
                    .font(.caption).foregroundStyle(Theme.coral)
                    .frame(maxWidth: .infinity, alignment: .leading)
            }
            HStack(spacing: 12) {
                VoiceOrb(phase: session.phase, level: session.listener.level, speaking: session.speaker.isSpeaking)
                    .onTapGesture { session.toggleMute() }
                    .help(session.phase == .muted ? "Start listening" : "Mute microphone")

                VStack(alignment: .leading, spacing: 2) {
                    Text(statusTitle).font(.caption.weight(.semibold)).foregroundStyle(statusColor)
                        .contentTransition(.opacity)
                    Text(caption)
                        .font(.callout)
                        .lineLimit(2)
                        .foregroundStyle(caption.isEmpty ? .secondary : .primary)
                        .contentTransition(.opacity)
                        .animation(.smooth(duration: 0.2), value: caption)
                }
                .frame(maxWidth: .infinity, alignment: .leading)

                if typing {
                    TextField("Type to the tutor…", text: $typed)
                        .textFieldStyle(.roundedBorder)
                        .focused($focused)
                        .frame(maxWidth: 280)
                        .onSubmit { sendTyped() }
                }

                controls
            }
        }
        .padding(.horizontal, 14)
        .padding(.vertical, 10)
        .glass()
        .animation(.snappy, value: session.phase)
        .animation(.snappy, value: typing)
    }

    @ViewBuilder private var controls: some View {
        HStack(spacing: 8) {
            if session.phase == .listening, !session.listener.partial.isEmpty {
                Button { session.listener.finishNow() } label: { Label("Send", systemImage: "arrow.up.circle.fill") }
                    .buttonStyle(.borderedProminent).tint(Theme.indigo)
                    .help("Send now instead of waiting for a pause")
            }
            if session.phase == .thinking || session.phase == .speaking {
                Button { session.interrupt() } label: { Label("Interrupt", systemImage: "hand.raised.fill") }
                    .buttonStyle(.bordered)
                    .keyboardShortcut(.escape, modifiers: [])
                    .help("Stop the tutor and talk (Esc)")
            }
            Menu {
                Picker("Language", selection: Binding(get: { session.language }, set: { session.setLanguage($0) })) {
                    ForEach(TutorLanguage.allCases) { Text($0.label).tag($0) }
                }
                .pickerStyle(.inline)
            } label: {
                Text(session.language.short).font(.callout.weight(.bold))
            }
            .menuIndicator(.hidden)
            .fixedSize()
            .help("Tutor language: English or 中文")
            Button { typing.toggle(); focused = typing } label: { Image(systemName: "keyboard") }
                .buttonStyle(.bordered).help("Type instead of talking")
            Button { session.toggleMute() } label: {
                Image(systemName: session.phase == .muted ? "mic.slash.fill" : "mic.fill")
            }
            .buttonStyle(.bordered)
            .disabled(session.phase == .thinking || session.phase == .speaking)
            .help(session.phase == .muted ? "Unmute" : "Mute")
            if let onEnd {
                Button(role: .destructive) { onEnd() } label: { Image(systemName: "xmark") }
                    .buttonStyle(.bordered).help("End voice session")
            }
        }
        .labelStyle(.iconOnly)
        .controlSize(.large)
    }

    private var quickAsks: [(String, String)] {
        let zh = session.language == .mandarin
        var out: [(String, String)] = []
        if session.problemCode != nil {
            out.append(zh ? ("讲讲这道题", "能不能用简单的话给我讲讲这道题在问什么？输入是什么，要输出什么？")
                          : ("Explain the problem", "Can you explain what this problem is asking, in simple words? What's the input and what do I output?"))
            out.append(zh ? ("讲一下样例", "能不能在白板上带我走一遍样例，解释为什么答案是这样？")
                          : ("Walk through the sample", "Can you walk me through the sample input on the board and show why the answer is what it is?"))
        }
        out.append(zh ? ("给个提示", "我卡住了，能给我一个小提示吗？") : ("Give me a hint", "I'm stuck. Can you give me a small hint?"))
        if session.problemCode != nil {
            out.append(zh ? ("看看我的代码", "能帮我看看我现在的代码哪里有问题吗？")
                          : ("Check my code", "Can you look at my current code and tell me what's wrong or missing?"))
        }
        out.append(zh ? ("再简单讲一遍", "我没听懂，能再讲简单一点吗？")
                      : ("Say that again simpler", "I didn't get that. Can you explain it again more simply?"))
        return out
    }

    private func sendTyped() {
        let t = typed
        typed = ""
        session.send(t)
    }

    private var statusTitle: String {
        switch session.phase {
        case .starting: session.listener.state.preparingMessage ?? "Starting microphone…"
        case .listening: session.listener.partial.isEmpty ? "Listening, go ahead" : "You"
        case .thinking: "Thinking…"
        case .speaking: "Tutor"
        case .muted: "Microphone off. Tap the orb to talk"
        }
    }

    private var statusColor: Color {
        switch session.phase {
        case .listening: Theme.mint
        case .thinking: Theme.amber
        case .speaking: Theme.indigo
        default: .secondary
        }
    }

    private var caption: String {
        switch session.phase {
        case .listening: session.listener.partial
        case .speaking: session.speaker.currentSentence
        case .thinking: session.lines.last(where: { $0.role == .student })?.text ?? ""
        default: ""
        }
    }
}

/// Animated status orb: reacts to the mic level while listening and pulses while the tutor talks.
struct VoiceOrb: View {
    let phase: VoiceTutor.Phase
    let level: Float
    let speaking: Bool

    var body: some View {
        let colors: [Color] = switch phase {
        case .listening: [Theme.mint, Theme.sky]
        case .thinking: [Theme.amber, Theme.coral]
        case .speaking: [Theme.indigo, .purple]
        default: [.gray, .gray.opacity(0.6)]
        }
        ZStack {
            Circle()
                .fill(colors[0].opacity(0.25))
                .scaleEffect(phase == .listening ? 1 + CGFloat(level) * 0.6 : 1)
                .animation(.easeOut(duration: 0.12), value: level)
            Circle()
                .fill(LinearGradient(colors: colors, startPoint: .topLeading, endPoint: .bottomTrailing))
                .padding(6)
                .phaseAnimator([1.0, phase == .speaking || phase == .thinking ? 1.12 : 1.0]) { v, s in
                    v.scaleEffect(s)
                } animation: { _ in .easeInOut(duration: 0.6) }
            Image(systemName: icon)
                .font(.system(size: 17, weight: .bold))
                .foregroundStyle(.white)
                .contentTransition(.symbolEffect(.replace))
        }
        .frame(width: 50, height: 50)
        .contentShape(.circle)
    }

    private var icon: String {
        switch phase {
        case .listening: "waveform"
        case .thinking: "ellipsis"
        case .speaking: "speaker.wave.2.fill"
        case .starting: "mic"
        case .muted: "mic.slash.fill"
        }
    }
}

/// Scrolling transcript of the voice session (code the tutor shows appears here).
struct VoiceTranscript: View {
    let session: VoiceTutor

    var body: some View {
        ScrollViewReader { proxy in
            ScrollView {
                LazyVStack(alignment: .leading, spacing: 12) {
                    if session.lines.isEmpty {
                        VStack(alignment: .leading, spacing: 6) {
                            Text("Talk to your tutor").font(.headline)
                            Text("Just start speaking, e.g. “I'm stuck on how to start this one” or “Can you draw a BFS on a small grid?”. Draw on the board and say “look at this” to get feedback on your idea.")
                                .font(.callout).foregroundStyle(.secondary)
                        }
                        .padding(.top, 8)
                    }
                    ForEach(session.lines) { line in
                        VStack(alignment: .leading, spacing: 4) {
                            HStack(spacing: 5) {
                                Text(line.role == .student ? "You" : "Tutor")
                                if line.sentBoard { Image(systemName: "photo").help("Board snapshot sent") }
                            }
                            .font(.caption.weight(.semibold))
                            .foregroundStyle(line.role == .student ? Theme.mint : Theme.indigo)
                            if line.role == .tutor {
                                if line.text.isEmpty { ProgressView().controlSize(.small) }
                                else { MarkdownView(text: line.text).textSelection(.enabled) }
                            } else {
                                Text(line.text).font(.callout)
                            }
                        }
                        .id(line.id)
                    }
                    Color.clear.frame(height: 1).id("end")
                }
                .padding()
            }
            .onChange(of: session.lines.last?.text) { withAnimation { proxy.scrollTo("end") } }
        }
    }
}
