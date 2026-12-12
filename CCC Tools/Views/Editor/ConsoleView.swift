import SwiftUI

/// Shows the result of a local g++ run: a compile error, or one row per sample with a verdict.
struct RunOutcomeView: View {
    let outcome: JudgeOutcome

    var body: some View {
        switch outcome {
        case .compileError(let msg):
            VStack(alignment: .leading, spacing: 8) {
                Label("Compilation error", systemImage: "xmark.octagon.fill")
                    .font(.headline).foregroundStyle(Theme.coral)
                OutputBox(text: msg, tint: Theme.coral)
            }
        case .results(let results, let warnings):
            VStack(alignment: .leading, spacing: 10) {
                summary(results)
                ForEach(results) { RunCaseRow(result: $0) }
                if !warnings.isEmpty {
                    DisclosureGroup {
                        OutputBox(text: warnings, tint: Theme.amber)
                    } label: {
                        Label("Compiler warnings", systemImage: "exclamationmark.triangle.fill")
                            .font(.subheadline.weight(.semibold)).foregroundStyle(Theme.amber)
                    }
                }
            }
        }
    }

    @ViewBuilder private func summary(_ results: [RunResult]) -> some View {
        let judged = results.filter { $0.verdict != .ran }
        let passed = judged.filter { $0.verdict == .ac }.count
        if !judged.isEmpty {
            let all = passed == judged.count
            Label(all ? "All \(judged.count) sample\(judged.count == 1 ? "" : "s") passed. Submit it!"
                      : "\(passed)/\(judged.count) samples passed",
                  systemImage: all ? "checkmark.seal.fill" : "xmark.seal.fill")
                .font(.headline)
                .foregroundStyle(all ? Theme.mint : Theme.coral)
                .contentTransition(.symbolEffect(.replace))
        }
    }
}

struct RunCaseRow: View {
    let result: RunResult
    @State private var open: Bool

    init(result: RunResult) {
        self.result = result
        _open = State(initialValue: result.verdict != .ac)
    }

    var body: some View {
        DisclosureGroup(isExpanded: $open.animation(.snappy)) {
            VStack(alignment: .leading, spacing: 8) {
                if !result.input.isEmpty { labeled("Input", result.input, .secondary) }
                if result.verdict == .wa, let exp = result.expected {
                    HStack(alignment: .top, spacing: 8) {
                        labeled("Expected", exp, Theme.mint)
                        labeled("Your output", result.output, Theme.coral)
                    }
                } else {
                    labeled("Output", result.output.isEmpty ? "(no output)" : result.output, .secondary)
                }
                if !result.stderr.isEmpty { labeled("stderr", result.stderr, Theme.amber) }
            }
            .padding(.top, 6)
        } label: {
            HStack(spacing: 10) {
                Text(result.verdict.rawValue)
                    .font(.caption.weight(.heavy))
                    .foregroundStyle(.white)
                    .frame(width: 42, height: 24)
                    .background(color.gradient, in: .rect(cornerRadius: 7))
                Text(result.title).font(.subheadline.weight(.medium))
                Spacer()
                Text(String(format: "%.0f ms", result.seconds * 1000))
                    .font(.caption.monospacedDigit()).foregroundStyle(.secondary)
            }
        }
        .padding(10)
        .background(color.opacity(0.07), in: .rect(cornerRadius: 12))
    }

    private var color: Color {
        switch result.verdict {
        case .ac: Theme.mint
        case .wa: Theme.coral
        case .rte: .purple
        case .tle: Theme.amber
        case .ran: Theme.sky
        }
    }

    private func labeled(_ title: String, _ text: String, _ tint: Color) -> some View {
        VStack(alignment: .leading, spacing: 4) {
            Text(title).font(.caption.weight(.semibold)).foregroundStyle(.secondary)
            OutputBox(text: text, tint: tint)
        }
        .frame(maxWidth: .infinity, alignment: .leading)
    }
}

struct OutputBox: View {
    let text: String
    var tint: Color = .secondary

    var body: some View {
        ScrollView(.horizontal) {
            Text(text.count > 20_000 ? String(text.prefix(20_000)) + "\n… (truncated)" : text)
                .font(.system(.caption, design: .monospaced))
                .textSelection(.enabled)
                .frame(maxWidth: .infinity, alignment: .leading)
                .padding(8)
        }
        .frame(maxHeight: 220)
        .background(tint.opacity(0.08), in: .rect(cornerRadius: 8))
        .overlay(RoundedRectangle(cornerRadius: 8).strokeBorder(tint.opacity(0.25)))
    }
}
