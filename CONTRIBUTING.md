# Contributing to CCC Tools

Thanks for helping! This app is for students preparing for the CCC Senior contest, so changes should make practising, learning or getting help faster and clearer.

## Setup

1. Install Xcode 27.2 or later and the Command Line Tools (`xcode-select --install`).
2. Clone the repo and turn on the secret-scanning hook:
   ```bash
   git config core.hooksPath .githooks
   ```
3. Open `CCC Tools.xcodeproj`, choose the **CCC Tools** scheme and **My Mac**, and press **⌘R**.

Signing uses Xcode's automatic signing. Don't commit your own team ID or bundle identifier changes.

## Ground rules

- **Never commit secrets.** API keys and tokens are entered in the app's Settings and stored in the Keychain. Don't add keys to code, tests, sample data, screenshots or issue reports. The pre-commit hook and CI will stop most mistakes; if one gets through anyway, see [SECURITY.md](SECURITY.md).
- **C++ and CCC Senior only.** Algorithm samples should be contest-ready C++ (C++20, `bits/stdc++.h` is fine).
- **Don't commit problem statements** or other contest material; they're loaded from DMOJ at runtime.
- **Keep it native.** SwiftUI, no new third-party Swift packages without discussing it in an issue first.

## Code style

- Swift 5 language mode with `MainActor` default isolation (see the build settings). Mark background helpers `nonisolated` and keep them `Sendable`.
- Use `@Observable` for state and keep views small.
- Platform-specific code (Process, local judge, Claude Code, AI voice) goes behind `#if os(macOS)` so the iOS and visionOS builds keep compiling.
- Comments explain *why*, not *what*.

## Before opening a pull request

- [ ] It builds for macOS **and** for the iOS Simulator with no new warnings:
      ```bash
      xcodebuild -scheme "CCC Tools" -destination 'platform=macOS' build
      xcodebuild -scheme "CCC Tools" -destination 'generic/platform=iOS Simulator' build
      ```
- [ ] `scripts/check-secrets.sh` passes.
- [ ] You tried the change in the running app (and say how in the PR).
- [ ] UI changes include a screenshot with no personal data (no tokens, usernames or emails).

Keep pull requests focused: one fix or feature each.
