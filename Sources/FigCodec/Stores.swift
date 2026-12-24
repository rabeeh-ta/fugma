import Foundation
import CoreGraphics

/// Outlines, pictures and blurs that every painter of a file shares. Safe to use from any thread.
final class Stores: @unchecked Sendable {
  let slabs = Slabs()
  let images = NSCache<NSString, CGImage>(), softs = NSCache<NSString, Painter.Soft>(), leans = NSCache<NSString, Painter.Lean>()
  private let lock = os_unfair_lock_t.allocate(capacity: 1), state = NSCondition()
  private var paths: [Int: CGPath] = [:], letters: [Int: Painter.Strokes] = [:], glasses: [UInt64: Painter.Glass] = [:], woven: [UInt64: Painter.Woven] = [:], making = Set<NSString>()
  init() { lock.initialize(to: os_unfair_lock()); images.totalCostLimit = Backed.on ? 320 << 20 : 96 << 20; softs.totalCostLimit = 48 << 20; leans.totalCostLimit = 24 << 20 }
  deinit { lock.deallocate() }
  @inline(__always) private func locked<T>(_ f: () -> T) -> T { os_unfair_lock_lock(lock); defer { os_unfair_lock_unlock(lock) }; return f() }

  func path(_ i: Int) -> CGPath? { locked { paths[i] } }
  func strokes(_ i: Int) -> Painter.Strokes? { locked { letters[i] } }
  func keep(_ s: Painter.Strokes, _ i: Int) { locked { letters[i] = s } }
  func keep(_ p: CGPath, _ i: Int) { locked { paths[i] = p } }
  func side(_ image: String) -> Int? { locked { sides[image] } }
  func keep(_ side: Int, _ image: String) { locked { sides[image] = side } }; private var sides: [String: Int] = [:]
  /// What is held now, so that a long job can put it back and leave nothing behind.
  var allPaths: [Int: CGPath] { get { locked { paths } } set { locked { paths = newValue; trims += 1 } } }
  func note(_ g: Painter.Glass, _ id: UInt64) { locked { glasses[id] = g } }
  /// Layers that blur what is behind them. Those that are gone are forgotten.
  func glass() -> [(node: Node, reach: CGFloat)] {
    let all = locked { glasses }, live = all.compactMap { g in g.value.node.map { (node: $0, reach: g.value.reach) } }
    if live.count != all.count { let dead = all.filter { $0.value.node == nil }.map(\.key); locked { for k in dead { if glasses[k]?.node == nil { glasses[k] = nil } } } }
    return live
  }
  func note(_ w: Painter.Woven, _ id: UInt64) { locked { woven[id] = w } }
  /// Layers filled with copies of another one.
  func wovens() -> [Painter.Woven] { let all = locked { woven }; for (k, w) in all where w.node == nil { locked { if woven[k]?.node == nil { woven[k] = nil } } }; return all.values.filter { $0.node != nil } }
  /// Goes up when everything is let go of, so that painters let go of theirs too.
  var era: Int { locked { trims } }; private var trims = 0
  func trim() { locked { trims += 1; sides = [:]; paths = [:]; letters = [:]; glasses = [:]; woven = [:] }; slabs.trim(); leans.removeAllObjects(); softs.removeAllObjects(); images.removeAllObjects() }

  /// Gives back what can be made again, while the page stays in use. What is known about blurs and patterns stays: without it a change behind one wouldn't show.
  func ease() { locked { trims += 1; paths = [:]; letters = [:] }; slabs.trim(); leans.removeAllObjects(); softs.removeAllObjects(); images.removeAllObjects() }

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
/// Enough about a layer to pass it over without looking at it. A large page has thousands that lie outside a square, and every square asks.
struct Whereabouts {
  let at: Int, box: CGRect, side: CGFloat, area: CGFloat, shown: Bool, sure: Bool
  static func all(_ l: [Node], _ order: [Node]) -> [Whereabouts]? {
    if l.contains(where: { $0.p.mask == true && $0.p.visible != false }) { return nil }
    var place: [ObjectIdentifier: Int] = [:]; let same = zip(l, order).allSatisfy { $0 === $1 }; if !same { for (i, n) in l.enumerated() { place[ObjectIdentifier(n)] = i } }
    return order.enumerated().map { i, n in let p = n.p, t = p.transform ?? .identity, s = p.size ?? .zero
      // The extent is only known for certain when nothing inside can stick out, or there is nothing inside.
      return Whereabouts(at: same ? i : place[ObjectIdentifier(n)]!, box: n.extent.applying(t), side: max(s.width, s.height), area: t.a * t.d - t.b * t.c, shown: p.visible != false && (p.opacity ?? 1) > 0 && p.type != "VARIABLE" && p.type != "VARIABLE_SET", sure: !n.hasChildren || n.clips) }
  }
  /// The same questions `draw` begins with. `seen` is what can be painted, in the coordinates `box` is in, and `m` the area of a unit square on the canvas.
  @inline(__always) func misses(_ seen: CGRect, _ m: CGFloat) -> Bool { !shown || side * sqrt(abs(m * area)) < 0.75 || sure && !seen.intersects(box) }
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
    // A layer that was only moved, as scrolling does, keeps its stamp and with it its finished shadows; the copy still has to be a new one.
    if let c = copy, c.stamp == stamp, c.p.transform == p.transform { return c }
    let c = Node(copyOf: self); copy = c; made(self); return c
  }
  /// A check: moving a layer the way scrolling does shows in the next copy, and the old copy stays as it was.
  public static func copiesFollowMoves() -> Bool {
    let top = Node(Props(PropsData()), 0), kid = Node(Props(PropsData()), 1); kid.p.transform = .identity; top.children = [kid]
    let a = top.copyForDrawing { _ in }; top.open(a) { _ in }
    kid.p.transform = CGAffineTransform(translationX: 0, y: -50); top.dirty()
    let b = top.copyForDrawing { _ in }; top.open(b) { _ in }
    return a !== b && a.children[0].p.transform?.ty == 0 && b.children[0].p.transform?.ty == -50 }
  /// Fills in the contents of the copy `c` of this layer. Only while holding the document, with this layer loaded and unchanged since the copy was made.
  func open(_ c: Node, _ made: (Node) -> Void) {
    var todo = [(self, c)], left = 300     // what lies further inside is taken along if it exists, so the document is asked for less often
    while let (n, c) = todo.popLast() {
      if c.opened { continue }
      let l = n.children.map { $0.copyForDrawing(made) }; left -= l.count; c.fill(l, n.extent)
      if left > 0 { for (a, b) in zip(n.children, l) where a.loaded && a.hasChildren && (!a.needsSettling || a.settled) { todo.append((a, b)) } }
    }
  }
  /// Loads the contents, and for a layer whose shadow or blur is made from them also what is further inside.
  func prepare(_ pause: () -> Bool) -> Bool { needsSettling ? settle(pause) : load(pause: pause) }
  var needsSettling: Bool { (p.effects ?? []).contains { $0.visible && ($0.type == 1 || $0.type == 2) } }
  /// Whether `settle` has nothing left to load.
  var settled: Bool { loaded && (clips || children.allSatisfy { $0.p.visible == false || !$0.hasChildren || $0.clips || $0.settled }) }
  /// Loads whatever can stick out of this layer, so that its extent is exact.
  func settle(_ pause: () -> Bool) -> Bool {
    guard load(pause: pause) else { return false }
    if clips { return true }
    for k in children where k.p.visible != false && k.hasChildren && !k.clips { if !k.settle(pause) { return false } }
    return true
  }
}

/// Pixels of decoded pictures, held in files that have no name and go away by themselves. The Mac writes them out and forgets them when memory is short,
/// and reads them back when they are drawn again, which is many times faster than decoding.
enum Backed {
  /// Not when the disk is nearly full.
  static let on: Bool = { ((try? FileManager.default.temporaryDirectory.resourceValues(forKeys: [.volumeAvailableCapacityKey]))?.volumeAvailableCapacity ?? 0) > 3 << 30 }()
  static let least = 256 << 10
  static func copy(_ i: CGImage, _ space: CGColorSpace) -> CGImage? {
    let row = (i.width * 4 + 63) / 64 * 64, n = row * i.height; guard on, n >= least else { return nil }
    var name = Array((NSTemporaryDirectory() + "tern-XXXXXXXX").utf8CString); let f = mkstemp(&name); guard f >= 0 else { return nil }; unlink(name); defer { close(f) }
    // Space is claimed now: a full disk must be noticed here, not while drawing.
    var claim = fstore_t(fst_flags: UInt32(F_ALLOCATEALL), fst_posmode: F_PEOFPOSMODE, fst_offset: 0, fst_length: off_t(n), fst_bytesalloc: 0)
    guard fcntl(f, F_PREALLOCATE, &claim) != -1, ftruncate(f, off_t(n)) == 0, let p = mmap(nil, n, PROT_READ | PROT_WRITE, MAP_SHARED, f, 0), p != MAP_FAILED else { return nil }
    let solid = [CGImageAlphaInfo.none, .noneSkipFirst, .noneSkipLast].contains(i.alphaInfo), info = CGBitmapInfo.byteOrder32Little.rawValue | (solid ? CGImageAlphaInfo.noneSkipFirst : .premultipliedFirst).rawValue
    guard let c = CGContext(data: p, width: i.width, height: i.height, bitsPerComponent: 8, bytesPerRow: row, space: space, bitmapInfo: info) else { munmap(p, n); return nil }
    c.setBlendMode(.copy); c.interpolationQuality = .none; c.draw(i, in: CGRect(x: 0, y: 0, width: i.width, height: i.height)); c.flush()
    guard let d = CGDataProvider(dataInfo: nil, data: p, size: n, releaseData: { _, p, n in munmap(UnsafeMutableRawPointer(mutating: p), n) }) else { munmap(p, n); return nil }
    return CGImage(width: i.width, height: i.height, bitsPerComponent: 8, bitsPerPixel: 32, bytesPerRow: row, space: space, bitmapInfo: CGBitmapInfo(rawValue: info), provider: d, decode: nil, shouldInterpolate: true, intent: .defaultIntent)
  }
}
