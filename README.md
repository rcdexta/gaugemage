# GaugeMage

GaugeMage is a native Swift menu bar monitor for Apple Silicon Macs running macOS 14 or later. It shows where the power of the Mac goes: which agent, app or command uses it, and which cores do the work. It also measures CPU, GPU, memory, network, and disk, and it finds the Claude Code and Codex sessions that run on the Mac. For everything else, [make a wish](#make-a-wish): say what you want to see, and GaugeMage makes a live gauge for it. The app and recorder are written in Swift. SwiftUI and AppKit power the interface, with a small C bridge for low-level macOS counters.

![Three GaugeMage panels: a wish with its ideas, the power of the Mac by agent and app, and the list of agent sessions](docs/panels.png)

CPU and Network are in the menu bar on first launch. Click a readout to open its own view in the glance panel, with the current reading, recent history, and the top processes. Click it again to close the panel. To add another readout, right-click the menu bar item and choose it under **Show in Menu Bar**, or choose **Show Power in Menu Bar** in the Power view of the panel. Choose **Open GaugeMage** for the window. The window has a sidebar of signals and saved gauges, tracks on one shared 15-minute time axis, and a sortable table for the selected signal. Drag on any track to move every track and the table to that sample. Press ⌘[ or ⌘] to step one sample, and ⇧⌘→ to return to live readings. The window subtitle reports the most pressing measured condition at the selected time. Disk Space shows startup storage capacity, free-space history, and disk throughput.

The CPU pane draws every CPU core as a lane in one track, grouped by cluster, above total CPU, GPU load, recorder delay, and thermal state. Its table ranks measured processes and names the agent run that owns each one. Missing samples leave gaps. Supported Apple Silicon counters supply each cluster’s active-time average clock speed in the summary bar. The CPU menu bar item shows one live bar per core by default. Settings also offers cluster load and total CPU history.

Use **Float** in the toolbar, or **Float** in a gauge's action menu, to open an always-on-top instrument. **Float CPU & GPU** opens a chip meter with a minute of history. Floating windows follow the live recorder while the window is closed or scrubbed into history. Move their edges together to snap them into alignment.

In **Settings → General**, choose the appearance and the accent color for graphs. Orange and red always mean pressure.

## Install

Run this command in Terminal:

```sh
curl -fsSL https://gaugemage.app/install | sh
```

The [script](site/install) compares the download with its published SHA-256, copies GaugeMage to `/Applications`, and opens it.

You can also open the DMG and drag GaugeMage into Applications. Apple did not notarize these builds, so macOS blocks the first launch of a copy that a browser downloaded. To open it, go to **System Settings → Privacy & Security** and choose **Open Anyway**. [Apple’s guidance on opening apps safely](https://support.apple.com/en-us/102445)

GaugeMage updates itself. Once a day it reads `update.json` from gaugemage.app. If a download does not carry a valid signature from the key in `Info.plist`, GaugeMage does not install it. When GaugeMage quits, or when the Mac is idle and no GaugeMage window is open, the update installs. To stop the checks, turn off **Check for Updates Automatically** in **Settings → General**.

GaugeMage sends no usage data. GitHub counts the downloads, and Cloudflare Web Analytics counts the visits to gaugemage.app without cookies.

The public repository’s `main` branch contains the Swift source. Its `gh-pages` branch serves the landing page and downloads. The source ZIP includes the Swift package, tests, and local app build script. [Source repository](https://github.com/rcdexta/gaugemage) · [Download the .dmg](https://github.com/rcdexta/gaugemage/releases/latest/download/GaugeMage.dmg)

## Build and run

The build targets arm64 and requires Xcode. The Command Line Tools alone do not have the SwiftUI macros that the macOS 27 SDK needs. From this directory:

```sh
export DEVELOPER_DIR=/Applications/Xcode.app/Contents/Developer
./scripts/build-app
open .build/GaugeMage.app
```

The script builds a release executable and signs the local app bundle ad hoc. To run the offline tests with Xcode installed:

```sh
DEVELOPER_DIR=/Applications/Xcode.app/Contents/Developer swift test
```

## Power

![The Power pane: watts flow from agents, apps and macOS to the performance cores, the efficiency cores and the GPU](docs/power.png)

The Power pane draws the watts of the Mac as a flow. Agents, apps and commands are on the left, and the performance cores, the efficiency cores and the GPU are on the right. The width of a ribbon shows watts. Each dot is a fixed number of instructions, shown under the flow. No part of this needs root access.

| Reading | Source |
| --- | --- |
| Whole Mac | The power controller of the Mac (SMC key `PSTR`) |
| CPU watts of an agent, app or command | The energy counters that the kernel keeps for each process, split by kind of core |
| Commands that ended between two samples | The energy total that the kernel keeps for each app and all that it started, minus the live processes. Agents get their part by the CPU time of the commands they waited for |
| macOS services | The same totals. The split by kind of core is an estimate from instruction counts |
| GPU watts of an app | The energy counter of the GPU, shared out by GPU time, so it is an estimate |

"Rest of the Mac" is the whole Mac minus these readings: the display, memory, storage, radios, and the parts of the chip outside the CPU and GPU.

To move an app or agent to the efficiency cores, click its leaf. The move includes every process that it started or starts later. The work uses much less power and takes longer. macOS also lowers the disk and network priority of these processes. GaugeMage then shows the measured watts before and now, and the speed as a part of the earlier speed. Click the leaf again to undo the move. When GaugeMage quits, all moved processes can use every core again. If GaugeMage crashes, the next launch does this.

## Agent runs

GaugeMage finds Claude Code and Codex sessions in the process list. A run is the agent process and every process that it started, such as shells, compilers, and test runners. The Agents pane shows the CPU, memory, process count, working folder, and start time of each run, and a CPU lane for each recent run. The CPU and Memory tables name the run that owns each process. Runs that ended in the last 15 minutes stay in the table.

GaugeMage does not track approvals. Versions 0.3.4 and earlier could add hooks to Claude Code and Codex for that. This version removes those entries when it starts and leaves other hooks unchanged.

## Largest folders

In Disk Space, choose **Startup data** or **Home**, then **Scan**. The list ranks the five largest immediate folders by allocated bytes, including hidden folders and their contents. Scanning runs only on demand and can be cancelled. It reads about a thousand entries per system call on up to 8 threads at utility priority, so other work on the Mac comes first. A home folder with 9 million entries takes about 30 seconds. The last completed ranking for each scope is cached locally with its scan time. Opening Disk Space never starts a walk.

The scan stays on one volume, skips unreadable entries, follows no symbolic links, and counts hard-linked files once per scan. APFS clones can share blocks, so a folder’s displayed allocation can exceed the space that deleting it frees.

## Make a wish

A wish is a sentence about something that you want to see, such as "watts that my agents burn" or "energy per token that my agents write". Open the Wish tab of the panel, press ⌃⌥W in any app, or press ⌘N in the window. Then type your wish and press Return.

The first ideas in the list join the chip with your agents:

| Idea | Source |
| --- | --- |
| Watts, instructions per second, and energy per instruction of all agents | Built in |
| Share of the agents' work that runs on the performance cores | Built in |
| Unified memory bandwidth, and the time that the performance cores wait for memory | Built in, if the chip reports it |
| Memory that the GPU holds, GPU power, performance core clock, new processes per second | Built in |
| Energy per token, tokens per minute, context size, and prompt cache hits | Spells that come with GaugeMage |

The bandwidth is an estimate, because the chip counts it in steps of 32 GB/s. The energy per token covers this Mac only, not the servers of the model. The four token spells read the token counts in the session files of Claude Code and Codex. Like every spell, they run only after you cast them.

If GaugeMage already measures your wish, the gauge appears at once. If not, your own Claude Code or Codex writes a spell, which is a short script that prints one number. This takes about 2 to 12 seconds. GaugeMage shows you the script, what it reads, and how often it runs. When you choose **Cast**, the spell runs, and its first number becomes the gauge. If the spell fails, GaugeMage shows the error, and the agent can write a better one.

The agent gets only the words of your wish. To repair a spell, it also gets the script and the error. It uses your own sign-in. Choose the agent in **Settings → Wishes**.

Every spell runs in a macOS sandbox:

| A spell | Limit |
| --- | --- |
| Files | It cannot change any file outside its own temporary folder |
| Home folder | It reads only the folders that you see before you cast it. Keys, passwords, browser data and `.env` files stay closed |
| Network | It stays off the network, unless you see "Uses the network" before you cast it |
| Apps | It cannot control other apps or stop other processes |
| Folders with a * | A * can end a name of at least 4 letters, such as `~/.claude*/projects` |
| Changes | A changed script, folder or network permission stops the spell until you cast it again |

A spell that reads your files and also uses the network can send what it reads. GaugeMage says so above the Cast button.

Each gauge is in the Spellbook, in the panel and in the sidebar of the window. From there you can show it in the menu bar, float it, move it to another pane, edit its recipe, or remove it. To share a gauge, choose **Copy Recipe**. Another person pastes the text as a wish, reads the spell and casts it.

A gauge is editable JSON. Choose **Edit Recipe…** from a gauge's action menu, or edit a saved file in `~/Library/Application Support/GaugeMage/Gauges` and choose **Reload** in **Settings → Wishes**. For example:

```json
{
  "version": 1,
  "title": "Compiler CPU",
  "sensor": "processCPU",
  "processes": ["swift-frontend", "clang", "rustc"],
  "chart": "bars"
}
```

Recipes support host and named-process CPU, power of the Mac and of named apps and agents, the readings in the table above, network throughput, memory and swap usage, disk throughput, GPU utilization, battery charge, spells, and numeric fields from a user-selected JSON or JSON Lines file. Numeric fields can be nested, such as `run.seconds`. Renderers support line, area and bar charts. Hardware availability varies by Mac.

## Recording

A separate process samples every two seconds and writes hourly JSON Lines files in `~/Library/Application Support/GaugeMage/History`. Each sample also records the agent runs and their states. The window keeps fifteen minutes in memory. The journal keeps the current hour and the hour before it. Network totals combine active physical links, including simultaneous Wi-Fi and Ethernet. The menu bar icon and the Network pane’s default route follow the macOS primary interface (IPv4, falling back to IPv6). The Network pane draws each link as its own track with its BSD device name and rates. A newly connected adapter establishes its own counter baseline. VPN tunnels and software bridges share their underlying ports’ measurements. Per-process network accounting uses a separate, slower collector. CPU percentages use the capacity of the entire Mac as their denominator.

The recorder can continue when the UI stalls and macOS still schedules it. After a kernel halt or power loss, only records already written to disk survive. Normal app quit stops the recorder.

In the CPU pane, choose **What Happened Just Now?** for the last minute of recorder delay, memory pressure, swap-outs, disk reads and writes, thermal state, and CPU. Scrubbing freezes the minute and shows the leading measured CPU processes at that time. Blank slots indicate missing readings. A delayed recorder tick measures how late its sampling loop ran. Swap-outs are pages per second.

The Network glance lists your processes that accept TCP connections from other machines, with their ports, the agent run that started each one, and the macOS application firewall state. It runs `lsof` and `socketfilterfw` every 10 seconds while the tab is open. Listeners on loopback only are counted, not listed. `lsof` cannot see processes of other users, and the results stay out of the journal.

In the live Network pane, **Measure latency** opts into numeric IPv4 pings to the current gateway and Cloudflare’s 1.1.1.1. GaugeMage repeats the pair after 15 seconds while the window shows that pane. The results are live and stay out of the journal. Some networks filter ping.

## Contribute

See the [contribution guide](CONTRIBUTE.md) for development and smoke checks and [AGENTS.md](AGENTS.md) for repository guidance.

## License

GaugeMage is available under the [MIT License](LICENSE).
