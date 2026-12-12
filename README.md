# GaugeMage

GaugeMage is a native Swift menu bar monitor for Apple Silicon Macs running macOS 14 or later. It measures CPU, GPU, memory, network, and disk, and it finds the Claude Code and Codex sessions that run on the Mac. The app and recorder are written in Swift. SwiftUI and AppKit power the interface, with a small C bridge for low-level macOS counters.

Agent runs, CPU, and Network are pinned in the menu bar on first launch. Click an item to open its glance panel with the current reading, recent history, and the top processes. Choose **Open GaugeMage** for the window. The window has a sidebar of signals and saved gauges, tracks on one shared 15-minute time axis, and a sortable table for the selected signal. Drag on any track to move every track and the table to that sample. Press ⌘[ or ⌘] to step one sample, and ⇧⌘→ to return to live readings. The window subtitle reports the most pressing measured condition at the selected time. Disk Space shows startup storage capacity, free-space history, and disk throughput.

The CPU pane draws every CPU core as a lane in one track, grouped by cluster, above total CPU, GPU load, recorder delay, and thermal state. Its table ranks measured processes and names the agent run that owns each one. Missing samples leave gaps. Supported Apple Silicon counters supply each cluster’s active-time average clock speed in the summary bar. The CPU menu bar item shows one live bar per core by default. Settings also offers cluster load and total CPU history.

Use **Float** in the toolbar, or **Float** in a gauge's action menu, to open an always-on-top instrument. **Float CPU & GPU** opens a chip meter with a minute of history. Floating windows follow the live recorder while the window is closed or scrubbed into history. Move their edges together to snap them into alignment.

In **Settings → General**, choose the appearance and the accent color for graphs. Purple always means that an agent waits for you. Orange and red always mean pressure.

## Install

Open the DMG and drag GaugeMage into Applications. The preview builds are ad hoc–signed and macOS may block the first launch because these builds lack Apple notarization. [Apple’s guidance on opening apps safely](https://support.apple.com/en-us/102445)

GaugeMage updates itself. Once a day it reads `update.json` from gaugemage.app. If a download does not carry a valid signature from the key in `Info.plist`, GaugeMage does not install it. When GaugeMage quits, or when the Mac is idle and no GaugeMage window is open, the update installs. To stop the checks, turn off **Check for Updates Automatically** in **Settings → General**.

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

## Agent runs

GaugeMage finds Claude Code and Codex sessions in the process list. A run is the agent process and every process that it started, such as shells, compilers, and test runners. The Runs pane shows the CPU, memory, process count, working folder, and start time of each run, and a CPU lane for each recent run. The CPU and Memory tables name the run that owns each process. Runs that ended in the last 15 minutes stay in the table.

Approval tracking is optional. In **Settings → Runs**, choose **Install** for each Claude Code or Codex configuration. GaugeMage adds its own hook entries and leaves other hooks unchanged. It saves one backup of each file before its first change. With hooks installed, a run that waits for your approval or your reply turns purple in the menu bar, the glance panel, and the window. GaugeMage clears the wait at the agent's next hook event, or when the run starts a command that keeps running for 10 seconds. A hook records the event name, the tool name, the session ID, the working folder, and the process ID. It never records prompts, code, or command text. Codex runs a new hook only after you trust it with `/hooks` in Codex. Choose **Remove** to delete only the GaugeMage entries.

## Largest folders

In Disk Space, choose **Startup data** or **Home**, then **Scan**. The list ranks the five largest immediate folders by allocated bytes, including hidden folders and their contents. Scanning runs only on demand and can be cancelled. It reads about a thousand entries per system call on up to 8 threads at utility priority, so other work on the Mac comes first. A home folder with 9 million entries takes about 30 seconds. The last completed ranking for each scope is cached locally with its scan time. Opening Disk Space never starts a walk.

The scan stays on one volume, skips unreadable entries, follows no symbolic links, and counts hard-linked files once per scan. APFS clones can share blocks, so a folder’s displayed allocation can exceed the space that deleting it frees.

## Make a gauge

Choose **New Gauge** (+) in the toolbar or at the bottom of the sidebar. Type to filter the local ideas, for example `upl`. Use the arrow keys to choose, Tab to complete the wording, and Return to preview. Choose the pane that shows the gauge, then **Add Gauge**. A saved gauge appears in the sidebar under Gauges and as a track in its pane. Select it to see its average, peak, and low over 15 minutes. From there you can move it to another pane, show it in the menu bar, float it, edit its recipe, or remove it. Gauges from earlier versions without a pane appear only in the sidebar.

For a custom request, select a signed-in Codex or Claude Code CLI in **Settings → Gauges**. When no local idea matches, choose **Ask Codex** or **Ask Claude Code** to send your own wording. The official local client receives the submitted text and the supported recipe schema. Suggestions, sampling, chart rendering, and saved gauges run locally.

A gauge is editable JSON. Choose **Edit Recipe…** from a gauge's action menu, or edit a saved file in `~/Library/Application Support/GaugeMage/Gauges` and choose **Reload** in **Settings → Gauges**. For example:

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

A separate process samples every two seconds and writes hourly JSON Lines files in `~/Library/Application Support/GaugeMage/History`. Each sample also records the agent runs and their states. The window keeps fifteen minutes in memory. The journal retains roughly one day. Network totals combine active physical links, including simultaneous Wi-Fi and Ethernet. The menu bar icon and the Network pane’s default route follow the macOS primary interface (IPv4, falling back to IPv6). The Network pane draws each link as its own track with its BSD device name and rates. A newly connected adapter establishes its own counter baseline. VPN tunnels and software bridges share their underlying ports’ measurements. Per-process network accounting uses a separate, slower collector. CPU percentages use the capacity of the entire Mac as their denominator.

The recorder can continue when the UI stalls and macOS still schedules it. After a kernel halt or power loss, only records already written to disk survive. Normal app quit stops the recorder.

In the CPU pane, choose **What Happened Just Now?** for the last minute of recorder delay, memory pressure, swap-outs, disk reads and writes, thermal state, and CPU. Scrubbing freezes the minute and shows the leading measured CPU processes at that time. Blank slots indicate missing readings. A delayed recorder tick measures how late its sampling loop ran. Swap-outs are pages per second.

The Network glance lists your processes that accept TCP connections from other machines, with their ports, the agent run that started each one, and the macOS application firewall state. It runs `lsof` and `socketfilterfw` every 10 seconds while the tab is open. Listeners on loopback only are counted, not listed. `lsof` cannot see processes of other users, and the results stay out of the journal.

In the live Network pane, **Measure latency** opts into numeric IPv4 pings to the current gateway and Cloudflare’s 1.1.1.1. GaugeMage repeats the pair after 15 seconds while the window shows that pane. The results are live and stay out of the journal. Some networks filter ping.

## Contribute

See the [contribution guide](CONTRIBUTE.md) for development and smoke checks and [AGENTS.md](AGENTS.md) for repository guidance.

## License

GaugeMage is available under the [MIT License](LICENSE).
