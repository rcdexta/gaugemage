import SwiftUI

/// One row in the track area. Every track shares the window's time axis.
struct Track: Identifiable {
  enum Kind {
    /// A line with a filled area, on a 0...ceiling scale.
    case series([Double?], ceiling: Double, color: Color)
    /// Download above the center line and upload below it.
    case mirrored(down: [Double?], up: [Double?], downColor: Color, upColor: Color)
    /// One thin lane per core, darker as load rises.
    case heat([[Double?]], color: Color)
    /// States drawn as colored spans: 0 none, 1 warning, 2 critical.
    case band([Int?])
    /// Run CPU, with spans where the run waited for approval.
    case run([Double?], waiting: [Bool], ceiling: Double, color: Color)
  }
  let id: String, title: String, value: String
  var detail: String? = nil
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
    start = last.addingTimeInterval(-900)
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
          .font(.system(size: 11, weight: .medium)).monospacedDigit()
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
        var t = (timeline.start.timeIntervalSince1970 / minute).rounded(.up) * minute
        while t <= timeline.end.timeIntervalSince1970 {
          let date = Date(timeIntervalSince1970: t)
          let x = timeline.x(date, size.width).rounded() + 0.5
          let major = Int(t / minute) % 5 == 0
          var tick = Path()
          tick.move(to: CGPoint(x: x, y: size.height - (major ? 7 : 4)))
          tick.addLine(to: CGPoint(x: x, y: size.height))
          ctx.stroke(tick, with: .color(.secondary.opacity(0.7)), lineWidth: 1)
          // A label that would run past the right edge is left out instead of clipped.
          if major && x + 34 < size.width {
            ctx.draw(
              Text(String(timeFormat.string(from: date).prefix(5))).font(.system(size: 10))
                .monospacedDigit().foregroundStyle(.secondary),
              at: CGPoint(x: x + 3, y: size.height / 2 - 1), anchor: .leading)
          }
          t += minute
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
          Text(track.title).font(.system(size: 11, weight: .medium)).lineLimit(1)
          Spacer(minLength: 4)
          Text(track.value).font(.system(size: 11)).monospacedDigit().lineLimit(1)
        }
        if let detail = track.detail {
          Text(detail).font(.system(size: 10)).foregroundStyle(.secondary).lineLimit(1)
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
}

/// Draws one track kind on the shared time axis. The glance panel uses it without a header.
struct TrackCanvas: View {
  let kind: Track.Kind, timeline: Timeline
  var cursor: Date? = nil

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
    func area(_ values: [Double?], ceiling: Double, color: Color, base: CGFloat, up: Bool) {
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
      ctx.fill(fill, with: .color(color.opacity(0.28)))
      ctx.stroke(line, with: .color(color), lineWidth: 1)
    }
    switch kind {
    case .series(let values, let ceiling, let color):
      area(values, ceiling: ceiling, color: color, base: size.height - pad, up: true)
    case .mirrored(let down, let up, let dc, let uc):
      let ceiling = max(1, (down + up).compactMap { $0 }.max() ?? 1)
      let mid = (size.height / 2).rounded()
      area(down, ceiling: ceiling, color: dc, base: mid, up: true)
      area(up, ceiling: ceiling, color: uc, base: mid, up: false)
      var axis = Path()
      axis.move(to: CGPoint(x: 0, y: mid + 0.5))
      axis.addLine(to: CGPoint(x: size.width, y: mid + 0.5))
      ctx.stroke(axis, with: .color(Color(nsColor: .separatorColor)), lineWidth: 0.5)
    case .heat(let rows, let color):
      let lane = h / CGFloat(max(1, rows.count))
      for (r, values) in rows.enumerated() {
        for (i, v) in values.enumerated() where i < frames.count {
          guard let v else { continue }
          let rect = CGRect(
            x: x(i), y: pad + CGFloat(r) * lane, width: width(i), height: max(1, lane - 0.5))
          ctx.fill(Path(rect), with: .color(color.opacity(0.08 + 0.92 * min(1, max(0, v / 100)))))
        }
      }
    case .band(let states):
      for (i, state) in states.enumerated() where i < frames.count {
        guard let state, state > 0 else { continue }
        let color = state >= 2 ? InstrumentTheme.critical : InstrumentTheme.warning
        ctx.fill(
          Path(CGRect(x: x(i), y: pad, width: width(i), height: h)),
          with: .color(color.opacity(0.75)))
      }
    case .run(let values, let waiting, let ceiling, let color):
      for (i, wait) in waiting.enumerated() where wait && i < frames.count {
        ctx.fill(
          Path(CGRect(x: x(i), y: pad, width: width(i), height: h)),
          with: .color(InstrumentTheme.waiting.opacity(0.35)))
      }
      area(values, ceiling: ceiling, color: color, base: size.height - pad, up: true)
    }
  }
}
