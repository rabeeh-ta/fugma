import Foundation
import CoreGraphics

/// Gives back what a page left alone doesn't need: the contents of layers away from the view, which are built again when somebody looks,
/// and what drawing kept of layers that have changed since. Nothing looks different afterwards, so nothing is drawn again.
/// Works in short turns, on the thread that changes layers, with the document.
public final class Folding {
  /// So many layers stay, the nearest to the view first. Zooming in or going back a little finds them there.
  public static let near = 20_000
  private let scene: Scene, page: Node, view: CGRect, whole: Set<ObjectIdentifier>
  /// Layers that have to stay the same objects: whatever is around them stays too.
  private var ties = Set<ObjectIdentifier>(), todo: [Node] = [], old: [[Node]] = [], room: Int, begun = false
  /// How many layers let go of their contents so far.
  public private(set) var folded = 0

  /// `view` is what is on screen, or nil when the page isn't shown. Nothing inside `whole` is touched, and `keep` stay the same objects.
  public init(_ s: Scene, _ g: Painter, _ p: Node, view v: CGRect?, room: Int = Folding.near, whole w: [Node] = [], keep: [Node] = []) {
    scene = s; page = p; self.room = v == nil ? 0 : room; view = v ?? .null; whole = Set(w.map(ObjectIdentifier.init))
    for n in w + keep { tie(n) }; for n in g.watched { tie(n) }
    for x in s.steps.allObjects { x.props.values.forEach { tie($0.node) }; for l in x.lists.values { tie(l.node); l.children.forEach(tie); l.node.ready?.forEach(tie) }; x.hosts.values.forEach(tie); x.picks.before?.forEach(tie); x.picks.after?.forEach(tie); x.kept.forEach(tie) } }
  private func tie(_ n: Node) { var k = n.parent; while let q = k, ties.insert(ObjectIdentifier(q)).inserted { k = q.parent } }

  /// Goes on until `end`. True when there is more to do.
  public func step(until end: Date) -> Bool {
    guard scene.waiting.isEmpty else { return false }     // copies that still have to follow a change
    if !begun { begun = true; todo = far(first: page.ready ?? []) }
    var n = 0
    while let k = todo.popLast() { visit(k); n += 1; if n % 8 == 0, Date() > end { return true } }
    if !old.isEmpty { Leftovers.drop(old); old = [] }
    if scene.cache.count > 10_000 { scene.trim() }; return false }

  /// Sorted so that the nearest come last, which is where they are taken from.
  private func far(first l: [Node]) -> [Node] {
    if view.isNull { return l }
    return l.map { k -> (Node, CGFloat) in let b = k.extent.applying(k.toPage); return (k, b.intersects(view) ? 0 : hypot(max(b.minX - view.maxX, view.minX - b.maxX, 0), max(b.minY - view.maxY, view.minY - b.maxY, 0))) }.sorted { $0.1 > $1.1 }.map(\.0) }
  private func visit(_ k: Node) {
    guard k.loaded, k.hasChildren, !whole.contains(ObjectIdentifier(k)) else { return }
    let c = count(k); if c <= room { room -= c; refreshed(k); return }
    let isCopy = k.p.type == "INSTANCE", tied = ties.contains(ObjectIdentifier(k))
    // A section or a frame in view that is too large to stay as it is keeps the part that is near.
    if k.p.type == "SECTION" || !isCopy && !k.insideInstance && (tied || room > 0 && k.extent.applying(k.toPage).intersects(view)) { todo += far(first: k.ready ?? []); return }
    if tied || k.insideInstance || isCopy && scene.component(of: k) == nil { return }
    fold(k) }

  private func count(_ h: Node) -> Int { var c = 0, l = [h]; while let k = l.popLast() { c += 1; if c > room { return c }; if k.loaded, k.hasChildren { l += k.children } }; return c }
  /// What was last drawn of a layer goes when the layer is another one by now.
  private func refreshed(_ h: Node) { var l = [h]; while let k = l.popLast() { if let c = k.copy, c.stamp != k.stamp { k.copy = nil }; if k.loaded, k.hasChildren { l += k.children } }; if h.copy == nil { above(h) } }
  /// The layers around it hold what was drawn of their contents as well.
  private func above(_ h: Node) { var n = h.parent; while let k = n, k.copy != nil { k.copy = nil; n = k.parent } }
  private func fold(_ h: Node) {
    let i = h.index, s = scene, n = h.children.count; guard n > 0 else { return }; var made: Node?
    old.append(h.fold((n, { [unowned s] k in if made == nil { made = try s.layer(i) }; guard let l = made?.loader, k < l.count else { throw FigError.truncated }; return try l.make(k) }))); above(h); folded += 1
    if old.count > 200 { Leftovers.drop(old); old = [] } }
}
extension Painter {
  /// Layers whose look depends on others: they blur what is behind them or repeat another layer. A change there has to reach them.
  var watched: [Node] { stores.glass().map(\.node) + stores.wovens().compactMap(\.node) }
}
/// For tests: a frame in a component whose contents a copy can replace.
extension Node { public var isOpening: Bool { p.refs?.contains { $0.field == "SLOT_CONTENT_ID" } == true } }
