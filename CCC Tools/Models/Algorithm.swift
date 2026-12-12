import SwiftUI

enum AlgoCategory: String, CaseIterable, Identifiable, Codable {
    case basics = "Basics"
    case search = "Searching"
    case graphs = "Graphs"
    case dp = "Dynamic Programming"
    case structures = "Data Structures"
    case math = "Math"
    case strings = "Strings"

    var id: String { rawValue }
    var short: String {
        switch self {
        case .dp: "DP"
        case .structures: "Structures"
        default: rawValue
        }
    }
    var icon: String {
        switch self {
        case .basics: "square.stack.3d.up"
        case .search: "magnifyingglass"
        case .graphs: "point.3.connected.trianglepath.dotted"
        case .dp: "tablecells"
        case .structures: "tree"
        case .math: "function"
        case .strings: "textformat.abc"
        }
    }
    var colors: [Color] {
        switch self {
        case .basics: [Color(red: 0.3, green: 0.6, blue: 1), Color(red: 0.2, green: 0.85, blue: 0.9)]
        case .search: [Color(red: 0.2, green: 0.8, blue: 0.6), Color(red: 0.5, green: 0.9, blue: 0.4)]
        case .graphs: [Color(red: 0.55, green: 0.35, blue: 1), Color(red: 0.9, green: 0.4, blue: 0.95)]
        case .dp: [Color(red: 1, green: 0.45, blue: 0.4), Color(red: 1, green: 0.7, blue: 0.3)]
        case .structures: [Color(red: 0.2, green: 0.5, blue: 0.95), Color(red: 0.55, green: 0.4, blue: 1)]
        case .math: [Color(red: 0.95, green: 0.6, blue: 0.2), Color(red: 1, green: 0.85, blue: 0.3)]
        case .strings: [Color(red: 0.9, green: 0.35, blue: 0.6), Color(red: 1, green: 0.55, blue: 0.5)]
        }
    }
    var gradient: LinearGradient { LinearGradient(colors: colors, startPoint: .topLeading, endPoint: .bottomTrailing) }
}

/// The CCC Senior level where a technique is needed.
enum AlgoLevel: Int, Codable, Comparable, CaseIterable, Identifiable {
    case s1 = 1, s2, s3, s4, beyond
    var id: Int { rawValue }
    static func < (a: Self, b: Self) -> Bool { a.rawValue < b.rawValue }
    var label: String {
        switch self {
        case .s1: "S1"
        case .s2: "S2"
        case .s3: "S3"
        case .s4: "S4"
        case .beyond: "S5 / bonus"
        }
    }
    var goal: String {
        switch self {
        case .s1, .s2, .s3: "Needed for full marks"
        case .s4: "Gets S4 partial marks"
        case .beyond: "Optional: beyond the target"
        }
    }
}

struct ProblemRef: Hashable, Codable {
    let code: String
    let name: String
}

struct Algorithm: Identifiable, Hashable {
    let id: String
    let name: String
    let category: AlgoCategory
    let level: AlgoLevel
    let time: String
    let summary: String
    let notes: [String]
    let cpp: String
    let sampleInput: String
    let sampleOutput: String
    let problems: [ProblemRef]

    func matches(_ query: String) -> Bool {
        let q = query.lowercased().trimmingCharacters(in: .whitespaces)
        if q.isEmpty { return true }
        let haystack = ([name, summary, category.rawValue, time, level.label] + notes + problems.map { "\($0.code) \($0.name)" })
            .joined(separator: " ").lowercased()
        return q.split(separator: " ").allSatisfy { haystack.contains($0) }
    }

    /// Context string sent to the tutor.
    var tutorContext: String {
        "The student is studying \"\(name)\" (\(time)). Summary: \(summary)\nTheir reference template:\n```cpp\n\(cpp)\n```"
    }
}
