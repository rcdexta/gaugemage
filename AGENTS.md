# Working on GaugeMage

GaugeMage is a native macOS menu bar monitor for Apple Silicon, built as a Swift package. Build and test it with `export DEVELOPER_DIR=/Applications/Xcode.app/Contents/Developer && swift test`. The tests also check the design and architecture rules in the source, and each failure names the rule.

Rules the tests cannot check:

- Lead with the most urgent measured condition and its age. A late recorder comes before any conclusion.
- Measured zero, missing data and estimates must look different in every chart and label.
- Keep slow collectors, filesystem scans and journal writes off the two-second sampling loop. Run scans on demand. Anything that sends network traffic or changes the user's agent setup is opt-in.
- Reuse the existing formatting, track and table components.
- After a UI change, render the panels offscreen in light and dark: `swift build`, then `GAUGEMAGE_SNAPSHOT=<folder> .build/debug/GaugeMage`, and again with `GAUGEMAGE_SNAPSHOT_DARK=1`.

Read README.md for product behavior, DESIGN.md for the design system, PRODUCT.md for product principles, CONTRIBUTE.md for smoke checks and packaging, and claude.rc/handoff.md for the release steps and open follow-ups.
