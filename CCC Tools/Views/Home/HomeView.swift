import SwiftUI

/// Home: countdown, "continue where you left off", and the S1–S4 study plan.
struct HomeView: View {
    @Environment(AppState.self) private var app

    var body: some View {
        NavigationStack {
            ScrollView {
                VStack(alignment: .leading, spacing: 22) {
                    CountdownCard()
                        .appearAnimation(index: 0)

                    if let code = app.progress.lastProblem {
                        ContinueCard(code: code)
                            .appearAnimation(index: 1)
                    }

                    VStack(alignment: .leading, spacing: 4) {
                        Text("Your CCC Senior plan").font(.title2.bold())
                        Text("Full marks on S1–S3, partial marks on S4.")
                            .font(.subheadline).foregroundStyle(.secondary)
                    }
                    .appearAnimation(index: 2)

                    LazyVGrid(columns: [GridItem(.adaptive(minimum: 320), spacing: 14)], spacing: 14) {
                        ForEach(Array(LevelPlan.all.enumerated()), id: \.element.id) { i, plan in
                            LevelCard(plan: plan)
                                .appearAnimation(index: 3 + i)
                        }
                    }

                    if app.settings.dmojUsername.isEmpty {
                        Button { app.showSettings = true } label: {
                            Label("Add your DMOJ username in Settings to track which problems you've solved",
                                  systemImage: "person.crop.circle.badge.plus")
                                .font(.subheadline.weight(.medium))
                                .frame(maxWidth: .infinity, alignment: .leading)
                                .card(padding: 14, radius: 16)
                        }
                        .buttonStyle(PressableStyle())
                    }
                }
                .padding()
                .frame(maxWidth: 980)
                .frame(maxWidth: .infinity)
            }
            .navigationTitle("Home")
            .toolbar { SettingsToolbarButton() }
            .refreshable { await app.problems.refreshUser(app.settings.dmojUsername) }
        }
    }
}

private struct CountdownCard: View {
    @Environment(AppState.self) private var app

    var body: some View {
        let target = app.settings.contestDate
        TimelineView(.periodic(from: .now, by: 60)) { ctx in
            let remaining = max(0, target.timeIntervalSince(ctx.date))
            let days = Int(remaining / 86_400)
            HStack(alignment: .center, spacing: 18) {
                VStack(alignment: .leading, spacing: 6) {
                    Text("CCC \(String(Calendar.current.component(.year, from: target)))")
                        .font(.headline).opacity(0.9)
                    HStack(alignment: .firstTextBaseline, spacing: 6) {
                        Text("\(days)")
                            .font(.system(size: 52, weight: .bold, design: .rounded))
                            .monospacedDigit()
                            .contentTransition(.numericText(countsDown: true))
                        Text("days to go").font(.title3.weight(.semibold)).opacity(0.9)
                    }
                    Text(target, format: .dateTime.weekday(.wide).month(.wide).day())
                        .font(.footnote).opacity(0.8)
                }
                Spacer()
                VStack(alignment: .trailing, spacing: 8) {
                    if app.progress.streak > 0 {
                        Label("\(app.progress.streak)-day streak", systemImage: "flame.fill")
                            .font(.subheadline.weight(.semibold))
                    }
                    let solved = app.problems.ccc.filter { app.problems.solved.contains($0.code) }.count
                    Label("\(solved) Senior solved", systemImage: "checkmark.seal.fill")
                        .font(.subheadline.weight(.semibold))
                }
            }
            .foregroundStyle(.white)
            .padding(22)
            .background { AnimatedMesh() }
            .clipShape(.rect(cornerRadius: 26))
            .shadow(color: Theme.indigo.opacity(0.3), radius: 18, y: 8)
        }
    }
}

private struct ContinueCard: View {
    @Environment(AppState.self) private var app
    let code: String

    var body: some View {
        let p = app.problems.summary(for: code)
        Button { app.openProblem(code) } label: {
            HStack(spacing: 14) {
                Image(systemName: "play.fill")
                    .font(.title3)
                    .foregroundStyle(.white)
                    .frame(width: 46, height: 46)
                    .background(Theme.brand, in: .circle)
                VStack(alignment: .leading, spacing: 2) {
                    Text("Continue where you left off").font(.caption.weight(.semibold)).foregroundStyle(.secondary)
                    Text(p.map { "\($0.ccc?.label ?? "") · \($0.title)" } ?? code).font(.headline).foregroundStyle(.primary)
                    if let y = p?.ccc?.year { Text("CCC \(String(y))").font(.caption).foregroundStyle(.secondary) }
                }
                Spacer()
                Image(systemName: "chevron.right").foregroundStyle(.tertiary)
            }
            .card(padding: 14, radius: 18)
        }
        .buttonStyle(PressableStyle())
    }
}

private struct LevelCard: View {
    @Environment(AppState.self) private var app
    let plan: LevelPlan

    var body: some View {
        let counts = app.problems.solvedCount(level: plan.level)
        let next = app.problems.nextUnsolved(level: plan.level)
        let topics = AlgorithmLibrary.all.filter { $0.level == plan.algoLevel }
        let learned = topics.filter { app.progress.learned.contains($0.id) }.count
        let fraction = counts.total == 0 ? 0 : Double(counts.solved) / Double(counts.total)

        VStack(alignment: .leading, spacing: 14) {
            HStack(spacing: 12) {
                Text(plan.title)
                    .font(.title2.weight(.heavy))
                    .foregroundStyle(.white)
                    .frame(width: 54, height: 54)
                    .background(LinearGradient(colors: plan.colors, startPoint: .topLeading, endPoint: .bottomTrailing),
                                in: .rect(cornerRadius: 15))
                VStack(alignment: .leading, spacing: 3) {
                    Text("Goal: \(plan.goal)").font(.headline)
                    Text(plan.detail).font(.caption).foregroundStyle(.secondary).fixedSize(horizontal: false, vertical: true)
                }
            }

            VStack(alignment: .leading, spacing: 6) {
                HStack {
                    Text("\(counts.solved) of \(counts.total) solved").font(.caption.weight(.semibold))
                    Spacer()
                    Text("\(Int(fraction * 100))%").font(.caption.monospacedDigit()).foregroundStyle(.secondary)
                }
                GeometryReader { geo in
                    ZStack(alignment: .leading) {
                        Capsule().fill(.quaternary)
                        Capsule().fill(LinearGradient(colors: plan.colors, startPoint: .leading, endPoint: .trailing))
                            .frame(width: max(6, geo.size.width * fraction))
                    }
                }
                .frame(height: 8)
                .animation(.spring(response: 0.8, dampingFraction: 0.8), value: fraction)
            }

            HStack(spacing: 8) {
                if let next {
                    Button { app.openProblem(next.code) } label: {
                        Label("Next: \(next.title)", systemImage: "arrow.right.circle.fill")
                            .lineLimit(1)
                            .frame(maxWidth: .infinity)
                    }
                    .buttonStyle(.borderedProminent)
                    .tint(plan.colors[0])
                }
                Button { app.showPractice(level: plan.level) } label: {
                    Text("All \(plan.title)")
                }
                .buttonStyle(.bordered)
            }
            .controlSize(.regular)

            Button {
                withAnimation(.snappy) { app.tab = .learn }
            } label: {
                HStack {
                    Image(systemName: "book.closed")
                    Text("\(plan.title) topics: \(learned)/\(topics.count) learned")
                    Spacer()
                    Image(systemName: "chevron.right").font(.caption)
                }
                .font(.caption.weight(.medium))
                .foregroundStyle(.secondary)
            }
            .buttonStyle(.plain)
        }
        .card(padding: 16, radius: 22)
    }
}
