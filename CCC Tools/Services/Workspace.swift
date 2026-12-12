import Foundation
#if os(macOS)
import AppKit
#endif

/// A local folder of per-problem solution files that VS Code opens as a workspace.
/// VS Code provides g++ compilation (⌘⇧B runs the bundled sample judge), IntelliSense and highlighting;
/// the app keeps the file and its own editor in sync.
enum Workspace {
    static var root: URL {
        let docs = FileManager.default.urls(for: .documentDirectory, in: .userDomainMask)[0]
        return docs.appendingPathComponent("CCC Workspace", isDirectory: true)
    }

    static var includeDir: URL { root.appendingPathComponent(".include", isDirectory: true) }

    static func fileName(problem: String) -> String { "\(problem).cpp" }

    /// The blank C++ file every new problem starts from.
    static let starter = """
    #include <bits/stdc++.h>
    using namespace std;
    using ll = long long;

    int main() {
        ios::sync_with_stdio(false);
        cin.tie(nullptr);

        return 0;
    }

    """

    static func fileURL(problem: String) -> URL {
        root.appendingPathComponent(problem, isDirectory: true)
            .appendingPathComponent(fileName(problem: problem))
    }

    static func read(_ url: URL) -> (text: String, modified: Date)? {
        guard let text = try? String(contentsOf: url, encoding: .utf8),
              let attrs = try? FileManager.default.attributesOfItem(atPath: url.path),
              let date = attrs[.modificationDate] as? Date else { return nil }
        return (text, date)
    }

    static func write(_ text: String, to url: URL) {
        try? FileManager.default.createDirectory(at: url.deletingLastPathComponent(), withIntermediateDirectories: true)
        try? Data(text.utf8).write(to: url, options: .atomic)
    }

    // MARK: Scaffold

    /// Writes the VS Code config, judge script and a clang-compatible <bits/stdc++.h>.
    static func ensureScaffold() {
        let fm = FileManager.default
        let files: [(String, String)] = [
            (".vscode/tasks.json", tasksJSON),
            (".vscode/settings.json", settingsJSON),
            (".vscode/c_cpp_properties.json", cppPropertiesJSON),
            (".ccc/judge.sh", judgeScript),
            (".include/bits/stdc++.h", stdcppHeader),
            ("README.md", readme),
        ]
        for (path, content) in files {
            let url = root.appendingPathComponent(path)
            try? fm.createDirectory(at: url.deletingLastPathComponent(), withIntermediateDirectories: true)
            if (try? String(contentsOf: url, encoding: .utf8)) != content {
                try? Data(content.utf8).write(to: url, options: .atomic)
            }
        }
    }

    // MARK: Samples

    /// Saves `sampleN.in` / `sampleN.out` next to the solution (for the VS Code ⌘⇧B judge).
    static func writeSamples(problem: String, samples: [SampleCase]) {
        let dir = root.appendingPathComponent(problem, isDirectory: true)
        for (i, s) in samples.enumerated() {
            let inURL = dir.appendingPathComponent("sample\(i + 1).in")
            if !FileManager.default.fileExists(atPath: inURL.path) { write(s.input, to: inURL) }
            let outURL = dir.appendingPathComponent("sample\(i + 1).out")
            if !s.output.isEmpty, !FileManager.default.fileExists(atPath: outURL.path) { write(s.output, to: outURL) }
        }
    }

    // MARK: Opening

    #if os(macOS)
    static let editorBundleIDs = ["com.microsoft.VSCode", "com.microsoft.VSCodeInsiders", "com.vscodium"]

    static var isVSCodeInstalled: Bool {
        editorBundleIDs.contains { NSWorkspace.shared.urlForApplication(withBundleIdentifier: $0) != nil }
    }

    /// Opens the workspace folder and the solution file in VS Code.
    static func openInVSCode(file: URL) async -> Bool {
        for id in editorBundleIDs {
            guard let app = NSWorkspace.shared.urlForApplication(withBundleIdentifier: id) else { continue }
            let config = NSWorkspace.OpenConfiguration()
            config.activates = true
            if (try? await NSWorkspace.shared.open([root, file], withApplicationAt: app, configuration: config)) != nil {
                return true
            }
        }
        // Fall back to the URL scheme.
        if let url = URL(string: "vscode://file" + file.path.addingPercentEncoding(withAllowedCharacters: .urlPathAllowed)!) {
            return NSWorkspace.shared.open(url)
        }
        return false
    }

    static func reveal(_ url: URL) {
        NSWorkspace.shared.activateFileViewerSelecting([url])
    }
    #endif

    // MARK: Templates

    private static let tasksJSON = #"""
    {
      "version": "2.0.0",
      "tasks": [
        {
          "label": "CCC: Compile & run samples",
          "type": "shell",
          "command": "bash",
          "args": ["${workspaceFolder}/.ccc/judge.sh", "${file}"],
          "group": { "kind": "build", "isDefault": true },
          "presentation": { "reveal": "always", "panel": "dedicated", "clear": true, "focus": false },
          "problemMatcher": ["$gcc"]
        },
        {
          "label": "CCC: Compile & run (type input)",
          "type": "shell",
          "command": "bash",
          "args": ["${workspaceFolder}/.ccc/judge.sh", "${file}", "--stdin"],
          "presentation": { "reveal": "always", "panel": "dedicated", "clear": true, "focus": true },
          "problemMatcher": ["$gcc"]
        }
      ]
    }
    """#

    private static let settingsJSON = #"""
    {
      "C_Cpp.default.cppStandard": "c++20",
      "C_Cpp.default.includePath": ["${workspaceFolder}/.include"],
      "files.exclude": {
        "**/.a.out": true, "**/.actual": true, "**/.stderr": true, "**/.time": true, "**/.classes": true
      },
      "files.autoSave": "afterDelay",
      "files.autoSaveDelay": 500
    }
    """#

    private static let cppPropertiesJSON = #"""
    {
      "configurations": [
        {
          "name": "CCC",
          "includePath": ["${workspaceFolder}/.include", "${default}"],
          "cppStandard": "c++20",
          "intelliSenseMode": "${default}"
        }
      ],
      "version": 4
    }
    """#

    private static let judgeScript = #"""
    #!/bin/bash
    # CCC Tools local judge — compiles a solution and runs it on every sampleN.in beside it.
    # Usage: judge.sh <source file> [--stdin]
    src="$1"
    if [ -z "$src" ] || [ ! -f "$src" ]; then echo "Open a solution file first."; exit 1; fi
    dir="$(cd "$(dirname "$src")" && pwd)"
    root="$(cd "$(dirname "$0")/.." && pwd)"
    ext="${src##*.}"

    if [ -z "$CXX" ]; then
      for c in g++-15 g++-14 g++-13 g++; do command -v "$c" >/dev/null 2>&1 && CXX="$c" && break; done
    fi

    case "$ext" in
      cpp|cc)
        echo "▸ $CXX -std=c++20 -O2 $(basename "$src")"
        "$CXX" -std=c++20 -O2 -Wall -Wextra -Wshadow -I"$root/.include" "$src" -o "$dir/.a.out" || { echo "✗ Compile error"; exit 1; }
        run=("$dir/.a.out") ;;
      c)
        gcc -O2 -Wall "$src" -o "$dir/.a.out" -lm || { echo "✗ Compile error"; exit 1; }
        run=("$dir/.a.out") ;;
      py)
        if command -v pypy3 >/dev/null 2>&1; then run=(pypy3 "$src"); else run=(python3 "$src"); fi ;;
      java)
        javac -d "$dir/.classes" "$src" || { echo "✗ Compile error"; exit 1; }
        run=(java -cp "$dir/.classes" Main) ;;
      *) echo "Unsupported file type: .$ext"; exit 1 ;;
    esac

    shopt -s nullglob
    inputs=("$dir"/sample*.in)
    if [ "$2" = "--stdin" ] || [ ${#inputs[@]} -eq 0 ]; then
      echo "▸ Running — type input, then Ctrl-D"
      "${run[@]}"
      exit $?
    fi

    TIMEFORMAT=%R
    pass=0
    for f in "${inputs[@]}"; do
      name="$(basename "$f" .in)"
      out="${f%.in}.out"
      { time "${run[@]}" < "$f" > "$dir/.actual" 2> "$dir/.stderr"; } 2> "$dir/.time"
      code=$?
      t="$(tail -n 1 "$dir/.time")"
      if [ $code -ne 0 ]; then
        echo "✗ $name  RTE (exit $code, ${t}s)"
        head -n 8 "$dir/.stderr"
      elif [ -f "$out" ] && diff -bB "$dir/.actual" "$out" > /dev/null; then
        echo "✓ $name  AC  (${t}s)"
        pass=$((pass + 1))
      elif [ -f "$out" ]; then
        echo "✗ $name  WA  (${t}s)"
        echo "  expected:"; sed 's/^/    /' "$out" | head -n 15
        echo "  got:";      sed 's/^/    /' "$dir/.actual" | head -n 15
      else
        echo "• $name  (${t}s) — no expected output; got:"
        sed 's/^/    /' "$dir/.actual" | head -n 15
      fi
    done
    echo "────────────"
    echo "$pass/${#inputs[@]} samples passed"
    """#

    /// GCC's <bits/stdc++.h> doesn't exist with Apple clang, so provide one.
    private static let stdcppHeader = """
    // Compatibility <bits/stdc++.h> for Apple clang (generated by CCC Tools).
    #pragma once
    #include <cassert>
    #include <cctype>
    #include <climits>
    #include <cstdint>
    #include <cmath>
    #include <cstdio>
    #include <cstdlib>
    #include <cstring>
    #include <ctime>
    #include <algorithm>
    #include <array>
    #include <bitset>
    #include <chrono>
    #include <complex>
    #include <deque>
    #include <functional>
    #include <iomanip>
    #include <iostream>
    #include <iterator>
    #include <limits>
    #include <list>
    #include <map>
    #include <numeric>
    #include <optional>
    #include <queue>
    #include <random>
    #include <set>
    #include <sstream>
    #include <stack>
    #include <string>
    #include <tuple>
    #include <unordered_map>
    #include <unordered_set>
    #include <utility>
    #include <vector>
    #include <bit>
    #include <string_view>
    #include <cstdint>

    // GCC/glibc extras that DMOJ's GCC accepts but Apple clang lacks.
    #ifndef LONG_LONG_MAX
    #define LONG_LONG_MAX LLONG_MAX
    #endif
    #ifndef LONG_LONG_MIN
    #define LONG_LONG_MIN LLONG_MIN
    #endif
    #ifndef ULONG_LONG_MAX
    #define ULONG_LONG_MAX ULLONG_MAX
    #endif
    #if defined(_LIBCPP_VERSION)
    namespace std {
    template <class T> constexpr T __gcd(T a, T b) { while (b) { T t = a % b; a = b; b = t; } return a < 0 ? -a : a; }
    constexpr int __lg(int n) { return 31 - __builtin_clz((unsigned)n); }
    constexpr long long __lg(long long n) { return 63 - __builtin_clzll((unsigned long long)n); }
    constexpr long long __lg(unsigned long long n) { return 63 - __builtin_clzll(n); }
    constexpr int __lg(unsigned n) { return 31 - __builtin_clz(n); }
    constexpr long __lg(long n) { return 63 - __builtin_clzll((unsigned long long)n); }
    }
    #endif

    """

    private static let readme = """
    # CCC Workspace

    Managed by **CCC Tools**. Each problem has its own folder with your solution and the DMOJ samples.

    - **⌘⇧B** in VS Code: compile with g++ (-std=c++20 -O2) and run every `sampleN.in`, diffing against `sampleN.out`.
    - **Terminal → Run Task → "CCC: Compile & run (type input)"** to type input yourself.
    - The CCC Tools editor can also compile and run samples itself (⌘B).
    - Edits sync automatically with the CCC Tools app. Submit from the app's **Submit** tab (⌘↩).
    - Install the **C/C++** extension (ms-vscode.cpptools) for IntelliSense. 
    """
}
