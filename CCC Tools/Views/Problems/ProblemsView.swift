import SwiftUI

/// Practice: every CCC Senior problem on DMOJ, filterable by S-level, grouped by year.
struct ProblemsView: View {
    @Environment(AppState.self) private var app
    @State private var query = ""
    @State private var hideSolved = false
    @AppStorage("practiceSort") private var sort: SortOrder = .pointsAscending

    enum SortOrder: String, CaseIterable, Identifiable {
        case pointsAscending, pointsDescending, newest
        var id: String { rawValue }
        var label: String {
            switch self {
            case .pointsAscending: "Points: easiest first"
            case .pointsDescending: "Points: hardest first"
            case .newest: "Year: newest first"
            }
        }
    }

    private var filtered: [ProblemSummary] {
        let q = query.lowercased().trimmingCharacters(in: .whitespaces)
        let solved = app.problems.solved
        return app.problems.ccc.filter { p in
            (app.practiceLevel == nil || p.ccc?.number == app.practiceLevel)
            && (!hideSolved || !solved.contains(p.code))
            && (q.isEmpty || p.code.contains(q) || p.name.lowercased().contains(q))
        }
    }

    /// Sections by question number (S1…S5), each sorted by DMOJ points.
    private var byNumber: [(number: Int, items: [ProblemSummary])] {
        Dictionary(grouping: filtered) { $0.ccc?.number ?? 0 }
            .map { ($0.key, sorted($0.value)) }
            .sorted { $0.number < $1.number }
    }

    private func sorted(_ items: [ProblemSummary]) -> [ProblemSummary] {
        items.sorted { a, b in
            let ya = a.ccc?.year ?? 0, yb = b.ccc?.year ?? 0
            switch sort {
            case .pointsAscending: return a.points != b.points ? a.points < b.points : ya > yb
            case .pointsDescending: return a.points != b.points ? a.points > b.points : ya > yb
            case .newest: return ya > yb
            }
        }
    }

    var body: some View {
        @Bindable var app = app
        NavigationStack(path: $app.practicePath) {
            List {
                Section {
                    levelPicker
                } footer: {
                    if let level = app.practiceLevel, level <= 4 {
                        Text(LevelPlan(level: level).detail)
                    } else if app.practiceLevel == 5 {
                        Text("S5 is beyond your target this year. Only try it for fun.")
                    }
                }
                .listRowBackground(Color.clear)
                .listRowInsets(EdgeInsets(top: 4, leading: 0, bottom: 4, trailing: 0))

                if app.problems.all.isEmpty {
                    Section {
                        if app.problems.isLoading {
                            HStack { Spacer(); ProgressView("Loading problems from DMOJ…"); Spacer() }
                                .padding(.vertical, 40)
                        } else {
                            ContentUnavailableView("No problems loaded", systemImage: "wifi.exclamationmark",
                                                   description: Text(app.problems.error ?? "Pull down to refresh."))
                        }
                    }
                } else {
                    ForEach(byNumber, id: \.number) { group in
                        Section {
                            ForEach(group.items) { p in
                                // A plain button (not NavigationLink): on the Mac, list links act like a
                                // selection and can push the wrong row or nothing.
                                Button { app.practicePath.append(p.code) } label: {
                                    HStack {
                                        ProblemRow(problem: p, solved: app.problems.solved.contains(p.code))
                                        Image(systemName: "chevron.right").font(.caption.weight(.semibold)).foregroundStyle(.tertiary)
                                    }
                                    .contentShape(.rect)
                                }
                                .buttonStyle(.plain)
                            }
                        } header: {
                            let solved = group.items.filter { app.problems.solved.contains($0.code) }.count
                            HStack(alignment: .firstTextBaseline) {
                                Text("S\(group.number)").font(.title3.bold()).foregroundStyle(.primary)
                                Text(group.number <= 3 ? "Full marks" : group.number == 4 ? "Partial marks" : "Bonus")
                                    .font(.caption.weight(.semibold))
                                    .foregroundStyle(group.number <= 3 ? Theme.indigo : group.number == 4 ? Theme.amber : .secondary)
                                Spacer()
                                Text("\(solved)/\(group.items.count) solved").monospacedDigit()
                            }
                            .textCase(nil)
                        }
                    }
                }
            }
            .animation(.smooth, value: filtered.map(\.code))
            .navigationTitle("Practice")
            .searchable(text: $query, prompt: "Search problems, e.g. escape room or ccc20s2")
            .refreshable {
                await app.problems.refresh()
                await app.problems.refreshUser(app.settings.dmojUsername)
            }
            .toolbar {
                ToolbarItem(placement: .automatic) {
                    Menu {
                        Picker("Sort", selection: $sort.animation(.snappy)) {
                            ForEach(SortOrder.allCases) { Text($0.label).tag($0) }
                        }
                        .pickerStyle(.inline)
                    } label: {
                        Label("Sort", systemImage: "arrow.up.arrow.down")
                    }
                    .help("Sort problems in each section")
                }
                ToolbarItem(placement: .automatic) {
                    Toggle(isOn: $hideSolved.animation(.snappy)) {
                        Label("Hide solved", systemImage: "eye.slash")
                    }
                    .help("Hide problems you've already solved")
                }
                SettingsToolbarButton()
            }
            .navigationDestination(for: String.self) { code in
                ProblemDetailView(code: code)
            }
        }
    }

    private var levelPicker: some View {
        @Bindable var app = app
        return Picker("Level", selection: $app.practiceLevel.animation(.snappy)) {
            Text("All").tag(Int?.none)
            ForEach(1...5, id: \.self) { n in Text("S\(n)").tag(Int?.some(n)) }
        }
        .pickerStyle(.segmented)
        .labelsHidden()
    }
}

struct ProblemRow: View {
    let problem: ProblemSummary
    let solved: Bool

    var body: some View {
        let level = problem.ccc?.number ?? 0
        HStack(spacing: 12) {
            ZStack {
                RoundedRectangle(cornerRadius: 10)
                    .fill(solved ? AnyShapeStyle(Theme.mint.gradient)
                                 : AnyShapeStyle(LinearGradient(colors: LevelPlan(level: min(max(level, 1), 4)).colors,
                                                                startPoint: .topLeading, endPoint: .bottomTrailing)))
                if solved {
                    Image(systemName: "checkmark").font(.headline.bold()).foregroundStyle(.white)
                } else {
                    Text(problem.ccc.map { "'" + String(format: "%02d", $0.year % 100) } ?? "?").font(.caption.weight(.heavy).monospaced()).foregroundStyle(.white)
                }
            }
            .frame(width: 38, height: 38)
            .opacity(level == 5 && !solved ? 0.55 : 1)

            VStack(alignment: .leading, spacing: 2) {
                Text(problem.title).font(.body.weight(.medium)).lineLimit(1)
                HStack(spacing: 6) {
                    Text("CCC \(String(problem.ccc?.year ?? 0))")
                    Text("·")
                    Text(problem.code).monospaced()
                }
                .font(.caption).foregroundStyle(.secondary)
            }
            Spacer()
            Text("\(problem.points.formatted(.number.precision(.fractionLength(0...1)))) pts")
                .font(.caption.monospacedDigit().weight(.semibold))
                .foregroundStyle(.secondary)
            if level >= 1 && level <= 4 && !solved {
                Text(level <= 3 ? "Full" : "Partial")
                    .font(.caption2.weight(.bold))
                    .foregroundStyle(level <= 3 ? Theme.indigo : Theme.amber)
                    .padding(.horizontal, 7).padding(.vertical, 3)
                    .background((level <= 3 ? Theme.indigo : Theme.amber).opacity(0.13), in: .capsule)
            }
        }
        .padding(.vertical, 2)
    }
}
