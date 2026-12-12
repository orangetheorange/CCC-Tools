<p align="center">
  <img src="docs/icon.png" width="128" alt="CCC Tools icon">
</p>

<h1 align="center">CCC Tools</h1>

<p align="center">
  A native study app for the <b>Canadian Computing Competition (CCC), Senior division</b>.<br>
  Practice real past problems in C++, judge them locally and on DMOJ, and get help from an AI tutor you can talk to.
</p>

<p align="center">
  <img alt="Platforms" src="https://img.shields.io/badge/platforms-macOS%20%7C%20iOS%20%7C%20visionOS-blue">
  <img alt="Swift" src="https://img.shields.io/badge/Swift-SwiftUI-orange">
  <img alt="License" src="https://img.shields.io/badge/license-MIT-green">
</p>

---

The app is built around one goal: **full marks on S1–S3 and partial marks on S4**. Everything is C++, everything is Senior-level, and the UI is meant to stay out of your way while you solve.

## Features

**Practice**
- Every CCC Senior problem on DMOJ, grouped by question number (S1–S5) and sorted by points, with "Full marks" / "Partial" goals per level.
- Native problem statements (not a web page), with the sample cases pulled out automatically.
- Built-in C++ editor with syntax highlighting, autocomplete, auto-indent and bracket pairing, with shortcuts: `⌘B` runs the samples, `⇧⌘B` runs custom input, `⌘↩` submits.
- Local judging with your Mac's compiler (`-std=c++20 -O2`), including a `bits/stdc++.h` shim so GCC-style code compiles with Apple clang.
- Submit to DMOJ and see results; browse your past submissions and reopen old code in the editor.
- Optional two-way sync with VS Code.

**Learn**
- 26 algorithms that actually matter for CCC, each as real, contest-ready C++ linked to past problems that use it: prefix sums, binary search on the answer, BFS/DFS, Dijkstra, Bellman-Ford, Floyd-Warshall, Kruskal + DSU, topological sort, knapsack and grid DP, LIS, Fenwick and segment trees, LCA and more.
- Contest cheat sheet, complexity estimator and a 3-hour mock contest timer.

**AI tutor**
- Chat tutor that gives hints instead of spoilers, explains the problem first, and can review your code.
- **Voice tutor with a shared whiteboard:** talk while you code; the tutor listens, answers out loud and draws grids, arrays, graphs and traces on a whiteboard you can draw on too.
- English and Mandarin (普通话).
- Optional natural AI voice (Qwen3-TTS) that runs entirely on your Mac.

## Requirements

| | |
|---|---|
| OS | macOS 27.2 or later on Apple Silicon (iOS / iPadOS / visionOS 27.2 for the companion builds) |
| Xcode | 27.2 or later |
| Compiler | Xcode Command Line Tools (`xcode-select --install`) for local judging |
| AI tutor | **Either** [Claude Code](https://claude.com/claude-code) installed and signed in (macOS, no API key needed) **or** a Claude API key |
| DMOJ | A free [dmoj.ca](https://dmoj.ca) account if you want to submit and see your history |

Local judging, Claude Code, the VS Code bridge and the AI voice are macOS-only. On iPhone/iPad the tutor uses the Claude API.

## Getting started

```bash
git clone <this-repo-url>
cd "CCC Tools"
git config core.hooksPath .githooks   # turn on the secret-scanning pre-commit hook
open "CCC Tools.xcodeproj"
```

Then pick the **CCC Tools** scheme and **My Mac**, and press **⌘R**.

> To run on a device or distribute the app you'll need to choose your own team under *Signing & Capabilities* and set your own bundle identifier.

### First-time setup (inside the app)

Open **Settings** (the gear in the toolbar):

1. **DMOJ account** – *Sign in with browser*, generate an API token on your DMOJ profile page, then paste it. The token is checked with DMOJ and stored in the Keychain.
2. **AI Tutor** – choose *Claude Code* (uses the Claude Code you're already signed in to) or *Claude API* and paste a key.
3. **AI voice** *(optional, macOS)* – *Install AI voice* downloads a private Python, the [mlx-audio](https://github.com/Blaizzy/mlx-audio) engine and the [Qwen3-TTS](https://huggingface.co/Qwen/Qwen3-TTS-12Hz-1.7B-CustomVoice) model (about 2 GB) into `~/Library/Application Support/CCCTools/tts`. Nothing else on your system is changed, and *Remove AI voice* deletes it all.

## Keys, tokens and privacy

This is a public repository, so **no secret ever lives in the code or in a file in the repo**:

- Your Claude API key and DMOJ token are entered in Settings and stored in the system **Keychain**. They are only sent to `api.anthropic.com` and `dmoj.ca` respectively.
- With the Claude Code backend, the app runs your local `claude` CLI and no key is handled by the app at all.
- Speech recognition and the AI voice run on-device.
- `.gitignore` excludes `.env` files, certificates, provisioning profiles and Xcode user data.
- `scripts/check-secrets.sh` scans for API keys and tokens. It runs as a **pre-commit hook** (after `git config core.hooksPath .githooks`) and in **GitHub Actions** on every push and pull request.

If you find a leaked secret or a security problem, please follow [SECURITY.md](SECURITY.md) instead of opening a public issue.

## Project structure

```
CCC Tools/
├── App/            App entry point and root tab view
├── Models/         Algorithm library (C++ templates)
├── Services/       DMOJ client and web bridge, Claude (API + Claude Code), local judge,
│                   workspace/VS Code sync, speech in/out, AI voice engine, whiteboard model
├── Stores/         Observable app state: settings, problems, chat tutor, voice tutor
├── Views/          SwiftUI screens: Home, Problems, Editor, Algorithms, Tutor, Whiteboard, Tools
└── AppIcon.icon/   Icon Composer app icon
scripts/            Repository tooling (secret scanner)
.githooks/          Git hooks (pre-commit secret scan)
.github/            CI workflow, issue and pull request templates
```

## Contributing

Contributions are welcome. See [CONTRIBUTING.md](CONTRIBUTING.md) for how to build, the code style, and what makes a good pull request.

## Acknowledgements

- Problems and judging by [DMOJ](https://dmoj.ca) through its public API.
- CCC problems are written by the Centre for Education in Mathematics and Computing (CEMC) at the University of Waterloo.
- AI tutor powered by [Claude](https://www.anthropic.com/claude).
- AI voice by [Qwen3-TTS](https://github.com/QwenLM/Qwen3-TTS) (Apache-2.0) running on [mlx-audio](https://github.com/Blaizzy/mlx-audio) (MIT), installed with [uv](https://github.com/astral-sh/uv).

This is an independent student project. It is not affiliated with or endorsed by the CEMC, the University of Waterloo, DMOJ, Anthropic or Alibaba. Problem statements are fetched from DMOJ at runtime and are not included in this repository.

## License

[MIT](LICENSE)
