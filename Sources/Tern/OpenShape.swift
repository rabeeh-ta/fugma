import AppKit
import FigCodec
import simd

/// One of the shapes whose points are open: the layer, its points as they are being changed, where it lies, and what of it is chosen.
final class OpenShape {
  /// None before the first line of a new shape is drawn.
  var node: Node?, toPage = CGAffineTransform.identity, toOwn = CGAffineTransform.identity
  var shape = Shape() { didSet { regions = nil; way = nil } }
  /// The points in the file, and those at the start of a drag.
  var saved = Network(), base = Shape(), before = Set<Int>()
  var chosen = Set<Int>() { didSet { if chosen != oldValue { picks = [] } } }
  /// Handles that were pressed. Several of them, chosen with Shift, move alike.
  var picks: [PointEditor.Handle] = []
  /// Points whose handles were moved apart. They no longer mirror each other.
  var free = Set<Int>()
  /// Pieces and points a drag changes. Everything else is drawn once and stays.
  var live: (pieces: [Int], points: [Int])?
  /// The layer as it was before it showed something that is only tried, and the outline that was worked out for that.
  var put: Snapshot?, ready: (shape: Shape, made: Settled)?
  /// What Escape goes back to in the middle of a drag.
  var pressed: (shape: Shape, chosen: Set<Int>, picks: [PointEditor.Handle])?
  /// The closed parts of it, once the Paint tool asked for them.
  var regions: [Region]?
  /// The way of its line for the Variable width tool, and the width points that are chosen.
  var way: WidthWay?, stops = Set<Int>()
  init(_ n: Node?) { node = n }
  /// Whether its points differ from those in the file.
  var changed: Bool { shape.net != saved }
}

/// The rows in the panel for the chosen points.
struct PointRows { let key: String, x: Field, y: Field, round: Field, way: Segmented }

/// Several shapes can be open at once: https://help.figma.com/hc/en-us/articles/360039957634
/// The tools work on the one under the pointer. What is done to chosen points is done to those of all of them.
extension PointEditor {
  var part: OpenShape { parts[active] }
  var nodes: [Node] { parts.compactMap(\.node) }
  /// Whether all of it is still what the page shows. The same file in another tab may have changed it, and then the layers here are others.
  var isHere: Bool { guard let page = canvas.page, let g = editor.engine else { return false }; return g.sync { (nodes + (home === page ? [] : [home])).allSatisfy { n in var k = n; while k !== page { guard let p = k.parent, p.children.contains(where: { $0 === k }) else { return false }; k = p }; return true } } }
  var node: Node? { get { part.node } set { part.node = newValue } }
  var shape: Shape { get { part.shape } _modify { yield &part.shape } }
  var base: Shape { get { part.base } _modify { yield &part.base } }
  var chosen: Set<Int> { get { part.chosen } _modify { yield &part.chosen } }
  var before: Set<Int> { get { part.before } set { part.before = newValue } }
  var picks: [Handle] { get { part.picks } _modify { yield &part.picks } }
  var free: Set<Int> { get { part.free } _modify { yield &part.free } }
  var live: (pieces: [Int], points: [Int])? { get { part.live } set { part.live = newValue } }
  var toPage: CGAffineTransform { part.toPage }
  var toOwn: CGAffineTransform { part.toOwn }

  /// Does something with each open shape, as if it were the only one.
  func each(_ f: () throws -> Void) rethrows { let was = active; defer { active = min(was, parts.count - 1) }; for i in parts.indices { active = i; try f() } }
  var chosenCount: Int { parts.reduce(0) { $0 + $1.chosen.count } }
  var pickCount: Int { parts.reduce(0) { $0 + $1.picks.count } }
  /// Chooses these points of the shape that is worked on, and none of the others.
  func only(_ l: Set<Int>) { for (i, p) in parts.enumerated() { p.chosen = i == active ? l : [] } }
  func chooseNone() { for p in parts { p.chosen = [] } }
  /// The chosen points of all shapes, on the page.
  var chosenSpots: [CGPoint] { var o: [CGPoint] = []; each { for i in chosen where shape.net.points.indices.contains(i) { o.append(page(shape.net.points[i].at)) } }; return o }

  /// Goes on with the shape whose handle, point or line is nearest to a place. Between shapes it is the one that was pressed last.
  func aimPart(at p: CGPoint) {
    guard parts.count > 1, grab == nil, from == nil else { return }; var best = min(latest, parts.count - 1), least = CGFloat.infinity; let q = inView(p)
    for i in parts.indices.reversed() { active = i; var d = CGFloat.infinity
      if handle(at: p) != nil { d = -20 } else if let k = point(at: p) { let c = spot(shape.net.points[k].at); d = hypot(c.x - q.x, c.y - q.y) } else if let s = shape.net.nearest(own(p), within: 6 * unit) { d = 8 + CGFloat(s.away / unit) }
      if d < least - 0.01 { least = d; best = i } }
    active = best }

  /// What the head of the panel says while nothing is chosen.
  var title: String { parts.count > 1 ? "\(parts.count) vectors" : "Vector" }

  // MARK: Adding and leaving out

  /// Opens these layers, keeping what is known of those that are open already.
  func open(_ l: [Node]) {
    let old = parts; parts = l.map { n in old.first { $0.node === n } ?? OpenShape(n) }; if parts.isEmpty { parts = [OpenShape(nil)] }; active = parts.count - 1; latest = active; load(); tell() }
  /// A click with Shift: another shape is opened too, and one that is open is left out again, unless it is the only one.
  func shiftClick(at p: CGPoint) {
    guard let n = neighbor(at: p, wait: true, others: false) else { return }; var l = nodes
    if let i = l.firstIndex(where: { $0 === n }) { guard l.count > 1 else { return }; l.remove(at: i) } else { if let o = editor.closed(n) { editor.say(o); return }; l.append(n) }
    finish(); busy = true; open(l); editor.pick(l); busy = false; retarget() }
}

extension Editor {
  /// Why the points of a layer can't be shown. nil when they can.
  func closed(_ n: Node) -> Refusal? {
    guard let g = engine, n.parent != nil else { return Refusal("Select a vector layer") }; if n.insideInstance { return Refusal("Shapes in an instance can't be changed yet") }; return g.scene.obstacle(n) ?? (g.scene.isRough(n) ? .rough : nil) }
  /// Whether Return opens the points of everything that is selected.
  /// The layers whose points are edited. With Multi-edit variants those of one variant: the others change along.
  var pointed: [Node] { let l = canvas.lead; return l.isEmpty ? picked : l }
  var pickedHavePoints: Bool { let l = pointed; return !l.isEmpty && l.allSatisfy(hasPoints) }
}
