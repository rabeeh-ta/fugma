import AppKit
import FigCodec

/// Handles inside a shape: rounding its corners, and how many points a star or polygon has and how sharp they are.
/// They show while the pointer is over the shape.
/// https://help.figma.com/hc/en-us/articles/360050986854 and https://help.figma.com/hc/en-us/articles/360040450133
extension Editor {
  static let corners = ["Top left corner radius", "Top right corner radius", "Bottom right corner radius", "Bottom left corner radius"]
  /// Shows a number in the panel while it is dragged on the canvas.
  func follow(_ help: String, _ v: Double?) {
    func look(_ x: NSView) { if let f = x as? Field, f.toolTip == help { if let v { f.value = Field.text(v) } else { f.isMixed = true } } else { x.subviews.forEach(look) } }; if help == "Corner radius", let f = fields["Radius"] { look(f) } else { groups.forEach(look); look(extra) } }
  /// Whether the pointer is over a layer that is large enough on screen to hold handles.
  func reached(_ n: Node, _ p: CGPoint) -> Bool {
    guard points == nil, let z = n.p.size, min(z.width, z.height) * canvas.zoom >= 50 else { return false }; let e = 4 / canvas.zoom; return CGRect(origin: .zero, size: z).insetBy(dx: -e, dy: -e).contains(p.applying(n.toPage.inverted())) }

  func shapeKnobs(_ k: Knobs, _ n: Node) {
    guard let g = engine, !n.isLocked, let z = n.p.size else { return }; let star = ["STAR", "REGULAR_POLYGON"].contains(n.p.type ?? ""), inner = n.p.type == "STAR"
    guard star ? g.scene.hindrance(n) == nil : n.insideInstance ? g.scene.canTake([n]) : true, !g.sync({ g.scene.pulls(n) }).isEmpty else { return }
    let pull = StarPull(z); func rest() -> CGFloat { 17 / canvas.zoom }; func now() -> (pulls: [CornerPull], q: (count: Int, inner: CGFloat)?) { g.sync { (g.scene.pulls(n), g.scene.points(n)) } }
    func radius(_ i: Int) -> CGFloat { star ? g.sync { g.scene.look(n).radius } : (n.p.radii ?? [0, 0, 0, 0])[i] }
    func said(_ v: CGFloat) -> String { Field.text(Double(v)) }
    k.inside = { [unowned self] in reached(n, $0) }
    k.dots = { let s = now(); var l = s.pulls.enumerated().map { i, c in Knobs.Dot(at: c.place(radius(i), rest: rest()).applying(n.toPage), shape: .side, help: "Radius \(said(radius(i)))") }
      if star, let q = s.q { l.append(.init(at: pull.count(q.count, inset: rest()).applying(n.toPage), shape: .side, help: "Count \(q.count)")); if inner { l.append(.init(at: pull.ratio(q.count, q.inner).applying(n.toPage), shape: .side, help: "Ratio \(said(q.inner * 100))%")) } }
      return l }
    // What the drag began with. Corners that are as round as can be have their handles in one place: then the way the pointer goes says which one is meant.
    var first = now(), start: [CGFloat] = [], from: CGPoint?, held: Int?
    k.cancel = { [unowned self] in endTrial(); fill(n) }
    k.drag = { [unowned self] d, at, keys, done in
      let p = at.applying(n.toPage.inverted()); if keys.contains(.function) { first = now(); start = first.pulls.indices.map(radius); from = p; held = nil; return }; guard let from else { return }; let c = first.pulls
      if d >= c.count {
        guard let q = first.q else { return }; let e: Edit
        if d == c.count { let v = pull.count(at: p); e = .shape(.count(v)); follow("Number of points", Double(v)) } else { let v = pull.ratio(at: p, q.count); e = .shape(.inner(v)); follow("How far out the inner points lie", Double(v * 100)) }
        if done { apply(n, e) } else { tryOut(n, [e]) }; return }
      let places = c.indices.map { c[$0].place(start[$0], rest: rest()) }
      if held == nil { let near = c.indices.filter { hypot(places[$0].x - places[d].x, places[$0].y - places[d].y) * canvas.zoom < 4 }, m = CGPoint(x: p.x - from.x, y: p.y - from.y); held = near.min { c[$0].way.x * m.x + c[$0].way.y * m.y < c[$1].way.x * m.x + c[$1].way.y * m.y } ?? d; k.took(held!) }
      let i = held!, to = CGPoint(x: places[i].x + p.x - from.x, y: places[i].y + p.y - from.y), v = c[i].radius(at: to, from: start[i], rest: rest())
      // Inside a copy one corner can't differ from the others.
      let alone = keys.contains(.option) && !star && !n.insideInstance, e: Edit = alone ? .look(.corners((0..<4).map { $0 == i ? v : start[$0] })) : .radius(v)
      if alone { follow(Self.corners[i], Double(v)); follow("Corner radius", nil) } else { follow("Corner radius", Double(v)); Self.corners.forEach { follow($0, Double(v)) } }
      if done { apply(n, e) } else { tryOut(n, [e]) } } }
}
