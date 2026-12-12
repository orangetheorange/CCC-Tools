import SwiftUI

/// Lightweight regex syntax highlighter for C++, Python and Java snippets.
enum SyntaxHighlighter {
    private static let cppKeywords = ["int", "long", "double", "float", "char", "bool", "void", "auto", "const", "struct", "class",
        "return", "if", "else", "for", "while", "do", "break", "continue", "using", "namespace", "template", "typename",
        "true", "false", "vector", "pair", "array", "queue", "priority_queue", "stack", "deque", "map", "set", "unordered_map",
        "string", "tuple", "unsigned", "static", "public", "private", "new", "this", "nullptr", "sizeof", "operator", "inline",
        "ll", "ull", "import", "final", "boolean", "String", "throws"]
    private static let pyKeywords = ["def", "return", "if", "elif", "else", "for", "while", "in", "not", "and", "or", "import",
        "from", "as", "class", "True", "False", "None", "lambda", "with", "break", "continue", "pass", "yield", "global",
        "nonlocal", "is", "range", "len", "print", "input", "list", "dict", "set", "int", "str", "map", "min", "max", "sum",
        "sorted", "enumerate", "zip"]

    static func highlight(_ code: String, language: String) -> AttributedString {
        var attr = AttributedString(code)
        let isPython = language.lowercased().hasPrefix("py")
        let keywords = isPython ? pyKeywords : cppKeywords
        let ns = code as NSString
        let full = NSRange(location: 0, length: ns.length)

        func paint(_ pattern: String, _ color: Color, options: NSRegularExpression.Options = []) {
            guard let re = try? NSRegularExpression(pattern: pattern, options: options) else { return }
            for m in re.matches(in: code, range: full) {
                if let r = Range(m.range, in: attr) { attr[r].foregroundColor = color }
            }
        }

        paint("\\b\\d+(\\.\\d+)?(e\\d+)?[LlUu]*\\b", Color(red: 0.98, green: 0.62, blue: 0.35))
        paint("\\b(" + keywords.joined(separator: "|") + ")\\b", Color(red: 0.78, green: 0.50, blue: 1.0))
        paint("\\b[A-Za-z_][A-Za-z0-9_]*(?=\\()", Color(red: 0.40, green: 0.74, blue: 1.0))
        if !isPython { paint("^\\s*#\\w+.*$", Color(red: 1.0, green: 0.48, blue: 0.62), options: .anchorsMatchLines) }
        paint("\"(\\\\.|[^\"\\\\])*\"|'(\\\\.|[^'\\\\])*'", Color(red: 0.55, green: 0.85, blue: 0.48))
        paint(isPython ? "#.*$" : "//.*$", Color.gray, options: .anchorsMatchLines)
        return attr
    }
}

struct CodeBlock: View {
    let code: String
    var language: String = "cpp"
    var showsHeader = true
    @State private var copied = false

    var body: some View {
        VStack(alignment: .leading, spacing: 0) {
            if showsHeader {
                HStack {
                    Text(language.isEmpty ? "code" : language.uppercased())
                        .font(.caption2.weight(.bold).monospaced())
                        .foregroundStyle(.secondary)
                    Spacer()
                    Button {
                        Clipboard.copy(code)
                        withAnimation(.snappy) { copied = true }
                        Task {
                            try? await Task.sleep(for: .seconds(1.5))
                            withAnimation(.snappy) { copied = false }
                        }
                    } label: {
                        Label(copied ? "Copied" : "Copy", systemImage: copied ? "checkmark" : "doc.on.doc")
                            .font(.caption.weight(.semibold))
                            .contentTransition(.symbolEffect(.replace))
                    }
                    .buttonStyle(.plain)
                    .foregroundStyle(copied ? Theme.mint : .secondary)
                }
                .padding(.horizontal, 14)
                .padding(.vertical, 8)
                .background(.white.opacity(0.04))
            }
            ScrollView(.horizontal, showsIndicators: false) {
                Text(SyntaxHighlighter.highlight(code, language: language))
                    .font(.system(.callout, design: .monospaced))
                    .foregroundStyle(Color(white: 0.92))
                    .textSelection(.enabled)
                    .padding(14)
                    .fixedSize(horizontal: true, vertical: false)
            }
        }
        .background(Color(red: 0.08, green: 0.08, blue: 0.12), in: .rect(cornerRadius: 14))
        .overlay(RoundedRectangle(cornerRadius: 14).strokeBorder(.white.opacity(0.08)))
        .environment(\.colorScheme, .dark)
    }
}

/// Renders tutor Markdown: fenced code blocks become `CodeBlock`s, the rest is inline Markdown.
struct MarkdownView: View {
    let text: String

    private enum Segment: Hashable {
        case prose(String)
        case code(String, String)
    }

    private var segments: [Segment] {
        var result: [Segment] = []
        var prose: [String] = []
        var code: [String] = []
        var lang = ""
        var inCode = false
        for line in text.components(separatedBy: "\n") {
            if line.trimmingCharacters(in: .whitespaces).hasPrefix("```") {
                if inCode {
                    result.append(.code(code.joined(separator: "\n"), lang))
                    code = []
                } else {
                    if !prose.isEmpty { result.append(.prose(prose.joined(separator: "\n"))); prose = [] }
                    lang = line.trimmingCharacters(in: .whitespaces).dropFirst(3).trimmingCharacters(in: .whitespaces)
                }
                inCode.toggle()
            } else if inCode {
                code.append(line)
            } else {
                prose.append(line)
            }
        }
        if inCode { result.append(.code(code.joined(separator: "\n"), lang)) }
        if !prose.isEmpty { result.append(.prose(prose.joined(separator: "\n"))) }
        return result
    }

    var body: some View {
        VStack(alignment: .leading, spacing: 10) {
            ForEach(Array(segments.enumerated()), id: \.offset) { _, seg in
                switch seg {
                case .prose(let s):
                    let trimmed = s.trimmingCharacters(in: .newlines)
                    if !trimmed.isEmpty { proseView(trimmed) }
                case .code(let c, let l):
                    CodeBlock(code: c, language: l)
                }
            }
        }
    }

    @ViewBuilder private func proseView(_ s: String) -> some View {
        VStack(alignment: .leading, spacing: 6) {
            ForEach(Array(s.components(separatedBy: "\n").enumerated()), id: \.offset) { _, line in
                lineView(line)
            }
        }
    }

    @ViewBuilder private func lineView(_ raw: String) -> some View {
        let line = raw.trimmingCharacters(in: .whitespaces)
        if line.isEmpty {
            Color.clear.frame(height: 2)
        } else if line.hasPrefix("#") {
            let title = line.drop(while: { $0 == "#" }).trimmingCharacters(in: .whitespaces)
            Text(inline(title)).font(.headline).padding(.top, 4)
        } else if line.hasPrefix("- ") || line.hasPrefix("* ") {
            HStack(alignment: .firstTextBaseline, spacing: 8) {
                Circle().fill(Theme.brand).frame(width: 5, height: 5).offset(y: -2)
                Text(inline(String(line.dropFirst(2))))
            }
            .padding(.leading, raw.hasPrefix("  ") ? 16 : 0)
        } else if let m = line.firstMatch(of: /^(\d+)\.\s+(.*)$/) {
            HStack(alignment: .firstTextBaseline, spacing: 6) {
                Text("\(m.1).").monospacedDigit().foregroundStyle(.secondary)
                Text(inline(String(m.2)))
            }
        } else if line.hasPrefix("> ") {
            Text(inline(String(line.dropFirst(2))))
                .foregroundStyle(.secondary)
                .padding(.leading, 10)
                .overlay(alignment: .leading) { Capsule().fill(Theme.indigo).frame(width: 3) }
        } else {
            Text(inline(raw))
        }
    }

    private func inline(_ s: String) -> AttributedString {
        (try? AttributedString(markdown: s, options: .init(interpretedSyntax: .inlineOnlyPreservingWhitespace)))
            ?? AttributedString(s)
    }
}
