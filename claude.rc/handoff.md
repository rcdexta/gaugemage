---
title: "GaugeMage project handoff"
agent: "codex"
---

# GaugeMage project handoff

## Release

1. Bump `CFBundleShortVersionString` and `CFBundleVersion` in Info.plist, commit, and push `main` to the `pages` remote.
2. Run `./scripts/build-site`. Mount `.build/site/GaugeMage.dmg` and check the app version.
3. Run `./scripts/publish-site`. It publishes `.build/site` to `gh-pages` and waits until gaugemage.app serves the same DMG.

The DMG is signed ad hoc. Developer ID signing and notarization wait for an Apple developer account.

## Open follow-ups

- Codex hooks run synchronously because Codex support for async hooks is unconfirmed. Measure the hook latency in a release build.
- A wait clears when the run works again or its transcript changes. Test that rule against real approval prompts in both agents.
- Try the glance panel placement and dismissal, window activation, and the Settings → Runs install on a real menu bar.
