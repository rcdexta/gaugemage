---
version: 1
slug: "sources-gauges-window-swift"
primary_target: "Sources/Gauges/Window.swift"
related_targets: ["Sources/Gauges/Glance.swift"]
---

Scope: the GaugeMage window, the menu bar glance panel, Settings, and the floating instruments. Mode: Operate.

Audience and job: a developer running Claude Code or Codex sessions and builds. They glance at the menu bar, open the glance panel to see what changed, and open the window to find the cause and attribute load to a run, process, core, or link.

## Direction contract

THESIS: GaugeMage is a native Mac instrument in the family of Activity Monitor, Instruments, and iStat Menus. It refuses the single dense popover with tabs, cards, and themed chrome.

OWN-WORLD: System materials and controls only. Sidebar source list, unified toolbar, native sortable Table, menu material for the glance panel. STK Bureau Sans with tabular figures. Labels and fills from system semantic colors. One user-chosen accent drives data series. Purple is reserved for waiting on you. Orange and red carry pressure and critical states.

STORY: The user sees which run or process is responsible, how old the evidence is, and whether a run waits for them. Then they scrub back to a slowdown.

FIRST VIEWPORT: Window at 960 x 640. Sidebar on the left: Runs, CPU, Memory, Network, Disk, then saved gauges, each with a live value. The toolbar holds the time position control (Live or the scrubbed time), a search field, and float. The window subtitle states the finding. The top half shows Instruments-style tracks on one shared 15-minute axis with a scrub cursor. The bottom half shows a sortable Table for the selected signal.

FORM: The category standard, played straight at the craft level of Activity Monitor, Instruments, and iStat Menus. seed: cbf7f0a3c91ff1e9

Signature interaction: one shared time cursor. Dragging on any track scrubs every track and the table to that sample.

FINISH: unreviewed and undocumented is unfinished; this build ends with the finish review, the verdict, DESIGN.md, and every shipping raster carrying its provenance
