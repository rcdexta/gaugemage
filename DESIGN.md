---
name: GaugeMage
description: A native Mac instrument that ties machine load to agent runs.
colors:
  data-accent: "#007AFF"
  data-blue: "#007AFF"
  data-teal: "#59ADC4"
  data-green: "#28CD41"
  data-graphite: "#8E8E93"
  second-series: "#8E8E93"
  efficiency-green: "#28CD41"
  pressure-orange: "#FF9500"
  critical-red: "#FF3B30"
  window-paper: "#ECECEC"
  control-well: "#FFFFFF"
  label-ink: "rgba(0, 0, 0, 0.85)"
  secondary-label: "rgba(0, 0, 0, 0.50)"
  separator-rule: "rgba(0, 0, 0, 0.10)"
typography:
  headline:
    fontFamily: "STK Bureau Sans, SF Pro, -apple-system, system-ui"
    fontSize: "17px"
    fontWeight: 600
    fontFeature: "tnum"
  title:
    fontFamily: "STK Bureau Sans, SF Pro, -apple-system, system-ui"
    fontSize: "13px"
    fontWeight: 600
  body:
    fontFamily: "STK Bureau Sans, SF Pro, -apple-system, system-ui"
    fontSize: "13px"
    fontWeight: 400
  value:
    fontFamily: "STK Bureau Sans, SF Pro, -apple-system, system-ui"
    fontSize: "12px"
    fontWeight: 500
    fontFeature: "tnum"
  track-label:
    fontFamily: "STK Bureau Sans, SF Pro, -apple-system, system-ui"
    fontSize: "11px"
    fontWeight: 500
  label:
    fontFamily: "STK Bureau Sans, SF Pro, -apple-system, system-ui"
    fontSize: "10px"
    fontWeight: 400
    fontFeature: "tnum"
  code:
    fontFamily: "SF Mono, ui-monospace, monospace"
    fontSize: "12px"
    fontWeight: 400
rounded:
  well: "4px"
  floating: "8px"
  glance: "10px"
spacing:
  hairline: "1px"
  tight: "4px"
  row: "8px"
  inset: "14px"
  sheet: "20px"
  stat-gap: "22px"
components:
  stat-label:
    textColor: "{colors.secondary-label}"
    typography: "{typography.label}"
  stat-value:
    textColor: "{colors.label-ink}"
    typography: "{typography.value}"
  track-header:
    backgroundColor: "{colors.window-paper}"
    textColor: "{colors.label-ink}"
    typography: "{typography.track-label}"
    width: "168px"
    padding: "0 10px"
  track-lane:
    backgroundColor: "{colors.control-well}"
    height: "34px"
  ruler:
    textColor: "{colors.secondary-label}"
    typography: "{typography.label}"
    height: "22px"
  info-bar-stale:
    textColor: "{colors.label-ink}"
    padding: "7px 14px"
  summary-bar:
    padding: "9px 14px"
  glance-panel:
    rounded: "{rounded.glance}"
    width: "400px"
    padding: "10px 14px"
  glance-header-value:
    textColor: "{colors.label-ink}"
    typography: "{typography.headline}"
  menu-row:
    textColor: "{colors.label-ink}"
    typography: "{typography.body}"
    rounded: "{rounded.well}"
    padding: "3px 9px"
  menu-row-hover:
    backgroundColor: "{colors.data-accent}"
    textColor: "#FFFFFF"
    rounded: "{rounded.well}"
  graph-well:
    backgroundColor: "{colors.control-well}"
    rounded: "{rounded.well}"
---

# Design System: GaugeMage

## Overview

**Creative North Star: "The Instrument Rack"**

GaugeMage is a native Mac instrument. It sits beside Activity Monitor, Xcode and Instruments, and iStat Menus, and it plays that category straight. Every surface uses system materials and system controls. Text is set in STK Bureau Sans, a narrow grotesque close to SF Pro. Nothing is themed. The app has two containers. A compact glance panel hangs from the menu bar. A window holds a sidebar, a track area and a sortable table.

The build is dense, but it is simple. It shows more readings, not more controls. Tables use Activity Monitor density. Tracks share one 15 minute time axis, and one cursor scrubs every track and the table together. Color carries meaning, not decoration. One user-chosen accent draws data. Orange and red mean pressure.

Web-style cards, custom chrome and costume themes are out. An earlier set of named themes (Phosphor, Cobalt, Graphite) was retired. The app maps each stored theme name to the nearest accent.

**Key Characteristics:**
- System materials only: sidebar source list, unified toolbar, menu material glance, grouped Settings form.
- One data accent, chosen from System, Blue, Teal, Green and Graphite.
- Orange and red for pressure, gray for the second series, green for the efficiency cores in the power flow.
- Activity Monitor tables: bordered, alternating rows, small control size.
- STK Bureau Sans with monospaced digits for every value.
- One shared time axis and one playhead across all tracks.

## Colors

All colors are macOS system colors. They follow light and dark appearance and Increase Contrast on their own. The hex values in the frontmatter are the light appearance values. The sidecar records the dark values and the source NSColor.

### Primary
- **Data Accent** (macOS accent, System Blue by default): draws the first series on every track. It also draws the per-core heat map, saved gauge lines, the glance progress bars, the active run dot and the What Happened Just Now bars. The user picks it in Settings, General.
- **Accent choices**: System, Blue (systemBlue), Teal (systemTeal), Green (systemGreen) and Graphite (systemGray). System uses the macOS accent. If the macOS accent is red, orange, pink or purple, System uses blue. Orange, red, pink and purple are left out on purpose. The picker draws them as 16 pt circles, like the accent swatches in System Settings.

### Secondary
- **Neutral Second Series** (systemGray): draws the second series, such as GPU, upload, swap-outs, disk writes and Mac CPU under All agents. It is neutral so it never reads as pressure. When the accent is Graphite, the second series switches to systemBlue so the two stay apart.
- **Light Accent** (the data accent at 50 percent): draws a part of the first series in a stack, such as system time under user time and compressed memory. Gray stays free for the GPU beside the CPU tracks.

### Tertiary
- **Efficiency Green** (systemGreen, or systemTeal under the Green accent): work on the efficiency cores, in the Power pane and the Power glance only. It colors their ribbons, core cells and track layer, and the leaf of a moved app or agent.
- **Pressure Orange** (systemOrange): warning states. Memory pressure Warning, thermal Serious, warning bands on tracks, and the overdue recorder.
- **Critical Red** (systemRed): critical states. Memory pressure Critical, thermal Critical, critical bands, and less than 5 GB free in the Disk Space glance.

### Neutral
- **Window Paper** (windowBackgroundColor): the window and track header background.
- **Control Well** (controlBackgroundColor): the background of every graph lane and graph well.
- **Label Ink** (labelColor): primary text and the playhead.
- **Secondary Label** (secondaryLabelColor): stat labels, track details, PIDs, the Run column, ruler labels and footnotes.
- **Separator Rule** (separatorColor): dividers, the mirrored axis and the faint graph grid.

### Named Rules
**The One Voice Rule.** Only the chosen accent draws data. The second series is gray. The Power views add Efficiency Green, because the difference between the two kinds of core is their subject. No other hue appears in a chart unless it carries a state.

**The Pressure Rule.** Orange and red mean pressure: warning and critical. They never draw an ordinary series.

**The Label Playhead Rule.** The cursor uses the label color, so it never reads as a data series.

## Typography

**Display Font:** none. GaugeMage has no display type.
**Body Font:** STK Bureau Sans in Book, Medium and Bold, bundled in Resources/Fonts. Semibold text uses Bold. Native controls (segmented pickers, the sidebar, tables, the toolbar and menu rows) and the menu bar readout keep SF Pro.
**Label/Mono Font:** SF Mono only for code: the recipe editor, where the user edits JSON, and the script of a spell.

**Character:** Bureau Sans at the macOS text style sizes, so it sits beside the native controls without a jump in size. It is narrower and tighter than SF Pro. Values always use monospaced digits, so columns and live numbers do not jitter. To return to SF Pro, run `defaults write org.gaugemage.app Typeface System` and relaunch.

### Hierarchy
- **Headline** (600, 17 pt, monospaced digits): the main value in a glance panel header, such as CPU percent or the run count.
- **Title** (600, 13 pt): the glance header title. Sheets use the system headline style for their title (Make a Wish, Edit Recipe).
- **Body** (400, 13 pt): glance panel text and menu rows. Lists inside the glance use the callout style.
- **Value** (500, 12 pt, monospaced digits): the value line of a Stat in the summary bar. Status item titles use the same weight with monospacedDigitSystemFont.
- **Track Label** (500, 11 pt): track titles and the ruler time readout. Track values use 11 pt regular with monospaced digits. Glance section titles use 11 pt semibold in the secondary label color.
- **Label** (400, 10 pt): track details and ruler minute labels. Stat labels and sidebar values use the system caption style.

### Named Rules
**The Steady Digits Rule.** Every number on screen uses monospaced digits.

**The One Face Rule.** Set app text with Font.ui, which draws Bureau Sans at the system text style sizes. Leave native controls and the menu bar readout in the system font. Do not add a second face or a display size.

## Layout

The window opens at 960 by 640 and has a minimum of 820 by 540. A NavigationSplitView holds a sidebar (190 to 260 pt, ideal 210) and a detail pane. The sidebar has two sections, Signals (Power, Agents, CPU, Memory, Network, Disk Space) and Spellbook (saved gauges). Each row shows a live value at the trailing edge in caption size. A top inset holds the Make a Wish field button, and a bottom inset holds the recorder state ("Recording every 2 s" or "Recorder overdue").

The detail pane stacks an optional info bar over a VSplitView. The top half is the track area. The bottom half is a dense table over a summary bar. The track area height fits its tracks, up to 360 pt ideal. The table area keeps at least 180 pt.

The track area has a 22 pt ruler and a 168 pt header column. Track heights follow the data. A state band is 22 pt and a series is 34 pt. A run lane is 38 pt. Mirrored network tracks are 40 to 60 pt. The heat map gives 4 pt to each core. One pt dividers separate every row.

The summary bar uses 14 pt horizontal and 9 pt vertical padding, with 22 pt between stats. Info bars use 14 by 7 pt. The glance panel is 400 pt wide with 14 by 10 pt content padding, 8 pt between blocks and 16 pt between stats. Settings is a fixed 500 by 420 grouped form. Sheets use 20 pt padding.

Time reads in two forms. An exact moment uses stamp(): the time today, "Yesterday" and the time, or the day and the time. A table column uses shortStamp(), which follows Mail's date column: the time today, then "Yesterday", then the day alone. Missing values show an em dash glyph. Rates show a down arrow for download and an up arrow for upload. A middle dot separates parts of one line.

## Elevation & Depth

GaugeMage is flat inside its windows. Depth comes from system materials, not from drawn shadows. The glance panel uses the menu material (NSVisualEffectView, behind window) and the system window shadow. Floating instruments use the regular material. The summary bar and the ruler use the bar material. The info bar is a 12 percent tint of its state color. No view draws its own shadow, except the picked glance tab, which lifts 1 pt like a native segmented control.

### Named Rules
**The Material Rule.** Use system materials and system window shadows for depth. Never draw a custom shadow.

## Shapes

Corners are small and native. Graph wells and menu row highlights round at 4 pt. Floating CPU instruments round at 8 pt. The glance panel masks its menu material at 10 pt, like a status item menu. Tables, tracks and bars stay square and run edge to edge, split by hairline separators. The accent swatches are 16 pt circles with a half point border.

## Components

### Buttons
- **Shape:** system buttons only. No custom button style.
- **Primary:** the default action (Cast, Save) uses the system default button with the Return shortcut.
- **Small actions:** buttons in the summary bar and info bar use the small control size (Move to Efficiency, Move Back, What Happened Just Now?).
- **Toolbar:** a ControlGroup holds Earlier, the time position and Later. The time position reads "Live" or the scrubbed stamp, and clicking it returns to live. A Float menu and a Make a Wish button (⌘N) follow.
- **Links:** a link style button turns a peak value into a jump to that moment.

### Inputs / Fields
- **Search:** the toolbar search field, labeled Filter, filters the current table.
- **Settings:** a grouped Form with segmented Appearance, the accent picker, toggles and pickers. Section footers use the Note helper. It sets secondary text at the leading edge, as in System Settings.
- **Wish field:** 14 pt text on the control well with an 8 pt radius, a wand symbol and a 1 pt accent border at 70 percent. The same shape at 13 pt opens the wish sheet from the top of the sidebar.
- **Recipe editor:** a TextEditor in SF Mono 12 pt with a separator border.

### Navigation
- **Sidebar:** a native source list with SF Symbols and live trailing values.
- **Settings:** a toolbar tab view with General, Menu Bar and Wishes panes, each with an SF Symbol. Menu Bar lists the built-in readings, then saved gauges in their own group, each with its source under its name.
- **Status item:** one menu bar item draws every pinned readout side by side, 10 pt apart, so no other app's item can land between them. CPU and Network draw custom template images. Power, Agents, Memory, Disk Space and saved gauges show a symbol and a monospaced title. A saved gauge shows its own symbol and its value without its name. A click opens the clicked readout's tab, and the panel hangs under that readout. A click in a gap goes to the nearest readout. A second click closes the panel, and a click on another readout switches to it. Only the open readout gets a highlight: a capsule in 15 percent label color, 5 pt wider than the readout on each side. A right click or Control-click opens a native menu: Show in Menu Bar with a check mark for each shown readout, then Make a Wish, Open GaugeMage, Settings and Quit. The pointer decides which readout was clicked, because macOS 27 reports every click at the middle of the item.

### Dense Table
Activity Monitor density through one helper, denseTable(): bordered style, alternating row backgrounds, small control size. Numeric columns align trailing with monospaced digits. PIDs and the Run column use the secondary label color. Every column sorts. Ended runs drop to the secondary color and show an em dash glyph for live values.

### Track Area (signature)
Instruments-style lanes on one 15 minute axis. Five kinds:
- **Series:** a 1 pt accent line over a 28 percent fill, on a 0 to ceiling scale.
- **Line:** a 1.5 pt accent line without a fill, for a spell. When its numbers stay far from zero, the scale covers only the part where they move.
- **Mirrored:** download above a center axis in the accent, upload below it in the second series color.
- **Heat:** one lane per core, in five load bands of accent opacity: 8 percent under 10 percent load, then 30, 55, 80 and full at 85 percent load and above. Banks sit apart by a 2 pt gap, each with a short label (E, P1, P2) on a small plate at the oldest edge. A key reads Idle, Moderate and Busy. Each column fills the interval that ends at its sample, so the newest sample reaches now.
- **Band:** spans at 75 percent opacity, orange for warning and red for critical.

Gaps longer than 9 seconds, or a new recorder session, break the line, so missing samples stay visible. The ruler ticks every minute and labels every five minutes. The ruler drops a label that does not fit at the right edge. It does not clip it. The playhead is a 1 pt label color line with a triangle handle on the ruler. Dragging on the ruler or any lane scrubs every track and the table.

### Summary Bar
A row of Stat views on the bar material, as in Activity Monitor. Each Stat puts a caption label in the secondary color over a 12 pt medium value. The Pressure stat turns orange or red with the memory pressure level. In the CPU pane, Listed gives the table's CPU of the whole Mac's, such as 28.6% of 43.3%, beside Unlisted, so the rows add up to the total.

### Info Bar
A full width bar above the tracks, like the info bar in Mail. It shows only for an overdue recorder (orange, clock symbol). It has a semibold finding, a secondary detail and a 12 percent orange tint. When it shows, the window subtitle summarizes the pane instead of repeating the finding.

### Glance Panel
A 400 pt panel in menu material that hangs from the clicked readout in the status item. A row of category tabs (Power, Agents, CPU, Memory, Network, Disk) comes first, and a Wish tab with a wand closes it. Each tab shows its name in 11 pt over its live value in 12 pt medium with monospaced digits. Each tab is as wide as its widest possible value, such as "99.9 GB free", plus an equal share of the room left. So values keep their full size, and the tabs hold still as numbers change. The value is tinted for memory pressure and low disk space. The panel opens on the clicked item's category. The tabs sit on a track with a 6 percent label fill and an 8 pt radius, so the row reads as one segmented control, as in Activity Monitor. The picked tab is a raised segment with a 6 pt radius: white in light mode, 16 percent white in dark mode, with a 1 pt shadow. Other tabs get a 5 percent fill on hover. The header has a 13 pt semibold title, a 17 pt semibold value and a caption detail. A graph well or progress bar, one or two rows of Stats and up to five apps and agent runs follow. The list groups helper processes under their app and each agent run with its whole process tree. A last row names what the list leaves out, so the rows add up to the total. On Network the rows come from one per-process sample, with that sample's time and its own Total row. When nettop fails, the Processes heading says why instead of listing rows. Below it, Open to other machines lists up to five processes that listen on a non-loopback address, one row per process with its agent run's project and its ports under a Ports column. A caption gives the firewall state, the check time and how many processes listen only on this Mac. A failed lsof says why, and an unknown firewall state reads "Firewall —". Link and process lists have a heading row with Down and Up over two right-aligned rate columns, so the rows carry no arrows. A mirrored chart in the panel labels the peak of each half at its oldest edge, and each half has its own scale. Each tab has a small segmented control above its graph that picks the graph style. CPU offers Heat map, Cores, Clusters and User & System. Heat map is the default. Cores gives every core a tile with its number, its load now and a 60 second strip, in one row per cluster, labelled E, P1 and P2 as on the heat map. Memory offers Used, Pressure, Composition and Swap. Network offers Throughput, Links and Processes. Disk offers Activity, Reads & Writes and Folders. Agents offers List and Timeline. Pressure colors each sample by its level, in the data accent, orange or red. A chart with two or more series has a color key in its time caption. The styles of one tab share one height, so the rows below stay in place. The panel keeps the choice of each tab between launches. The window shows every style at once. History styles are tracks on its time axis. Moment styles, such as the core bars and the folder bar, sit in its summary bar and follow the cursor. A tab that is not in the menu bar adds a first menu row, such as Show Power in Menu Bar. Menu rows (Open GaugeMage, Settings, Quit GaugeMage) highlight in the macOS accent with white text, like menu items.

### Run Glyph
One 18 pt wide slot per state, so names line up. A small filled circle in the accent for active and a small hollow secondary circle for idle. Ended runs show a tertiary stop circle.

### Power Flow (signature)
Who uses the power is on the left and the chip is on the right. A ribbon joins them, and its width shows watts. Each row has a name, a detail and its watts: an agent with its whole process tree, an app, a command, or a system service. Everything else is the last row, so the rows add up to the total. The three blocks on the right are the performance cores, the efficiency cores and the GPU, each with its watts over one cell per core. A cell gets stronger as its core gets busier.

One dot is a fixed number of instructions, and the key under the flow gives that number. A dot crosses faster when the cluster clock is higher. The busiest moment of the last minute sets the scale, so a drop in watts looks like a drop. Ribbons use the data accent, Efficiency Green and gray at 45 percent opacity.

Core Animation moves the dots, and nothing moves while the view is hidden, covered, scrubbed or stale, or when Reduce Motion is on. Then the dots stand still where they would flow. A change to this view needs a new measurement of its cost: the live flow must stay within 20 mW of the Memory pane.

The leaf button at the start of a row moves that app or agent to the efficiency cores, and a filled green leaf means that it is there. The move bar under the flow gives the measured watts before and now, and the speed as a part of the earlier speed. Rows that GaugeMage cannot move have no leaf.

### Wish (signature)
One view in the panel and in the window sheet: the wish field, the spellbook, and ideas. The ideas come in three groups: live readings of this Mac with their values, spells that come with GaugeMage and are ready to cast, and examples that the agent answers. Each group starts with ideas that join the chip with the agents. An idea without a value on this Mac does not appear. Words filter the ideas, and the last row always sends the words to the agent. A built-in reading comes before a spell.

A well of 104 pt, the stage, shows the wish while it comes true. Dust drifts there as a slow whirl while the agent writes and while the user reads. When the user casts the spell, the dust gathers into the shape of the first number, and the number takes its place. Then the graph draws itself from left to right. This takes 1.6 seconds and happens once per gauge. The dust uses the data accent and the ink color, at 30 frames per second, and only while a wish is open. With Reduce Motion on, the dust stands still and the gauge appears at once. A wish that fails has no stage: it has the reason and one button.

A spell shows its script in SF Mono 11 pt on a well, then the facts with symbols: each folder that it reads on its own full line, that it cannot change files or apps, the network, and how often it runs. The user sees all of this before the Cast button.

### Chip Meter
A 360 pt floating instrument in the regular material with an 8 pt radius. The title row holds the chip name, a muted CPU label, the whole chip's load in 17 pt bold and Live. That load is the biggest number on the meter. Each bank (Efficiency, Performance, then GPU) has a title row with its core count, its load and its clock. Cores sit in tiles, up to six per row, each with its percent over a 60 second strip. The GPU strip fills one wide tile in gray, the GPU's color. One caption under the banks says that every strip runs from 0 to 100%.

### Gauge Detail
The lower half of a saved gauge pane. A dense source table for process gauges, or the script and the four facts of a spell, with a Cast button when the spell is not approved and the error when its last run failed. Then a summary bar with Now, Average, Peak (a link to the moment) and Low. One ellipsis circle menu holds every gauge action, like Finder's action menu.

## Do's and Don'ts

### Do:
- **Do** draw data in the chosen accent and the second series in systemGray (systemBlue under Graphite).
- **Do** use systemOrange for warning and systemRed for critical, and nothing else in a chart.
- **Do** build every table with denseTable(), trailing aligned numbers and monospaced digits.
- **Do** put every new track on the shared time axis, with the label color playhead.
- **Do** show exact moments with stamp() and table dates with shortStamp().
- **Do** use system controls and system materials, and set text with Font.ui.

### Don't:
- **Do not** add orange, red, pink or purple to the accent choices.
- **Do not** draw a second series in a state color.
- **Do not** add cards, custom chrome, custom shadows or named themes.
- **Do not** add another typeface or use proportional digits for values.
- **Do not** bridge a gap in the samples with a line.
