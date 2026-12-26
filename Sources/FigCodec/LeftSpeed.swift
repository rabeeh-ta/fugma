import Foundation
import CoreGraphics

/// How long the window has to wait to know what has to be painted again after a step, and for one move while a value is dragged. On a real design; tells only times and numbers.
public enum LeftSpeed {
  private static func ms(_ f: () throws -> Void) rethrows -> Double { let t = DispatchTime.now().uptimeNanoseconds; try f(); return Double(DispatchTime.now().uptimeNanoseconds - t) / 1e6 }
  struct Row { var what: String, changed: Int, step: Double, places: Double, left: Double, tick: Double, tickLeft: Double }
  /// `most`: the largest page that is looked at, in layers.
  public static func run(_ u: URL, most: Int) throws {
    let g = try Engine(u), s = g.scene; defer { g.stop() }; var rows: [Row] = []; let p = g.painter
    let pages = s.pages.indices.map { ($0, s.everything(in: s.pages[$0]).count) }.filter { $0.1 > 20 && $0.1 < most }.sorted { $0.1 > $1.1 }.prefix(6)
    for (at, size) in pages { try autoreleasepool { let page = try s.page(at); s.shown = page; defer { s.shown = nil }
      var all: [Node] = []; func walk(_ n: Node) { all.append(n); for c in n.children { walk(c) } }; let read = ms { for c in page.children { walk(c) } }
      var uses: [Int: Int] = [:]; for n in all where n.p.type == "INSTANCE" { if let m = s.component(of: n) { uses[m, default: 0] += 1 } }
      func top(_ f: (Node) -> Bool, _ by: (Node) -> Int) -> Node? { all.filter(f).max { by($0) < by($1) } }
      func under(_ n: Node) -> Int { n.children.reduce(1) { $0 + under($1) } }
      var tries: [(String, Node, [Edit])] = []
      if let m = top({ $0.p.type == "SYMBOL" && !$0.insideInstance }, { uses[$0.index] ?? 0 }) { tries.append(("color of a component with \(uses[m.index] ?? 0) instances here", m, [.fill([1, 0, 0, 1])])); if m.lane != nil { tries.append(("padding of it", m, [.flow(.pads([9, 9, 9, 9]))])) } }
      if let f = top({ $0.lane != nil && !$0.insideInstance }, under) { tries.append(("gap of the largest auto layout, \(under(f)) layers", f, [.flow(.gap(17))])); if let k = f.children.first(where: { $0.p.visible != false && $0.isLoose }) { tries.append(("its first layer hidden", k, [.visible(false)])) } }
      if let f = top({ $0.isLoose && $0.hasChildren && $0.parent?.p.type == "CANVAS" }, under) { tries.append(("the largest frame moved, \(under(f)) layers", f, [.move(CGPoint(x: (f.p.transform?.tx ?? 0) + 30, y: f.p.transform?.ty ?? 0))])); tries.append(("the largest frame resized", f, [.resize(CGSize(width: (f.p.size?.width ?? 100) + 40, height: f.p.size?.height ?? 100))])) }
      if let i = top({ $0.p.type == "INSTANCE" && !$0.insideInstance }, under) { tries.append(("the largest instance, \(under(i)) layers, resized", i, [.resize(CGSize(width: (i.p.size?.width ?? 100) + 40, height: i.p.size?.height ?? 100))])) }
      print("page with \(size) layers, \(all.count) with those in instances, read in \(Int(read)) ms")
      for (w, n, e) in tries { do {
        // As the window does it: the areas before, the step, the areas after, and what was left.
        var st = Step(); let step = try ms { st = try s.change([(n, e)]) }; var a: [CGRect] = [], b: [CGRect] = []
        let places = ms { a = p.affected(st.changed.filter { $0.top === page }.map(\.reach)) }, left = ms { b = p.affected(s.left(by: st, on: page)) }; _ = (a, b)
        // A move while it is dragged: the last one is taken back, the next is made.
        var back = Step(), next = Step(); let tick = try ms { back = s.revert(st, g.archive); next = try s.change([(n, e)]) }
        let again = ms { for q in [back, next] where q.changed.count < 500 { _ = p.affected(s.left(by: q, on: page)); _ = p.affected(q.changed.filter { $0.top === page }.map(\.reach)) } }
        rows.append(Row(what: w, changed: st.changed.count, step: step, places: places, left: left, tick: tick, tickLeft: again)); _ = s.revert(next, g.archive)
        print(String(format: "  %6d changed | step %8.2f ms | places now %7.2f | places before %7.2f | a drag's move %8.2f, its places %7.2f | ", st.changed.count, step, places, left, tick, again) + w)
      } catch { print("  refused: \(w)", (error as? Refusal)?.message ?? "\(error)") } } } }
    print(String(format: "at most: places before %.2f ms for a step, places of a drag's move %.2f ms", rows.map(\.left).max() ?? 0, rows.map(\.tickLeft).max() ?? 0)) }
}
