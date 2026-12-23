import CoreGraphics
import Foundation

/// One screen while a prototype plays: layers of its own, so nothing that happens here reaches the design.
/// Everything except reading `shows` needs the document, see `Engine.sync`.
public final class Stage {
  /// A component copy wherever it is: the outermost copy's record and the way down from it.
  public struct Key: Hashable { let host: Int, path: UInt64 }
  let scene: Scene
  /// A page that holds only this screen, at 0, 0, and whatever is open over it.
  public let page: Node
  public private(set) var screen: Node
  public let index: Int
  var shows: [Key: GUID] = [:]
  private var made: [ObjectIdentifier: (node: Weak, key: Key, again: () throws -> Node)] = [:], read: [ObjectIdentifier: (node: Weak, links: [Link])] = [:]
  private var slid: [ObjectIdentifier: (node: Weak, at: CGPoint)] = [:]
  final class Weak { weak var node: Node?; init(_ n: Node) { node = n } }

  public init(_ s: Scene, screen i: Int, ground: Int) throws {
    scene = s; index = i; page = Node(try s.load(ground), ground); screen = page
    let n = try s.build(i, [], 1, self); var t = n.p.transform ?? .identity; let f = CGRect(origin: .zero, size: n.p.size ?? .zero).applying(t); t.tx -= f.minX; t.ty -= f.minY
    n.p.transform = t; n.p.visible = true; screen = n; page.children = [n]
  }
  public var size: CGSize { screen.pageFrame.size }

  private func key(_ i: Int, _ scopes: [Scene.Scope], _ inner: [Scene.Scope]) -> Key { Key(host: scopes.first?.host ?? i, path: inner.first?.path.bits ?? 0) }
  /// Puts a copy into its state. True when that has another size, so what was worked out for the first one doesn't fit.
  func turn(_ i: Int, _ p: inout Props, _ given: inout Props, _ scopes: [Scene.Scope], _ inner: [Scene.Scope], _ grown: CGFloat, _ s: Scene) throws -> (Bool, [GUID: GUID]?) {
    guard let now = shows[key(i, scopes, inner)], let was = p.swapped ?? p.symbol, now != was, let a = s.byGUID[was], let b = s.byGUID[now] else { return (false, nil) }
    let k = grown * (p.factor ?? 1), x = try s.load(a).size ?? .zero, y = try s.load(b).size ?? .zero; var z = p.size ?? .zero
    if abs(z.width - x.width * k) < 0.5 { z.width = y.width * k }; if abs(z.height - x.height * k) < 0.5 { z.height = y.height * k }
    p.size = z; p.swapped = now; given.size = nil; given.swapped = nil; given.fillGeo = nil; given.strokeGeo = nil
    let t = try pairing(a, b); if let has = p.assigns { var l = has; for (new, old) in t.defs where new != old { l[new] = has[old] }; p.assigns = l }
    return (true, t.names)
  }
  private struct Pair: Hashable { let a: Int, b: Int }
  private var paired: [Pair: (names: [GUID: GUID], defs: [GUID: GUID])] = [:]
  private func pairing(_ a: Int, _ b: Int) throws -> (names: [GUID: GUID], defs: [GUID: GUID]) {
    if let p = paired[Pair(a: a, b: b)] { return p }
    var l: [GUID: GUID] = [:]; let known = try scene.pairs(a, b); for (old, new) in known where old != new { l[new] = old }
    // The rest by name alone, first with first, wherever they are; then texts in the order they come.
    func rest(_ i: Int, _ used: Set<GUID>) throws -> [(key: GUID, name: String, text: Bool)] { var o: [(GUID, String, Bool)] = []; func go(_ i: Int) throws { for k in scene.inside(i) { let g = try scene.key(k); if !used.contains(g) { o.append((g, scene.title(k) + "|" + scene.kind(k), scene.kind(k) == "TEXT")) }; try go(k) } }; try go(i); return o }
    var x = try rest(a, Set(known.keys)), y = try rest(b, Set(known.values))
    for q in y { if let k = x.firstIndex(where: { $0.name == q.name }) { l[q.key] = x.remove(at: k).key } }
    y.removeAll { l[$0.key] != nil || !$0.text }; x.removeAll { !$0.text }; if x.count == y.count { for (o, n) in zip(x, y) { l[n.key] = o.key } }
    let p = (l, scene.alikeDefs(a, b)); paired[Pair(a: a, b: b)] = p; return p }
  /// The id that the copies around a layer know it by.
  private func name(_ n: Node) throws -> GUID {
    let k = try scene.key(n.index); guard let c = n.nearest, let o = own(c), let now = shows[o.key].flatMap({ scene.byGUID[$0] }), let was = try scene.load(c.index).symbol.flatMap({ scene.byGUID[$0] }), was != now else { return k }
    return try pairing(was, now).names[k] ?? k }
  func note(_ n: Node, _ i: Int, _ scopes: [Scene.Scope], _ inner: [Scene.Scope], _ depth: Int, _ loose: Bool, _ s: Scene) {
    if loose { loosened.insert(ObjectIdentifier(n)) } else { loosened.remove(ObjectIdentifier(n)) }
    named[key(i, scopes, inner)] = Weak(n); made[ObjectIdentifier(n)] = (Weak(n), key(i, scopes, inner), { [unowned s, weak self] in try s.build(i, scopes, depth, self) })
  }
  private func own(_ n: Node) -> (key: Key, again: () throws -> Node)? { made[ObjectIdentifier(n)].flatMap { $0.node.node === n ? ($0.key, $0.again) : nil } }
  public func key(_ n: Node) -> Key? { own(n)?.key }

  // MARK: States
  /// The copy that a change of state is about: the nearest one around `n` whose component has this state too.
  public func holder(_ n: Node, _ to: Int) -> Node? {
    guard let set = scene.setOf(to) else { return nil }; var k: Node? = n
    while let c = k { if let i = scene.component(of: c), scene.setOf(i) == set { return c }; k = c.parent }; return nil }
  public func state(_ n: Node) -> Int? { scene.component(of: n) }
  /// Shows another state of a copy. Returns the new layer and what has to be drawn again.
  public func show(_ n: Node, _ to: Int) throws -> (node: Node, area: CGRect)? {
    guard let o = own(n), let up = n.parent, let at = up.children.firstIndex(where: { $0 === n }) else { return nil }
    let old = shows[o.key], first = began[o.key] ?? Began(size: n.p.size ?? .zero, at: n.p.transform ?? .identity); var box = area(n); shows[o.key] = scene.guid(of: to)
    let new: Node; do { new = try o.again() } catch { shows[o.key] = old; throw error }
    // Everything around it goes back to where the design has it, and is then arranged for the new size.
    if let top = first.top?.node { box = box.union(area(top)) }
    for m in first.moved { if let k = m.node.node { k.p.size = m.size; k.p.transform = m.at; k.p.fillGeo = m.fill; k.p.strokeGeo = m.line; k.dirty() } }
    n.p.size = first.size; n.p.transform = first.at; var around: [Node] = [], k = n.parent
    while let q = k, q.p.type != "CANVAS", q.arranges, Solver.agrees(q) { around.append(q); if !q.hugs(0) && !q.hugs(1) { break }; k = q.parent }
    new.p.transform = first.at; new.p.visible = n.p.visible; var l = up.children; l[at] = new; up.children = l
    var now = first; now.moved = []; now.top = nil; let plain = loosened.remove(ObjectIdentifier(new)) == nil
    if !plain { arrange(new) }
    if let top = around.last, let z = new.p.size, abs(z.width - first.size.width) + abs(z.height - first.size.height) > 0.02 {
      let a = scene.layout(top, width: top.hugs(0) && !top.fills(0) ? nil : top.p.size?.width, height: top.hugs(1) && !top.fills(1) ? nil : top.p.size?.height, touched: [new], careful: false)
      if !a.layers.isEmpty { box = box.union(area(top)); now.top = Weak(top) }
      for q in a.layers where q.node !== new { now.moved.append(Moved(q.node)); put(q) }; if let q = a.layers.first(where: { $0.node === new }) { put(q) }
      if let s = top.p.size, abs(s.width - a.size.width) + abs(s.height - a.size.height) > 0.02 { now.moved.append(Moved(top)); size(top, a.size) }; top.dirty() }
    began[o.key] = plain && now.moved.isEmpty ? nil : now
    if n === screen { screen = new }; if made.count > 20_000 { sweep() }
    return (new, box.union(area(new)).union(now.top?.node.map(area) ?? .null))
  }
  /// Where a layer was before the copy next to it changed.
  private struct Moved { let node: Weak, size: CGSize?, at: CGAffineTransform?, fill: [PathRef]?, line: [PathRef]?; init(_ n: Node) { node = Weak(n); size = n.p.size; at = n.p.transform; fill = n.p.fillGeo; line = n.p.strokeGeo } }
  private struct Began { let size: CGSize, at: CGAffineTransform; var moved: [Moved] = [], top: Weak? }
  private var began: [Key: Began] = [:], loosened = Set<ObjectIdentifier>()
  private func size(_ n: Node, _ z: CGSize) { n.p.size = z; if Painter.boxes.contains(n.p.type ?? "") { n.p.fillGeo = nil; n.p.strokeGeo = nil }; n.dirty() }
  private func put(_ q: Solver.Seat) { if let z = q.node.p.size, abs(z.width - q.size.width) + abs(z.height - q.size.height) > 0.02 { size(q.node, q.size) }; q.node.p.transform = q.at; q.node.dirty() }
  /// Puts the contents of a copy in place for what they are in this state.
  private func arrange(_ n: Node) {
    guard n.p.stack == 1 || n.p.stack == 2 || n.hasChildren else { return }; var inside: [Node] = []
    func go(_ k: Node) { for c in k.children where c.p.visible != false && c.p.type != "INSTANCE" && c.arranges && !scene.showsSlot(c) { inside.append(c) }; for c in k.children where c.p.type != "INSTANCE" && c.hasChildren && inside.count < 400 { go(c) } }; go(n)
    let a = scene.layout(n, width: n.hugs(0) && !n.fills(0) ? nil : n.p.size?.width, height: n.hugs(1) && !n.fills(1) ? nil : n.p.size?.height, touched: inside, careful: false)
    for q in a.layers { put(q) }; if let z = n.p.size, a.size.width.isFinite, a.size.height.isFinite, abs(z.width - a.size.width) + abs(z.height - a.size.height) > 0.02 { size(n, a.size) } }
  private func sweep() { made = made.filter { $0.value.node.node != nil }; read = read.filter { $0.value.node.node != nil }; slid = slid.filter { $0.value.node.node != nil } }
  /// Everything a layer paints, on the page, cut to the frames around it.
  public func area(_ n: Node) -> CGRect {
    var r = n.extent.applying(n.toPage), k = n.parent
    while let c = k { if c.clips { r = r.intersection(c.pageFrame.insetBy(dx: -2, dy: -2)) }; k = c.parent }
    return r }
  /// The copy that has this key now.
  public func copy(_ k: Key) -> Node? { named[k]?.node.flatMap { $0.top === page ? $0 : nil } }
  private var named: [Key: Weak] = [:]
  /// Whether a layer is still part of what is on show.
  public func holds(_ n: Node) -> Bool { n.top === page }

  // MARK: Under the pointer
  /// Layers under a point, each with those around it: the first way is the one on top, inside out.
  public func ways(_ at: CGPoint, most: Int = 6) -> [[Node]] {
    var out: [[Node]] = []
    func go(_ n: Node, _ p: CGPoint, _ up: [Node]) {
      guard out.count < most, n.p.visible != false, let t = n.p.transform, abs(t.a * t.d - t.b * t.c) > 1e-9 else { return }
      let q = p.applying(t.inverted()), inside = CGRect(origin: .zero, size: n.p.size ?? .zero).contains(q); if n.clips && !inside { return }
      let me = [n] + up, before = out.count
      if n.hasChildren, n.p.type != "BOOLEAN_OPERATION" { for k in n.stacked(n.children).reversed() { go(k, q, me) } }
      if inside, out.count == before { out.append(me) }
    }
    for k in page.children.reversed() { go(k, at, []) }; return out
  }
  public func links(_ n: Node) -> [Link] {
    if let r = read[ObjectIdentifier(n)], r.node.node === n { return r.links }
    let l = (try? scene.links(n, name)) ?? []; read[ObjectIdentifier(n)] = (Weak(n), l); return l }
  /// Every layer that is there, from the outside in. `go` false leaves out what is inside.
  public func each(_ f: (Node) -> Bool) { func go(_ n: Node) { guard n.p.visible != false, f(n) else { return }; for k in n.children { go(k) } }; for k in page.children { go(k) } }

  // MARK: Scrolling
  private func trait(_ n: Node, _ f: String) -> Int? { guard let d = try? scene.merged(n)[f] else { return nil }; return try? scene.read(d) { try $0.varuint() } }
  private var ways_: [Int: String] { [1: "HORIZONTAL", 2: "VERTICAL", 3: "BOTH"] }
  private var scrolls: [ObjectIdentifier: (node: Weak, x: Bool, y: Bool)] { get { known } set { known = newValue } }; private var known: [ObjectIdentifier: (node: Weak, x: Bool, y: Bool)] = [:]
  /// How far the contents of a frame can move, or nil if it doesn't scroll.
  public func room(_ n: Node) -> CGRect? {
    guard n.p.type != "CANVAS", n.hasChildren, let s = n.p.size else { return nil }; let id = ObjectIdentifier(n)
    if scrolls[id]?.node.node !== n { let v = trait(n, "scrollDirection") ?? 0; scrolls[id] = (Weak(n), v & 1 == 1, v & 2 == 2) }
    let k = scrolls[id]!; guard k.x || k.y else { return nil }; let at = offset(n)
    let b = n.children.filter { $0.p.visible != false && !fixed($0) }.reduce(CGRect.null) { $0.union(CGRect(origin: .zero, size: $1.p.size ?? .zero).applying($1.p.transform ?? .identity)) }.offsetBy(dx: at.x, dy: at.y)
    guard !b.isNull else { return nil }; let w = k.x ? max(b.maxX - s.width, 0) : 0, h = k.y ? max(b.maxY - s.height, 0) : 0
    return w > 0.5 || h > 0.5 ? CGRect(x: 0, y: 0, width: w, height: h) : nil }
  public func offset(_ n: Node) -> CGPoint { slid[ObjectIdentifier(n)].flatMap { $0.node.node === n ? $0.at : nil } ?? .zero }
  private var still: [ObjectIdentifier: (node: Weak, yes: Bool)] = [:]
  /// Stays in place while the frame around it scrolls.
  public func fixed(_ n: Node) -> Bool { let id = ObjectIdentifier(n); if let s = still[id], s.node.node === n { return s.yes }; let y = trait(n, "scrollBehavior") == 1; still[id] = (Weak(n), y); return y }
  /// Moves the contents of a frame. Returns what has to be drawn again, or nil if it is at the end already.
  public func scroll(_ n: Node, to: CGPoint) -> CGRect? {
    guard let r = room(n) else { return nil }; let was = offset(n), now = CGPoint(x: min(max(to.x, 0), r.width), y: min(max(to.y, 0), r.height)); guard now != was else { return nil }
    for c in n.children where !fixed(c) { var t = c.p.transform ?? .identity; t.tx -= now.x - was.x; t.ty -= now.y - was.y; c.p.transform = t }
    slid[ObjectIdentifier(n)] = (Weak(n), now); n.dirty(); return area(n) }
  /// Layers of the screen itself that stay put while the whole screen scrolls.
  public func pinned() -> [Node] { screen.children.filter { $0.p.visible != false && fixed($0) } }
  public func move(_ n: Node, by d: CGPoint) { var t = n.p.transform ?? .identity; t.tx += d.x; t.ty += d.y; n.p.transform = t; (n.parent ?? n).dirty() }

  // MARK: Over the screen
  public struct Over { public let node: Node, veil: Node?, closes: Bool, index: Int }
  public private(set) var over: [Over] = []
  /// Opens another frame over the screen. `view` is the part of the page in view, `from` the layer that was used.
  public func open(_ i: Int, view: CGRect, from: Node?, offset: CGPoint?) throws -> Over {
    let n = try scene.build(i, [], 1, self), f = try scene.own(i), s = n.p.size ?? .zero; func number(_ k: String) -> Int { f[k].flatMap { d in try? scene.read(d) { try $0.varuint() } } ?? 0 }
    var at = CGPoint(x: view.midX - s.width / 2, y: view.midY - s.height / 2)
    switch number("overlayPositionType") { case 1, 4: at.x = view.minX; case 3, 6: at.x = view.maxX - s.width; case 7: if let b = from?.pageFrame { at = CGPoint(x: b.minX + (offset?.x ?? 0), y: b.minY + (offset?.y ?? 0)) }; default: break }
    switch number("overlayPositionType") { case 1, 2, 3: at.y = view.minY; case 4, 5, 6: at.y = view.maxY - s.height; default: break }
    n.p.transform = CGAffineTransform(translationX: at.x.rounded(), y: at.y.rounded()); n.p.visible = true
    var veil: Node?
    if let d = f["overlayBackgroundAppearance"], let v = try? scene.fields("OverlayBackgroundAppearance", d), let t = v["backgroundType"], try scene.read(t, { try $0.varuint() }) == 1 {
      var p = PropsData(); p.type = "FRAME"; p.size = view.size; p.transform = CGAffineTransform(translationX: view.minX, y: view.minY); var q = Paint(); q.color = try v["backgroundColor"].map { try scene.read($0) { try $0.color() } } ?? [0, 0, 0, 0.25]; q.opacity = q.color[3]; p.fills = [q]; veil = Node(Props(p), page.index) }
    let o = Over(node: n, veil: veil, closes: number("overlayBackgroundInteraction") == 1, index: i); over.append(o); page.children = [screen] + over.flatMap { [$0.veil, $0.node].compactMap { $0 } }; return o
  }
  public func close(_ n: Int = 1) { over.removeLast(min(n, over.count)); page.children = [screen] + over.flatMap { [$0.veil, $0.node].compactMap { $0 } } }
}

extension Props {
  /// Letters that were set for a copy stay right when everything around them moves.
  func lettersOnly() -> Props { let me = self; var d = PropsData(); d.glyphs = me.glyphs; d.decorations = me.decorations; if me.glyphs != nil { d.size = me.size }; return Props(d) }
}
