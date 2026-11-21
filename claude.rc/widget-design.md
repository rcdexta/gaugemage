---
title: "GaugeMage widget design pass"
agent: "codex"
---

# GaugeMage widget design pass

Design for the developer who keeps this panel beside a build. In one glance they should be able to tell which cores are busy, whether the load is sustained, and whether the reading is still live. The floating Apple Silicon chip meter is the primary surface. The menu bar is where someone notices a change, and the inspector is where they find the cause.

<img src="widget/floating-chip.png" width="360" alt="Current floating M4 Max meter with four efficiency cores, two banks of six performance cores and an aggregate GPU strip.">

*Current native panel, shown at its 360 × 224 pt footprint. Core 00 reads 64%, the first performance core reads 19%, and the GPU reads 22%. Keep that much evidence available at a glance.*

## First pass on the floating panel

1. **Give every core the same time scale on screen.** In the capture, four efficiency cores fill the width occupied by six performance cores. The same burst looks longer in an efficiency strip. Start with six equal-width columns, leave the unused positions as plain background, and wrap larger banks. Keep 0–100% vertical and newest-at-right across every core. Mark “60 s” once for the group. Use the leftover space on a short row only if it earns its place.

2. **Make the current value easier to find than the core ID.** Today both are 9 pt in each cell. Try a quieter ID at upper left and a stronger tabular percentage at upper right, with the history directly underneath. Give the right edge enough room for 100%. Keep frequency on the cluster header and explain on hover that GHz averages the time the cluster was active. On the GPU row, make “GPU” and its utilization prominent and treat the hardware core count as secondary. The single strip measures the whole GPU.

3. **Give stale data first claim on attention.** Sketch the panel after the recorder misses samples, then again after recovery. Keep the last measured values visible, put “Last sample 14 s ago” above them, and leave a gap in history when sampling resumes. A measured zero gets a baseline mark. An unavailable clock gets a quiet dash. For a fresh, actionable condition, try one line with the measured evidence and a route to the inspector. Keep the normal panel compact. Name a process only when its measurement supports the finding.

## Follow the signal through the Mac UI

<img src="widget/menu-bar.png" width="173" alt="Separate CPU and network menu bar readouts.">

Keep CPU and Network independently clickable. Anchor the CPU percentage and stack download above upload on fixed baselines. Check the readout against its neighbors as values cross 9% to 100% and KB/s to MB/s. Keep the network readout useful across active links, including Ethernet and Wi-Fi.

The current CPU inspector leads with elevated memory pressure while CPU sits at 21.5%. Preserve that ordering. In this capture only the process table header fits above the wish field. Find room for the first measured contributor when one is available. Keep the wish field reachable and show contextual suggestions on focus. Give the small float control a generous hit area, a keyboard focus state, and the label “Float chip meter”. Show the floating panel as live even when the inspector is viewing an older sample. [Current CPU inspector](widget/cpu-inspector.png)

## Make the four themes recognizable in grayscale

Use the same recording for every theme. Carry each treatment into its Settings preview so choosing a tile predicts the widget that opens.

| Theme | Direction for the meter |
| :--- | :--- |
| Phosphor | A terminal instrument. Stepped bars, monospaced labels, dark wells. Keep amber as a series color and give warnings a text label. |
| Cobalt | A drafting instrument. Thin rules, square corners, cyan traces on blue. Keep the grid quieter than the lowest readable trace. |
| Ember | A bench instrument. Warm paper, serif section labels, fine ticks. Reserve the analog dial for the aggregate inspector reading so every per-core strip stays legible. |
| Graphite | A printed instrument panel. Strong horizontal rules, tabular numerals, a reversed aggregate reading. Let weight establish hierarchy in monochrome. |

## What to bring back

- A native-size menu bar, inspector and detached panel showing the same sample. Include an inactive window on a busy desktop. Compare the panel at 1× and Retina.
- One panel with a single saturated core and one with a short burst across a whole bank. At normal viewing size a reader should be able to point to the core or bank, read its value, and distinguish the two events.
- A stale-to-recovered pair and a larger Apple Silicon layout with a missing clock. Also show the “Logical cores” fallback when cluster names are unavailable. Preserve missing samples, core IDs and units through each transition.
- Four theme variants using identical values. Specify shared roles for numbers, history, labels and alerts so an open-source contributor can add a fifth. Specify redraws on sample arrival and native focus feedback. The meter should stay quiet between samples.

Implementation references for the handoff are the [chip layout](../Sources/Gauges/ChipView.swift), [floating panel](../Sources/Gauges/Instruments.swift), [menu bar readout](../Sources/Gauges/StatusReadout.swift) and [theme definitions](../Sources/Gauges/Theme.swift).
