import AppKit
import FigCodec

/// While a side of a layer in auto layout is dragged: it catches at the size of all the room there is, and fills the frame when it is let go there.
/// Control lets go of it, as of every other line. Then the layer keeps the size it was given.
final class FillSnap {
  private unowned let canvas: Canvas; private var layers: [(node: Node, full: [CGFloat?])] = [], goal: [CGFloat?] = [nil, nil], room: CGRect?; private let marks = CAShapeLayer()
  /// The layers that fill when the pointer is let go now, and in which directions.
  private(set) var ways: [(node: Node, ways: [Int])] = []
  /// A layer that fills its cells in a grid catches at the edges of the cells beside them too, and takes as many as it then covers.
  private var spans: [[(count: Int, size: CGFloat)]] = [[], []], behind: [[(count: Int, size: CGFloat)]] = [[], []], taken: [Int?] = [nil, nil], back = [false, false]
  /// The cells it can take towards the side that is dragged: 1 is right or down, 0 left or up.
  private func cells(_ d: Int, _ g: CGFloat) -> [(count: Int, size: CGFloat)] { g == 1 ? spans[d] : g == 0 ? behind[d] : [] }
  struct Cells { let node: Node, columns: Int?, rows: Int?, back: [Bool]
    var changes: [Edit] { let ahead = (rows: back[1] ? nil : rows, columns: back[0] ? nil : columns), behind = (rows: back[1] ? rows : nil, columns: back[0] ? columns : nil)
      return (ahead.rows == nil && ahead.columns == nil ? [] : [.flow(.span(rows: ahead.rows, columns: ahead.columns))]) + (behind.rows == nil && behind.columns == nil ? [] : [.flow(.reach(rows: behind.rows, columns: behind.columns))]) } }
  var cells: Cells? { taken == [nil, nil] ? nil : layers.first.map { Cells(node: $0.node, columns: taken[0], rows: taken[1], back: back) } }
  init(_ c: Canvas) { canvas = c; marks.actions = ["path": NSNull()]; marks.fillColor = nil; marks.strokeColor = Arranger.tint; marks.lineWidth = 1; c.layer?.addSublayer(marks) }

  /// `f` is the box around the layers, on the page.
  func begin(_ l: [Node], _ f: CGRect, _ g: Engine) {
    clear(); guard canvas.marks.isEmpty, let p = l.first?.parent, p.arranges, l.count <= 50, l.allSatisfy({ $0.parent === p }), Scene.straight(p.toPage) else { return }; let k = p.toPage.a, tall = p.toPage.d
    layers = g.sync { l.map { ($0, g.scene.full($0)) } }; room = l.count == 1 ? g.sync { g.scene.roomBox(l[0]) }?.applying(p.toPage) : nil
    for d in 0...1 { guard let t = layers[0].full[d] else { continue }
      // Several at once: only across the direction they run in, where all of them have the same room.
      if l.count > 1 { guard !p.isGrid, p.p.stack != d + 1, layers.allSatisfy({ abs(($0.full[d] ?? -1) - t) < 0.01 }) else { continue } }
      goal[d] = t * (d == 0 ? k : tall) }
    if l.count == 1, p.isGrid { (spans, behind) = g.sync { ((0...1).map { g.scene.spanRooms(l[0], $0) }, (0...1).map { g.scene.spanRooms(l[0], $0, back: true) }) } }
    if l.count > 1, let z = p.p.size { let q = p.pads; room = CGRect(x: q[0], y: q[1], width: z.width - q[0] - q[2], height: z.height - q[1] - q[3]).applying(p.toPage) } }
  func clear() { spans = [[], []]; behind = [[], []]; taken = [nil, nil]; back = [false, false]; layers = []; goal = [nil, nil]; ways = []; room = nil; if marks.path != nil { marks.path = nil } }

  /// The box with the sides that are near all the room there is set to just that. `bare` is what the pointer alone would make of it, `even` keeps its proportions.
  func fit(_ r: CGRect, _ bare: CGRect, from f: CGRect, _ g: CGPoint, middle: Bool, even: Bool, reach: CGFloat) -> CGRect {
    func near(_ d: Int) -> CGFloat? {
      if !middle, !even, let up = layers.first?.node.parent?.toPage, let s = cells(d, d == 0 ? g.x : g.y).map({ $0.size * (d == 0 ? up.a : up.d) }).min(by: { abs($0 - (d == 0 ? bare.width : bare.height)) < abs($1 - (d == 0 ? bare.width : bare.height)) }) { return abs((d == 0 ? bare.width : bare.height) - s) <= reach ? s : nil }
      guard (d == 0 ? g.x : g.y) != 0.5, let t = goal[d] else { return nil }; return abs((d == 0 ? bare.width : bare.height) - t) <= reach ? t : nil }
    func along(_ lo: CGFloat, _ hi: CGFloat, _ g: CGFloat, _ v: CGFloat) -> CGFloat { middle || g == 0.5 ? (lo + hi - v) / 2 : g == 0 ? hi - v : lo }
    let w = near(0), h = near(1); var o = r
    if even { guard f.width > 0, f.height > 0, let k = w.map({ $0 / f.width }) ?? h.map({ $0 / f.height }) else { return r }; o.size = CGSize(width: f.width * k, height: f.height * k); o.origin = CGPoint(x: along(f.minX, f.maxX, g.x, o.width), y: along(f.minY, f.maxY, g.y, o.height)); return o }
    if let w { o.size.width = w; o.origin.x = along(f.minX, f.maxX, g.x, w) }; if let h { o.size.height = h; o.origin.y = along(f.minY, f.maxY, g.y, h) }; return o }
  /// Looks which layers fill now that the box went from `f` to `r`, and shows the edges they reach. True when that is not what it was.
  func look(_ r: CGRect?, from f: CGRect, _ g: CGPoint, even: Bool) -> Bool {
    let was = ways.map(\.ways), had = taken; ways = []; taken = [nil, nil]; back = [g.x == 0, g.y == 0]
    if let r, let p = layers.first?.node.parent { let k = p.toPage
      for (n, full) in layers { guard let z = n.p.size, f.width > 0, f.height > 0 else { continue }; let now = (first[ObjectIdentifier(n)] ?? z); var l: [Int] = []
        for d in 0...1 where (d == 0 ? g.x : g.y) != 0.5 && (goal[d] != nil || !cells(d, d == 0 ? g.x : g.y).isEmpty) { let v = d == 0 ? now.width * r.width / f.width : now.height * r.height / f.height
          if !even, let s = cells(d, d == 0 ? g.x : g.y).first(where: { abs(v - $0.size) < 0.01 / (d == 0 ? k.a : k.d) }) { l.append(d); taken[d] = s.count; continue }
          guard let t = full[d] else { continue }; if abs(v - t) < 0.01 / (d == 0 ? k.a : k.d) { l.append(d) } }
        // Both sides can't follow the frame when one follows the other.
        if even, l.count > 1 { l = [l[0]] }; if !l.isEmpty { ways.append((n, l)) } } }
    show(Set(ways.flatMap(\.ways))); return was != ways.map(\.ways) || had != taken }
  /// The sizes the layers had when the drag began. While it goes on they have others.
  private var first: [ObjectIdentifier: CGSize] = [:]
  func remember(_ l: [Node]) { first = Dictionary(l.map { (ObjectIdentifier($0), $0.p.size ?? .zero) }) { a, _ in a } }
  private func show(_ ways: Set<Int>) {
    guard var r = room, !ways.isEmpty else { if marks.path != nil { marks.path = nil }; return }; if let up = layers.first?.node.parent?.toPage { for d in 0...1 { if let c = taken[d], let s = cells(d, back[d] ? 0 : 1).first(where: { $0.count == c }) { if d == 0 { let w = s.size * up.a; if back[0] { r.origin.x = r.maxX - w }; r.size.width = w } else { let h = s.size * up.d; if back[1] { r.origin.y = r.maxY - h }; r.size.height = h } } } }; let q = canvas.screen(r), p = CGMutablePath(); func at(_ v: CGFloat) -> CGFloat { v.rounded() + 0.5 }
    if ways.contains(0) { for x in [q.minX, q.maxX] { p.move(to: CGPoint(x: at(x), y: q.minY)); p.addLine(to: CGPoint(x: at(x), y: q.maxY)) } }
    if ways.contains(1) { for y in [q.minY, q.maxY] { p.move(to: CGPoint(x: q.minX, y: at(y))); p.addLine(to: CGPoint(x: q.maxX, y: at(y))) } }; marks.path = p }
  /// What the label under the box says after the number: the word the panel has there too.
  func word(_ d: Int) -> String { layers.count == 1 && ways.first?.ways.contains(d) == true ? " Fill" : "" }
  /// For the test driver.
  var text: String { ways.isEmpty ? "nothing fills" : ways.map { "'\($0.node.p.name ?? "")' fills \($0.ways.map { $0 == 0 ? "width" : "height" }.joined(separator: " and "))" }.joined(separator: ", ") + (cells.map { " of \($0.columns.map { "\($0) columns" } ?? "")\($0.rows.map { " \($0) rows" } ?? "")\($0.columns != nil && $0.back[0] || $0.rows != nil && $0.back[1] ? " back" : "")" } ?? "") }
}

extension Arranger {
  /// The box of a resize, caught at the room there is. True as well when only what fills has changed.
  func roomy(_ r: CGRect, _ bare: CGRect, from f: CGRect, _ g: CGPoint, _ keys: NSEvent.ModifierFlags) -> (CGRect, Bool) {
    guard !scaling, !keys.contains(.control), !keys.contains(.command) else { return (r, full.look(nil, from: f, g, even: false)) }
    let even = keys.contains(.shift) || one.map { $0.proportions != nil && $0.p.type != "TEXT" } == true, middle = keys.contains(.option)
    let q = full.fit(r, middle ? fromMiddle(bare, f) : bare, from: f, g, middle: middle, even: even, reach: 6 / canvas.zoom); return (q, full.look(q, from: f, g, even: even)) }
}
extension Editor {
  /// A change of size, after which these layers fill the frames around them.
  func filling(_ l: [(node: Node, ways: [Int])], _ cells: FillSnap.Cells? = nil, _ f: @escaping (Engine) throws -> Step) -> (Engine) throws -> Step {
    guard !l.isEmpty else { return f }; return { g in try g.scene.recorded { _ = try f(g); _ = try g.scene.change(l.map { x in (x.node, x.ways.map { .flow(.size($0, .fill)) } + (cells?.changes ?? [])) }) } } }
}
