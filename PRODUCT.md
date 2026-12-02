# Product

<!-- impeccable:product-schema 1 -->

## Platform

macos

GaugeMage is a native macOS app built with SwiftUI and AppKit. Apple platform guidance applies. It runs on Apple Silicon Macs with macOS 14 or later.

## Users

The primary user is a developer who runs AI coding agents (Claude Code, Codex) and builds on a Mac. They keep GaugeMage in the menu bar or in a floating panel beside their work. They glance at it to learn three things: what each agent run is doing, what the Mac is spending on it, and whether a run is waiting for them. When the Mac slows down, they open the inspector to find the cause.

## Product Purpose

GaugeMage measures the Mac and explains what it measures. The menu bar is where the user notices a change. The inspector is where they find the cause. Floating panels keep live instruments beside the work. Success means that the user names the cause of a slowdown in one glance. The cause can be a run, a process, a core, or a link. The user also trusts that the reading is current.

## Positioning

GaugeMage connects machine load to agent runs. For each Claude Code or Codex run, it adds up the CPU, memory, and disk of that run's process tree. It also shows which runs wait for approval. A general system monitor cannot make that connection. GaugeMage also leads every inspector with the most urgent measured condition, not a fixed chart.

## Operating Context

- The user works in a terminal or editor with one or more agent sessions open, often beside a build.
- The menu bar shows CPU and Network by default. Memory, Disk Space, and saved gauges can be pinned.
- A separate recorder process samples every two seconds and writes hourly JSON Lines files. The inspector holds 15 minutes in memory. The journal keeps about 24 hours.
- Custom gauges ("wishes") are JSON recipes. The user's signed-in Claude Code or Codex CLI can draft one from plain words.

## Capabilities and Constraints

- Measured zero, missing data, and estimates must look different in every chart and label.
- Stale evidence comes before conclusions. A late recorder is the top finding.
- The sampling loop stays independent of the UI, slow collectors, and journal writes. Filesystem scans run only on demand. Probes that make network traffic are opt-in.
- Older journals and gauge recipes must still decode.
- Run detection uses up to three sources. The first is the agent process tree, which is read-only. The second is metadata from session files in `~/.claude/projects` and `~/.codex/sessions`: working directory, timestamps, and event types. GaugeMage never reads or shows prompt or reply text. The third is opt-in agent hooks that the user installs from Settings, which report tool and approval events.
- Theme choice is reduced to a small set of accent colors on one native design. The design follows the system light or dark appearance.
- The menu bar glance panel and the window replace the single popover inspector.
- Undecided: the exact run timeline length and whether runs get their own menu bar item.

## Brand Commitments

The product name is GaugeMage. Copy is plain and factual. It names the measurement and its source and makes no claims beyond the evidence.

GaugeMage looks and behaves like a native Mac app. It belongs beside Activity Monitor, Xcode and Instruments, and iStat Menus. It uses system materials, system controls, and system type. Web-style cards, custom chrome, and costume themes are out. The menu bar opens a compact glance panel. The full detail lives in a window with a sidebar, a track area, and a sortable table.

## Evidence on Hand

- Real screenshots from an M4 Max in `site/media` and `claude.rc/widget`.
- Live readings from the installed app on this Mac.
- No testimonials, user counts, or benchmarks exist. Do not invent them.

## Product Principles

1. Lead with the most urgent measured condition, and say how old the evidence is.
2. Dense, but simple: show more readings, not more controls.
3. If the measurement supports it, attribute load to a cause: a run, a process, a core, or a link. Otherwise, show the load without a cause.
4. Native first: system controls, system typography, and keyboard access.
5. Read-only by default. Anything that changes the agent setup of the user or sends traffic is opt-in.
