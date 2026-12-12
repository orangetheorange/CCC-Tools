import SwiftUI

struct TutorView: View {
    @Environment(AppState.self) private var app
    @State private var showHistory = false

    var body: some View {
        NavigationStack {
            ChatView()
                .navigationTitle(app.tutor.current?.title ?? "AI Tutor")
                .inlineTitle()
                .toolbar {
                    ToolbarItem(placement: .navigation) {
                        Button { showHistory = true } label: { Image(systemName: "clock.arrow.circlepath") }
                            .help("Past chats")
                    }
                    ToolbarItem(placement: .primaryAction) {
                        Button {
                            Task {
                                await app.startVoice(problem: nil)
                                app.showVoiceSheet = true
                            }
                        } label: { Label("Voice + whiteboard", systemImage: "waveform.circle.fill") }
                        .help("Talk to the tutor with a shared whiteboard")
                    }
                    ToolbarItem(placement: .primaryAction) {
                        Button {
                            app.tutor.newConversation()
                        } label: { Image(systemName: "square.and.pencil") }
                        .help("New chat")
                    }
                    SettingsToolbarButton()
                }
                .sheet(isPresented: Bindable(app).showVoiceSheet) {
                    if let v = app.voice { VoiceSessionView(session: v) }
                }
                .sheet(isPresented: $showHistory) {
                    ConversationListView()
                        .presentationDetents([.medium, .large])
                }
        }
    }
}

private struct ConversationListView: View {
    @Environment(AppState.self) private var app
    @Environment(\.dismiss) private var dismiss

    var body: some View {
        NavigationStack {
            List {
                ForEach(app.tutor.conversations) { c in
                    Button {
                        app.tutor.select(c.id)
                        dismiss()
                    } label: {
                        VStack(alignment: .leading, spacing: 3) {
                            HStack {
                                Text(c.title).font(.body.weight(.medium)).lineLimit(1)
                                if c.id == app.tutor.currentID {
                                    Image(systemName: "checkmark").foregroundStyle(Theme.indigo)
                                }
                            }
                            Text("\(c.messages.count) messages · \(c.updated.formatted(.relative(presentation: .named)))")
                                .font(.caption).foregroundStyle(.secondary)
                        }
                    }
                    .buttonStyle(.plain)
                    .swipeActions {
                        Button(role: .destructive) { app.tutor.delete(c.id) } label: { Label("Delete", systemImage: "trash") }
                    }
                    .contextMenu {
                        Button(role: .destructive) { app.tutor.delete(c.id) } label: { Label("Delete", systemImage: "trash") }
                    }
                }
            }
            .overlay {
                if app.tutor.conversations.isEmpty {
                    EmptyStateView(icon: "bubble.left.and.bubble.right", title: "No chats yet", message: "Start one from the Tutor tab.")
                }
            }
            .navigationTitle("Chats")
            .toolbar { ToolbarItem(placement: .confirmationAction) { Button("Done") { dismiss() } } }
        }
        .frame(minWidth: 380, minHeight: 420)
    }
}

private struct ChatView: View {
    @Environment(AppState.self) private var app
    @State private var draft = ""
    @FocusState private var focused: Bool

    var body: some View {
        let tutor = app.tutor
        let messages = tutor.current?.messages ?? []

        ScrollViewReader { proxy in
            ScrollView {
                LazyVStack(alignment: .leading, spacing: 14) {
                    if messages.isEmpty {
                        WelcomeView { prompt in
                            draft = prompt
                            focused = true
                        }
                        .padding(.top, 30)
                    }
                    if let ctx = tutor.current?.context, !messages.isEmpty {
                        Label(ctx.components(separatedBy: "\n").first ?? ctx, systemImage: "paperclip")
                            .font(.caption)
                            .foregroundStyle(.secondary)
                            .lineLimit(2)
                            .padding(10)
                            .background(.quaternary.opacity(0.4), in: .rect(cornerRadius: 12))
                    }
                    ForEach(messages) { msg in
                        MessageBubble(message: msg,
                                      isStreaming: tutor.isStreaming && msg.id == messages.last?.id,
                                      activity: msg.id == messages.last?.id ? tutor.activity : nil)
                            .id(msg.id)
                            .transition(.asymmetric(
                                insertion: .move(edge: .bottom).combined(with: .opacity).combined(with: .scale(scale: 0.96, anchor: msg.role == .user ? .bottomTrailing : .bottomLeading)),
                                removal: .opacity))
                    }
                    if let error = tutor.error {
                        ErrorBanner(message: error) {
                            if !app.settings.tutorReady { app.showSettings = true }
                            tutor.error = nil
                        }
                        .transition(.move(edge: .bottom).combined(with: .opacity))
                    }
                    Color.clear.frame(height: 1).id("bottom")
                }
                .padding()
                .frame(maxWidth: 820)
                .frame(maxWidth: .infinity)
            }
            .scrollDismissesKeyboard(.interactively)
            .onChange(of: messages.last?.text) {
                withAnimation(.smooth(duration: 0.25)) { proxy.scrollTo("bottom", anchor: .bottom) }
            }
            .onChange(of: messages.count) {
                withAnimation(.smooth) { proxy.scrollTo("bottom", anchor: .bottom) }
            }
            .onAppear { proxy.scrollTo("bottom", anchor: .bottom) }
        }
        .safeAreaInset(edge: .bottom) {
            InputBar(draft: $draft, focused: $focused)
        }
    }
}

private struct WelcomeView: View {
    @Environment(AppState.self) private var app
    let pick: (String) -> Void

    private let suggestions: [(String, String)] = [
        ("speedometer", "N ≤ 200,000 — which complexities will pass in 1 second?"),
        ("map", "Give me a 4-week CCC Senior study plan, S1 to S4."),
        ("point.3.connected.trianglepath.dotted", "When should I use BFS instead of Dijkstra?"),
        ("tablecells", "How do I come up with the DP state for a problem?"),
    ]

    var body: some View {
        VStack(spacing: 20) {
            ZStack {
                Circle().fill(Theme.brand).frame(width: 84, height: 84)
                    .shadow(color: Theme.indigo.opacity(0.5), radius: 20, y: 8)
                Image(systemName: "graduationcap.fill").font(.system(size: 36)).foregroundStyle(.white)
                    .symbolEffect(.wiggle, options: .nonRepeating)
            }
            VStack(spacing: 6) {
                Text("Your CCC tutor").font(.title.bold())
                Text("Hints first, full solutions only when you ask. Paste code for a review, or open a problem and tap **Ask tutor**.")
                    .font(.subheadline).foregroundStyle(.secondary).multilineTextAlignment(.center)
                    .frame(maxWidth: 440)
            }
            if !app.settings.tutorReady {
                Button { app.showSettings = true } label: {
                    Label(app.settings.tutorBackend == .claudeCode ? "Set up Claude Code to start" : "Add your Claude API key to start",
                          systemImage: app.settings.tutorBackend == .claudeCode ? "terminal.fill" : "key.fill")
                }
                .buttonStyle(GradientButtonStyle())
            } else if app.settings.tutorBackend == .claudeCode {
                Label("Running on Claude Code on this Mac", systemImage: "terminal")
                    .font(.caption).foregroundStyle(.secondary)
            }
            LazyVGrid(columns: [GridItem(.adaptive(minimum: 250), spacing: 10)], spacing: 10) {
                ForEach(Array(suggestions.enumerated()), id: \.offset) { i, s in
                    Button { pick(s.1) } label: {
                        HStack(alignment: .top, spacing: 10) {
                            Image(systemName: s.0).foregroundStyle(Theme.brand).frame(width: 22)
                            Text(s.1).font(.subheadline).foregroundStyle(.primary).multilineTextAlignment(.leading)
                            Spacer(minLength: 0)
                        }
                        .card(padding: 14, radius: 16)
                    }
                    .buttonStyle(PressableStyle())
                    .appearAnimation(index: i + 1)
                }
            }
        }
        .frame(maxWidth: .infinity)
    }
}

private struct MessageBubble: View {
    let message: ChatMessage
    let isStreaming: Bool
    let activity: String?

    var body: some View {
        HStack(alignment: .top, spacing: 10) {
            if message.role == .user { Spacer(minLength: 60) }
            else {
                Image(systemName: "graduationcap.fill")
                    .font(.caption)
                    .foregroundStyle(.white)
                    .frame(width: 28, height: 28)
                    .background(Theme.brand, in: .circle)
            }

            VStack(alignment: .leading, spacing: 8) {
                if message.role == .user {
                    Text(message.text)
                        .textSelection(.enabled)
                        .foregroundStyle(.white)
                        .padding(.horizontal, 14).padding(.vertical, 10)
                        .background(Theme.brand, in: .rect(cornerRadius: 20))
                } else {
                    if message.text.isEmpty {
                        TypingIndicator(label: activity ?? "Thinking…")
                    } else {
                        MarkdownView(text: message.text)
                            .textSelection(.enabled)
                        if isStreaming, let activity {
                            TypingIndicator(label: activity)
                        }
                    }
                    if let note = message.note {
                        Label(note, systemImage: "info.circle").font(.caption).foregroundStyle(.secondary)
                    }
                    if !isStreaming && !message.text.isEmpty {
                        Button {
                            Clipboard.copy(message.text)
                        } label: {
                            Label("Copy", systemImage: "doc.on.doc").font(.caption)
                        }
                        .buttonStyle(.plain)
                        .foregroundStyle(.tertiary)
                    }
                }
            }
            .frame(maxWidth: message.role == .user ? 560 : .infinity, alignment: message.role == .user ? .trailing : .leading)

            if message.role == .assistant { Spacer(minLength: 0) }
        }
    }
}

private struct TypingIndicator: View {
    let label: String

    var body: some View {
        HStack(spacing: 8) {
            PhaseAnimator([0, 1, 2]) { phase in
                HStack(spacing: 4) {
                    ForEach(0..<3) { i in
                        Circle()
                            .fill(Theme.brand)
                            .frame(width: 7, height: 7)
                            .scaleEffect(phase == i ? 1.3 : 0.7)
                            .opacity(phase == i ? 1 : 0.4)
                    }
                }
            } animation: { _ in .easeInOut(duration: 0.35) }
            Text(label).font(.caption).foregroundStyle(.secondary)
                .contentTransition(.opacity)
                .animation(.smooth, value: label)
        }
        .padding(.horizontal, 12).padding(.vertical, 8)
        .background(.quaternary.opacity(0.4), in: .capsule)
    }
}

private struct ErrorBanner: View {
    let message: String
    let action: () -> Void

    var body: some View {
        HStack(alignment: .top, spacing: 10) {
            Image(systemName: "exclamationmark.triangle.fill").foregroundStyle(Theme.coral)
            Text(message).font(.subheadline)
            Spacer()
            Button("OK", action: action).font(.subheadline.weight(.semibold))
        }
        .padding(12)
        .background(Theme.coral.opacity(0.12), in: .rect(cornerRadius: 14))
    }
}

private struct InputBar: View {
    @Environment(AppState.self) private var app
    @Binding var draft: String
    var focused: FocusState<Bool>.Binding
    @Namespace private var ns

    var body: some View {
        @Bindable var tutor = app.tutor
        VStack(spacing: 8) {
            ScrollView(.horizontal, showsIndicators: false) {
                HStack(spacing: 6) {
                    ForEach(TutorMode.allCases) { mode in
                        let selected = tutor.mode == mode
                        Button {
                            withAnimation(.spring(response: 0.35, dampingFraction: 0.8)) { tutor.mode = mode }
                        } label: {
                            Label(mode.label, systemImage: mode.icon)
                                .font(.caption.weight(.semibold))
                                .padding(.horizontal, 11).padding(.vertical, 6)
                                .foregroundStyle(selected ? .white : .secondary)
                                .background {
                                    if selected { Capsule().fill(Theme.brand).matchedGeometryEffect(id: "mode", in: ns) }
                                }
                        }
                        .buttonStyle(.plain)
                    }
                }
                .padding(.horizontal, 4)
            }

            HStack(alignment: .bottom, spacing: 8) {
                TextField("Ask about a problem, paste code…", text: $draft, axis: .vertical)
                    .lineLimit(1...8)
                    .textFieldStyle(.plain)
                    .focused(focused)
                    .padding(.leading, 16)
                    .padding(.vertical, 13)
                    .frame(maxWidth: .infinity, alignment: .leading)
                    #if os(macOS)
                    // Return sends and keeps the cursor in the box; Shift-Return adds a new line.
                    .onKeyPress(.return, phases: .down) { press in
                        if press.modifiers.contains(.shift) || press.modifiers.contains(.option) {
                            draft += "\n"
                        } else {
                            send()
                        }
                        return .handled
                    }
                    #else
                    .onSubmit(send)
                    #endif

                Button {
                    if tutor.isStreaming { tutor.stop() } else { send() }
                } label: {
                    Image(systemName: tutor.isStreaming ? "stop.fill" : "arrow.up")
                        .font(.headline.bold())
                        .foregroundStyle(.white)
                        .frame(width: 36, height: 36)
                        .background(canSend || tutor.isStreaming ? AnyShapeStyle(Theme.brand) : AnyShapeStyle(Color.gray.opacity(0.4)), in: .circle)
                        .contentTransition(.symbolEffect(.replace))
                }
                .buttonStyle(PressableStyle())
                .disabled(!canSend && !tutor.isStreaming)
                .padding(6)
                .keyboardShortcut(.return, modifiers: .command)
                .help(tutor.isStreaming ? "Stop" : "Send (Return)")
            }
            // Clicking anywhere on the bar (not just on the text line) puts the cursor in the box.
            .contentShape(.rect(cornerRadius: 24))
            .onTapGesture { focused.wrappedValue = true }
            .glass(radius: 24)
        }
        .padding(.horizontal)
        .padding(.bottom, 8)
        .frame(maxWidth: 820)
        .frame(maxWidth: .infinity)
    }

    private var canSend: Bool { !draft.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty }

    private func send() {
        guard canSend, !app.tutor.isStreaming else { return }
        app.tutor.send(draft)
        withAnimation(.snappy) { draft = "" }
    }
}
