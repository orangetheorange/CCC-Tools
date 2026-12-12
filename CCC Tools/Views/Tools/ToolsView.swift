import SwiftUI

private enum ToolKind: String, Hashable, CaseIterable, Identifiable {
    case timer, complexity, cheatsheet
    var id: String { rawValue }
    var title: String {
        switch self {
        case .timer: "Mock Contest Timer"
        case .complexity: "Complexity Estimator"
        case .cheatsheet: "Contest Cheat Sheet"
        }
    }
    var subtitle: String {
        switch self {
        case .timer: "3 hours, like the real CCC"
        case .complexity: "Will my solution pass?"
        case .cheatsheet: "Fast I/O, limits, gotchas"
        }
    }
    var icon: String {
        switch self {
        case .timer: "timer"
        case .complexity: "speedometer"
        case .cheatsheet: "list.bullet.clipboard"
        }
    }
    var colors: [Color] {
        switch self {
        case .timer: [.pink, Theme.indigo]
        case .complexity: [Theme.sky, Theme.mint]
        case .cheatsheet: [Theme.amber, Theme.coral]
        }
    }
}

struct ToolsView: View {
    @Namespace private var zoom

    var body: some View {
        NavigationStack {
            ScrollView {
                LazyVGrid(columns: [GridItem(.adaptive(minimum: 260), spacing: 14)], spacing: 14) {
                    ForEach(Array(ToolKind.allCases.enumerated()), id: \.element) { i, tool in
                        NavigationLink(value: tool) {
                            VStack(alignment: .leading, spacing: 14) {
                                Image(systemName: tool.icon)
                                    .font(.title)
                                    .foregroundStyle(.white)
                                    .frame(width: 56, height: 56)
                                    .background(LinearGradient(colors: tool.colors, startPoint: .topLeading, endPoint: .bottomTrailing),
                                                in: .rect(cornerRadius: 16))
                                Text(tool.title).font(.headline).foregroundStyle(.primary)
                                Text(tool.subtitle).font(.subheadline).foregroundStyle(.secondary)
                            }
                            .card(padding: 18)
                        }
                        .buttonStyle(PressableStyle())
                        .matchedTransitionSource(id: tool, in: zoom)
                        .appearAnimation(index: i)
                    }
                }
                .padding()
            }
            .navigationTitle("Tools")
            .toolbar { SettingsToolbarButton() }
            .navigationDestination(for: ToolKind.self) { tool in
                Group {
                    switch tool {
                    case .timer: ContestTimerView()
                    case .complexity: ComplexityEstimatorView()
                    case .cheatsheet: CheatSheetView()
                    }
                }
                .navigationTitle(tool.title)
                .inlineTitle()
                #if os(iOS)
                .navigationTransition(.zoom(sourceID: tool, in: zoom))
                #endif
            }
        }
    }
}

// MARK: - Contest timer

struct ContestTimerView: View {
    @AppStorage("timerEnd") private var endStamp: Double = 0          // when running
    @AppStorage("timerRemaining") private var pausedRemaining: Double = 3 * 3600
    @AppStorage("timerDuration") private var duration: Double = 3 * 3600

    private var running: Bool { endStamp > Date.now.timeIntervalSince1970 - 1 && endStamp != 0 }

    var body: some View {
        TimelineView(.periodic(from: .now, by: 1)) { ctx in
            let remaining = running ? max(0, endStamp - ctx.date.timeIntervalSince1970) : pausedRemaining
            let progress = remaining / duration
            VStack(spacing: 32) {
                ZStack {
                    ProgressRing(progress: progress, lineWidth: 18,
                                 gradient: AngularGradient(colors: remaining < 900 ? [Theme.coral, Theme.amber, Theme.coral] : [Theme.indigo, Theme.sky, Theme.mint, Theme.indigo],
                                                           center: .center))
                    VStack(spacing: 6) {
                        Text(format(remaining))
                            .font(.system(size: 54, weight: .bold, design: .rounded))
                            .monospacedDigit()
                            .contentTransition(.numericText(countsDown: true))
                            .animation(.snappy, value: Int(remaining))
                        Text(running ? "Contest in progress" : remaining <= 0 ? "Time's up — pencils down!" : "Ready")
                            .font(.subheadline).foregroundStyle(.secondary)
                    }
                }
                .frame(width: 300, height: 300)
                .padding(.top, 20)

                HStack(spacing: 16) {
                    Button {
                        withAnimation(.snappy) {
                            if running {
                                pausedRemaining = max(0, endStamp - Date.now.timeIntervalSince1970)
                                endStamp = 0
                            } else if pausedRemaining > 0 {
                                endStamp = Date.now.timeIntervalSince1970 + pausedRemaining
                            }
                        }
                    } label: {
                        Label(running ? "Pause" : "Start", systemImage: running ? "pause.fill" : "play.fill")
                            .contentTransition(.symbolEffect(.replace))
                            .frame(width: 120)
                    }
                    .buttonStyle(GradientButtonStyle())

                    Button {
                        withAnimation(.snappy) { endStamp = 0; pausedRemaining = duration }
                    } label: {
                        Label("Reset", systemImage: "arrow.counterclockwise").frame(width: 100)
                    }
                    .buttonStyle(.bordered)
                    .controlSize(.large)
                }

                if !running {
                    Picker("Length", selection: Binding(get: { duration }, set: { duration = $0; pausedRemaining = $0 })) {
                        Text("1 h").tag(3600.0)
                        Text("2 h").tag(7200.0)
                        Text("3 h (CCC)").tag(10800.0)
                    }
                    .pickerStyle(.segmented)
                    .frame(maxWidth: 320)
                    .transition(.opacity)
                }

                VStack(alignment: .leading, spacing: 8) {
                    Label("Read all 5 problems in the first 10 minutes.", systemImage: "1.circle")
                    Label("Bank partial marks: subtasks count on the CCC.", systemImage: "2.circle")
                    Label("Don't sink an hour into one problem — rotate.", systemImage: "3.circle")
                }
                .font(.subheadline)
                .foregroundStyle(.secondary)
                .card()
                .frame(maxWidth: 460)
            }
            .padding()
            .frame(maxWidth: .infinity)
        }
    }

    private func format(_ t: Double) -> String {
        let s = Int(t.rounded(.up))
        return String(format: "%d:%02d:%02d", s / 3600, s % 3600 / 60, s % 60)
    }
}

// MARK: - Complexity estimator

struct ComplexityEstimatorView: View {
    @State private var exponent: Double = 5.3   // log10(N)
    @State private var seconds: Double = 1

    private var n: Double { pow(10, exponent) }

    private let rows: [(String, (Double) -> Double, String)] = [
        ("O(1) / O(log n)", { log2(max($0, 2)) }, "Math formula, binary search"),
        ("O(√n)", { sqrt($0) }, "Divisor enumeration"),
        ("O(n)", { $0 }, "One pass, two pointers, BFS/DFS"),
        ("O(n log n)", { $0 * log2(max($0, 2)) }, "Sorting, Dijkstra, BIT/segment tree"),
        ("O(n √n)", { $0 * sqrt($0) }, "Sqrt decomposition"),
        ("O(n²)", { $0 * $0 }, "All pairs, 2D DP"),
        ("O(n³)", { $0 * $0 * $0 }, "Floyd–Warshall, interval DP"),
        ("O(2ⁿ · n)", { $0 > 60 ? .infinity : pow(2, $0) * $0 }, "Bitmask DP, subsets"),
        ("O(n!)", { $0 > 20 ? .infinity : tgamma($0 + 1) }, "All permutations"),
    ]

    var body: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: 18) {
                VStack(alignment: .leading, spacing: 10) {
                    Text("Input size N").font(.headline)
                    Text(formatN(n))
                        .font(.system(size: 44, weight: .bold, design: .rounded))
                        .monospacedDigit()
                        .contentTransition(.numericText())
                        .animation(.snappy, value: formatN(n))
                    Slider(value: $exponent, in: 0.7...9, step: 0.05)
                    HStack {
                        ForEach([("20", 1.301), ("500", 2.699), ("5000", 3.699), ("10⁵", 5.0), ("2·10⁵", 5.301), ("10⁶", 6.0), ("10⁹", 9.0)], id: \.0) { label, e in
                            Button(label) { withAnimation(.snappy) { exponent = e } }
                                .buttonStyle(.bordered)
                                .controlSize(.small)
                        }
                    }
                    Stepper("Time limit: \(seconds.formatted())s", value: $seconds, in: 0.5...5, step: 0.5)
                        .font(.subheadline)
                }
                .card()

                VStack(spacing: 8) {
                    ForEach(rows, id: \.0) { name, f, examples in
                        let ops = f(n)
                        let budget = 1e8 * seconds
                        let ratio = ops / budget
                        let color: Color = ratio <= 0.5 ? Theme.mint : ratio <= 3 ? Theme.amber : Theme.coral
                        HStack(spacing: 12) {
                            Image(systemName: ratio <= 0.5 ? "checkmark.circle.fill" : ratio <= 3 ? "exclamationmark.circle.fill" : "xmark.circle.fill")
                                .foregroundStyle(color)
                                .font(.title3)
                                .contentTransition(.symbolEffect(.replace))
                            VStack(alignment: .leading, spacing: 2) {
                                Text(name).font(.headline.monospaced())
                                Text(examples).font(.caption).foregroundStyle(.secondary)
                            }
                            Spacer()
                            Text(ops.isFinite ? "≈ " + formatN(ops) : "∞").font(.caption.monospacedDigit()).foregroundStyle(.secondary)
                        }
                        .padding(12)
                        .background(color.opacity(0.08), in: .rect(cornerRadius: 14))
                        .animation(.smooth, value: color)
                    }
                }

                Text("Rule of thumb: about 10⁸ simple operations per second in C++. Aim for a count well under that, since constant factors add up.")
                    .font(.footnote).foregroundStyle(.secondary)
            }
            .padding()
            .frame(maxWidth: 720)
            .frame(maxWidth: .infinity)
        }
    }

    private func formatN(_ x: Double) -> String {
        if x >= 1e15 { return String(format: "%.1e", x) }
        if x >= 1e6 { return String(format: "%.2g", x).replacingOccurrences(of: "e+0", with: "e").replacingOccurrences(of: "e+", with: "e") }
        return Int(x.rounded()).formatted()
    }
}

// MARK: - Cheat sheet

struct CheatSheetView: View {
    var body: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: 16) {
                block("Fast input/output", "bolt") {
                    CodeBlock(code: Workspace.starter, language: "cpp")
                }
                block("Integer limits", "number") {
                    MarkdownView(text: """
                    - `int` holds up to about **2.1 × 10⁹** — sums and products of big numbers need `long long` (about **9.2 × 10¹⁸**).
                    - `n * (n - 1) / 2` with n = 10⁵ overflows `int`. Cast first: `1LL * n * (n - 1) / 2`.
                    - Comparing floating-point numbers: use integers or a tolerance (`1e-9`).
                    """)
                }
                block("Memory", "memorychip") {
                    MarkdownView(text: """
                    - 10⁶ `int` ≈ 4 MB, 10⁶ `long long` ≈ 8 MB. A 5000 × 5000 `int` table is 100 MB, which is too much for most limits.
                    - Global arrays are zero-initialised and avoid stack overflow.
                    - Prefer `vector` over `map` when keys are small integers: it's much faster.
                    """)
                }
                block("CCC strategy", "flag.checkered") {
                    MarkdownView(text: """
                    - Each problem has subtasks. A brute force that passes the small cases is worth real points.
                    - Write the brute force first, then use it to **stress test** your fast solution.
                    - Re-read the output format: spacing, newlines, "-1 if impossible".
                    - Test edge cases: N = 1, all elements equal, maximum values, disconnected graphs.
                    """)
                }
            }
            .padding()
            .frame(maxWidth: 820)
            .frame(maxWidth: .infinity)
        }
    }

    private func block<C: View>(_ title: String, _ icon: String, @ViewBuilder _ content: () -> C) -> some View {
        VStack(alignment: .leading, spacing: 12) {
            SectionHeader(title: title, icon: icon)
            content()
        }
        .card()
    }
}
