---
title: "GaugeMage project handoff"
agent: "codex"
---

# GaugeMage project handoff

GaugeMage is a native Mac menu bar monitor for Apple Silicon and macOS 14 or later. The menu bar shows ongoing activity. One menu bar item holds every pinned readout. A glance panel under the clicked readout shows the current reading and the top processes. The window shows which processes and agent runs use resources, and its shared time axis lets you look back at a slowdown. Live instruments can stay beside the work in a floating window. The window subtitle reports a measured condition or the leading measured contributor. When the recorder is overdue, an info bar states the age of the evidence.

## State at handoff

Verified December 1, 2026, Pacific time.

| Surface | State |
| :--- | :--- |
| Installed app | GaugeMage **0.1.4** runs from `~/Applications/GaugeMage.app`. The UI and sampler were both running and the sampler was writing fresh history. |
| Development | Work from `main` in the GaugeMage checkout. Local `main` is ahead of the 0.1.4 release with the MIT license, the agent run monitor, and the native window and glance panel. These commits are not pushed. |
| Local landing page | `.build/site/index.html`. The header leads with **Download for Mac**, with inspector, Settings, and chip-meter previews across four themes. These previews show the 0.1.4 interface and need new screenshots before the next release. |
| Public GitHub | `rcdexta/gaugemage` uses `main` for the app source and `gh-pages` for the site, installer, and app source ZIP. The prior public preview DMG at `6349ccb` mounted as **0.1.2**. The release packaged for this handoff is **0.1.4**. |
| Custom domain | GitHub Pages serves `gaugemage.app` with HTTPS enforced. The certificate covers the apex and `www`. It was approved on December 1, 2026 and expires on March 1, 2027. GitHub renews it automatically. |

The three docs for getting underway are the [README](../README.md), the [contribution guide](../CONTRIBUTE.md), and the [agent guide](../AGENTS.md). [Public repository](https://github.com/rcdexta/gaugemage) · [Current preview installer](https://raw.githubusercontent.com/rcdexta/gaugemage/refs/heads/gh-pages/GaugeMage.dmg)

## Next release on local main

| Surface | Behavior |
| :--- | :--- |
| Window | A native window with a sidebar of signals and saved gauges, each with a live value. The top half shows Instruments-style tracks on one 15-minute axis. Dragging on any track moves every track and the table to that sample. The bottom half shows a sortable table and an Activity Monitor-style summary bar. The app shows a Dock icon only while the window is open. |
| Glance panel | Each readout in the menu bar item opens a compact panel in menu material, like iStat Menus. A row of category tabs with live values switches between Runs, CPU, Memory, Network, and Disk in place. Each tab shows the reading, a short history, extra stats, the top processes, a waiting runs line, and Open, Settings, and Quit. |
| Agent runs | The recorder finds Claude Code and Codex sessions in the process list and attributes each process tree to its run. The Runs pane shows CPU, memory, processes, folder, start time, and a lane for each run. Opt-in hooks from **Settings → Runs** add the approval and reply waits, drawn in purple everywhere. Codex asks the user to trust a new hook. |
| Accent | The four costume themes became one native palette with a user accent for data series. Saved theme names migrate to the closest accent. Purple is reserved for waits, and orange and red for pressure. |
| Gauges | **New Gauge** opens a sheet with local ideas and the provider request. A selected gauge shows the CPU of each source process, then its average, peak, and low. Its action menu moves it to another pane, pins it, floats it, edits the recipe, or removes it. |

## What 0.1.4 ships

| Surface | Behavior |
| :--- | :--- |
| Menu bar | CPU and Network are pinned by default. CPU has a live bar per logical core, with alternatives for cluster load and total CPU history. Network stacks down and up rates and follows the primary interface for its icon. Settings can pin Memory, Disk Space, or a saved gauge. |
| CPU and Overview | The CPU view shows each logical core’s measured percentage and bar, grouped by hardware cluster where available. Compatible counters add active-time cluster frequency. GPU gets a separate block with detected core count and overall device load. The total CPU trace is scrub-ready and sits below the core readings. Overview adds a compact system summary. |
| Floating instruments | **Float CPU & GPU** opens an always-on-top panel with a minute of per-core history and a distinct GPU history strip. Click to open or drag the button to place it. Network and individual charts can also float. The floating panels keep following the recorder while the inspector shows a past sample. |
| Recent events | **CPU → What happened just now?** aligns recorder delay, memory pressure, swap-outs, disk reads and writes, thermal state, and CPU on the same minute. Scrub to the sample and inspect the measured CPU contributors. Gaps represent missing readings. A late recorder wake describes its sampling delay. |
| Network | Physical link totals cover concurrent Wi-Fi and Ethernet. Separate rows show each link and the default route. Per-process traffic is measured independently using `nettop` on an eight-second schedule. **Measure latency** opts into periodic IPv4 pings to the current gateway and 1.1.1.1 while the live Network inspector is open. |
| Memory and Disk Space | Memory shows pressure context, resident memory leaders, and wired, compressed, and swap amounts. Disk Space shows startup volume capacity and disk rates. Click **Scan** to rank the five largest immediate folders in Home or Startup data by allocated bytes. The walk runs at background priority and caches the last completed result. APFS shared blocks can make that ranking differ from reclaimable space. |
| Ideas and wishes | Contextual suggestions match partial words. Tab completes, arrows move through suggestions, and Return chooses a suggestion or submits a custom request. A suggested gauge goes into the current pane. Provider and file-based recipes use an inline preview before adding. Saved gauges survive relaunch and can be edited, pinned, or removed. Legacy recipes without a pane appear in Overview. |
| Themes | Graphite uses monochrome and strong rules. Phosphor uses green mono readouts. Cobalt uses navy and cyan with condensed headings. Ember uses warm tones and serif headings. The themes extend through the inspector, Settings, wish area, and floating instruments, with variants for macOS light and dark appearances. |
| Landing page | Plain product copy sits beside a photograph-backed Mac preview. Visitors can switch between Network, Settings, and the chip meter in all four themes. They can open screenshots at full size and download the DMG from the header. The site preview and installer are packaged together for version 0.1.4. |

GaugeMage reports GPU load for the device as a whole. Process CPU percentages use the capacity of the entire Mac as the denominator. A process ranked highest in a sample was the leading measured contributor at that time. A pressure warning alone supplies system-wide context.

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
      └──▶ SwiftUI window, glance panels, Settings, and the gauge sheet

Claude Code or Codex hook ──▶ GaugeMage --hook ──▶ Runs/events.jsonl ──▶ recorder run states
```

The app spawns the same executable in recorder mode. The recorder checks that the app is still its parent. If macOS still schedules the recorder, it can keep collecting during a recoverable UI stall. While the socket is full, live frames can drop. When the UI catches up, it can backfill from the journal. The journal writer is bounded. When writes fail or fall behind, it records a warning. A normal app quit stops the child. A kernel halt or power loss leaves the samples already written to disk.

The UI keeps the last 15 minutes in memory. Journals keep the current and the previous hour in `~/Library/Application Support/GaugeMage/History`. A journal line keeps CPU only for the 32 busiest process names and the names that saved gauges watch. Each hour file starts with full runs. Later lines store only the numbers and state of each run until a run starts, ends or changes its details. The app gets every full sample through its pipe, so only restored history is slimmer. Saved gauge JSON files live beside them in `Gauges`. Use `GAUGEMAGE_DATA_DIRECTORY` for an isolated test run. Recipe JSON has a version, a sensor, a chart type, and optional scope or source fields. Changing the schema requires compatibility with earlier recipe and journal files.

Custom wishes use the user’s selected, signed-in Codex or Claude Code CLI. The CLI receives the submitted wish and allowed recipe schema. GaugeMage checks the returned JSON and renders supported metrics locally. For a local measurement, the user chooses the JSON or JSON Lines file and numeric field. The returned recipe describes how to read the data.

## Where to work

| Area | Files |
| :--- | :--- |
| App lifecycle and Settings | [App.swift](../Sources/Gauges/App.swift), [main.swift](../Sources/Gauges/main.swift), [Model.swift](../Sources/Gauges/Model.swift) |
| Sampling and persistence | [Sampler.swift](../Sources/Gauges/Sampler.swift), [Reading.swift](../Sources/Gauges/Reading.swift), [MacProbe](../Sources/MacProbe) |
| Window, glance, and floating instruments | [Window.swift](../Sources/Gauges/Window.swift), [Tracks.swift](../Sources/Gauges/Tracks.swift), [Glance.swift](../Sources/Gauges/Glance.swift), [Trace.swift](../Sources/Gauges/Trace.swift), [ChipView.swift](../Sources/Gauges/ChipView.swift), [RecentMinute.swift](../Sources/Gauges/RecentMinute.swift), [Instruments.swift](../Sources/Gauges/Instruments.swift), [StatusReadout.swift](../Sources/Gauges/StatusReadout.swift) |
| Network and storage | [NetworkLinks.swift](../Sources/Gauges/NetworkLinks.swift), [Traffic.swift](../Sources/Gauges/Traffic.swift), [LatencyView.swift](../Sources/Gauges/LatencyView.swift), [FolderUsage.swift](../Sources/Gauges/FolderUsage.swift) |
| Agent runs and hooks | [Runs.swift](../Sources/Gauges/Runs.swift), [AgentHooks.swift](../Sources/Gauges/AgentHooks.swift) |
| Accent and gauges | [Theme.swift](../Sources/Gauges/Theme.swift), [Composer.swift](../Sources/Gauges/Composer.swift), [WishField.swift](../Sources/Gauges/WishField.swift), [Wishes.swift](../Sources/Gauges/Wishes.swift), [FileSampler.swift](../Sources/Gauges/FileSampler.swift) |
| Website and builds | [site](../site), [build-app](../scripts/build-app), [build-site](../scripts/build-site), [Info.plist](../Info.plist) |

The first design pass and its reference images live in [Widget design pass](widget-design.md). That document records the original direction. The implementation and screenshots in `site/media` represent later revisions.

## Packaging and remaining work

- **Build and check locally.** Use `./scripts/build-app` to produce the arm64 app bundle. Use `./scripts/build-site` from the full Git checkout after committing the intended changes. It builds from the commit, creates a drag-to-Applications DMG and app source ZIP, and stages the static site locally. Mount and check the version inside the DMG. Check the header download and compare the downloaded bytes with the staged file.
- **Publish artifacts separately from the development checkout.** The `pages` remote publishes static output via `gh-pages`. Preserve the custom domain in `CNAME` and the public branch’s `.nojekyll`. Check that the public site and installer correspond to the same intended build after deployment.
- **Distribution.** The preview DMG is signed ad hoc. A public release with standard macOS trust needs Developer ID signing and Apple notarization, which waits for an Apple developer account. GaugeMage uses the MIT License, and the source ZIP includes `LICENSE`.
- **Run monitor follow-ups.** Codex hooks run synchronously because Codex support for `async` hooks is unconfirmed. Measure the hook latency in a release build. When the run starts to work again or its transcript changes, the wait clears. Check that rule against real approval prompts in both agents.
- **Native UI follow-ups.** Debug snapshots verified the window and glance rendering in light and dark appearance. Try the glance panel placement and dismissal, the window activation, and Settings → Runs install on a real menu bar. Replace the site previews before the next release.

## Verification already done

On local `main`, the XCTest run executed 22 tests with zero failures and the opt-in live provider test skipped. The run engine was checked against live sessions on this Mac, and the hook path was checked end to end with an isolated data folder. A debug build with `GAUGEMAGE_SNAPSHOT` rendered every pane and glance panel offscreen in light and dark appearance, including synthetic approval and reply waits.

The 0.1.4 XCTest run executed 14 tests with zero failures and the opt-in live provider test skipped. Native UI checks on the M4 Max covered all 16 CPU core labels and values and the separate 40-core GPU readout. They also covered opening and closing the floating panel. The app and child recorder were checked after installation. The local site passed installer and gallery checks at 320, 390, 970, and 1440 pixels. Broader Mac hardware checks, a fresh public install, and custom-domain HTTPS are separate release checks.
