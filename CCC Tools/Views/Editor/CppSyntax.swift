import Foundation
#if canImport(UIKit)
import UIKit
typealias PColor = UIColor
typealias PFont = UIFont
#elseif canImport(AppKit)
import AppKit
typealias PColor = NSColor
typealias PFont = NSFont
#endif

/// C++ highlighting, completion and editing helpers shared by the Mac and iOS editors.
enum CppSyntax {
    static let background = PColor(red: 0.075, green: 0.078, blue: 0.11, alpha: 1)
    static let gutter = PColor(red: 0.06, green: 0.063, blue: 0.09, alpha: 1)
    static let foreground = PColor(white: 0.9, alpha: 1)
    static let lineNumber = PColor(white: 0.42, alpha: 1)
    static let cursor = PColor(red: 0.55, green: 0.6, blue: 1, alpha: 1)

    private static let keywordColor = PColor(red: 0.78, green: 0.5, blue: 1, alpha: 1)
    private static let typeColor = PColor(red: 0.35, green: 0.85, blue: 0.85, alpha: 1)
    private static let functionColor = PColor(red: 0.42, green: 0.74, blue: 1, alpha: 1)
    private static let numberColor = PColor(red: 0.98, green: 0.65, blue: 0.4, alpha: 1)
    private static let stringColor = PColor(red: 0.58, green: 0.86, blue: 0.5, alpha: 1)
    private static let commentColor = PColor(white: 0.48, alpha: 1)
    private static let preprocessorColor = PColor(red: 1, green: 0.5, blue: 0.62, alpha: 1)

    static func font(size: CGFloat = 13.5) -> PFont {
        PFont.monospacedSystemFont(ofSize: size, weight: .regular)
    }

    static let keywords = ["alignas", "auto", "bool", "break", "case", "catch", "char", "class", "const", "constexpr",
        "continue", "default", "delete", "do", "double", "else", "enum", "explicit", "extern", "false", "float", "for",
        "friend", "goto", "if", "inline", "int", "long", "mutable", "namespace", "new", "noexcept", "nullptr", "operator",
        "private", "protected", "public", "return", "short", "signed", "sizeof", "static", "struct", "switch",
        "template", "this", "throw", "true", "try", "typedef", "typename", "union", "unsigned", "using", "virtual",
        "void", "volatile", "while"]

    static let types = ["vector", "pair", "map", "set", "multiset", "multimap", "unordered_map", "unordered_set", "queue",
        "priority_queue", "deque", "stack", "string", "array", "tuple", "bitset", "greater", "less", "list", "ll", "ull",
        "ld", "pii", "pll", "vi", "vll", "size_t", "int64_t", "uint64_t", "int32_t", "istringstream", "ostringstream",
        "function", "optional"]

    static let library = ["sort", "stable_sort", "reverse", "lower_bound", "upper_bound", "binary_search", "max", "min",
        "swap", "accumulate", "partial_sum", "iota", "fill", "memset", "make_pair", "make_tuple", "push_back", "emplace_back",
        "pop_back", "push", "pop", "top", "front", "back", "begin", "end", "rbegin", "rend", "size", "empty", "insert",
        "erase", "find", "count", "clear", "resize", "assign", "substr", "to_string", "stoi", "stoll", "getline", "cin",
        "cout", "cerr", "endl", "ios", "sync_with_stdio", "tie", "printf", "scanf", "abs", "sqrt", "pow", "gcd", "lcm",
        "next_permutation", "unique", "max_element", "min_element", "__builtin_popcount", "__builtin_popcountll",
        "__lg", "LLONG_MAX", "LLONG_MIN", "INT_MAX", "INT_MIN", "first", "second", "emplace", "nth_element",
        "fixed", "setprecision", "main", "include", "define", "bits/stdc++.h", "std"]

    private static let keywordRegex = try! NSRegularExpression(pattern: "\\b(" + keywords.joined(separator: "|") + ")\\b")
    private static let typeRegex = try! NSRegularExpression(pattern: "\\b(" + types.joined(separator: "|") + ")\\b")
    private static let numberRegex = try! NSRegularExpression(pattern: "\\b(0x[0-9a-fA-F]+|\\d+(\\.\\d+)?(e[+-]?\\d+)?)[uUlLfF]*\\b")
    private static let functionRegex = try! NSRegularExpression(pattern: "\\b[A-Za-z_][A-Za-z0-9_]*(?=\\s*\\()")
    private static let preprocessorRegex = try! NSRegularExpression(pattern: "^\\s*#\\s*\\w+[^\\n]*", options: .anchorsMatchLines)
    private static let stringRegex = try! NSRegularExpression(pattern: "\"(\\\\.|[^\"\\\\\\n])*\"?|'(\\\\.|[^'\\\\\\n])*'")
    private static let commentRegex = try! NSRegularExpression(pattern: "//[^\\n]*|/\\*[\\s\\S]*?(\\*/|$)")

    static var baseAttributes: [NSAttributedString.Key: Any] {
        [.font: font(), .foregroundColor: foreground]
    }

    /// Re-colours the whole storage (fast enough for contest-sized files).
    static func highlight(_ storage: NSTextStorage) {
        let text = storage.string
        let full = NSRange(location: 0, length: (text as NSString).length)
        storage.beginEditing()
        storage.setAttributes(baseAttributes, range: full)
        func paint(_ re: NSRegularExpression, _ color: PColor) {
            for m in re.matches(in: text, range: full) {
                storage.addAttribute(.foregroundColor, value: color, range: m.range)
            }
        }
        paint(numberRegex, numberColor)
        paint(functionRegex, functionColor)
        paint(typeRegex, typeColor)
        paint(keywordRegex, keywordColor)
        paint(preprocessorRegex, preprocessorColor)
        paint(stringRegex, stringColor)
        paint(commentRegex, commentColor)
        storage.endEditing()
    }

    // MARK: Completion

    /// Suggestions for the identifier prefix: language words plus identifiers already in the file.
    static func completions(for prefix: String, in text: String, limit: Int = 12) -> [String] {
        guard prefix.count >= 1 else { return [] }
        var seen = Set<String>()
        var local: [String] = []
        let ns = text as NSString
        if let re = try? NSRegularExpression(pattern: "\\b[A-Za-z_][A-Za-z0-9_]{2,}\\b") {
            for m in re.matches(in: text, range: NSRange(location: 0, length: ns.length)) {
                let w = ns.substring(with: m.range)
                if seen.insert(w).inserted { local.append(w) }
            }
        }
        let lower = prefix.lowercased()
        let pool = local + keywords + types + library
        var out: [String] = []
        var added = Set<String>()
        for w in pool where w != prefix && w.lowercased().hasPrefix(lower) && added.insert(w).inserted {
            out.append(w)
        }
        // Shorter, exact-case matches first
        out.sort { a, b in
            let ea = a.hasPrefix(prefix), eb = b.hasPrefix(prefix)
            return ea != eb ? ea : a.count < b.count
        }
        return Array(out.prefix(limit))
    }

    // MARK: Editing helpers

    static let indentUnit = "    "
    static let pairs: [String: String] = ["(": ")", "[": "]", "{": "}", "\"": "\"", "'": "'"]
    static let closers: Set<String> = [")", "]", "}", "\"", "'"]

    static func isIdentifierChar(_ c: Character) -> Bool { c.isLetter || c.isNumber || c == "_" }

    /// Leading whitespace of the line containing `location`.
    static func indentation(of text: NSString, at location: Int) -> String {
        let line = text.lineRange(for: NSRange(location: min(location, text.length), length: 0))
        let s = text.substring(with: line)
        return String(s.prefix { $0 == " " || $0 == "\t" })
    }

    /// Text to insert for Return: keeps indentation, indents after `{`, and splits `{}` onto three lines.
    /// Returns the string and the cursor offset inside it.
    static func newline(in text: NSString, at location: Int) -> (String, Int) {
        let indent = indentation(of: text, at: location)
        let before = location > 0 ? text.substring(with: NSRange(location: location - 1, length: 1)) : ""
        let after = location < text.length ? text.substring(with: NSRange(location: location, length: 1)) : ""
        if before == "{" {
            let inner = "\n" + indent + indentUnit
            if after == "}" { return (inner + "\n" + indent, inner.utf16.count) }
            return (inner, inner.utf16.count)
        }
        let s = "\n" + indent
        return (s, s.utf16.count)
    }

    /// Toggles `// ` on every line touched by `range`. Returns the replacement range and text.
    static func toggleComment(in text: NSString, range: NSRange) -> (NSRange, String) {
        let lines = text.lineRange(for: range)
        let block = text.substring(with: lines)
        var parts = block.components(separatedBy: "\n")
        let trailing = parts.last == "" ? parts.removeLast() : nil
        let allCommented = parts.filter { !$0.trimmingCharacters(in: .whitespaces).isEmpty }
            .allSatisfy { $0.trimmingCharacters(in: .whitespaces).hasPrefix("//") }
        let minIndent = parts.filter { !$0.trimmingCharacters(in: .whitespaces).isEmpty }
            .map { $0.prefix { $0 == " " }.count }.min() ?? 0
        let changed = parts.map { line -> String in
            if line.trimmingCharacters(in: .whitespaces).isEmpty { return line }
            if allCommented {
                if let r = line.range(of: "// ") ?? line.range(of: "//") { return line.replacingCharacters(in: r, with: "") }
                return line
            }
            let idx = line.index(line.startIndex, offsetBy: minIndent)
            return String(line[..<idx]) + "// " + String(line[idx...])
        }
        return (lines, changed.joined(separator: "\n") + (trailing != nil ? "\n" : ""))
    }
}
