import Foundation
import CoreGraphics

/// Outlines, pictures and blurs that every painter of a file shares. Safe to use from any thread.
final class Stores: @unchecked Sendable {
  let images = NSCache<NSString, CGImage>(), softs = NSCache<NSString, Painter.Soft>(), leans = NSCache<NSString, Painter.Lean>()
  private let lock = os_unfair_lock_t.allocate(capacity: 1), state = NSCondition()
  private var paths: [Int: CGPath] = [:], letters: [Int: Painter.Strokes] = [:], glasses: [UInt64: Painter.Glass] = [:], making = Set<NSString>()
  init() { lock.initialize(to: os_unfair_lock()); images.totalCostLimit = 96 << 20; softs.totalCostLimit = 48 << 20; leans.totalCostLimit = 24 << 20 }
  deinit { lock.deallocate() }
  @inline(__always) private func locked<T>(_ f: () -> T) -> T { os_unfair_lock_lock(lock); defer { os_unfair_lock_unlock(lock) }; return f() }

  func path(_ i: Int) -> CGPath? { locked { paths[i] } }
  func strokes(_ i: Int) -> Painter.Strokes? { locked { letters[i] } }
  func keep(_ s: Painter.Strokes, _ i: Int) { locked { letters[i] = s } }
  func keep(_ p: CGPath, _ i: Int) { locked { paths[i] = p } }
  /// What is held now, so that a long job can put it back and leave nothing behind.
  var allPaths: [Int: CGPath] { get { locked { paths } } set { locked { paths = newValue } } }
  func note(_ g: Painter.Glass, _ id: UInt64) { locked { glasses[id] = g } }
  /// Layers that blur what is behind them. Those that are gone are forgotten.
  func glass() -> [(node: Node, reach: CGFloat)] {
    let all = locked { glasses }, live = all.compactMap { g in g.value.node.map { (node: $0, reach: g.value.reach) } }
    if live.count != all.count { let dead = all.filter { $0.value.node == nil }.map(\.key); locked { for k in dead { if glasses[k]?.node == nil { glasses[k] = nil } } } }
    return live
  }
  func trim() { locked { paths = [:]; letters = [:]; glasses = [:] }; leans.removeAllObjects(); softs.removeAllObjects(); images.removeAllObjects() }

  /// Several squares often need the same blurred picture at once. The first to ask makes it; the others wait for it.
  /// Returns false when somebody else has just finished it, so it is worth looking again.
  func claim(_ k: NSString) -> Bool {
    state.lock(); defer { state.unlock() }
    if making.insert(k).inserted { return true }
    while making.contains(k) { state.wait() }; return false
  }
  func release(_ k: NSString) { state.lock(); making.remove(k); state.broadcast(); state.unlock() }
}

/// Numbers for layers, so that a layer and its copy for drawing are known to be the same.
enum Serial {
  private static let lock = { let l = os_unfair_lock_t.allocate(capacity: 1); l.initialize(to: os_unfair_lock()); return l }()
  nonisolated(unsafe) private static var last: UInt64 = 0
  static func next() -> UInt64 { os_unfair_lock_lock(lock); defer { os_unfair_lock_unlock(lock) }; last += 1; return last }
}
/// Guards the contents of copies. A few locks shared by all of them.
enum Latch {
  private static let all = { let l = os_unfair_lock_t.allocate(capacity: 64); l.initialize(repeating: os_unfair_lock(), count: 64); return l }()
  @inline(__always) static func with<T>(_ id: UInt64, _ f: () -> T) -> T { let l = all + Int(id & 63); os_unfair_lock_lock(l); defer { os_unfair_lock_unlock(l) }; return f() }
}

/// Read-only copies of layers. Squares are drawn from these on several threads while the document itself stays free to change.
/// A copy shares the layer's values, which are copied on write. It is made while holding the document, is never changed afterwards except that its contents
/// are filled in once, and is used for as long as the layer's stamp stays the same.
extension Node {
  /// Only while holding the document.
  func copyForDrawing(_ made: (Node) -> Void) -> Node {
    if let c = copy, c.stamp == stamp { return c }
    let c = Node(copyOf: self); copy = c; made(self); return c
  }
  /// Fills in the contents of the copy `c` of this layer. Only while holding the document, with this layer loaded and unchanged since the copy was made.
  func open(_ c: Node, _ made: (Node) -> Void) {
    var todo = [(self, c)], left = 300     // what lies further inside is taken along if it exists, so the document is asked for less often
    while let (n, c) = todo.popLast() {
      if c.opened { continue }
      let l = n.children.map { $0.copyForDrawing(made) }; left -= l.count; c.fill(l, n.extent)
      if left > 0 { for (a, b) in zip(n.children, l) where a.loaded && a.hasChildren { todo.append((a, b)) } }
    }
  }
  /// Loads the contents, and for a layer whose shadow or blur is made from them also what is further inside.
  func prepare(_ pause: () -> Bool) -> Bool { (p.effects ?? []).contains { $0.visible && ($0.type == 1 || $0.type == 2) } ? settle(pause) : load(pause: pause) }
  /// Loads whatever can stick out of this layer, so that its extent is exact.
  func settle(_ pause: () -> Bool) -> Bool {
    guard load(pause: pause) else { return false }
    if clips { return true }
    for k in children where k.p.visible != false && k.hasChildren && !k.clips { if !k.settle(pause) { return false } }
    return true
  }
}
