import SwiftUI

/// Your DMOJ submissions to one problem (from DMOJ itself, so older ones made on the website show up too).
/// Tap one to read its code, load it into the editor, or see the judge's results.
struct PastSubmissionsView: View {
    @Environment(AppState.self) private var app
    let code: String
    /// Replaces the editor's code.
    let onOpenInEditor: (String) -> Void

    @State private var items: [SubmissionSummary] = []
    @State private var loading = false
    @State private var error: String?
    @State private var open: SubmissionSummary?

    private var username: String? {
        let name = app.settings.dmojAccount ?? app.settings.dmojUsername
        return name.isEmpty ? nil : name
    }

    /// Submissions made from the app that DMOJ hasn't listed yet.
    private var pendingLocal: [SubmissionRecord] {
        app.problems.submissions.filter { rec in rec.problem == code && !items.contains { $0.id == rec.id } }
    }

    var body: some View {
        Group {
            if username == nil {
                ContentUnavailableView {
                    Label("Sign in to see your submissions", systemImage: "person.crop.circle.badge.questionmark")
                } description: {
                    Text("Your past code for this problem comes from your DMOJ account.")
                } actions: {
                    Button("Open Settings") { app.showSettings = true }.buttonStyle(.borderedProminent)
                }
            } else if items.isEmpty && pendingLocal.isEmpty {
                if loading {
                    ProgressView("Loading your submissions…").frame(maxWidth: .infinity, maxHeight: .infinity)
                } else if let error {
                    ContentUnavailableView("Couldn't load submissions", systemImage: "wifi.exclamationmark",
                                           description: Text(error))
                } else {
                    ContentUnavailableView("No submissions yet", systemImage: "tray",
                                           description: Text("You haven't submitted to this problem on DMOJ."))
                }
            } else {
                List {
                    ForEach(pendingLocal) { rec in
                        row(result: rec.result, id: rec.id, language: rec.language, date: rec.date, points: rec.points,
                            time: nil, pending: true)
                    }
                    ForEach(items) { s in
                        Button { open = s } label: {
                            row(result: s.result, id: s.id, language: s.language, date: s.submitted, points: s.points,
                                time: s.time, pending: false)
                        }
                        .buttonStyle(.plain)
                    }
                }
                .scrollContentBackground(.hidden)
                .overlay(alignment: .top) { if loading { ProgressView().controlSize(.small).padding(4) } }
            }
        }
        .task(id: app.problems.submissions.count) { await load() }
        .refreshable { await load() }
        .sheet(item: $open) { s in
            SubmissionSourceView(summary: s, problemPoints: app.problems.summary(for: code)?.points) { src in
                onOpenInEditor(src)
            }
        }
    }

    private func row(result: String?, id: Int, language: String, date: Date?, points: Double?,
                     time: Double?, pending: Bool) -> some View {
        HStack(spacing: 10) {
            Text(result ?? "…")
                .font(.caption.weight(.heavy))
                .foregroundStyle(.white)
                .frame(width: 44, height: 28)
                .background(Theme.verdictColor(result).gradient, in: .rect(cornerRadius: 8))
            VStack(alignment: .leading, spacing: 2) {
                Text("#\(String(id)) · \(language)").font(.subheadline.weight(.medium))
                Group {
                    if pending { Text("Judging…") }
                    else if let date { Text(date, format: .dateTime.year().month().day().hour().minute()) }
                }
                .font(.caption).foregroundStyle(.secondary)
            }
            Spacer()
            VStack(alignment: .trailing, spacing: 2) {
                if let points {
                    Text("\(points.formatted(.number.precision(.fractionLength(0...1)))) pts")
                        .font(.caption.monospacedDigit().weight(.semibold))
                }
                if let time { Text(String(format: "%.2fs", time)).font(.caption2.monospacedDigit()).foregroundStyle(.secondary) }
            }
            if !pending { Image(systemName: "chevron.right").font(.caption).foregroundStyle(.tertiary) }
        }
        .contentShape(.rect)
    }

    private func load() async {
        guard let username else { return }
        loading = true
        defer { loading = false }
        do {
            let list = try await DMOJClient.shared.submissions(user: username, problem: code)
            withAnimation(.snappy) { items = list }
            error = nil
        } catch {
            self.error = error.localizedDescription
        }
    }
}

/// Shows the code of one past submission.
struct SubmissionSourceView: View {
    @Environment(AppState.self) private var app
    @Environment(\.dismiss) private var dismiss
    @Environment(\.openURL) private var openURL
    let summary: SubmissionSummary
    let problemPoints: Double?
    let onOpenInEditor: (String) -> Void

    @State private var source: String?
    @State private var error: String?
    @State private var confirmReplace = false
    @State private var showResults = false

    var body: some View {
        NavigationStack {
            VStack(alignment: .leading, spacing: 12) {
                HStack(spacing: 8) {
                    Pill(text: summary.result ?? "?", icon: "flag.checkered", color: Theme.verdictColor(summary.result))
                    if let p = summary.points {
                        Pill(text: "\(p.formatted()) / \((problemPoints ?? 0).formatted()) pts", icon: "star", color: Theme.amber)
                    }
                    Pill(text: summary.language, icon: "chevron.left.forwardslash.chevron.right", color: Theme.sky)
                    if let d = summary.submitted {
                        Text(d, format: .dateTime.year().month().day().hour().minute())
                            .font(.caption).foregroundStyle(.secondary)
                    }
                    Spacer()
                }

                Group {
                    if let source {
                        ScrollView {
                            CodeBlock(code: source, language: summary.isCpp ? "cpp" : "")
                        }
                    } else if let error {
                        ContentUnavailableView {
                            Label("Couldn't load the code", systemImage: "lock.doc")
                        } description: {
                            Text(error)
                        } actions: {
                            Button("Open Settings") { dismiss(); app.showSettings = true }
                        }
                    } else {
                        ProgressView("Loading code from DMOJ…").frame(maxWidth: .infinity, maxHeight: .infinity)
                    }
                }
                .frame(maxHeight: .infinity)
            }
            .padding()
            .navigationTitle("Submission #\(String(summary.id))")
            .inlineTitle()
            .toolbar {
                ToolbarItem(placement: .cancellationAction) { Button("Close") { dismiss() } }
                ToolbarItemGroup(placement: .primaryAction) {
                    Button { showResults = true } label: { Label("Test results", systemImage: "checklist") }
                        .help("See the judge's result for each test case")
                    Button { if let source { Clipboard.copy(source) } } label: { Label("Copy", systemImage: "doc.on.doc") }
                        .disabled(source == nil)
                    Button { openURL(DMOJClient.submissionURL(summary.id)) } label: { Label("View on DMOJ", systemImage: "safari") }
                }
                ToolbarItem(placement: .confirmationAction) {
                    Button("Open in editor") { confirmReplace = true }
                        .disabled(source == nil)
                        .help("Replace the code in the editor with this submission")
                }
            }
            .confirmationDialog("Replace the code in the editor with submission #\(String(summary.id))?",
                                isPresented: $confirmReplace) {
                Button("Replace editor code", role: .destructive) {
                    if let source { onOpenInEditor(source) }
                    dismiss()
                }
            } message: {
                Text(summary.isCpp ? "Your current code will be overwritten." :
                     "This submission is \(summary.language), not C++. Your current code will be overwritten.")
            }
            .sheet(isPresented: $showResults) {
                SubmissionResultView(submissionID: summary.id, problem: summary.problem,
                                     languageKey: summary.language, source: source ?? "")
            }
        }
        .frame(minWidth: 640, minHeight: 560)
        .task {
            do { source = try await DMOJClient.shared.source(summary.id) }
            catch { self.error = error.localizedDescription }
        }
    }
}
