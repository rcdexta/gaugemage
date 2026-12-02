---
title: "GaugeMage project handoff"
agent: "codex"
---

# GaugeMage project handoff

GaugeMage is a native Mac menu bar monitor for Apple Silicon and macOS 14 or later. The menu bar shows ongoing activity, the inspectors show which processes are using resources, and the history lets you look back at a slowdown. Live instruments can stay beside the work in a floating window. The first line of an inspector reports a measured condition or leading measured contributor. When the recorder is overdue, that line identifies the age of the evidence.

## State at handoff

Verified December 1, 2026, Pacific time.

| Surface | State |
| :--- | :--- |
| Installed app | GaugeMage **0.1.4** runs from `~/Applications/GaugeMage.app`. The UI and sampler were both running and the sampler was writing fresh history. |
| Development | Work from `main` in the GaugeMage checkout. Version 0.1.4 adds per-core CPU load and a separate GPU readout. |
| Local landing page | `.build/site/index.html`. The header leads with **Download for Mac**, with real inspector, Settings, and chip-meter previews across four themes. |
| Public GitHub | `rcdexta/gaugemage` uses `main` for the app source and `gh-pages` for the site, installer, and app source ZIP. The prior public preview DMG at `6349ccb` mounted as **0.1.2**. The release packaged for this handoff is **0.1.4**. |
| Custom domain | GitHub Pages reports a built site configured for `gaugemage.app`, with HTTPS enforcement off. TLS checks for the apex and `www` returned a certificate hostname mismatch. Treat the public site URL as unavailable in normal browsers until both hosts pass HTTPS verification. |

The three docs for getting underway are the [README](../README.md), the [contribution guide](../CONTRIBUTE.md), and the [agent guide](../AGENTS.md). GitHub serves the installer directly while the custom domain’s certificate is pending. [Public repository](https://github.com/rcdexta/gaugemage) · [Current preview installer](https://raw.githubusercontent.com/rcdexta/gaugemage/refs/heads/gh-pages/GaugeMage.dmg)

## What shipped locally

| Surface | Behavior |
| :--- | :--- |
| Menu bar | CPU and Network are pinned by default. CPU has a live bar per logical core, with alternatives for cluster load and total CPU history. Network stacks down and up rates and follows the primary interface for its icon. Settings can pin Memory, Disk Space, or a saved gauge. |
| CPU and Overview | The CPU view shows each logical core’s measured percentage and bar, grouped by hardware cluster where available. Compatible counters add active-time cluster frequency. GPU gets a separate block with detected core count and overall device utilization. The total CPU trace is scrub-ready and sits below the core readings. Overview adds a compact system summary. |
| Floating instruments | **Float CPU & GPU** opens an always-on-top panel with a minute of per-core history and a distinct GPU history strip. Click to open or drag the button to place it. Network and individual charts can also float. The floating panels keep following the recorder while the inspector shows a past sample. |
| Recent events | **CPU → What happened just now?** aligns recorder delay, memory pressure, swap-outs, disk reads and writes, thermal state, and CPU on the same minute. Scrub to the sample and inspect the measured CPU contributors. Gaps represent missing readings. A late recorder wake describes its sampling delay. |
| Network | Physical link totals cover concurrent Wi-Fi and Ethernet. Separate rows show each link and the default route. Per-process traffic is measured independently using `nettop` on an eight-second schedule. **Measure latency** opts into periodic IPv4 pings to the current gateway and 1.1.1.1 while the live Network inspector is open. |
| Memory and Disk Space | Memory shows pressure context, resident memory leaders, and wired, compressed, and swap amounts. Disk Space shows startup volume capacity and disk rates. Click **Scan** to rank the five largest immediate folders in Home or Startup data by allocated bytes. The walk runs at background priority and caches the last completed result. APFS shared blocks can make that ranking differ from reclaimable space. |
| Ideas and wishes | Contextual suggestions match partial words. Tab completes, arrows move through suggestions, and Return chooses a suggestion or submits a custom request. A suggested gauge goes into the current pane. Provider and file-based recipes use an inline preview before adding. Saved gauges survive relaunch and can be edited, pinned, or removed. Legacy recipes without a pane appear in Overview. |
| Themes | Graphite uses monochrome and strong rules. Phosphor uses green mono readouts. Cobalt uses navy and cyan with condensed headings. Ember uses warm tones and serif headings. The themes extend through the inspector, Settings, wish area, and floating instruments, with variants for macOS light and dark appearances. |
| Landing page | Plain product copy sits beside a photograph-backed Mac preview. Visitors can switch between Network, Settings, and the chip meter in all four themes, open screenshots at full size, and download the DMG from the header. The site preview and installer are packaged together for version 0.1.4. |

GaugeMage reports GPU utilization for the device as a whole. Process CPU percentages use the capacity of the entire Mac as the denominator. A process ranked highest in a sample was the leading measured contributor at that time. A pressure warning alone supplies system-wide context.

## Architecture and data flow

The installed app is Swift. The Swift package has one executable target, one C bridge target, and an XCTest target. The small C bridge uses Darwin and Apple Silicon counters where Swift does not directly own the interface. The static website has its own HTML, CSS, and JavaScript.

```text
macOS counters          nettop and selected JSON files
      |                        |
      v                        v
Swift recorder child process on a two-second sampling loop
      |                                    |
      | Unix datagrams                     | bounded writer queue
      v                                    v
Swift Model                           Hourly JSONL journal
      |                                    |
      ├◀────── reload and catch-up ───────┘
      |
      ├──▶ AppKit menu bar and floating windows
      └──▶ SwiftUI inspectors, Settings, and wish widgets
```

The app spawns the same executable in recorder mode. The recorder checks that the app is still its parent. It can keep collecting during a recoverable UI stall if macOS still schedules it. Live frames can drop while the socket is full, and the UI can backfill from the journal when it catches up. The journal writer is bounded and records a warning when writes fail or fall behind. A normal app quit stops the child. A kernel halt or power loss leaves the samples already written to disk.

The UI keeps the last 15 minutes in memory. Journals retain roughly 24 hours in `~/Library/Application Support/GaugeMage/History`. Saved gauge JSON files live beside them in `Gauges`. Use `GAUGEMAGE_DATA_DIRECTORY` for an isolated test run. Recipe JSON has a version, a sensor, a chart type, and optional scope or source fields. Changing the schema requires compatibility with earlier recipe and journal files.

Custom wishes use the user’s selected, signed-in Codex or Claude Code CLI. The CLI receives the submitted wish and allowed recipe schema. GaugeMage validates the returned JSON and renders supported metrics locally. For a local measurement, the user chooses the JSON or JSON Lines file and numeric field. The returned recipe supplies data configuration.

## Where to work

| Area | Files |
| :--- | :--- |
| App lifecycle and Settings | [App.swift](../Sources/Gauges/App.swift), [main.swift](../Sources/Gauges/main.swift), [Model.swift](../Sources/Gauges/Model.swift) |
| Sampling and persistence | [Sampler.swift](../Sources/Gauges/Sampler.swift), [Reading.swift](../Sources/Gauges/Reading.swift), [MacProbe](../Sources/MacProbe) |
| Inspectors and floating instruments | [Inspector.swift](../Sources/Gauges/Inspector.swift), [ChipView.swift](../Sources/Gauges/ChipView.swift), [RecentMinute.swift](../Sources/Gauges/RecentMinute.swift), [Instruments.swift](../Sources/Gauges/Instruments.swift), [StatusReadout.swift](../Sources/Gauges/StatusReadout.swift) |
| Network and storage | [NetworkLinks.swift](../Sources/Gauges/NetworkLinks.swift), [Traffic.swift](../Sources/Gauges/Traffic.swift), [LatencyView.swift](../Sources/Gauges/LatencyView.swift), [FolderUsage.swift](../Sources/Gauges/FolderUsage.swift) |
| Themes and wishes | [Theme.swift](../Sources/Gauges/Theme.swift), [WishField.swift](../Sources/Gauges/WishField.swift), [Wishes.swift](../Sources/Gauges/Wishes.swift), [FileSampler.swift](../Sources/Gauges/FileSampler.swift) |
| Website and builds | [site](../site), [build-app](../scripts/build-app), [build-site](../scripts/build-site), [Info.plist](../Info.plist) |

The first design pass and its reference images live in [Widget design pass](widget-design.md). That document records the original direction. The implementation and screenshots in `site/media` represent later revisions.

## Packaging and remaining work

- **Build and verify locally.** Use `./scripts/build-app` to produce the arm64 app bundle. Use `./scripts/build-site` from the full Git checkout after committing the intended changes. It builds from the commit, creates a drag-to-Applications DMG and app source ZIP, and stages the static site locally. Mount and check the version inside the DMG. Verify the header download and compare the downloaded bytes with the staged file.
- **Publish artifacts separately from the development checkout.** The `pages` remote publishes static output via `gh-pages`. Preserve the custom domain in `CNAME` and the public branch’s `.nojekyll`. Confirm that the public site and installer correspond to the same intended build after deployment.
- **Resolve the domain and distribution state.** HTTPS for `gaugemage.app` and `www.gaugemage.app` still needs a valid certificate and verified redirects. The preview DMG is signed ad hoc. A public release with standard macOS trust needs Developer ID signing and Apple notarization. Choose a license before describing GaugeMage as open source. There is no project license file in the checkout at handoff.
- **Track the proposed run monitor separately.** Agent sessions, approval state, job-to-process attribution, and a run timeline were design ideas. The current app is a machine and process monitor. A run-aware model, provider hooks, and cross-run attribution still need product and engineering work.

## Verification already done

The 0.1.4 XCTest run executed 14 tests with zero failures and the opt-in live provider test skipped. Native UI checks on the M4 Max verified all 16 CPU core labels and values, the separate 40-core GPU readout, and opening and closing the floating panel. The app and child recorder were checked after installation. The local site passed installer and gallery checks at 320, 390, 970, and 1440 pixels. Broader Mac hardware validation, a fresh public install, and custom-domain HTTPS are separate release checks.
