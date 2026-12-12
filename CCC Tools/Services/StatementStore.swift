import Foundation

struct SampleCase: Codable, Hashable {
    var input: String
    var output: String
}

/// A DMOJ problem statement converted to Markdown, plus its sample cases.
struct Statement: Codable, Hashable {
    let code: String
    let markdown: String
    let samples: [SampleCase]
    let fetched: Date
}

/// Fetches problem statements from DMOJ (through the WebKit bridge) and caches them on disk.
@Observable
final class StatementStore {
    private(set) var cache: [String: Statement] = [:]
    private var inFlight: [String: Task<Statement, Error>] = [:]

    func cached(_ code: String) -> Statement? {
        if let s = cache[code] { return s }
        if let s = DiskStore.load(Statement.self, from: "statements/\(code).json") {
            cache[code] = s
            return s
        }
        return nil
    }

    func load(_ code: String, force: Bool = false) async throws -> Statement {
        if !force, let s = cached(code) { return s }
        if let t = inFlight[code] { return try await t.value }
        let task = Task { try await Self.fetch(code) }
        inFlight[code] = task
        defer { inFlight[code] = nil }
        let statement = try await task.value
        cache[code] = statement
        try? FileManager.default.createDirectory(at: DiskStore.directory.appendingPathComponent("statements"),
                                                 withIntermediateDirectories: true)
        DiskStore.save(statement, to: "statements/\(code).json")
        return statement
    }

    private static func fetch(_ code: String) async throws -> Statement {
        let page = try await DMOJWebBridge.shared.fetch("/problem/\(code)")
        guard page.status == 200 else { throw DMOJError.api(page.status, "couldn't load the statement") }
        guard let result = try await DMOJWebBridge.shared.convertStatement(html: page.text) else {
            throw DMOJError.api(0, "statement not found on the page")
        }
        return Statement(code: code,
                         markdown: TeX.render(in: result.markdown),
                         samples: result.samples,
                         fetched: .now)
    }
}

extension DMOJWebBridge {
    /// Parses statement HTML with the browser's own DOM parser and walks it into Markdown.
    /// Math becomes ⟦…⟧ (inline) or ⟦⟦…⟧⟧ (display) holding the TeX source.
    func convertStatement(html: String) async throws -> (markdown: String, samples: [SampleCase])? {
        let js = #"""
        const doc = new DOMParser().parseFromString(html, 'text/html');
        const root = doc.querySelector('.content-description') || doc.querySelector('#content-left .content-description');
        if (!root) return null;

        const tex = (el) => {
          const t = el.querySelector('.tex-text');
          let s = t ? t.textContent : ((el.querySelector('img') || {}).alt || el.textContent);
          return s.trim().replace(/^(\$\$|~|\\\(|\\\[)/, '').replace(/(\$\$|~|\\\)|\\\])$/, '').trim();
        };
        const kids = (n) => Array.from(n.childNodes).map(conv).join('');
        const conv = (n) => {
          if (n.nodeType === 3) return n.textContent.replace(/\s+/g, ' ');
          if (n.nodeType !== 1) return '';
          const tag = n.tagName.toLowerCase();
          const cls = (n.getAttribute('class') || '');
          if (cls.includes('inline-math')) return '⟦' + tex(n) + '⟧';
          if (cls.includes('display-math')) return '\n\n⟦⟦' + tex(n) + '⟧⟧\n\n';
          if (tag === 'script' || tag === 'style' || tag === 'noscript') return '';
          if (/^h[1-6]$/.test(tag)) return '\n\n' + '#'.repeat(Math.min(+tag[1] + 1, 4)) + ' ' + kids(n).trim() + '\n\n';
          switch (tag) {
            case 'p': case 'div': return '\n\n' + kids(n).trim() + '\n\n';
            case 'br': return '\n';
            case 'strong': case 'b': { const k = kids(n).trim(); return k ? '**' + k + '**' : ''; }
            case 'em': case 'i': { const k = kids(n).trim(); return k ? '*' + k + '*' : ''; }
            case 'code': return '`' + n.textContent + '`';
            case 'pre': return '\n\n```\n' + n.textContent.replace(/\n+$/, '') + '\n```\n\n';
            case 'ul': case 'ol': {
              let i = 0;
              return '\n\n' + Array.from(n.children).map(li => (tag === 'ol' ? (++i) + '. ' : '- ') + kids(li).trim().replace(/\n+/g, ' ')).join('\n') + '\n\n';
            }
            case 'hr': return '\n\n---\n\n';
            case 'img': return n.alt ? '[image: ' + n.alt + ']' : '';
            case 'table':
              return '\n\n' + Array.from(n.querySelectorAll('tr')).map(tr =>
                Array.from(tr.children).map(td => kids(td).trim()).join(' | ')).join('\n') + '\n\n';
            default: return kids(n);
          }
        };
        const markdown = conv(root).replace(/^[ \t\u00a0]+$/gm, '').replace(/\n{3,}/g, '\n\n').trim();

        // Samples: each "Sample Input/Output" heading followed by a <pre>.
        const inputs = [], outputs = [];
        const all = Array.from(root.querySelectorAll('h1,h2,h3,h4,h5,h6,p,pre'));
        let pending = null;
        for (const el of all) {
          const tag = el.tagName.toLowerCase();
          if (tag === 'pre') {
            if (pending) { (pending === 'in' ? inputs : outputs).push(el.textContent.replace(/\n+$/, '') + '\n'); pending = null; }
          } else {
            const t = el.textContent.toLowerCase().trim();
            const heading = tag !== 'p' || t.length < 60;
            if (!heading) continue;
            if (/explanation/.test(t)) pending = null;
            else if (/sample/.test(t) && /output/.test(t)) pending = 'out';   // "Sample Output 1", "Output for Sample Input"
            else if (/sample/.test(t) && /input/.test(t)) pending = 'in';
            else if (tag !== 'p') pending = null;
          }
        }
        return { markdown: markdown, inputs: inputs, outputs: outputs };
        """#
        let result = try await callJS(js, arguments: ["html": html])
        guard let dict = result as? [String: Any], let md = dict["markdown"] as? String else { return nil }
        let ins = dict["inputs"] as? [String] ?? []
        let outs = dict["outputs"] as? [String] ?? []
        let samples = ins.enumerated().map { i, input in SampleCase(input: input, output: i < outs.count ? outs[i] : "") }
        return (md, samples)
    }
}

/// Turns TeX math into readable Unicode text.
enum TeX {
    /// Replaces ⟦tex⟧ and ⟦⟦tex⟧⟧ markers in a Markdown string.
    static func render(in markdown: String) -> String {
        var s = markdown
        s = s.replacing(/⟦⟦(.*?)⟧⟧/.dotMatchesNewlines()) { "\n\n> " + toUnicode(String($0.1)) + "\n\n" }
        s = s.replacing(/⟦(.*?)⟧/.dotMatchesNewlines()) { toUnicode(String($0.1)) }
        return s
    }

    private static let symbols: [(String, String)] = [
        ("\\leq", "≤"), ("\\geq", "≥"), ("\\le", "≤"), ("\\ge", "≥"), ("\\neq", "≠"), ("\\ne", "≠"),
        ("\\times", "×"), ("\\cdot", "·"), ("\\ldots", "…"), ("\\cdots", "⋯"), ("\\dots", "…"),
        ("\\lfloor", "⌊"), ("\\rfloor", "⌋"), ("\\lceil", "⌈"), ("\\rceil", "⌉"),
        ("\\rightarrow", "→"), ("\\leftarrow", "←"), ("\\to", "→"), ("\\infty", "∞"), ("\\pm", "±"),
        ("\\in", "∈"), ("\\notin", "∉"), ("\\sum", "∑"), ("\\prod", "∏"), ("\\oplus", "⊕"), ("\\approx", "≈"),
        ("\\lt", "<"), ("\\gt", ">"), ("\\land", "∧"), ("\\lor", "∨"), ("\\neg", "¬"), ("\\cup", "∪"), ("\\cap", "∩"),
        ("\\subseteq", "⊆"), ("\\emptyset", "∅"), ("\\alpha", "α"), ("\\beta", "β"), ("\\gamma", "γ"), ("\\delta", "δ"),
        ("\\epsilon", "ε"), ("\\lambda", "λ"), ("\\mu", "μ"), ("\\pi", "π"), ("\\sigma", "σ"), ("\\theta", "θ"),
        ("\\Delta", "Δ"), ("\\left", ""), ("\\right", ""), ("\\displaystyle", ""), ("\\limits", ""),
        ("\\bmod", " mod "), ("\\mod", " mod "), ("\\quad", "  "), ("\\qquad", "    "),
        ("\\,", " "), ("\\;", " "), ("\\:", " "), ("\\!", ""), ("\\ ", " "),
        ("\\{", "{"), ("\\}", "}"), ("\\_", "_"), ("\\%", "%"), ("\\$", "$"), ("\\#", "#"), ("\\&", "&"),
    ]
    private static let sup: [Character: Character] = ["0": "⁰", "1": "¹", "2": "²", "3": "³", "4": "⁴", "5": "⁵", "6": "⁶",
        "7": "⁷", "8": "⁸", "9": "⁹", "+": "⁺", "-": "⁻", "n": "ⁿ", "i": "ⁱ", "(": "⁽", ")": "⁾", "k": "ᵏ", "m": "ᵐ"]
    private static let sub: [Character: Character] = ["0": "₀", "1": "₁", "2": "₂", "3": "₃", "4": "₄", "5": "₅", "6": "₆",
        "7": "₇", "8": "₈", "9": "₉", "+": "₊", "-": "₋", "i": "ᵢ", "j": "ⱼ", "k": "ₖ", "n": "ₙ", "m": "ₘ", "x": "ₓ",
        "a": "ₐ", "e": "ₑ", "o": "ₒ", "r": "ᵣ", "t": "ₜ", "(": "₍", ")": "₎"]

    static func toUnicode(_ input: String) -> String {
        var s = input
        // \text{..}, \mathrm{..} etc. keep their content
        s = s.replacing(/\\(?:text|mathrm|textrm|texttt|mathit|mathbf|textbf|operatorname|mathtt)\s*\{([^{}]*)\}/) { String($0.1) }
        s = s.replacing(/\\[dt]?frac\s*\{([^{}]*)\}\s*\{([^{}]*)\}/) { "(\($0.1))/(\($0.2))" }
        s = s.replacing(/\\sqrt\s*\{([^{}]*)\}/) { "√(\($0.1))" }
        s = s.replacing(/\\pmod\s*\{([^{}]*)\}/) { " (mod \($0.1))" }
        for (k, v) in symbols {
            s = s.replacing(try! Regex(NSRegularExpression.escapedPattern(for: k) + (k.last!.isLetter ? "(?![A-Za-z])" : "")), with: v)
        }
        s = script(s, marker: "^", map: sup, fallback: "^")
        s = script(s, marker: "_", map: sub, fallback: "_")
        s = s.replacingOccurrences(of: "{", with: "").replacingOccurrences(of: "}", with: "")
        s = s.replacing(/\s{2,}/, with: " ")
        return s.trimmingCharacters(in: .whitespaces)
    }

    /// Handles x^{...}, x^2, a_{i}, a_i.
    private static func script(_ s: String, marker: Character, map: [Character: Character], fallback: String) -> String {
        var out = ""
        var i = s.startIndex
        while i < s.endIndex {
            let c = s[i]
            guard c == marker else { out.append(c); i = s.index(after: i); continue }
            var j = s.index(after: i)
            guard j < s.endIndex else { out.append(c); break }
            var body: Substring
            if s[j] == "{" {
                var depth = 0, k = j
                while k < s.endIndex {
                    if s[k] == "{" { depth += 1 } else if s[k] == "}" { depth -= 1; if depth == 0 { break } }
                    k = s.index(after: k)
                }
                body = s[s.index(after: j)..<min(k, s.endIndex)]
                j = k < s.endIndex ? s.index(after: k) : k
            } else {
                body = s[j...j]
                j = s.index(after: j)
            }
            let converted = body.map { map[$0] }
            if converted.allSatisfy({ $0 != nil }) {
                out += String(converted.compactMap { $0 })
            } else {
                out += fallback + (body.count == 1 ? String(body) : "(\(body))")
            }
            i = j
        }
        return out
    }
}
