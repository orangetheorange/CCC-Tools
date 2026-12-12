import SwiftUI

/// Learn: a plain list of standard C++ templates grouped by the CCC level that needs them.
struct AlgorithmsView: View {
    @Environment(AppState.self) private var app
    @State private var query = ""

    var body: some View {
        @Bindable var app = app
        NavigationStack(path: $app.learnPath) {
            List {
                ForEach(AlgorithmLibrary.grouped(), id: \.level) { group in
                    let items = group.items.filter { $0.matches(query) }
                    if !items.isEmpty {
                        Section {
                            ForEach(items) { algo in
                                Button { app.learnPath.append(algo.id) } label: {
                                    HStack {
                                        AlgorithmRow(algo: algo, learned: app.progress.learned.contains(algo.id))
                                        Image(systemName: "chevron.right").font(.caption.weight(.semibold)).foregroundStyle(.tertiary)
                                    }
                                    .contentShape(.rect)
                                }
                                .buttonStyle(.plain)
                            }
                        } header: {
                            HStack(spacing: 8) {
                                Text(group.level.label).font(.headline).foregroundStyle(.primary)
                                Text(group.level.goal).font(.caption).foregroundStyle(.secondary)
                            }
                            .textCase(nil)
                        }
                    }
                }
            }
            .overlay {
                if AlgorithmLibrary.all.allSatisfy({ !$0.matches(query) }) {
                    ContentUnavailableView.search(text: query)
                }
            }
            .navigationTitle("Learn")
            .searchable(text: $query, prompt: "Search templates: dijkstra, binary search, grid…")
            .toolbar { SettingsToolbarButton() }
            .navigationDestination(for: String.self) { id in
                if let algo = AlgorithmLibrary.algorithm(id) {
                    AlgorithmDetailView(algo: algo)
                }
            }
        }
    }
}

private struct AlgorithmRow: View {
    let algo: Algorithm
    let learned: Bool

    var body: some View {
        HStack(spacing: 12) {
            Image(systemName: algo.category.icon)
                .font(.callout)
                .foregroundStyle(.white)
                .frame(width: 32, height: 32)
                .background(algo.category.gradient, in: .rect(cornerRadius: 8))
            VStack(alignment: .leading, spacing: 2) {
                Text(algo.name).font(.body.weight(.medium))
                Text(algo.time).font(.caption.monospaced()).foregroundStyle(.secondary)
            }
            Spacer()
            if learned {
                Image(systemName: "checkmark.circle.fill").foregroundStyle(Theme.mint)
            }
        }
        .padding(.vertical, 2)
    }
}
