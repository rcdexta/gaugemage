import SwiftUI

struct Trace: View {
  let frames: [Reading], recipe: Recipe, cursor: Date?, color: Color, skin: InstrumentTheme
  var scrub: (Date) -> Void
  var body: some View {
    GeometryReader { geo in
      Canvas { ctx, size in
        let vals = frames.map(recipe.value)
        let range = recipe.range(frames)
        let w = size.width - 7
        let h = size.height - 9
        let start = frames.first?.date.timeIntervalSince1970 ?? 0
        let duration = max(1, (frames.last?.date.timeIntervalSince1970 ?? start) - start)
        skin.drawGrid(ctx, size)
        var line = Path()
        var fill = Path()
        var previous: Reading?
        var endX: CGFloat?
        func completeArea() {
          if let endX {
            fill.addLine(to: CGPoint(x: endX, y: 4 + h))
            fill.closeSubpath()
          }
        }
        for (r, v) in zip(frames, vals) {
          guard let v else {
            completeArea()
            previous = nil
            endX = nil
            continue
          }
          let x = 3 + w * (r.date.timeIntervalSince1970 - start) / duration
          let y = 4 + h * (1 - min(1, max(0, (v - range.lowerBound) / (range.upperBound - range.lowerBound))))
          let pt = CGPoint(x: x, y: y)
          if previous == nil || r.session != previous?.session
            || r.date.timeIntervalSince(previous!.date) > 9
          {
            completeArea()
            line.move(to: pt)
            fill.move(to: CGPoint(x: x, y: 4 + h))
            fill.addLine(to: pt)
          } else {
            line.addLine(to: pt)
            fill.addLine(to: pt)
          }
          if recipe.chart == "bars" {
            ctx.fill(Path(CGRect(x: x - 1, y: y, width: 2, height: 4 + h - y)), with: .color(color))
          }
          previous = r
          endX = x
        }
        completeArea()
        if recipe.chart == "area", range.lowerBound == 0 { ctx.fill(fill, with: .color(color.opacity(0.16))) }
        if recipe.chart != "bars" {
          ctx.stroke(line, with: .color(color), lineWidth: skin.name == "Graphite" ? 2.8 : 1.65)
        }
        if let target = cursor ?? frames.last?.date,
          let i = frames.lastIndex(where: { $0.date <= target }), let v = vals[i]
        {
          let x = 3 + w * (frames[i].date.timeIntervalSince1970 - start) / duration
          let y = 4 + h * (1 - min(1, max(0, (v - range.lowerBound) / (range.upperBound - range.lowerBound))))
          var mark = Path()
          mark.move(to: CGPoint(x: x, y: 4))
          mark.addLine(to: CGPoint(x: x, y: 4 + h))
          ctx.stroke(
            mark, with: .color(skin.muted), style: StrokeStyle(lineWidth: 1, dash: [2, 3]))
          ctx.fill(
            Path(ellipseIn: CGRect(x: x - 2.6, y: y - 2.6, width: 5.2, height: 5.2)),
            with: .color(color))
        }
      }.contentShape(Rectangle()).gesture(
        DragGesture(minimumDistance: 0).onChanged { event in
          guard let first = frames.first, let last = frames.last else { return }
          let f = min(1, max(0, (event.location.x - 3) / max(1, geo.size.width - 7)))
          let t = first.date.addingTimeInterval(last.date.timeIntervalSince(first.date) * f)
          if let frame = frames.min(by: {
            abs($0.date.timeIntervalSince(t)) < abs($1.date.timeIntervalSince(t))
          }) {
            scrub(frame.date)
          }
        })
    }.accessibilityLabel(recipe.title + " history")
  }
}
