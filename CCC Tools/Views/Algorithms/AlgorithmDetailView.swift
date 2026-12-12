import SwiftUI

struct AlgorithmDetailView: View {
    @Environment(AppState.self) private var app
    let algo: Algorithm

    @State private var running = false
    @State private var outcome: JudgeOutcome?

    var body: some View {
        let learned = app.progress.learned.contains(algo.id)
        ScrollView {
            VStack(alignment: .leading, spacing: 18) {
                // Header
                VStack(alignment: .leading, spacing: 8) {
                    HStack(spacing: 8) {
                        Pill(text: algo.level.label, color: Theme.indigo)
                        Pill(text: algo.time, icon: "clock", color: .secondary)
                    }
                    Text(algo.name).font(.largeTitle.bold())
                    Text(algo.summary).font(.body).foregroundStyle(.secondary)
                }

                // Actions
                HStack(spacing: 10) {
                    Button {
                        withAnimation(.spring(response: 0.4, dampingFraction: 0.6)) { app.progress.toggleLearned(algo.id) }
                    } label: {
                        Label(learned ? "Learned" : "Mark as learned", systemImage: learned ? "checkmark.circle.fill" : "circle")
                            .contentTransition(.symbolEffect(.replace))
                    }
                    .buttonStyle(.borderedProminent)
                    .tint(learned ? Theme.mint : Theme.indigo)
                    .sensoryFeedback(.success, trigger: learned)

                    Button {
                        Task {
                            app.askTutor(title: algo.name, context: algo.tutorContext,
                                         prompt: "Walk me through this \(algo.name) template line by line, and tell me which kinds of CCC problems should make me reach for it.",
                                         mode: .explain)
                        }
                    } label: {
                        Label("Explain with tutor", systemImage: "graduationcap")
                    }
                    .buttonStyle(.bordered)
                }

                // Notes
                VStack(alignment: .leading, spacing: 8) {
                    ForEach(algo.notes, id: \.self) { note in
                        HStack(alignment: .firstTextBaseline, spacing: 10) {
                            Image(systemName: "lightbulb.fill").foregroundStyle(Theme.amber).font(.caption)
                            Text(note).font(.subheadline)
                        }
                    }
                }
                .card(padding: 14, radius: 16)

                // Code
                VStack(alignment: .leading, spacing: 10) {
                    HStack {
                        Text("Template").font(.title3.bold())
                        Spacer()
                        #if os(macOS)
                        Button {
                            runSample()
                        } label: {
                            if running { ProgressView().controlSize(.small) }
                            else { Label("Run sample", systemImage: "play.fill") }
                        }
                        .buttonStyle(.bordered)
                        .disabled(running)
                        .keyboardShortcut("b", modifiers: .command)
                        #endif
                    }
                    CodeBlock(code: algo.cpp, language: "cpp")
                }

                // Sample I/O
                HStack(alignment: .top, spacing: 12) {
                    ioBox("Sample input", algo.sampleInput)
                    ioBox("Expected output", algo.sampleOutput)
                }

                if let outcome {
                    RunOutcomeView(outcome: outcome)
                        .transition(.move(edge: .bottom).combined(with: .opacity))
                }

                if !algo.problems.isEmpty {
                    VStack(alignment: .leading, spacing: 8) {
                        Text("Practice it").font(.title3.bold())
                        ForEach(algo.problems, id: \.code) { ref in
                            Button { app.openProblem(ref.code) } label: {
                                HStack {
                                    Text(CCCInfo(code: ref.code).map { "CCC '\(String($0.year).suffix(2)) \($0.label)" } ?? ref.code.uppercased())
                                        .font(.caption.weight(.bold).monospaced())
                                        .foregroundStyle(Theme.indigo)
                                        .frame(width: 96, alignment: .leading)
                                    Text(ref.name).foregroundStyle(.primary)
                                    Spacer()
                                    if app.problems.solved.contains(ref.code) {
                                        Image(systemName: "checkmark.circle.fill").foregroundStyle(Theme.mint)
                                    }
                                    Image(systemName: "chevron.right").font(.caption).foregroundStyle(.tertiary)
                                }
                                .padding(12)
                                .background(.quaternary.opacity(0.4), in: .rect(cornerRadius: 12))
                            }
                            .buttonStyle(PressableStyle())
                        }
                    }
                }
            }
            .padding()
            .frame(maxWidth: 860, alignment: .leading)
            .frame(maxWidth: .infinity)
            .animation(.snappy, value: outcome)
        }
        .navigationTitle(algo.name)
        .inlineTitle()
    }

    private func ioBox(_ title: String, _ text: String) -> some View {
        VStack(alignment: .leading, spacing: 6) {
            Text(title).font(.caption.weight(.semibold)).foregroundStyle(.secondary)
            Text(text.trimmingCharacters(in: .newlines))
                .font(.system(.callout, design: .monospaced))
                .textSelection(.enabled)
                .frame(maxWidth: .infinity, alignment: .leading)
                .padding(10)
                .background(.quaternary.opacity(0.4), in: .rect(cornerRadius: 10))
        }
        .frame(maxWidth: .infinity)
    }

    private func runSample() {
        #if os(macOS)
        running = true
        Task {
            outcome = await LocalJudge.run(source: algo.cpp, cases: [("Sample", algo.sampleInput, algo.sampleOutput)])
            running = false
        }
        #endif
    }
}
