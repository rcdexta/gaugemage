# Working on GaugeMage

GaugeMage is a native Swift app for Apple Silicon Macs on macOS 14 or later. SwiftUI and AppKit render the interface. The Swift recorder uses the C bridge in `Sources/MacProbe` for low-level counters. The product site is static HTML, CSS, and JavaScript.

- Read [README.md](README.md) for product behavior and [CONTRIBUTE.md](CONTRIBUTE.md) for development and verification.
- Keep the inspector’s most urgent measured condition at the top. Put stale evidence ahead of conclusions. Distinguish measured zero, missing data, and estimates in charts and labels.
- Keep the sampling loop independent of the UI, slow collectors, and journal writes. Keep filesystem scans on demand and probes that generate traffic opt-in.
- Preserve decoding of older `Reading` journals and gauge recipes. A saved gauge without pane metadata belongs in Overview. Preserve the originating pane when a wish completes asynchronously.
- Use the existing theme, formatting, and sampling components where they fit. Prefer native controls and preserve keyboard interaction, menu bar alignment, and inspector density.
- Keep generated installer and site output in `.build/`. The `pages` remote serves the public site from `gh-pages`. The public `main` branch contains the Swift source and its history.

Run the Swift tests and build the app for code changes. Verify UI changes in the native inspector or floating window and verify site changes at phone and desktop widths. See the contribution guide for commands and smoke checks.
