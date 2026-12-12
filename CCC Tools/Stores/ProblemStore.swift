import SwiftUI

struct SubmissionRecord: Codable, Identifiable, Hashable {
    let id: Int
    let problem: String
    let language: String
    let date: Date
    var result: String?
    var points: Double?
    var total: Double?
}

@Observable
final class ProblemStore {
    private(set) var all: [ProblemSummary] = []
    private(set) var lastRefresh: Date?
    private(set) var isLoading = false
    var error: String?

    private(set) var user: DMOJUser?
    private(set) var languages: [DMOJLanguage] = []
    private(set) var submissions: [SubmissionRecord] = []

    private let client = DMOJClient.shared

    init() {
        all = DiskStore.load([ProblemSummary].self, from: "problems.json") ?? []
        lastRefresh = UserDefaults.standard.object(forKey: "problemsRefreshed") as? Date
        user = DiskStore.load(DMOJUser.self, from: "user.json")
        languages = DiskStore.load([DMOJLanguage].self, from: "languages.json") ?? []
        submissions = DiskStore.load([SubmissionRecord].self, from: "submissions.json") ?? []
    }

    var solved: Set<String> { Set(user?.solvedProblems ?? []) }

    /// CCC Senior problems, newest first, then by number.
    var ccc: [ProblemSummary] {
        all.filter { $0.ccc?.isSenior == true }.sorted { a, b in
            let x = a.ccc!, y = b.ccc!
            if x.year != y.year { return x.year > y.year }
            return x.number < y.number
        }
    }

    func senior(level: Int) -> [ProblemSummary] { ccc.filter { $0.ccc!.number == level } }

    /// Most recent unsolved problem for a level (recent CCCs match today's style best).
    func nextUnsolved(level: Int) -> ProblemSummary? {
        let set = solved
        return senior(level: level).first { !set.contains($0.code) }
    }

    func solvedCount(level: Int) -> (solved: Int, total: Int) {
        let items = senior(level: level)
        let set = solved
        return (items.filter { set.contains($0.code) }.count, items.count)
    }

    func summary(for code: String) -> ProblemSummary? { all.first { $0.code == code } }

    func refreshIfNeeded() async {
        if all.isEmpty || (lastRefresh.map { Date.now.timeIntervalSince($0) > 86_400 * 3 } ?? true) {
            await refresh()
        }
    }

    func refresh() async {
        guard !isLoading else { return }
        isLoading = true
        defer { isLoading = false }
        do {
            let fetched = try await client.allProblems()
            withAnimation(.smooth) { all = fetched }
            lastRefresh = .now
            UserDefaults.standard.set(lastRefresh, forKey: "problemsRefreshed")
            DiskStore.save(fetched, to: "problems.json")
            error = nil
        } catch {
            self.error = error.localizedDescription
        }
    }

    func refreshUser(_ username: String) async {
        let name = username.trimmingCharacters(in: .whitespaces)
        guard !name.isEmpty else { user = nil; return }
        do {
            let u = try await client.user(name)
            withAnimation(.smooth) { user = u }
            DiskStore.save(u, to: "user.json")
        } catch {
            self.error = error.localizedDescription
        }
    }

    func loadLanguages() async {
        guard languages.isEmpty else { return }
        if let langs = try? await client.languages() {
            languages = langs.sorted { $0.displayName < $1.displayName }
            DiskStore.save(languages, to: "languages.json")
        }
    }

    func record(_ rec: SubmissionRecord) {
        if let i = submissions.firstIndex(where: { $0.id == rec.id }) { submissions[i] = rec }
        else { submissions.insert(rec, at: 0) }
        DiskStore.save(submissions, to: "submissions.json")
    }

    func markSolvedLocally(_ code: String) {
        guard let u = user, !u.solvedProblems.contains(code) else { return }
        user = DMOJUser(id: u.id, username: u.username, points: u.points, performancePoints: u.performancePoints,
                        problemCount: (u.problemCount ?? 0) + 1, solvedProblems: u.solvedProblems + [code],
                        rank: u.rank, rating: u.rating)
    }

}
