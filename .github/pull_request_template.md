## What and why

<!-- The change, and the issue it closes ("Closes #…"). -->

## Checks

- [ ] `(cd HomeboxKit && swift test)`
- [ ] `xcodebuild test -scheme SwiftBox` (unit and UI tests) on an iPhone simulator
- [ ] New user-facing strings have a French translation in `Localizable.xcstrings`
- [ ] `xcodegen generate` run and the project committed, if files were added or removed
- [ ] No credentials, tokens, real server addresses or personal data

<!-- Target `dev`. Only release and hotfix pull requests target `main` (see AGENTS.md › Branches and releases). -->
