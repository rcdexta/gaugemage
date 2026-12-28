# Product

<!-- impeccable:product-schema 1 -->

## Platform

macos

GaugeMage is a native macOS app built with SwiftUI and AppKit. Apple platform guidance applies. It runs on Apple Silicon Macs with macOS 14 or later.

## Users

The primary user is a developer who runs AI coding agents (Claude Code, Codex) and builds on a Mac. They keep GaugeMage in the menu bar or in a floating panel beside their work. They glance at it to learn two things: what each agent, app and command costs the Mac, and where on the chip that work runs. When the Mac slows down, they open the inspector to find the cause.

## Product Purpose

GaugeMage measures the Mac and explains what it measures. The menu bar is where the user notices a change. The inspector is where they find the cause. Floating panels keep live instruments beside the work. A wish adds what the Mac does not measure yet: the user says what they want to see, and a live gauge appears. Success means that the user names the cause of a slowdown in one glance. The cause can be a run, a process, a core, or a link. The user also trusts that the reading is current.

## Positioning

GaugeMage connects machine load to agent runs. For each Claude Code or Codex run, it adds up the power, CPU, memory, and disk of that run's process tree. The total includes commands that started and ended between two samples, which a list of processes cannot show. The Power pane draws where the watts go, and one click moves a run and all that it started to the efficiency cores, with the measured effect. No list of gauges can hold everything that a developer wants to see. So the name is a promise: the user makes a wish in plain words, and the user's own agent writes the spell for it. GaugeMage also leads every inspector with the most urgent measured condition, not a fixed chart.

## Operating Context

- The user works in a terminal or editor with one or more agent sessions open, often beside a build.
- The menu bar shows CPU and Network by default. The user adds Power, Agents, Memory, Disk Space and saved gauges. A click on a readout opens that readout's own view.
- A separate recorder process samples every two seconds and writes hourly JSON Lines files. The inspector holds 15 minutes in memory. The journal keeps the current hour and the hour before it.
- A wish is what the user types. A spell is the short script that the user's signed-in Claude Code or Codex CLI writes for it. A gauge is the live result, stored as a JSON recipe. The Spellbook is the list of saved gauges. If GaugeMage already measures the wish, no agent is asked. The first ideas join Apple silicon (watts, instructions, unified memory, cores) with agent work (tokens, context, cache).

## Capabilities and Constraints

- Measured zero, missing data, and estimates must look different in every chart and label.
- Stale evidence comes before conclusions. A late recorder is the top finding.
- The sampling loop stays independent of the UI, slow collectors, and journal writes. Filesystem scans run only on demand. Probes that make network traffic are opt-in.
- Older journals and gauge recipes must still decode.
- No spell runs before the user reads it and casts it. A changed script or permission needs a new cast. Spells run in a macOS sandbox without write access, and they reach only the folders and the network that the user approved.
- A spell that fails shows its error. It never shows a zero or an old value as if it were current.
- The agent gets only the words of the wish. For a repair, it also gets the script and its error.
- Run detection uses two sources. The first is the agent process tree, which is read-only. The second is metadata from session files in `~/.claude/projects` and `~/.codex/sessions`: working directory, timestamps, and event types. GaugeMage never shows prompt or reply text. The token spells open the session files only after the user casts them, and they use only the token counts, message ids and times. GaugeMage does not track whether an agent waits for its user. Earlier versions did that with hooks, and this version removes its own hook entries at launch.
- CPU energy per process and per app group comes from the kernel. The watts of the whole Mac come from the power controller. The GPU watts of one app are its share of GPU time, so they are an estimate.
- When GaugeMage quits, every process that it moved must be able to use all cores again. After a crash, the next launch does this.
- Theme choice is reduced to a small set of accent colors on one native design. The design follows the system light or dark appearance.
- The menu bar glance panel and the window replace the single popover inspector.
- Undecided: the exact run timeline length and whether runs get their own menu bar item.

## Brand Commitments

The product name is GaugeMage. Copy is plain and factual. It names the measurement and its source and makes no claims beyond the evidence.

GaugeMage looks and behaves like a native Mac app. It belongs beside Activity Monitor, Xcode and Instruments, and iStat Menus. It uses system materials and system controls, and sets its text in STK Bureau Sans. Web-style cards, custom chrome, and costume themes are out. The wizard lives in the words (wish, spell, cast, spellbook) and in one animation, not in decoration. The menu bar opens a compact glance panel. The full detail lives in a window with a sidebar, a track area, and a sortable table.

## Evidence on Hand

- Real screenshots from an M4 Max in `site/media`.
- Live readings from the installed app on this Mac.
- No testimonials, user counts, or benchmarks exist. Do not invent them.

## Product Principles

1. Lead with the most urgent measured condition, and say how old the evidence is.
2. Dense, but simple: show more readings, not more controls.
3. If the measurement supports it, attribute load to a cause: a run, a process, a core, or a link. Otherwise, show the load without a cause.
4. Native first: system controls, one typeface, and keyboard access.
5. Read-only by default. Anything that changes how other software runs, or that sends traffic, happens only when the user asks for it, and the user can undo it.
