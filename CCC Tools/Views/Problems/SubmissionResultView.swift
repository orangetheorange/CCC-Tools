import SwiftUI

/// Live judging view: polls DMOJ and animates test cases in as they're graded.
struct SubmissionResultView: View {
    @Environment(AppState.self) private var app
    @Environment(\.dismiss) private var dismiss
    @Environment(\.openURL) private var openURL

    let submissionID: Int
    let problem: String
    let languageKey: String
    let source: String

    @State private var sub: SubmissionDetail?
    @State private var error: String?
    @State private var celebrate = 0

    private var flatCases: [(label: String, status: String, time: Double?)] {
        guard let sub else { return [] }
        var out: [(String, String, Double?)] = []
        for item in sub.cases {
            if item.type == "batch", let cases = item.cases {
                for (i, c) in cases.enumerated() {
                    out.append(("\(item.batchId ?? 0).\(i + 1)", c.status, c.time))
                }
            } else {
                out.append(("\(item.caseId ?? out.count + 1)", item.status ?? "?", item.time))
            }
        }
        return out
    }

    var body: some View {
        NavigationStack {
            ScrollView {
                VStack(spacing: 24) {
                    verdictBadge
                        .padding(.top, 12)

                    if let sub {
                        HStack(spacing: 12) {
                            metric("Points", "\((sub.casePoints ?? 0).formatted(.number.precision(.fractionLength(0...2))))/\((sub.caseTotal ?? 0).formatted())")
                            metric("Time", sub.time.map { String(format: "%.2fs", $0) } ?? "—")
                            metric("Memory", sub.memory.map { String(format: "%.1f MB", $0 / 1024) } ?? "—")
                        }
                        .transition(.opacity.combined(with: .move(edge: .bottom)))
                    }

                    if !flatCases.isEmpty {
                        VStack(alignment: .leading, spacing: 10) {
                            SectionHeader(title: "Test cases", icon: "square.grid.3x3.fill")
                            LazyVGrid(columns: [GridItem(.adaptive(minimum: 64), spacing: 8)], spacing: 8) {
                                ForEach(Array(flatCases.enumerated()), id: \.offset) { _, c in
                                    VStack(spacing: 2) {
                                        Text(c.status).font(.caption.weight(.heavy))
                                        Text(c.label).font(.caption2.monospaced()).opacity(0.8)
                                    }
                                    .foregroundStyle(.white)
                                    .frame(maxWidth: .infinity, minHeight: 48)
                                    .background(Theme.verdictColor(c.status).gradient, in: .rect(cornerRadius: 12))
                                    .transition(.scale(scale: 0.4).combined(with: .opacity))
                                    .help(c.time.map { String(format: "%.3fs", $0) } ?? "")
                                }
                            }
                        }
                        .card()
                    }

                    if let error {
                        Label(error, systemImage: "exclamationmark.triangle").foregroundStyle(Theme.coral)
                    }

                    if let sub, sub.isFinished {
                        actions(sub)
                            .transition(.move(edge: .bottom).combined(with: .opacity))
                    }
                }
                .padding()
                .animation(.spring(response: 0.45, dampingFraction: 0.75), value: flatCases.count)
                .animation(.spring(response: 0.5, dampingFraction: 0.8), value: sub?.status)
            }
            .navigationTitle("Submission #\(submissionID)")
            .inlineTitle()
            .toolbar {
                ToolbarItem(placement: .confirmationAction) { Button("Done") { dismiss() } }
                ToolbarItem(placement: .primaryAction) {
                    Button { openURL(DMOJClient.submissionURL(submissionID)) } label: { Image(systemName: "safari") }
                }
            }
        }
        .frame(minWidth: 420, minHeight: 520)
        .sensoryFeedback(.success, trigger: celebrate)
        .task { await poll() }
    }

    private var verdictBadge: some View {
        let finished = sub?.isFinished ?? false
        let code = finished ? (sub?.result ?? sub?.status ?? "?") : (sub?.status ?? "QU")
        let color = finished ? Theme.verdictColor(code) : Theme.sky
        return VStack(spacing: 14) {
            ZStack {
                Circle().fill(color.opacity(0.15)).frame(width: 150, height: 150)
                    .scaleEffect(finished ? 1 : 0.9)
                if !finished {
                    Circle()
                        .trim(from: 0, to: 0.7)
                        .stroke(Theme.brand, style: StrokeStyle(lineWidth: 6, lineCap: .round))
                        .frame(width: 130, height: 130)
                        .rotationEffect(.degrees(celebrateSpin))
                        .animation(.linear(duration: 1).repeatForever(autoreverses: false), value: celebrateSpin)
                }
                Circle().fill(color.gradient).frame(width: 110, height: 110)
                    .shadow(color: color.opacity(0.5), radius: 18, y: 6)
                Group {
                    if finished && code == "AC" {
                        Image(systemName: "checkmark").font(.system(size: 48, weight: .heavy))
                            .symbolEffect(.bounce, value: celebrate)
                    } else {
                        Text(code).font(.system(size: 32, weight: .heavy, design: .rounded))
                    }
                }
                .foregroundStyle(.white)
                .contentTransition(.symbolEffect(.replace))
            }
            Text(Verdict.name(code))
                .font(.title2.bold())
                .contentTransition(.opacity)
            if !finished {
                Text("Judging on DMOJ…").font(.subheadline).foregroundStyle(.secondary)
            }
        }
        .onAppear { celebrateSpin = 360 }
    }

    @State private var celebrateSpin: Double = 0

    private func metric(_ title: String, _ value: String) -> some View {
        VStack(spacing: 4) {
            Text(value).font(.headline.monospacedDigit()).contentTransition(.numericText())
            Text(title).font(.caption).foregroundStyle(.secondary)
        }
        .card(padding: 12, radius: 16)
    }

    @ViewBuilder private func actions(_ sub: SubmissionDetail) -> some View {
        if sub.result != "AC" {
            Button {
                dismiss()
                let failing = flatCases.first { $0.status != "AC" }
                app.askTutor(
                    title: "Debug: \(problem)",
                    context: "DMOJ problem \(problem): \(DMOJClient.problemURL(problem).absoluteString)\nVerdict: \(Verdict.name(sub.result ?? sub.status)) — \((sub.casePoints ?? 0).formatted())/\((sub.caseTotal ?? 0).formatted()) points" + (failing.map { "\nFirst failing case: \($0.label) (\($0.status))" } ?? ""),
                    prompt: "My submission got \(Verdict.name(sub.result ?? sub.status)). Help me figure out why — don't just rewrite it.\n\n```\n\(source)\n```")
                app.tutor.mode = .debug
            } label: {
                Label("Ask tutor why", systemImage: "ant")
            }
            .buttonStyle(GradientButtonStyle(gradient: LinearGradient(colors: [Theme.coral, Theme.amber], startPoint: .leading, endPoint: .trailing)))
        } else {
            Label("Nice work! Marked as solved.", systemImage: "party.popper.fill")
                .font(.headline)
                .foregroundStyle(Theme.mint)
        }
    }

    private func poll() async {
        for attempt in 0..<180 {
            do {
                let s = try await DMOJClient.shared.submission(submissionID)
                withAnimation { sub = s }
                if s.isFinished {
                    app.problems.record(SubmissionRecord(id: s.id, problem: problem, language: s.language, date: .now,
                                                         result: s.result ?? s.status, points: s.casePoints, total: s.caseTotal))
                    if s.result == "AC" {
                        app.problems.markSolvedLocally(problem)
                        celebrate += 1
                    }
                    return
                }
                error = nil
            } catch {
                if attempt > 3 { self.error = error.localizedDescription }
            }
            try? await Task.sleep(for: .seconds(attempt < 20 ? 1 : 2))
            if Task.isCancelled { return }
        }
    }
}
