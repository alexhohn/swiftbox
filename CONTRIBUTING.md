# Contributing to SwiftBox

Thanks for helping! SwiftBox is a community iPhone app for [Homebox](https://github.com/sysadminsmedia/homebox), not affiliated with the Homebox team.

## Reporting a bug or asking for a feature

Open an [issue](https://github.com/alexhohn/swiftbox/issues/new/choose) and fill in the form. For a bug, the app version (Settings, at the bottom), the iOS version, the Homebox version and how you reach the server (local network, Tailscale, reverse proxy) usually explain most problems.

Security problems: see [SECURITY.md](SECURITY.md), not a public issue. Problems of the Homebox server itself belong to [sysadminsmedia/homebox](https://github.com/sysadminsmedia/homebox/issues).

## Changing the code

Requirements: Xcode with the iOS 26 SDK or newer, and [XcodeGen](https://github.com/yonaskolb/XcodeGen) if you add or remove files.

1. Fork the repository and create a branch from `main`: `feat/…`, `fix/…`, `docs/…`, `test/…` or `chore/…`.
2. Keep to the project rules in [AGENTS.md](AGENTS.md): SwiftUI, iOS 17 minimum, **no third-party dependency**, project generated from `project.yml`.
3. Every new user-facing string needs a French translation in `SwiftBox/Resources/Localizable.xcstrings` (English keys). If you don't speak French, say so in the pull request and the maintainer will add it.
4. Add or update tests: Swift Testing in `HomeboxKit/Tests` and `SwiftBoxTests`, XCTest UI tests in `SwiftBoxUITests`. The "Try with Demo Data" mode (`-demo` launch argument) needs no server.
5. Run the checks:
   ```bash
   (cd HomeboxKit && swift test)
   xcodebuild test -scheme SwiftBox -destination 'platform=iOS Simulator,name=iPhone 17 Pro'
   ```
6. Commit in English with [Conventional Commits](https://www.conventionalcommits.org/) (`feat:`, `fix:`, `docs:`, `test:`, `chore:`) and open a pull request into `main`. CI runs the tests and a Release build; it must pass before the merge.

Never commit credentials, tokens, real server addresses or personal data. To test against a real Homebox, use a throwaway server (`scripts/test-server.sh`), never your own inventory.

Version numbers, signing and App Store releases are handled by the maintainer.

## Licence

SwiftBox is GPL-3.0. By contributing, you agree that your contribution is released under the same licence.
