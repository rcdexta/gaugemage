# GaugeMage

GaugeMage is a native Swift menu bar monitor for Apple Silicon Macs running macOS 14 or later. The app and recorder are written in Swift. SwiftUI and AppKit power the interface, with a small C bridge for low-level macOS counters. CPU and Network are pinned on first launch. Disk Space shows startup storage capacity, free-space history, and disk throughput. Pin it in Settings to keep free space in the menu bar. Click either item to inspect a live reading, scrub recent history, or see which processes contributed. The first row reports the most pressing measured condition at the selected time.

The CPU inspector shows every CPU core’s usage, grouped by cluster, and the top measured processes at the selected time. The GPU has its own section with the detected core count and overall GPU load. Choose **Float CPU & GPU** to open an always-on-top window with a minute of history. Missing samples leave gaps and measured idle cores draw a baseline. Supported Apple Silicon counters supply each cluster’s active-time average clock speed. The CPU menu bar shows one live bar per core by default. Settings also offers cluster load and total CPU history.

Click the small window icon on a chart to float it, or drag the icon to place it beside another app. Floating chip, GPU, network, and gauge windows follow the live recorder while the inspector is closed or scrubbed into history. Move their edges together to snap them into alignment.

## Install

Open the DMG and drag GaugeMage into Applications. The preview builds are ad hoc–signed and macOS may block the first launch because these builds lack Apple notarization. [Apple’s guidance on opening apps safely](https://support.apple.com/en-us/102445)

The public repository’s `main` branch contains the Swift source. Its `gh-pages` branch serves the landing page and downloads. The source ZIP includes the Swift package, tests, and local app build script. [Source repository](https://github.com/rcdexta/gaugemage) · [Download the Mac preview](https://raw.githubusercontent.com/rcdexta/gaugemage/refs/heads/gh-pages/GaugeMage.dmg)

## Build and run

The build targets arm64 and requires a Swift 5.10 or newer toolchain. From this directory:

```sh
./scripts/build-app
open .build/GaugeMage.app
```

The script builds a release executable and signs the local app bundle ad hoc. To run the offline tests with Xcode installed:

```sh
DEVELOPER_DIR=/Applications/Xcode.app/Contents/Developer swift test
```

## Largest folders

In Disk Space, choose **Startup data** or **Home**, then **Scan**. The list ranks the five largest immediate folders by allocated bytes, including hidden folders and their contents. Scanning runs on demand at background priority, pauses between batches, and can be cancelled. The last completed ranking for each scope is cached locally with its scan time. Opening Disk Space never starts a walk.

The scan stays on one volume, skips unreadable entries, follows no symbolic links, and counts hard-linked files once per scan. APFS clones can share blocks, so a folder’s displayed allocation can exceed what deleting it would free.

## Make a gauge

Click **Ideas** or the wish field to browse suggestions for the current view. In Network, type `net upl`. Use the arrow keys to choose, Tab to complete the wording, and Return to add the widget to this pane. File and custom wishes show an inline preview first. Use **Remove widget** beneath a saved chart to delete it. Older gauges appear in Overview. Open Settings from the gear to pin it. The four theme tiles preview the instrument in your selected appearance.

For a custom request, select a signed-in Codex or Claude Code CLI in Settings. Press Return when there is no local match, or choose **Ask Codex** or **Ask Claude Code** beneath the suggestions to send your own wording. The official local client receives the submitted text and the supported recipe schema. Suggestions, sampling, chart rendering, and saved gauges run locally.

A gauge is editable JSON. Select **Edit recipe** in the inspector or edit a saved file in `~/Library/Application Support/GaugeMage/Gauges` and relaunch. For example:

```json
{
  "version": 1,
  "title": "Compiler CPU",
  "sensor": "processCPU",
  "processes": ["swift-frontend", "clang", "rustc"],
  "chart": "bars"
}
```

Recipes support host and named-process CPU, network throughput, memory and swap usage, disk throughput, GPU utilization, battery charge, and numeric fields from a user-selected JSON or JSON Lines file. Numeric fields can be nested, such as `run.seconds`. Renderers support line, area and bar charts. Hardware availability varies by Mac.

## Recording

A separate process samples every two seconds and writes hourly JSON Lines files in `~/Library/Application Support/GaugeMage/History`. The inspector keeps fifteen minutes in memory. The journal retains roughly one day. Network totals combine active physical links, including simultaneous Wi-Fi and Ethernet. The menu icon and the inspector’s Default route row follow the macOS primary interface (IPv4, falling back to IPv6). The inspector shows each link’s BSD device name and rates. A newly connected adapter establishes its own counter baseline. VPN tunnels and software bridges share their underlying ports’ measurements. Per-process network accounting uses a separate, slower collector. CPU percentages use the capacity of the entire Mac as their denominator.

The recorder can continue when the UI stalls and macOS still schedules it. After a kernel halt or power loss, only records already written to disk survive. Normal app quit stops the recorder.

Open **CPU → What happened just now?** for the last minute of recorder delay, memory pressure, swap-outs, disk reads and writes, thermal state, and CPU. Scrubbing freezes the minute and shows the leading measured CPU processes at that time. Blank slots indicate missing readings. A delayed recorder tick measures how late its sampling loop ran. Swap-outs are pages per second.

In the live **Network** inspector, **Measure latency** opts into numeric IPv4 pings to the current gateway and Cloudflare’s 1.1.1.1. GaugeMage repeats the pair after 15 seconds while that view is open. The results are live and stay out of the journal. Some networks filter ping.

## Contribute

See the [contribution guide](CONTRIBUTE.md) for development and smoke checks and [AGENTS.md](AGENTS.md) for repository guidance.

## License

GaugeMage is available under the [MIT License](LICENSE).
