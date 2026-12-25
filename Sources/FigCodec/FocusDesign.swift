import Foundation
import CoreGraphics

/// One design of a file alone on a page, to look at closely and to try other sizes and modes on.
/// It lives in an engine of its own beside the file, so what is tried is not in the design, not in its undo steps and not in what is saved.
/// One thread at a time may use it, with that engine to itself.
public final class FocusDesign {
  /// A width and a height for the design, and a mode for some sets of variables. Everything else is as it is in the file.
  public struct Tries: Equatable, Sendable { public var width: CGFloat?, height: CGFloat?, modes: [GUID: GUID]
    public init(width: CGFloat? = nil, height: CGFloat? = nil, modes: [GUID: GUID] = [:]) { self.width = width; self.height = height; self.modes = modes }
    public var isEmpty: Bool { width == nil && height == nil && modes.isEmpty } }
  public struct Mode: Equatable, Sendable { public let id: GUID, name: String }
  /// A set of variables that something in the design follows: its modes, the one it has in the file, and the one that is shown.
  public struct Choice: Equatable, Sendable { public let set: GUID, name: String, modes: [Mode], own: GUID?, now: GUID? }
  /// The design with what is tried. Layers are made when they are needed, so those of one look are to be read before the next try.
  public struct Look { public let page: Node, root: Node, tries: Tries, box: CGRect; public var choices: [Choice] }

  public let engine: Engine, index: Int
  /// Its size in the file, and whether it can have another one.
  public let size: CGSize, resizes: Bool
  /// The sets it follows, once they were looked for.
  public private(set) var sets: [Choice]?
  private let ground: Int; private var steps: [Step] = []
  private var scene: Scene { engine.scene }

  /// `e` is an engine beside the one of the file, see `Engine(beside:)`.
  public init(_ e: Engine, _ i: Int) throws {
    let s = e.scene; engine = e; index = i; guard let g = s.ground(i) else { throw Refusal(message: "This design isn’t there any more") }; ground = g
    let (n, _) = try s.found(.init(i)), page = Node(try s.load(g), g); page.children = [n]; size = n.p.size ?? .zero
    resizes = ["FRAME", "SYMBOL", "INSTANCE"].contains(n.p.type ?? "") && !n.isGroup && s.hindrance(n) == nil }

  /// The sets of variables that something in the design follows. This reads all of its layers, so it can be done in another engine while the design is shown already.
  public static func choices(_ e: Engine, _ i: Int) -> [Choice] {
    let s = e.scene; guard s.modes.any, let g = s.ground(i), let n = try? s.found(.init(i)).0 else { return [] }
    // The mode comes from the design itself, a section around it, or the page.
    var around: [[GUID: GUID]] = [], k: Int? = i; while let q = k, around.count < 512 { if let p = try? s.load(q) { around.append(q == g ? (p.modes ?? [:]).merging(s.modes.look) { $1 } : p.modes ?? [:]) }; if q == g { break }; k = s.parent(q) }
    let used = s.sets(in: n); return s.modes.groups(items: false).filter { used.contains($0.id) }.map { c in
      let own = around.lazy.compactMap { $0[c.id] }.first { m in c.modes.contains { $0.id == m } } ?? c.modes.first?.id; return Choice(set: c.id, name: c.name, modes: c.modes.map { Mode(id: $0.id, name: $0.name) }, own: own, now: own) } }
  public func know(_ l: [Choice]) { sets = l }

  /// Shows the design with this and nothing else. What was tried before is taken back first, so sizes don't add up.
  public func look(_ t: Tries = Tries()) throws -> Look {
    back(); if sets == nil, !t.modes.isEmpty { sets = Self.choices(engine, index) }; let sets = sets ?? []; var t = t; t.modes = t.modes.filter { g, m in sets.contains { $0.set == g && $0.own != m && $0.modes.contains { $0.id == m } } }
    func side(_ v: CGFloat?, _ own: CGFloat) -> CGFloat? { guard resizes, let v, v.isFinite else { return nil }; let q = min(max(v, 1), 100_000); return abs(q - own) < 0.005 ? nil : q }
    t.width = side(t.width, size.width); t.height = side(t.height, size.height)
    do {
      if !t.modes.isEmpty { let n = try stand().1; steps.append(try scene.recorded { for (g, m) in t.modes.sorted(by: { $0.key < $1.key }) { _ = try scene.modes.choose(m, for: g, on: [n]) } }) }
      // After the modes, as they can decide on distances and sizes too. A side that isn't tried goes on fitting what is inside.
      if t.width != nil || t.height != nil { let n = try stand().1, z = n.p.size ?? size; steps.append(try scene.change([(n, [.resize(CGSize(width: t.width ?? z.width, height: t.height ?? z.height))])])) }
    } catch { back(); throw error }
    let (page, n) = try stand(); return Look(page: page, root: n, tries: t, box: n.pageFrame, choices: sets.map { c in Choice(set: c.set, name: c.name, modes: c.modes, own: c.own, now: t.modes[c.set] ?? c.own) }) }
  private func back() { for s in steps.reversed() { _ = scene.revert(s, engine.archive) }; steps = [] }
  /// The design read again, alone on a page with the color of its own.
  private func stand() throws -> (Node, Node) { let n = try scene.found(.init(index)).0, page = Node(try scene.load(ground), ground); n.p.visible = true; page.children = [n]; n.dirty(); return (page, n) }
}
