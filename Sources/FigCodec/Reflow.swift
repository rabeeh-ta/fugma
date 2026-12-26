import Foundation
import CoreGraphics

/// Puts frames in order again while a step changes layers in them. It looks at the frames before the change, to learn which of them
/// Tern arranges the same way the file does, and settles them afterwards. The others are left as they are.
final class Reflow {
  let scene: Scene, solver = Solver()
  private unowned let step: Step
  private var seen = Set<ObjectIdentifier>(), snug = Set<ObjectIdentifier>(), texts: [ObjectIdentifier: TextModel?] = [:]
  /// Layers inside component copies that got another place or size, by copy.
  private var inside: [ObjectIdentifier: (copy: Node, layers: [Node])] = [:]
  /// Something in a copy was changed there, so the copy is put in order as a whole. Texts in copies are laid out again whenever they get another width, and take part with their new height:
  /// in real files 1,877 of 1,906 such texts have letters of their own for it, and 41 other lines.
  var words = false; private var reset: [ObjectIdentifier: (node: Node, model: TextModel)] = [:]
  init(_ s: Scene, _ p: Step) {
    scene = s; step = p
    solver.measure = { [unowned self] n, w in self.measure(n, w) }
    solver.enter = { [unowned s] n in !s.showsSlot(n) }
    solver.guides = { [unowned s] n in s.grids(n).list }
  }

  // MARK: Before the change
  /// Looks at a frame and the ones whose size depends on it.
  func look(_ n: Node?) {
    var k = n; while let q = k, q.arranges || q.isBundle, seen.insert(ObjectIdentifier(q)).inserted { if q.arranges { solver.vouch(q) } else if q.isGroup, scene.fits(q) { snug.insert(ObjectIdentifier(q)) }; k = q.parent } }
  /// Arranges this frame even if the file had it differently, because someone just said how.
  func insist(_ n: Node) { solver.insist(n) }

  /// A layer inside a copy is about to change. The frames around it, up to the copy, are looked at while they are still in order.
  func stir(_ n: Node) {
    guard n.insideInstance else { return }; stirred.append(n); var k = n.parent
    while let q = k { if q.arranges, seen.insert(ObjectIdentifier(q)).inserted { solver.vouch(q) }; if !q.insideInstance { look(q.parent); break }; k = q.parent } }
  private var stirred: [Node] = []
  /// Frames inside a copy follow what changed in them. Where nothing around them arranges its layers, they end up with their own new size.
  /// Copies that arrange their own layers are given back: they have to be put in order as a whole.
  private func calm() throws -> [Node] {
    guard !stirred.isEmpty else { return [] }; var whole: [Node] = [], tops: [Node] = [], once = Set<ObjectIdentifier>()
    for n in stirred { solver.touched.insert(ObjectIdentifier(n)); var k = n.parent, top: Node?
      func end() { if let t = top, once.insert(ObjectIdentifier(t)).inserted { tops.append(t) }; top = nil }
      while let q = k, q.insideInstance { solver.touched.insert(ObjectIdentifier(q)); if q.arranges, solver.trusts(q) { top = q } else { end() }; if q.p.absolute == true { end() }; k = q.parent }
      if let h = k { if h.arranges && solver.trusts(h) { if top != nil || words { whole.append(h) } } else { end() } } }
    stirred = []; guard !tops.isEmpty else { return whole }
    for t in tops { let z = t.p.size ?? .zero, a = solver.solve(t, t.hugs(0) ? nil : z.width, t.hugs(1) ? nil : z.height)
      if abs(a.size.width - z.width) > Self.slack || abs(a.size.height - z.height) > Self.slack { try resize(t, a.size) }; for s in a.seats ?? [] { try place(s) } }
    try finish(); return whole }

  // MARK: After it
  private func orderly(_ n: Node) -> Bool { n.arranges ? solver.trusts(n) : n.isGroup && snug.contains(ObjectIdentifier(n)) }
  func settle(_ l: [Node]) throws {
    var todo: [(node: Node, deep: Int)] = [], queued = Set<ObjectIdentifier>()
    func add(_ n: Node) { if queued.insert(ObjectIdentifier(n)).inserted { var d = 0, k = n.parent; while let q = k { d += 1; k = q.parent }; todo.append((n, d)) } }
    solver.touched.formUnion(renewed)
    // Outside such frames a text takes its new size at once.
    for (id, m) in texts where renewed.contains(id) { if let m, let n = l.lazy.flatMap(\.children).first(where: { ObjectIdentifier($0) == id }), n.parent.map({ !orderly($0) }) ?? true { scene.note(n, step); try scene.write(n, m) } }
    for h in try calm() { add(h) }
    for n in l where !n.insideInstance || n.slotted >= 0 { var k = n; while scene.isGone(k.index), let q = k.parent { k = q }; if orderly(k) { add(k) }
      // Groups and combined shapes have been fitted to their layers by now, so the frame around them puts them in their place again.
      if k.isBundle, !k.insideInstance { var q = k.parent; while let u = q, u.isBundle { q = u.parent }; if let q, q.arranges, orderly(q) { add(q) } } }
    while let i = todo.indices.max(by: { todo[$0].deep < todo[$1].deep }) {
      let n = todo.remove(at: i).node, z = n.p.size ?? .zero; if n.isGrid { try scene.seatGrid(n, step) }; solver.touched.insert(ObjectIdentifier(n))
      let a = solver.solve(n, n.isGroup || n.hugs(0) ? nil : z.width, n.isGroup || n.hugs(1) ? nil : z.height)
      let same = abs(a.size.width - z.width) <= Self.slack && abs(a.size.height - z.height) <= Self.slack && a.shift == .zero
      // Its own size is as before, or nobody around it minds: this is as far as the change reaches.
      if !same || pushes(n), let q = n.parent, orderly(q), q.isGroup || n.flows { add(q); continue }
      if a.shift != .zero { try scene.setTransform(n, CGAffineTransform(translationX: a.shift.x, y: a.shift.y).concatenating(n.p.transform ?? .identity), step) }
      if !same { try resize(n, a.size) }
      for s in a.seats ?? [] { try place(s) }
    }
    try finish()
  }
  /// Whether a layer that fills needs another size for what is in it now, in a frame that is as large as its contents.
  private func pushes(_ n: Node) -> Bool {
    guard let q = n.parent, let z = n.p.size, (q.p.stack ?? 0) < 3 else { return false }
    if n.p.type == "TEXT", q.p.stack == 1, q.hugs(0), n.fills(0), let v = measure(n, .infinity)?.width, abs(v - z.width) > Self.slack { return true }
    return [(z.width, z.height), (z.height, z.width)].enumerated().contains { d, s in q.hugs(d) && n.fills(d) && solver.grows(n, d, s.1).map { v in abs(v - s.0) > Self.slack && (v > s.0 || d == (q.p.stack ?? 0) - 1 || q.children.allSatisfy { !$0.flows || $0.fills(d) }) } == true } }
  /// Gives a layer another size. What is in it follows.
  func resize(_ n: Node, to z: CGSize) throws {
    let a = solver.solve(n, z.width, z.height); try resize(n, z); for s in a.seats ?? [] { try place(s) }; try finish(); solver.forget() }

  /// Works out a copy of a component from what it holds itself. nil lets the contents decide a side. `touched` are layers in it that changed.
  func arrange(_ n: Node, _ w: CGFloat?, _ h: CGFloat?, touched: [Node]) throws {
    solver.careful = false; for t in touched { var k: Node? = t; while let q = k { solver.touched.insert(ObjectIdentifier(q)); if q === n { break }; k = q.parent } }
    let a = solver.solve(n, w, h), z = n.p.size ?? .zero
    if abs(a.size.width - z.width) > Self.slack || abs(a.size.height - z.height) > Self.slack { try resize(n, a.size) }
    for s in a.seats ?? [] { try place(s) }; try finish() }

  /// Differences below this are rounding, not changes, so the layer keeps its record.
  static let slack: CGFloat = 0.01
  private func place(_ s: Solver.Seat) throws {
    let n = s.node, a = solver.solve(n, s.w, s.h), z = n.p.size ?? .zero, t = n.p.transform ?? .identity
    if abs(z.width - s.size.width) > Self.slack || abs(z.height - s.size.height) > Self.slack { try resize(n, s.size) }
    if abs(t.tx - s.at.tx) > Self.slack || abs(t.ty - s.at.ty) > Self.slack {
      if n.insideInstance { scene.note(n, step); n.p.transform = s.at; n.dirty(); gather(n) } else { try scene.setTransform(n, s.at, step) } }
    for q in a.seats ?? [] { try place(q) }
    // Its layers can have moved against each other, so what they make together is worked out again.
    if n.isCombined, a.seats != nil, !n.insideInstance { scene.note(n, step); try scene.redraw(shape: n) }
  }
  private func resize(_ n: Node, _ z: CGSize) throws {
    // A text on a path keeps its size whatever its frame does: its letters would no longer stand on the line.
    if n.isPathText { return }
    let old = n.p.size ?? .zero, box = Painter.boxes.contains(n.p.type ?? "")
    if n.insideInstance {
      if n.slotted >= 0 { scene.note(n.slotted, step); try scene.patch(n.slotted, ["size": encoded(z.width, z.height)]) }
      scene.note(n, step); n.p.size = z; if n.p.type == "TEXT", var m = model(n) { m.box = z; reset[ObjectIdentifier(n)] = (n, m) }; if box { n.p.fillGeo = nil; n.p.strokeGeo = nil } else if n.p.type != "TEXT" { try scene.stretch(n, from: old, to: z, step) }; n.dirty(); gather(n); return }
    if n.p.type == "TEXT", var m = model(n) { scene.note(n, step); m.box = z; try scene.write(n, m); return }
    if n.p.type == "LINE" { try scene.setSize(n, z, step, keeping: true); try scene.redraw(line: n); return }
    if box { try scene.setSize(n, z, step) } else { try scene.setSize(n, z, step, keeping: true); if n.p.type != "TEXT" { try scene.stretch(n, from: old, to: z, step) } }
  }
  private func gather(_ n: Node) { var k = n; while k.insideInstance, let q = k.parent { k = q }; inside[ObjectIdentifier(k), default: (k, [])].layers.append(n) }
  private func finish() throws { for v in inside.values { scene.note(v.copy, step); try scene.writeInside(v.copy, v.layers) }; inside = [:]
    try scene.reset(texts: Array(reset.values)); reset = [:] }

  // MARK: Text
  /// The text of a layer, if Tern lays it out exactly as the file does. Otherwise its lines stay as they are.
  private func model(_ n: Node) -> TextModel? {
    let id = ObjectIdentifier(n); if let m = texts[id] { return m }
    var out: TextModel?
    func read() -> TextModel? { if let m = try? scene.textModel(n.index), let l = scene.relaid(m), abs(l.size.width - m.box.width) < 0.5, abs(l.size.height - m.box.height) < 0.5 { return m }; return nil }
    func readInside() -> TextModel? { if let q = n.isScaled ? try? scene.drawnModel(n) : try? scene.textModel(n), let l = scene.relaid(q), abs(l.size.width - q.box.width) < 0.5, abs(l.size.height - q.box.height) < 0.5 { return q }; return nil }
    if n.insideInstance { out = scene.shelf.map { $0.inside(n, scene, readInside) } ?? readInside() }
    if !n.insideInstance, let m = scene.shelf.map({ $0.model(n.index, scene, read) }) ?? read() { out = m }
    else if !n.insideInstance { step.kept.append(n) }
    texts[id] = .some(out); return out }
  /// A text that now sizes itself another way. It is measured again.
  func retune(_ n: Node, _ to: Int) throws {
    renewed.insert(ObjectIdentifier(n)); guard var m = model(n) else { return }
    try scene.restyle(&m, nil, .autoSize(to)); texts[ObjectIdentifier(n)] = m }
  private var renewed = Set<ObjectIdentifier>()
  /// The same for a text in a copy. How it sizes itself is kept with the copy, so only its measure changes here.
  func renew(text n: Node, _ to: Int) { guard var m = model(n) else { return }; m.autoSize = to; texts[ObjectIdentifier(n)] = m }
  private func measure(_ n: Node, _ w: CGFloat?) -> CGSize? { guard var m = model(n) else { return nil }; if w == .infinity { m.autoSize = 1 } else if let w { m.box.width = w }; return scene.laid(m)?.size }
}

extension Scene {
  /// Whether Tern can arrange this frame: it knows the kind, and would leave everything where the file has it.
  public func arranges(_ n: Node) -> Bool { n.arranges && (!n.insideInstance || n.slotted >= 0) && Solver.agrees(n) }
  /// Whether a layer's place is decided by the frame around it.
  public func seated(_ n: Node) -> Bool { n.parent?.arranges == true && n.p.absolute != true }
  /// A slot shows layers from elsewhere in the file, which belong to whoever filled it.
  func showsSlot(_ n: Node) -> Bool { guard n.p.type != "INSTANCE", n.insideInstance, n.slotted < 0, let k = n.children.first else { return false }; return heads[k.index].parent != heads[n.index].guid }

  /// Where everything in a frame goes at a given size, without changing anything. nil lets the frame work out a side from its contents.
  /// For layers whose values differ from the record, such as those inside component copies: what counts is what the nodes say now.
  /// `measure` gives the size of a text at a width, `touched` are layers whose contents changed. Only layers that end up elsewhere are listed.
  public func layout(_ frame: Node, width: CGFloat?, height: CGFloat?, touched: [Node] = [], careful: Bool = true, rest: (() -> Bool)? = nil, measure: @escaping (Node, CGFloat?) -> CGSize? = { _, _ in nil }) -> (size: CGSize, layers: [Solver.Seat]) {
    let s = Solver(); s.careful = careful; s.measure = measure; s.enter = { [unowned self] n in _ = rest?(); return !showsSlot(n) }; s.guides = { [unowned self] n in grids(n).list }
    for n in touched + [frame] { var k: Node? = n; while let q = k { if careful, q.arranges { s.vouch(q) }; s.touched.insert(ObjectIdentifier(q)); if q === frame { break }; k = q.parent } }
    let a = s.solve(frame, width, height); var out: [Solver.Seat] = []
    func go(_ l: [Solver.Seat]) { for q in l { let z = q.node.p.size ?? .zero, t = q.node.p.transform ?? .identity
      if abs(z.width - q.size.width) > Reflow.slack || abs(z.height - q.size.height) > Reflow.slack || abs(t.tx - q.at.tx) > Reflow.slack || abs(t.ty - q.at.ty) > Reflow.slack { out.append(q) }
      go(s.solve(q.node, q.w, q.h).seats ?? []) } }
    go(a.seats ?? []); return (a.size, out)
  }

  // MARK: Outlines
  /// Shapes keep their outline as points, so it has to grow with them. Lines around the shape are stretched along.
  /// The same for the look alone, without anything new in the file: another mode, or a variable that was changed.
  func stretchLook(_ n: Node, from a: CGSize, to b: CGSize) {
    guard n.p.fillGeo != nil || n.p.strokeGeo != nil else { return }; let kx = a.width > 0 ? b.width / a.width : 1, ky = a.height > 0 ? b.height / a.height : 1; guard abs(kx - 1) + abs(ky - 1) > 1e-6 else { return }
    if abs(kx - ky) < 1e-4 * max(kx, ky) { n.p.geoScale = (n.p.geoScale ?? 1) * kx } else { n.p.fillGeo = n.p.fillGeo?.map { centres.scaled($0, kx, ky, self) }; n.p.strokeGeo = n.p.strokeGeo?.map { centres.scaled($0, kx, ky, self) } }
    n.dirty() }
  func stretch(_ n: Node, from a: CGSize, to b: CGSize, _ s: Step) throws {
    let kx = a.width > 0 ? b.width / a.width : 1, ky = a.height > 0 ? b.height / a.height : 1
    func grown(_ l: [PathRef]?) -> [PathRef]? { l?.map { r in guard let d = outline(r.blob, kx, ky) else { return r }; var q = r; q.blob = addBlob(d, s); return q } }
    n.p.fillGeo = grown(n.p.fillGeo); n.p.strokeGeo = grown(n.p.strokeGeo); n.dirty()
    guard !n.insideInstance else { return }
    // The file keeps more about each outline than its points, so only the number of the points changes.
    let f = try fields("NodeChange", doc.bytes(n.index)); var ch: [String: Data?] = [:]
    for (k, l) in [("fillGeometry", n.p.fillGeo), ("strokeGeometry", n.p.strokeGeo)] { guard let old = f[k], let l else { continue }; let all = try items("Path", old); guard all.count == l.count else { continue }
      var w = Writer(); w.uint(all.count); for (d, r) in zip(all, l) { var v = Writer(); v.uint(r.blob); w.d.append(try rewrite("Path", d, ["commandsBlob": v.d])) }; ch[k] = w.d }
    if !ch.isEmpty { let keep = n.p; try patch(n.index, ch); n.p = keep }
  }
  func outline(_ i: Int, _ kx: CGFloat, _ ky: CGFloat) -> Data? {
    guard let d = doc.blobRecord(i) else { return nil }
    return try? d.withUnsafeBytes { raw in
      var r = Reader(raw.bindMemory(to: UInt8.self).baseAddress!, count: raw.count), out = [UInt8](raw); _ = try r.varuint(); let x = Float(kx), y = Float(ky)
      try out.withUnsafeMutableBytes { o in
        while r.pos < r.count { let c = try r.byte(); guard c <= 4 else { throw FigError.truncated }
          for _ in 0..<(c == 0 ? 0 : c == 1 ? 1 : Int(c) - 1) { let p = r.pos; try r.advance(8)
            o.storeBytes(of: raw.loadUnaligned(fromByteOffset: p, as: Float.self) * x, toByteOffset: p, as: Float.self); o.storeBytes(of: raw.loadUnaligned(fromByteOffset: p + 4, as: Float.self) * y, toByteOffset: p + 4, as: Float.self) } } }
      return Data(out) }
  }

  // MARK: Component copies
  /// One field of a message, without looking at the ones after it.
  private func field(_ type: String, _ src: Data, _ name: String) throws -> Data? {
    guard let def = doc.schema.index[type] else { throw FigError.badSchema(type) }
    return try read(src) { r in while true { let id = try r.varuint(); if id == 0 { return nil }; let f = try doc.schema.field(def, id), s = r.pos; try doc.schema.skip(f, &r); if f.name == name { return Data(bytes: r.base + s, count: r.pos - s) } } } }
  /// Stores where layers inside a component copy are now. The file keeps that with the copy, addressed by path.
  func writeInside(_ copy: Node, _ layers: [Node]) throws {
    var all = try items("NodeChange", field("NodeChange", doc.bytes(copy.index), "derivedSymbolData")), at: [Data: Int] = [:], seen = Set<ObjectIdentifier>()
    for (i, d) in all.enumerated() { if let p = try field("NodeChange", d, "guidPath").flatMap({ try field("GUIDPath", $0, "guids") }) { at[p] = i } }
    for n in layers where seen.insert(ObjectIdentifier(n)).inserted {
      var path = [try key(n)], k = n.parent; while let q = k, q !== copy { if q.p.type == "INSTANCE" { path.insert(try key(q), at: 0) }; k = q.parent }
      var g = Writer(); g.uint(path.count); for p in path { g.uint(Int(p >> 32)); g.uint(Int(p & 0xffffffff)) }
      let z = n.p.size ?? .zero; var sz = Writer(); sz.float(z.width); sz.float(z.height)
      var ch: [String: Data?] = ["size": sz.d, "transform": matrix(n.p.transform ?? .identity)]
      for (f, l) in [("fillGeometry", n.p.fillGeo), ("strokeGeometry", n.p.strokeGeo)] {
        guard let l, !Painter.boxes.contains(n.p.type ?? ""), n.p.type != "TEXT" else { if n.p.type != "TEXT" { ch[f] = .some(nil) }; continue }
        var w = Writer(); w.uint(l.count); for r in l { var v = Writer(); v.uint(try atDrawnSize(r.blob, n)); w.d.append(try rewrite("Path", Data([0]), ["commandsBlob": v.d, "windingRule": Data([r.evenOdd ? 1 : 0])])) }; ch[f] = w.d }
      if let i = at[g.d] { all[i] = try rewrite("NodeChange", all[i], ch) }
      else { ch["guidPath"] = try rewrite("GUIDPath", Data([0]), ["guids": g.d]); at[g.d] = all.count; all.append(try rewrite("NodeChange", Data([0]), ch.filter { $0.value != nil })) }
    }
    var w = Writer(); w.uint(all.count); for d in all { w.d.append(d) }
    let keep = copy.p; try patch(copy.index, ["derivedSymbolData": w.d]); copy.p = keep
  }
}
