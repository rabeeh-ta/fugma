import Foundation
import CoreGraphics

/// A component with settings of its own, tried before an instance of it is in the file.
public struct PartTrial {
  /// What was set. A path leads to a copy inside, by the records of the layers on the way; an empty one is the component itself.
  public enum Turn { case variant([Int], String, String), property([Int], GUID, Scene.Value), mode(GUID, GUID) }
  public let part: Int; public private(set) var turns: [Turn] = []
  public init(_ part: Int) { self.part = part }
  public var isTouched: Bool { !turns.isEmpty }
  /// Everything is done again in this order, as another variant takes along what was set before it.
  public mutating func turn(_ t: Turn) {
    func place(_ t: Turn) -> String { switch t { case .variant(let p, let a, _): return "v\(p) \(a)"; case .property(let p, let g, _): return "p\(p) \(g)"; case .mode(let s, _): return "m\(s)" } }
    if case .mode = t { turns.removeAll { place($0) == place(t) } } else if let l = turns.last, place(l) == place(t) { turns.removeLast() }; turns.append(t) }
}

/// What the window about a component shows of a trial.
public struct PartLook {
  public struct Group { public let path: [Int], name: String, axes: [VariantAxis], properties: [ComponentProperty] }
  /// The component itself first, then the copies in it that show their properties outside.
  public let groups: [Group], size: CGSize
  /// Collections that change how it looks, with the mode it is in.
  public let modes: [(set: Modes.Group, now: GUID)]
  /// Names of the components that properties show now.
  public let names: [Int: String]
  /// The copy as it was, all of it, and what its letters are drawn with.
  let node: Node, blobs: [Int] }

/// What is written about a component, and where it is.
public struct PartAbout { public let name: String, note: String, link: String, page: String, variants: Int, isLibrary: Bool }

extension Scene {
  /// The variant people start with: the one at the top left of its set.
  public func standard(of part: Int) -> Int? {
    guard kind(part) != "SYMBOL" else { return part }
    var best: Int?, at = CGPoint.zero
    for i in inside(part) where kind(i) == "SYMBOL" { let t = (try? load(i))?.transform ?? .identity; if best == nil || (abs(t.ty - at.y) > 0.5 ? t.ty < at.y : t.tx < at.x) { best = i; at = CGPoint(x: t.tx, y: t.ty) } }; return best }
  /// The same for any variant of the set. A component without variants is its own.
  public func starting(with i: Int) -> Int { setOf(i).flatMap(standard) ?? i }
  /// Needs the document.
  public func about(part i: Int) -> PartAbout? {
    guard ["SYMBOL", "FRAME"].contains(kind(i)), !isGone(i), mainPlace(i) != .deleted, let f = try? own(i) else { return nil }; func text(_ d: Data?) -> String { d.flatMap { try? read($0) { try $0.string() } } ?? "" }
    let link = (try? items("SymbolLink", f["symbolLinks"]).first.flatMap { try fields("SymbolLink", $0)["uri"] }) ?? nil, page = climb(i).flatMap { pages.indices.contains($0.page) ? title(pages[$0.page]) : nil }
    return PartAbout(name: title(i), note: text(f["symbolDescription"]), link: text(link), page: page ?? "", variants: kind(i) == "FRAME" ? inside(i).filter { kind($0) == "SYMBOL" }.count : 0, isLibrary: f["sourceLibraryKey"].map { !text($0).isEmpty } ?? false) }

  /// Collections with more than one mode that change how a component looks, through the variables that it and the components in it follow. Reads much, so not for the main thread.
  public func modeSets(of part: Int) -> [Modes.Group] {
    guard modes.any, let walk = LinkWalk(doc.schema, keys: varKeys, twins) else { return [] }; var seen = Set([part]), todo = [part], used = Set<GUID>(), f = LinkWalk.Found(), left = 20_000
    while let i = todo.popLast(), left > 0 { left -= 1; let d = doc.bytes(i); guard !d.isEmpty else { continue }
      d.withUnsafeBytes { raw in _ = try? walk.read(raw.bindMemory(to: UInt8.self).baseAddress!, 0..<raw.count, drawn: false, &f) }; for l in f.links { used.insert(l.id) }
      for g in f.swaps + (f.symbol.map { [$0] } ?? []) { if let k = byGUID[g], seen.insert(k).inserted { todo.append(k) } }; for k in inside(i) where seen.insert(k).inserted { todo.append(k) } }
    var sets = Set<GUID>(), told = Set<GUID>(), way = Array(used); while let g = way.popLast() { guard told.insert(g).inserted, let v = modes.variable(g) else { continue }; if let s = v.set { sets.insert(s) }; for x in v.values { way += x.value.leads } }
    return sets.isEmpty ? [] : modes.groups(items: false).filter { sets.contains($0.id) && $0.modes.count > 1 } }

  /// The copy that a path leads to.
  private func inner(_ path: [Int], of n: Node) throws -> Node { var k = n; for i in path { guard let next = k.children.first(where: { $0.index == i }) else { throw Refusal(message: "That part isn't in this variant") }; k = next }; return k }
  private func path(to k: Node, from n: Node) -> [Int] { var out: [Int] = [], q = k; while q !== n, let up = q.parent { out.append(q.index); q = up }; return out.reversed() }
  /// Does everything that was set again, on a copy that was just made. What isn't there any more in the variant that was chosen is left out.
  private func apply(_ t: PartTrial, to n: Node) throws {
    for x in t.turns { switch x {
      case .variant(let p, let axis, let v): if let k = try? inner(p, of: n), let to = variant(k, axis, v), to != component(of: k) { _ = try swap(k, to: to) }
      case .property(let p, let id, let v): if let k = try? inner(p, of: n), properties(k).contains(where: { $0.id == id }) { _ = try setProperty(k, id, v) }
      case .mode(let s, let m): _ = try modes.choose(m, for: s, on: [n]) } } }

  /// Makes the copy, tells what can be set on it, and takes it away again: the file is as it was, byte for byte. It is on no page, only its colors are those it would have on `page`.
  /// `sets`: from `modeSets`. For the main thread, with the document. Afterwards `picture`, and then `forget`.
  public func look(_ t: PartTrial, on page: Node?, _ a: Archive, sets: [Modes.Group]) throws -> PartLook {
    guard let main = standard(of: t.part), !isGone(main), mainPlace(main) != .deleted else { throw Refusal(message: "This component isn't there any more") }; var n: Node!
    let s = try recorded(a) { let s = recorder!, id = fresh(), home = page.map { guid(of: $0.index) } ?? pages.first.map { guid(of: $0) } ?? 0, key = newOrders(inRecord: home, 1)[0], name = componentName(main)
      let b = try rewrite("NodeChange", copyRecord(of: main, named: name), ["guid": encoded(guid: id), "parentIndex": parentField(home, key), "visible": Data([1]), "transform": matrix(.identity)])
      n = try layer(insert(b, Head(guid: id, parent: home, order: key, type: typeID("INSTANCE"), name: name), s)); try apply(t, to: n) }
    // Taking it away gives the layer its first look back, so what is drawn is one more, built whole while the record is still there.
    let shown = try layer(n.index); var todo = [shown]; while let k = todo.popLast() { todo += k.children }
    let groups = ([n!] + exposed(n)).map { k in PartLook.Group(path: path(to: k, from: n), name: k === n ? "" : k.p.name ?? "", axes: variantAxes(k), properties: properties(k)) }.filter { $0.path.isEmpty || !$0.axes.isEmpty || !$0.properties.isEmpty }
    var names: [Int: String] = [:]; for g in groups { for q in g.properties { if case .component(let i)? = q.value { names[i] = componentName(i) } } }
    let now = sets.map { s -> (set: Modes.Group, now: GUID) in let own = modes.mode(of: s.id, at: n), up = page.map { modes.mode(of: s.id, at: $0).id } ?? nil; return (s, (own.own ? own.id : up ?? own.id) ?? s.modes[0].id) }
    let blobs = s.leaveBlobs(); _ = revert(s, a); return PartLook(groups: groups, size: shown.p.size ?? .zero, modes: now, names: names, node: shown, blobs: blobs) }
  /// `most`: how large it may be, in points. On any thread, with the document.
  public func picture(_ l: PartLook, most: CGSize, scale: CGFloat, _ p: Painter) -> CGImage? { let f = l.node.pageFrame, k = min(most.width / max(f.width, 1), most.height / max(f.height, 1), 1); return p.picture(l.node, scale: k * scale) }
  /// Once it is drawn, its letters go too. For the main thread, with the document.
  public func forget(_ l: PartLook) { for i in l.blobs { doc.setBlob(i, Data()) } }

  /// Puts an instance on a page as it was tried.
  public func place(_ t: PartTrial, in parent: Node, at middle: CGPoint) throws -> (Step, Node) {
    guard let main = standard(of: t.part), mainPlace(main) != .deleted else { throw Refusal(message: "This component isn't there any more") }; var n: Node!
    let s = try recorded { n = try placeCopy(of: main, in: parent, at: middle).1; guard t.isTouched else { return }; try apply(t, to: n)
      // Another size keeps the middle where it was put.
      let z = n.p.size ?? .zero, o = middle.applying(parent.toPage.inverted()); guard n.parent?.arranges != true, let at = n.p.transform, n.parent === parent else { return }; let to = CGPoint(x: (o.x - z.width / 2).rounded(), y: (o.y - z.height / 2).rounded())
      if abs(at.tx - to.x) > 0.5 || abs(at.ty - to.y) > 0.5 { _ = try change([(n, [.move(to)])]) } }
    return (s, n) }
}

extension Engine {
  /// Draws a trial beside everything else that is drawn, and calls `done` on a drawing thread, with nil when it isn't wanted any more. Shadows around it are in the picture.
  /// `most`: how large it may be, in points.
  public func draw(_ l: PartLook, most: CGSize, scale: CGFloat, live: @escaping () -> Bool, done: @escaping (CGImage?) -> Void) {
    let f = sync { l.node.room.applying(l.node.toPage) }; guard f.width > 0, f.height > 0, f.width.isFinite, f.height.isFinite else { return done(nil) }
    tile(l.node, f, scale: min(most.width / f.width, most.height / f.height, 1) * scale, live: live) { out in switch out { case .draft: break; case .final(let im): done(im); case .cancelled: done(nil) } } }
}
private extension Node {
  /// The room a layer takes with its lines and shadows, in its own coordinates, without the margin that drawing leaves around everything.
  var room: CGRect {
    let line = (p.strokes ?? []).isEmpty ? 0 : p.strokeWeight ?? 0; var r = CGRect(origin: .zero, size: p.size ?? .zero).insetBy(dx: -line, dy: -line)
    if !clips { for c in children where c.p.visible != false { r = r.union(c.room.applying(c.p.transform ?? .identity)) } }
    for e in p.effects ?? [] where e.visible && e.type != 3 { r = r.insetBy(dx: -e.reach, dy: -e.reach) }; return r }
}
