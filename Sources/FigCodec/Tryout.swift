import Foundation
import CoreGraphics

/// A component to try out: one instance on an empty page, in a scene of its own over the same bytes. The file, its undo steps and what is saved know nothing of it.
/// Only one thread at a time may use it, any thread.
public final class Tryout {
  /// The instance itself, or one inside it whose properties are shown outside.
  public struct Part { public let path: [GUID], name: String, component: Int?, axes: [VariantAxis], properties: [ComponentProperty] }
  /// A set of variables the component uses, with the mode it has now.
  public struct Choice { public let set: GUID, name: String, modes: [(id: GUID, name: String)], now: GUID? }
  public enum Change { case variant([GUID], String, String), property([GUID], GUID, Scene.Value), mode(GUID, GUID) }

  public let scene: Scene; private let archive: Archive, start: Start; private var home: Node?, index = -1
  public private(set) var copy: Node?
  /// What was tried so far, in order, so that an instance on the canvas can be given the same.
  public private(set) var changes: [Change] = []
  /// What is there when it opens: an instance as it is, or the component with nothing changed.
  private struct Start { var record: Int? = nil, main = -1, owner = -1, modes: [GUID: GUID] = [:], given: [Change] = [], background: [CGFloat]? = nil }

  /// `n` is an instance, a main component or a set of the scene that is open. Quick: nothing is read or drawn yet. Call it with that scene to yourself.
  public init(_ s: Scene, _ a: Archive, _ n: Node) throws {
    var t = Start()
    switch n.p.type {
    case "INSTANCE": guard let c = s.component(of: n) else { throw Refusal(message: "Its main component isn’t in this file") }; t.main = c
      if n.insideInstance { t.given = s.properties(n).compactMap { p in p.changed ? p.value.map { .property([], p.id, $0) } : nil } } else { t.record = n.index; var k = s.parent(n.index); while let q = k, !s.isPage(q), q != s.parent(q) { if s.kind(q) == "SYMBOL" { t.owner = q; break }; k = s.parent(q) } }
    case "SYMBOL": t.main = n.index
    default: guard s.isVariantSet(n) else { throw Refusal(message: "Select a component or an instance") }; t.main = s.standard(n.index) }
    // It looks as it does where it is: the modes around it come along.
    var k: Node? = n; while let q = k { for (g, m) in q.p.modes ?? [:] where t.modes[g] == nil { t.modes[g] = m }; if q.p.type == "CANVAS" { t.modes.merge(s.modes.look.filter { l in !Self.said(l.key, n) }) { $1 }; t.background = q.p.background }; k = q.parent }
    start = t; archive = a; scene = Scene(beside: s) }
  /// Whether a layer around `n`, below the page, says something for a set itself.
  private static func said(_ set: GUID, _ n: Node) -> Bool { var k: Node? = n; while let q = k, q.p.type != "CANVAS" { if q.p.modes?[set] != nil { return true }; k = q.parent }; return false }

  /// Puts the instance on its page. Takes as long as reading the component does.
  public func open() throws {
    scene.modes.start(); let (_, p) = try scene.addPage("Playground", at: scene.pages.count); guard let at = scene.pages.firstIndex(of: p) else { return }; let (page, _) = try scene.emptyPage(at); home = page; scene.shown = page
    if !start.modes.isEmpty { _ = try scene.recorded { for (g, m) in start.modes { _ = try? scene.modes.choose(m, for: g, on: [page]) } } }
    let n: Node
    if let i = start.record { n = try scene.paste(Scene.Copied(records: scene.taken(i), roots: [(i, scene.parent(i) ?? -1, start.owner, .identity)]), into: page, above: nil) { _ in .identity }.1[0]; if n.p.visible == false { _ = try scene.change([(n, [.visible(true)])]) } }
    else { n = try scene.placeCopy(of: start.main, in: page, at: .zero).1 }
    index = n.index; copy = n; try renew(); for x in start.given { try? put(x) } }
  /// The layer is built from its record again, so that everything that follows from the change is in it.
  private func renew() throws { guard let home else { return }; let n = try scene.layer(index); home.children = [n]; scene.modes.settle(n); copy = n }
  private func put(_ c: Change) throws { guard let copy else { return }; defer { try? renew() }; try scene.apply(c, to: copy) }
  public func apply(_ c: Change) throws { try put(c); changes.append(c) }

  // MARK: What there is to choose
  public var main: Int { start.main }
  public var name: String { start.main < 0 ? "" : scene.componentName(start.main) }
  public var background: [CGFloat]? { start.background }
  public func parts() -> [Part] {
    guard let copy else { return [] }
    return ([copy] + scene.exposed(copy)).compactMap { n -> Part? in guard let way = n === copy ? [] : scene.way(n) else { return nil }; return Part(path: way, name: n.p.name ?? "", component: scene.component(of: n), axes: scene.variantAxes(n), properties: scene.properties(n)) }.filter { !$0.axes.isEmpty || !$0.properties.isEmpty } }
  /// Sets with several modes that something in the component follows, now that it looks like this.
  public func choices() -> [Choice] {
    guard let copy, scene.modes.any else { return [] }; let used = scene.sets(in: copy)
    return scene.modes.groups(items: false).filter { used.contains($0.id) }.map { g in Choice(set: g.id, name: g.home, modes: g.modes, now: scene.modes.mode(of: g.id, at: copy).id) } }

  /// The component as large as it is, or smaller where it wouldn't fit. A small one is drawn up to twice as large. `k`: pixels for a point.
  public func picture(in most: CGSize, _ k: CGFloat, pause: (() -> Bool)? = nil) -> CGImage? {
    guard let copy else { return nil }; let p = Painter(scene, archive), z = p.painted(copy).size; guard z.width > 0, z.height > 0 else { return nil }
    let f = min(2, most.width / z.width, most.height / z.height) * k; return p.preview(copy, ExportSpec(.png), in: CGSize(width: max(z.width * f, 1), height: max(z.height * f, 1)), pause: pause) }
}

extension Scene {
  /// The way to a layer inside an instance.
  func way(_ n: Node) -> [GUID]? { try? spot(n).path }
  /// Does to `n`, an instance, what was tried on another one.
  func apply(_ c: Tryout.Change, to n: Node) throws {
    func part(_ w: [GUID]) throws -> Node { if w.isEmpty { return n }; guard let k = exposed(n).first(where: { way($0) == w }) else { throw Refusal(message: "That isn’t there any more") }; return k }
    switch c {
    case .variant(let w, let axis, let value): let k = try part(w); guard let i = variant(k, axis, value) else { throw Refusal(message: "No variant has \(axis) set to \(value)") }; _ = try swap(k, to: i)
    case .property(let w, let id, let v): if case .component(let i) = v { guard heads.indices.contains(i), kind(i) == "SYMBOL", !isGone(i) else { throw Refusal(message: "This component isn’t there any more") } }; _ = try setProperty(part(w), id, v)
    case .mode(let set, let mode): _ = try modes.choose(mode, for: set, on: [n]) } }
  /// Puts an instance with everything that was tried on the canvas. One step.
  public func place(_ c: Int, tried l: [Tryout.Change], in parent: Node, at middle: CGPoint) throws -> (Step, Node) {
    var made: Node!; let s = try recorded { made = try placeCopy(of: c, in: parent, at: middle).1; for x in l { try apply(x, to: made) } }; return (s, made) }

  /// The sets whose variables decide something in a layer, also by way of styles and of other variables.
  func sets(in n: Node) -> Set<GUID> {
    guard let walk = LinkWalk(doc.schema, keys: varKeys, twins) else { return [] }; var todo = Set<Int>(), seen = Set<Int>(), found = LinkWalk.Found(), vars = Set<GUID>()
    for k in [n] + below(n) { todo.insert(k.index); if let c = component(of: k) { todo.insert(c) }; for g in [k.p.fillStyle, k.p.strokeStyle, k.p.textStyle] { if let g, let i = byGUID[g] { todo.insert(i) } } }
    let links = ["styleIdForText", "styleIdForEffect", "styleIdForGrid"]
    while let i = todo.popFirst() { guard i >= 0, seen.insert(i).inserted else { continue }; let d = doc.bytes(i); guard !d.isEmpty else { continue }
      try? d.withUnsafeBytes { raw in try walk.read(raw.bindMemory(to: UInt8.self).baseAddress!, 0..<raw.count, drawn: false, &found) }; vars.formUnion(found.links.map(\.id))
      if let f = try? own(i) { for k in links { if let s = styleRecord(f[k]) { todo.insert(s) } } } }
    var out = Set<GUID>(), way = Array(vars); while let g = way.popLast() { guard let v = modes.variable(g) else { continue }; if let s = v.set { out.insert(s) }; for x in v.values { if case .link(let to) = x.value, vars.insert(to).inserted { way.append(to) } } }
    return out }
}
