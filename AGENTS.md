# Working on GaugeMage

GaugeMage is a native Swift app for Apple Silicon Macs on macOS 14 or later. SwiftUI and AppKit render the interface. The Swift recorder uses the C bridge in `Sources/MacProbe` for low-level counters. The product site is static HTML, CSS, and JavaScript.

- Read [README.md](README.md) for product behavior and [CONTRIBUTE.md](CONTRIBUTE.md) for development and verification.
- Keep the most urgent measured condition in the window subtitle, or in the info bar when it needs the user now. Put stale evidence ahead of conclusions. Distinguish measured zero, missing data, and estimates in charts and labels.
- Keep the sampling loop independent of the UI, slow collectors, and journal writes. Keep filesystem scans on demand and probes that generate traffic opt-in.
- Preserve decoding of older `Reading` journals and gauge recipes. A saved gauge without pane metadata appears only in the sidebar. Preserve the originating pane when a wish completes asynchronously.
- Use the existing formatting, track, and sampling components where they fit. Use system materials, controls, and semantic colors. The accent draws data, purple means an agent waits for the user, and orange and red mean pressure. Preserve keyboard interaction, menu bar alignment, and table density.
- Keep generated installer and site output in `.build/`. The `pages` remote serves the public site from `gh-pages`. The public `main` branch contains the Swift source and its history.

Run the Swift tests and build the app for code changes. Verify UI changes in the native window, glance panel, or floating window and verify site changes at phone and desktop widths. See the contribution guide for commands and smoke checks.
