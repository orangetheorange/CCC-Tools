import Foundation

// MARK: - API models (https://dmoj.ca/api/v2)

nonisolated struct ProblemSummary: Codable, Identifiable, Hashable, Sendable {
    let code: String
    let name: String
    let types: [String]
    let group: String
    let points: Double
    let partial: Bool
    var id: String { code }

    /// Name without the "CCC '20 S2 - " prefix.
    var title: String {
        name.replacing(/^CCC '\d\d S\d\s*[-–:]\s*/, with: "")
    }

    /// Parses DMOJ CCC codes like `ccc20s2` / `ccc19j5` / `ccc96s1`.
    var ccc: CCCInfo? { CCCInfo(code: code) }
}

nonisolated struct CCCInfo: Hashable, Sendable {
    let year: Int
    let division: Character   // "s" or "j"
    let number: Int

    init?(code: String) {
        let c = Array(code.lowercased())
        guard c.count == 7, String(c[0..<3]) == "ccc",
              let yy = Int(String(c[3..<5])), c[5] == "s" || c[5] == "j",
              let n = Int(String(c[6])) else { return nil }
        year = yy >= 90 ? 1900 + yy : 2000 + yy
        division = c[5]
        number = n
    }
    var isSenior: Bool { division == "s" }
    var label: String { "\(isSenior ? "S" : "J")\(number)" }
}

nonisolated struct ProblemDetail: Decodable, Sendable {
    let code: String
    let name: String
    let authors: [String]?
    let types: [String]
    let group: String
    let timeLimit: Double
    let memoryLimit: Int
    let points: Double
    let partial: Bool
    let languages: [String]
}

nonisolated struct DMOJUser: Codable, Sendable {
    let id: Int?
    let username: String
    let points: Double?
    let performancePoints: Double?
    let problemCount: Int?
    let solvedProblems: [String]
    let rank: String?
    let rating: Int?
}

nonisolated struct DMOJLanguage: Codable, Identifiable, Hashable, Sendable {
    let id: Int
    let key: String
    let shortName: String?
    let commonName: String
    let aceModeName: String?
    let pygmentsName: String?
    let codeTemplate: String?
    var displayName: String { shortName?.isEmpty == false ? shortName! : key }
}

nonisolated struct TestCaseResult: Decodable, Hashable, Sendable {
    let caseId: Int?
    let status: String
    let time: Double?
    let memory: Double?
    let points: Double?
    let total: Double?
}

nonisolated struct CaseItem: Decodable, Hashable, Sendable {
    let type: String
    let caseId: Int?
    let batchId: Int?
    let status: String?
    let time: Double?
    let memory: Double?
    let points: Double?
    let total: Double?
    let cases: [TestCaseResult]?
}

nonisolated struct SubmissionDetail: Decodable, Sendable {
    let id: Int
    let problem: String
    let user: String
    let date: String
    let time: Double?
    let memory: Double?
    let points: Double?
    let language: String
    let status: String
    let result: String?
    let casePoints: Double?
    let caseTotal: Double?
    let cases: [CaseItem]

    /// Statuses after which the judge won't change anything.
    var isFinished: Bool { ["D", "IE", "CE", "AB"].contains(status) }
}

/// One row of a user's submission list (`/api/v2/submissions`).
nonisolated struct SubmissionSummary: Codable, Identifiable, Hashable, Sendable {
    let id: Int
    let problem: String
    let user: String
    let date: String
    let language: String
    let time: Double?
    let memory: Double?
    let points: Double?
    let result: String?

    var submitted: Date? {
        let f = ISO8601DateFormatter()
        f.formatOptions = [.withInternetDateTime, .withFractionalSeconds]
        if let d = f.date(from: date) { return d }
        f.formatOptions = [.withInternetDateTime]
        return f.date(from: date)
    }
    var isCpp: Bool { language.uppercased().hasPrefix("CPP") }
}

// MARK: - Envelope

private nonisolated struct Envelope<T: Decodable>: Decodable {
    let data: T?
    let error: APIError?
    struct APIError: Decodable { let code: Int; let message: String }
}
private nonisolated struct ListData<T: Decodable>: Decodable {
    let objects: [T]
    let hasMore: Bool
    let totalPages: Int?
}
private nonisolated struct DetailData<T: Decodable>: Decodable { let object: T }

enum DMOJError: LocalizedError {
    case api(Int, String)
    case missingToken
    case submitFailed(String)

    var errorDescription: String? {
        switch self {
        case .api(let code, let msg): "DMOJ error \(code): \(msg)"
        case .missingToken: "Sign in to DMOJ in Settings to see your submitted code."
        case .submitFailed(let msg): msg
        }
    }
}

// MARK: - Client

final class DMOJClient {
    static let shared = DMOJClient()
    static let base = URL(string: "https://dmoj.ca")!

    private let decoder: JSONDecoder = {
        let d = JSONDecoder()
        d.keyDecodingStrategy = .convertFromSnakeCase
        return d
    }()

    var token: String? { Keychain.get("dmoj-token") }

    private func get<T: Decodable>(_ path: String, query: [URLQueryItem] = [], auth: Bool = false) async throws -> T {
        var comps = URLComponents(url: Self.base.appendingPathComponent(path), resolvingAgainstBaseURL: false)!
        if !query.isEmpty { comps.queryItems = query }
        var req = URLRequest(url: comps.url!)
        req.setValue("CCCTools/1.0", forHTTPHeaderField: "User-Agent")
        if auth, let token, !token.isEmpty {
            req.setValue("Bearer \(token)", forHTTPHeaderField: "Authorization")
        }
        let (data, response) = try await URLSession.shared.data(for: req)
        let status = (response as? HTTPURLResponse)?.statusCode ?? 0
        if let env = try? decoder.decode(Envelope<T>.self, from: data) {
            if let err = env.error { throw DMOJError.api(err.code, err.message) }
            if let value = env.data { return value }
        }
        throw DMOJError.api(status, status == 429 ? "rate limited — try again in a minute" : "unexpected response")
    }

    /// Fetches every public problem (paged, ~1000 per page).
    func allProblems() async throws -> [ProblemSummary] {
        var page = 1
        var out: [ProblemSummary] = []
        while true {
            let list: ListData<ProblemSummary> = try await get("api/v2/problems", query: [.init(name: "page", value: "\(page)")])
            out += list.objects
            if !list.hasMore || page >= 50 { break }
            page += 1
        }
        return out
    }

    func problem(_ code: String) async throws -> ProblemDetail {
        let d: DetailData<ProblemDetail> = try await get("api/v2/problem/\(code)", auth: true)
        return d.object
    }

    func user(_ username: String) async throws -> DMOJUser {
        let d: DetailData<DMOJUser> = try await get("api/v2/user/\(username)")
        return d.object
    }

    func languages() async throws -> [DMOJLanguage] {
        let l: ListData<DMOJLanguage> = try await get("api/v2/languages")
        return l.objects
    }

    /// A user's submissions to one problem, newest first. Public: no sign-in needed.
    func submissions(user: String, problem: String) async throws -> [SubmissionSummary] {
        let l: ListData<SubmissionSummary> = try await get("api/v2/submissions", query: [
            .init(name: "user", value: user), .init(name: "problem", value: problem),
        ])
        return l.objects.sorted { $0.id > $1.id }
    }

    /// The exact source code of a submission. DMOJ only shows it to its author, so this uses the
    /// sign-in token. Sources never change, so they're cached on disk.
    func source(_ id: Int) async throws -> String {
        let cacheName = "sources/\(id).json"
        if let cached = DiskStore.load(String.self, from: cacheName) { return cached }
        guard let token, !token.isEmpty else { throw DMOJError.missingToken }
        let r = try await DMOJWebBridge.shared.fetch("/src/\(id)/raw", bearer: token)
        if r.url?.path.contains("/accounts/login") == true || r.status == 401 {
            throw DMOJError.submitFailed("Your DMOJ sign-in has expired. Sign in again from Settings.")
        }
        if r.status == 403 || r.status == 404 {
            throw DMOJError.submitFailed("DMOJ won't show this source. Only the account that submitted it can see it.")
        }
        guard r.status == 200 else { throw DMOJError.api(r.status, "couldn't load the source") }
        DiskStore.save(r.text, to: cacheName)
        return r.text
    }

    func submission(_ id: Int) async throws -> SubmissionDetail {
        if let token, !token.isEmpty {
            let d: DetailData<SubmissionDetail> = try await get("api/v2/submission/\(id)", auth: true)
            return d.object
        }
        // No API token: read it through the signed-in web session instead.
        let r = try await DMOJWebBridge.shared.fetch("/api/v2/submission/\(id)")
        let env = try decoder.decode(Envelope<DetailData<SubmissionDetail>>.self, from: Data(r.text.utf8))
        if let err = env.error { throw DMOJError.api(err.code, err.message) }
        guard let obj = env.data?.object else { throw DMOJError.api(r.status, "unexpected response") }
        return obj
    }

    /// Submits source code through the WebKit bridge (DMOJ's submit form is behind a browser check).
    /// Authenticates with the API token when set (DMOJ skips CSRF for token requests), otherwise
    /// with the web session. Returns the new submission id.
    func submit(problem: String, languageID: Int, source: String) async throws -> Int {
        let bearer = token?.trimmingCharacters(in: .whitespaces)
        let r = try await DMOJWebBridge.shared.fetch("/problem/\(problem)/submit", method: "POST",
                                                     form: ["source": source, "language": "\(languageID)", "judge": ""],
                                                     bearer: bearer?.isEmpty == false ? bearer : nil)
        if let path = r.url?.path, let match = path.firstMatch(of: /submission\/(\d+)/), let id = Int(match.1) {
            return id
        }
        if r.url?.path.contains("/accounts/login") == true {
            throw DMOJError.submitFailed("Not signed in to DMOJ. Open Settings and use “Sign in with browser”.")
        }
        if let li = r.text.firstMatch(of: /<ul class="errorlist[^"]*">\s*<li>(.*?)<\/li>/) {
            throw DMOJError.submitFailed(String(li.1).replacingOccurrences(of: "<[^>]+>", with: "", options: .regularExpression))
        }
        switch r.status {
        case 400: throw DMOJError.submitFailed("DMOJ rejected your sign-in token. Sign in again from Settings.")
        case 401: throw DMOJError.submitFailed("Your DMOJ sign-in has expired (the token was regenerated). Sign in again from Settings.")
        case 403: throw DMOJError.submitFailed("Not allowed to submit. You may need to verify your email on DMOJ, or the problem is restricted.")
        case 429: throw DMOJError.submitFailed("Too many submissions. Wait a moment and try again.")
        default: throw DMOJError.submitFailed("DMOJ didn't accept the submission (HTTP \(r.status)). The language may not be allowed, or the queue is full.")
        }
    }

    static func problemURL(_ code: String) -> URL { base.appendingPathComponent("problem/\(code)") }
    static func submissionURL(_ id: Int) -> URL { base.appendingPathComponent("submission/\(id)") }
}

// MARK: - Verdict helpers

enum Verdict {
    static func name(_ code: String) -> String {
        switch code {
        case "AC": "Accepted"
        case "WA": "Wrong Answer"
        case "TLE": "Time Limit Exceeded"
        case "MLE": "Memory Limit Exceeded"
        case "OLE": "Output Limit Exceeded"
        case "IR": "Invalid Return"
        case "RTE": "Runtime Error"
        case "CE": "Compile Error"
        case "IE": "Internal Error"
        case "SC": "Short-circuited"
        case "AB": "Aborted"
        case "QU": "Queued"
        case "P": "Processing"
        case "G": "Grading"
        default: code
        }
    }
}
