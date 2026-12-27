import SwiftUI

/// One row in the track area. Every track shares the window's time axis.
struct Track: Identifiable {
  enum Kind {
    /// A line with a filled area, on a 0...ceiling scale.
    case series([Double?], ceiling: Double, color: Color)
    /// A line without a fill, for a number whose graph does not start at zero.
    case line([Double?], range: ClosedRange<Double>, color: Color)
    /// Download above the center line and upload below it.
    /// Independent gives each half its own scale. Use it only where each half's scale is labelled.
    case mirrored(
      down: [Double?], up: [Double?], downColor: Color, upColor: Color, independent: Bool = false)
    /// One thin lane per core, darker as load rises. Groups set each bank apart under a label.
    case heat([[Double?]], color: Color, groups: [HeatGroup] = [])
    /// States drawn as colored spans: 0 none, 1 warning, 2 critical.
    case band([Int?])
    /// Series stacked from the base up, first layer at the bottom.
    case stacked([Layer], ceiling: Double)
    /// Columns colored by level: 0 the data color, 1 warning, 2 critical.
    case levels([Double?], levels: [Int?], ceiling: Double, color: Color)
  }
  struct Layer {
    let values: [Double?], color: Color
    init(_ values: [Double?], _ color: Color) {
      self.values = values
      self.color = color
    }
  }
  let id: String, title: String, value: String
  var detail: String? = nil
  /// Color keys for a track with more than one series. They show under the detail.
  var keys: [LegendItem] = []
  let kind: Kind
  var height: CGFloat = 34
}

/// The time window that every track and the ruler draw against.
struct Timeline {
  let frames: [Reading], start: Date, end: Date
  init(frames: [Reading], end: Date?) {
    self.frames = frames
    let last = max(end ?? .distantPast, frames.last?.date ?? Date())
    self.end = last
    // Fit the history the app has, up to 15 minutes, so a short history fills the track.
    start = min(
      last.addingTimeInterval(-60),
      max(last.addingTimeInterval(-900), frames.first?.date ?? last))
  }
  func x(_ date: Date, _ width: CGFloat) -> CGFloat {
    width * CGFloat(date.timeIntervalSince(start) / end.timeIntervalSince(start))
  }
  func date(_ x: CGFloat, _ width: CGFloat) -> Date {
    start.addingTimeInterval(end.timeIntervalSince(start) * Double(min(1, max(0, x / width))))
  }
  /// A frame starts a new segment after a gap, so missing samples stay visible.
  func breaks(_ i: Int) -> Bool {
    i == 0 || frames[i].session != frames[i - 1].session
      || frames[i].date.timeIntervalSince(frames[i - 1].date) > 9
  }
}

struct TrackArea: View {
  let tracks: [Track], timeline: Timeline, cursor: Date?
  let scrub: (Date) -> Void
  static let header: CGFloat = 168

  var body: some View {
    VStack(spacing: 0) {
      HStack(spacing: 0) {
        Text(cursor.map { timeFormat.string(from: $0) } ?? "Live")
          .font(.ui(size: 11, weight: .medium)).monospacedDigit()
          .foregroundStyle(cursor == nil ? Color.secondary : Color.primary)
          .frame(width: Self.header, alignment: .leading).padding(.leading, 10)
        Divider()
        Ruler(timeline: timeline, cursor: cursor, scrub: scrub)
      }.frame(height: 22).background(.bar)
      Divider()
      ScrollView(.vertical) {
        VStack(spacing: 0) {
          ForEach(tracks) { track in
            TrackRow(track: track, timeline: timeline, cursor: cursor, scrub: scrub)
            Divider()
          }
        }
      }.scrollIndicators(.automatic)
    }
  }
}

private struct Ruler: View {
  let timeline: Timeline, cursor: Date?, scrub: (Date) -> Void
  var body: some View {
    GeometryReader { geo in
      Canvas { ctx, size in
        let minute = 60.0
        let every = timeline.end.timeIntervalSince(timeline.start) <= 300 ? 1 : 5
        var t = (timeline.start.timeIntervalSince1970 / minute).rounded(.up) * minute
        while t <= timeline.end.timeIntervalSince1970 {
          let date = Date(timeIntervalSince1970: t)
          let x = timeline.x(date, size.width).rounded() + 0.5
          let major = Int(t / minute) % every == 0
          var tick = Path()
          tick.move(to: CGPoint(x: x, y: size.height - (major ? 7 : 4)))
          tick.addLine(to: CGPoint(x: x, y: size.height))
          ctx.stroke(tick, with: .color(.secondary.opacity(0.7)), lineWidth: 1)
          // Clock labels stay clear of the span label at the left and "now" at the right.
          if major && x > 56 && x + 64 < size.width {
            ctx.draw(
              Text(String(timeFormat.string(from: date).prefix(5))).font(.ui(size: 10))
                .monospacedDigit().foregroundStyle(.secondary),
              at: CGPoint(x: x + 3, y: size.height / 2 - 1), anchor: .leading)
          }
          t += minute
        }
        // The span and "now" at the ends, so a burst and a sustained climb read apart.
        let seconds = Int(timeline.end.timeIntervalSince(timeline.start))
        for (label, x, anchor) in [
          (seconds < 120 ? "−\(seconds) s" : "−\(seconds / 60) min", 4.0, UnitPoint.leading),
          ("now", size.width - 4, UnitPoint.trailing),
        ] {
          ctx.draw(
            Text(label).font(.ui(size: 10)).monospacedDigit().foregroundStyle(.secondary),
            at: CGPoint(x: x, y: size.height / 2 - 1), anchor: anchor)
        }
        if let cursor {
          Cursor.draw(ctx, x: timeline.x(cursor, size.width), height: size.height, handle: true)
        }
      }.contentShape(Rectangle())
        .gesture(
          DragGesture(minimumDistance: 0).onChanged {
            scrub(timeline.date($0.location.x, geo.size.width))
          })
    }
  }
}

/// The playhead. It uses the label color so it never reads as a data series.
enum Cursor {
  static func draw(_ ctx: GraphicsContext, x: CGFloat, height: CGFloat, handle: Bool = false) {
    let x = x.rounded() + 0.5
    var line = Path()
    line.move(to: CGPoint(x: x, y: 0))
    line.addLine(to: CGPoint(x: x, y: height))
    ctx.stroke(line, with: .color(.primary), lineWidth: 1)
    guard handle else { return }
    var head = Path()
    head.move(to: CGPoint(x: x - 5, y: height - 8))
    head.addLine(to: CGPoint(x: x + 5, y: height - 8))
    head.addLine(to: CGPoint(x: x, y: height))
    head.closeSubpath()
    ctx.fill(head, with: .color(.primary))
  }
}

private struct TrackRow: View {
  let track: Track, timeline: Timeline, cursor: Date?, scrub: (Date) -> Void

  var body: some View {
    HStack(spacing: 0) {
      VStack(alignment: .leading, spacing: 1) {
        HStack(spacing: 4) {
          Text(track.title).font(.ui(size: 11, weight: .medium)).lineLimit(1)
          Spacer(minLength: 4)
          Text(track.value).font(.ui(size: 11)).monospacedDigit().lineLimit(1)
        }
        if let detail = track.detail {
          Text(detail).font(.ui(size: 10)).foregroundStyle(.secondary).lineLimit(1)
        }
        if !track.keys.isEmpty {
          // One line when the keys fit, otherwise two.
          ViewThatFits(in: .horizontal) {
            keys(track.keys)
            VStack(alignment: .leading, spacing: 1) {
              keys(Array(track.keys.prefix(2)))
              keys(Array(track.keys.dropFirst(2)))
            }
          }.font(.ui(size: 10)).foregroundStyle(.secondary).lineLimit(1)
        }
      }.padding(.horizontal, 10).frame(width: TrackArea.header, alignment: .leading)
      Divider()
      GeometryReader { geo in
        TrackCanvas(kind: track.kind, timeline: timeline, cursor: cursor)
          .contentShape(Rectangle())
          .gesture(
            DragGesture(minimumDistance: 0).onChanged {
              scrub(timeline.date($0.location.x, geo.size.width))
            })
      }.background(Color(nsColor: .controlBackgroundColor))
    }.frame(height: track.height)
      .accessibilityElement(children: .ignore)
      .accessibilityLabel(track.title + ", " + track.value)
  }

  private func keys(_ items: [LegendItem]) -> some View {
    HStack(spacing: 6) { ForEach(items.indices, id: \.self) { LegendKey(item: items[$0]) } }
      .fixedSize()
  }
}

/// Draws one track kind on the shared time axis. The glance panel uses it without a header.
struct TrackCanvas: View {
  let kind: Track.Kind, timeline: Timeline
  var cursor: Date? = nil
  @Environment(\.displayScale) private var scale

  var body: some View {
    Canvas { ctx, size in
      draw(ctx, size)
      if let cursor { Cursor.draw(ctx, x: timeline.x(cursor, size.width), height: size.height) }
    }
  }

  private func draw(_ ctx: GraphicsContext, _ size: CGSize) {
    let frames = timeline.frames
    let pad: CGFloat = 3
    let h = size.height - 2 * pad
    func x(_ i: Int) -> CGFloat { timeline.x(frames[i].date, size.width) }
    func width(_ i: Int) -> CGFloat {
      i + 1 < frames.count && !timeline.breaks(i + 1) ? max(1, x(i + 1) - x(i)) : 2
    }
    func area(
      _ values: [Double?], ceiling: Double, color: Color, base: CGFloat, up: Bool,
      replace: Bool = false
    ) {
      var line = Path()
      var fill = Path()
      var open = false
      var lastX: CGFloat = 0
      for (i, v) in values.enumerated() {
        guard let v, i < frames.count else {
          if open {
            fill.addLine(to: CGPoint(x: lastX, y: base))
            open = false
          }
          continue
        }
        let px = x(i)
        let span = CGFloat(min(1, max(0, v / max(ceiling, .leastNonzeroMagnitude))))
        let py = up ? base - span * (base - pad) : base + span * (size.height - pad - base)
        if !open || timeline.breaks(i) {
          if open { fill.addLine(to: CGPoint(x: lastX, y: base)) }
          line.move(to: CGPoint(x: px, y: py))
          fill.move(to: CGPoint(x: px, y: base))
          fill.addLine(to: CGPoint(x: px, y: py))
          open = true
        } else {
          line.addLine(to: CGPoint(x: px, y: py))
          fill.addLine(to: CGPoint(x: px, y: py))
        }
        lastX = px
      }
      if open { fill.addLine(to: CGPoint(x: lastX, y: base)) }
      // A replacing fill covers the series drawn under it, so stacked fills never mix.
      var fillContext = ctx
      if replace { fillContext.blendMode = .copy }
      fillContext.fill(fill, with: .color(color.opacity(0.28)))
      ctx.stroke(line, with: .color(color), lineWidth: 1)
    }
    switch kind {
    case .series(let values, let ceiling, let color):
      area(values, ceiling: ceiling, color: color, base: size.height - pad, up: true)
    case .line(let values, let range, let color):
      var line = Path(), open = false
      for i in frames.indices {
        guard let v = values[i] else {
          open = false
          continue
        }
        let share = (v - range.lowerBound) / (range.upperBound - range.lowerBound)
        let point = CGPoint(x: x(i), y: pad + h * (1 - min(1, max(0, share))))
        if open, !timeline.breaks(i) { line.addLine(to: point) } else { line.move(to: point) }
        line.addLine(to: CGPoint(x: point.x + width(i), y: point.y))
        open = true
      }
      ctx.stroke(line, with: .color(color), style: StrokeStyle(lineWidth: 1.5, lineJoin: .round))
    case .mirrored(let down, let up, let dc, let uc, let independent):
      let shared = max(1, (down + up).compactMap { $0 }.max() ?? 1)
      let mid = (size.height / 2).rounded()
      area(
        down, ceiling: independent ? max(1, down.compactMap { $0 }.max() ?? 1) : shared, color: dc,
        base: mid, up: true)
      area(
        up, ceiling: independent ? max(1, up.compactMap { $0 }.max() ?? 1) : shared, color: uc,
        base: mid, up: false)
      var axis = Path()
      axis.move(to: CGPoint(x: 0, y: mid + 0.5))
      axis.addLine(to: CGPoint(x: size.width, y: mid + 0.5))
      ctx.stroke(axis, with: .color(Color(nsColor: .separatorColor)), lineWidth: 0.5)
    case .heat(let rows, let color, let groups):
      // Each bank sits apart by a small gap, in bank order.
      let order = groups.isEmpty ? [Array(rows.indices)] : groups.map { $0.ids.filter { rows.indices.contains($0) } }
      let count = order.reduce(0) { $0 + $1.count }
      let gaps =
        HeatLayout.laneGap * CGFloat(max(0, count - order.count))
        + HeatLayout.groupGap * CGFloat(order.count - 1)
      let lane = max(1, (size.height - 2 * HeatLayout.pad - gaps) / CGFloat(max(1, count)))
      // Square time blocks a point apart, like the lanes, so each block reads on its own. They
      // count back from "now" at the right edge on whole pixels, so every block is the same size.
      let gap = HeatLayout.laneGap
      let block = lane + gap
      let right = (size.width * scale).rounded() / max(1, scale)
      let columns = max(1, Int(((right + gap) / block).rounded(.up)))
      let origin = right + gap - CGFloat(columns) * block
      var y = HeatLayout.pad
      var labels = [(String, CGFloat)]()
      for (g, ids) in order.enumerated() {
        if !groups.isEmpty { labels.append((groups[g].label, y)) }
        for r in ids {
          // A sample covers the interval that ends at its time, so the newest one reaches "now".
          // Each block shows the mean load over the time it covers.
          var sum = [Double](repeating: 0, count: columns)
          var covered = sum
          for (i, v) in rows[r].enumerated() where i < frames.count {
            guard let v else { continue }
            let start = i > 0 && !timeline.breaks(i) ? x(i - 1) : x(i) - 2
            let end = x(i)
            var k = max(0, Int(((start - origin) / block).rounded(.down)))
            while k < columns, origin + CGFloat(k) * block < end {
              let left = origin + CGFloat(k) * block
              let overlap = min(end, left + block) - max(start, left)
              if overlap > 0 {
                sum[k] += v * overlap
                covered[k] += overlap
              }
              k += 1
            }
          }
          // A block with less than half its time recorded stays empty, so gaps stay visible.
          for k in 0..<columns where covered[k] >= block / 2 {
            let rect = CGRect(x: origin + CGFloat(k) * block, y: y, width: lane, height: lane)
            // Load bands read apart at a glance, where a smooth fade blurs moderate and busy cores.
            ctx.fill(Path(rect), with: .color(color.opacity(HeatBand.opacity(sum[k] / covered[k]))))
          }
          y += lane + HeatLayout.laneGap
        }
        y += HeatLayout.groupGap - HeatLayout.laneGap
      }
      // Bank labels sit on small plates at each bank's top left, over the oldest blocks.
      for (label, top) in labels {
        let text = ctx.resolve(
          Text(label).font(.ui(size: 11, weight: .semibold)).foregroundStyle(Color.primary.opacity(0.85)))
        let s = text.measure(in: size)
        let plate = CGRect(x: 6, y: top + 1, width: s.width + 8, height: 14)
        ctx.fill(
          Path(roundedRect: plate, cornerRadius: 3),
          with: .color(Color(nsColor: .controlBackgroundColor).opacity(0.88)))
        ctx.draw(text, at: CGPoint(x: plate.minX + 4, y: plate.midY), anchor: .leading)
      }
    case .band(let states):
      for (i, state) in states.enumerated() where i < frames.count {
        guard let state, state > 0 else { continue }
        let color = state >= 2 ? InstrumentTheme.critical : InstrumentTheme.warning
        ctx.fill(
          Path(CGRect(x: x(i), y: pad, width: width(i), height: h)),
          with: .color(color.opacity(0.75)))
      }
    case .stacked(let layers, let ceiling):
      // Running totals, drawn from the top layer down. Each lower fill replaces the one above.
      var sums = [[Double?]]()
      for layer in layers {
        sums.append(
          sums.last.map { below in
            zip(below, layer.values).map { b, v in b.flatMap { b in v.map { b + $0 } } }
          } ?? layer.values)
      }
      for i in layers.indices.reversed() {
        area(
          sums[i], ceiling: ceiling, color: layers[i].color, base: size.height - pad, up: true,
          replace: i < layers.count - 1)
      }
    case .levels(let values, let levels, let ceiling, let color):
      for (i, v) in values.enumerated() where i < frames.count {
        guard let v else { continue }
        let level = i < levels.count ? levels[i] ?? 0 : 0
        let tint =
          level >= 2 ? InstrumentTheme.critical : level == 1 ? InstrumentTheme.warning : color
        let top = CGFloat(min(1, max(0, v / max(ceiling, .leastNonzeroMagnitude)))) * h
        ctx.fill(
          Path(CGRect(x: x(i), y: pad + h - top, width: width(i), height: max(1, top))),
          with: .color(tint.opacity(0.55)))
      }
    }
  }
}
