import Foundation
import WebKit

/// DMOJ's HTML pages (including the submit form) sit behind a Cloudflare browser check that plain
/// URLSession requests can't pass. This bridge runs `fetch()` inside a real WebKit page on dmoj.ca, so
/// requests carry the browser-check cookie and (if the user signed in on the web) their session.
@Observable
final class DMOJWebBridge {
    static let shared = DMOJWebBridge()

    private let page = WebPage(configuration: DMOJWebBridge.configuration)

    /// Every DMOJ web view shares the persistent default store, so a web sign-in is seen everywhere.
    static var configuration: WebPage.Configuration {
        var c = WebPage.Configuration()
        c.websiteDataStore = .default()
        return c
    }

    private var preparing: Task<Void, Error>?

    struct Response {
        let status: Int
        let url: URL?
        let text: String
    }

    /// Loads a light dmoj.ca page and waits for the browser check to clear.
    func prepare() async throws {
        if page.url?.host == "dmoj.ca", !page.isLoading, !page.title.localizedCaseInsensitiveContains("just a moment") {
            return
        }
        if let preparing { return try await preparing.value }
        let task = Task {
            page.load(URLRequest(url: DMOJClient.base.appendingPathComponent("about/")))
            for _ in 0..<100 {
                try await Task.sleep(for: .milliseconds(250))
                if !page.isLoading, page.url?.host == "dmoj.ca",
                   !page.title.isEmpty, !page.title.localizedCaseInsensitiveContains("just a moment") {
                    return
                }
            }
            throw DMOJError.submitFailed("DMOJ's browser check didn't finish. Open the problem's Statement tab once (complete the check if one appears), then try again.")
        }
        preparing = task
        defer { preparing = nil }
        try await task.value
    }

    /// Same-origin fetch from inside the dmoj.ca page.
    func fetch(_ path: String, method: String = "GET", form: [String: String]? = nil, bearer: String? = nil) async throws -> Response {
        try await prepare()
        let body = form.map { f in
            f.map { "\($0.key)=\(Self.encode($0.value))" }.joined(separator: "&")
        } ?? ""
        let js = """
        const headers = {};
        if (body.length > 0) headers['Content-Type'] = 'application/x-www-form-urlencoded';
        if (bearer.length > 0) {
            headers['Authorization'] = 'Bearer ' + bearer;
        } else {
            const m = document.cookie.match(/(?:^|; )csrftoken=([^;]+)/);
            if (m) headers['X-CSRFToken'] = decodeURIComponent(m[1]);
        }
        const init = { method: method, headers: headers, credentials: 'same-origin', redirect: 'follow' };
        if (body.length > 0) init.body = body;
        const r = await fetch(path, init);
        const text = await r.text();
        return { status: r.status, url: r.url, text: text };
        """
        let result = try await page.callJavaScript(js, arguments: [
            "path": path, "method": method, "body": body, "bearer": bearer ?? "",
        ])
        guard let dict = result as? [String: Any] else {
            throw DMOJError.submitFailed("Unexpected response from DMOJ.")
        }
        let status = (dict["status"] as? NSNumber)?.intValue ?? 0
        return Response(status: status,
                        url: (dict["url"] as? String).flatMap(URL.init(string:)),
                        text: dict["text"] as? String ?? "")
    }

    /// Runs JavaScript in the bridge page (used for DOM parsing).
    func callJS(_ body: String, arguments: [String: Any]) async throws -> Any? {
        try await prepare()
        return try await page.callJavaScript(body, arguments: arguments)
    }

    enum TokenError: LocalizedError {
        case badFormat, rejected, unknown(Int)
        var errorDescription: String? {
            switch self {
            case .badFormat: "That doesn't look like a DMOJ API token. It should be 48 letters, digits, - or _. Copy it again from your DMOJ profile."
            case .rejected: "DMOJ didn't accept this token. It may have been regenerated. Generate a new one and paste it again."
            case .unknown(let code): "Couldn't check the token with DMOJ (HTTP \(code)). Try again in a moment."
            }
        }
    }

    /// Checks an API token with DMOJ and returns the username it belongs to.
    /// DMOJ authenticates `Authorization: Bearer` on every page, and `/user` shows the caller's own profile.
    func account(forToken raw: String) async throws -> String {
        let token = raw.trimmingCharacters(in: .whitespacesAndNewlines)
        guard token.wholeMatch(of: /[A-Za-z0-9_\-]{48}/) != nil else { throw TokenError.badFormat }
        let r = try await fetch("/user", bearer: token)
        if r.status == 401 || r.status == 400 { throw TokenError.rejected }
        guard r.status == 200 else { throw TokenError.unknown(r.status) }
        if let m = r.text.firstMatch(of: /href="\/user\/([^\/"?#]+)\/solved"/) {
            return String(m.1).removingPercentEncoding ?? String(m.1)
        }
        if r.url?.path.contains("/accounts/login") == true { throw TokenError.rejected }
        throw TokenError.unknown(r.status)
    }

    private static func encode(_ s: String) -> String {
        var allowed = CharacterSet.alphanumerics
        allowed.insert(charactersIn: "-._*")
        return s.addingPercentEncoding(withAllowedCharacters: allowed) ?? ""
    }
}
