import CoreGraphics
import Foundation

/// What a running prototype changed: the values of variables, and the modes of its page. It never reaches the file.
/// Every change makes a new one. Whatever is built from a screen, also later on another thread, goes on with the one its screen was made with.
/// https://help.figma.com/hc/en-us/articles/14506587589399 and /15253268379799
public final class PlayValues {
  /// By variable and mode. Only results, never a link or a formula: "count + 1" would follow itself.
  let worth: [GUID: [GUID: Modes.Value]]
  /// By set. This is the page's own choice: frames that say something themselves keep it.
  let modes: [GUID: GUID]
  /// What the page itself says for those sets. What stands in a frame was put in place for that.
  let under: [GUID: GUID]
  var ways: [[GUID: GUID]: Modes.Way] = [:]
  init(_ w: [GUID: [GUID: Modes.Value]] = [:], _ m: [GUID: GUID] = [:], under u: [GUID: GUID] = [:]) { worth = w; modes = m; under = u }
  /// The modes that were in force in the design where these are now.
  func usual(_ p: [GUID: GUID]) -> [GUID: GUID] { var p = p; for (s, m) in modes where p[s] == m { p[s] = under[s] }; return p }
  public var count: Int { worth.count + modes.count }
}

extension Modes {
  /// The mode that a set is in with these choices.
  func mode(of set: GUID?, _ picks: [GUID: GUID]) -> GUID { set.flatMap { picks[$0] ?? modes(of: $0).first?.id } ?? 0 }
  /// Makes a result fit a variable: numbers become words, nothing else changes its kind. nil when it can't.
  func fitting(_ v: Value, _ k: Kind) -> Value? {
    switch (k, v) { case (.color, .color), (.number, .number), (.text, .text), (.bool, .bool): return v; case (.text, .number(let d)): return .text(Self.plain(d)); default: return nil } }
  /// What this is worth with these modes and values.
  public func worth(_ v: Value, _ picks: [GUID: GUID], _ play: PlayValues?) -> Value? { worked(v, picks, 0, play)?.value }
}

extension Stage {
  /// The modes in force at a layer: what the frames around it say, from the inside out, then the page or what the prototype chose for it.
  public func picks(at n: Node?, _ now: PlayValues?) -> [GUID: GUID] {
    var out: [GUID: GUID] = [:], k = n; while let q = k, q !== page { if let m = q.p.modes { out.merge(m) { a, _ in a } }; k = q.parent }
    out.merge(modes(at: n)) { a, _ in a }; out.merge(now?.modes ?? [:]) { a, _ in a }; out.merge((page.p.modes ?? [:]).merging(scene.modes.look) { $1 }) { a, _ in a }; return out }
  /// `Set variable` on a layer. Only the mode that is in force there gets the new value. nil when nothing is different after it.
  public func set(_ g: GUID, to v: Modes.Value, at n: Node?, _ now: PlayValues?) -> PlayValues? {
    let m = scene.modes; guard let mine = m.variable(g), !mine.gone else { return nil }; let p = picks(at: n, now), mode = m.mode(of: mine.set, p)
    guard let new = m.worth(v, p, now).flatMap({ m.fitting($0, mine.kind) }), new != m.worth(.link(g), p, now) else { return nil }
    var all = now?.worth ?? [:]; all[g, default: [:]][mode] = new; return PlayValues(all, now?.modes ?? [:], under: now?.under ?? [:]) }
  /// `Set variable mode`, for the page.
  public func choose(_ mode: GUID, for set: GUID, _ now: PlayValues?) -> PlayValues? {
    let m = scene.modes; guard m.modes(of: set).contains(where: { $0.id == mode }) else { return nil }; let was = now?.modes[set] ?? m.look[set] ?? page.p.modes?[set] ?? m.modes(of: set).first?.id
    guard was != mode else { return nil }; var all = now?.modes ?? [:]; all[set] = mode; var under = now?.under ?? [:]; under[set] = m.look[set] ?? page.p.modes?[set]; return PlayValues(now?.worth ?? [:], all, under: under) }
  /// Whether a condition is met. nil when it can't be worked out.
  public func meets(_ v: Modes.Value, at n: Node?, _ now: PlayValues?) -> Bool? { if case .bool(let b)? = scene.modes.worth(v, picks(at: n, now), now) { return b }; return nil }

  /// A copy shows another state now, `was` before. Variables that decide its properties are worth what the new state says.
  /// https://help.figma.com/hc/en-us/articles/14506587589399 (Prototype with variables and components)
  public func tell(_ n: Node, was: Int, _ now: PlayValues?) -> PlayValues? {
    let l = scene.variantLinks(n); guard !l.isEmpty, let to = state(n), to != was, let set = scene.setOf(to) else { return nil }
    let a = Scene.variant(scene.title(was)), b = Scene.variant(scene.title(to)), all = scene.defs(set); var out = now, did = false
    for k in l { guard let g = k.to, let axis = scene.axis(k, set, all), let new = b.first(where: { $0.0 == axis })?.1, new != a.first(where: { $0.0 == axis })?.1, let v = scene.modes.variable(g) else { continue }
      let value: Modes.Value; switch v.kind { case .text: value = .text(new); case .number: guard let d = Double(new) else { continue }; value = .number(d); case .bool: guard let b = Modes.Value.text(new).shows else { continue }; value = .bool(b); default: continue }
      if let next = self.set(g, to: value, at: n, out) { out = next; did = true } }
    return did ? out : nil }
  /// A state for a copy, with what its variables decide: of a remembered state only the rest counts.
  func fitting(_ n: Node, _ to: Int) -> Int {
    guard values != nil || scene.modes.numbers else { return to }; let l = scene.variantLinks(n); guard !l.isEmpty, let w = scene.modes.way(picks(at: n, values), values) else { return to }
    return scene.modes.followed(l, from: to, w) ?? to }

  // MARK: Other values
  /// What became of a stage that was made again.
  public struct Remade { public let stage: Stage
    /// The layers that stand for the ones before.
    public var heirs: [ObjectIdentifier: Node] = [:]
    /// Layers that weren't there or weren't shown before, or show another state.
    public var new: [Node] = []
    /// Where something looks different now.
    public var areas: [CGRect] = []
    /// How far the one before had come when its states and places were taken over, see `changes`.
    public internal(set) var seen = 0 }
  /// The same screen with other values, on the same page: states, scrolled frames and what is open over it stay as they are. The layers are other ones.
  public func again(_ v: PlayValues?) throws -> Remade { try again(v, room: room) }
  /// The same for a window of another size, see `Responsive.swift`.
  public func again(_ v: PlayValues?, room r: CGSize?) throws -> Remade { let m = try remade(v, room: r); m.stage.take(self); return m }
  /// This one was changed while another was made from it, or nobody needs that any more.
  public struct Outdated: Error {}
  /// The same, but the new one isn't on show yet: `take` does that. `rest` is asked often, so that the work can go on beside the window: it gives up the document for a moment, and says whether to go on.
  /// `fresh`: the design was changed. Then everything is drawn and its links are read again, and only the layers in `keep` get an heir: the others aren't even built until something draws them.
  public func remade(_ v: PlayValues?, room r: CGSize?, fresh anew: Bool = false, keep: [Node] = [], rest: (() -> Bool)? = nil) throws -> Remade {
    let lay = over.map(\.index), new = try Stage(after: self, v, r, rest: rest); if let rest, !rest() || over.map(\.index) != lay { throw Outdated() }
    // That was the long part, and states may have changed meanwhile. They are taken over from here on, as they are now.
    let then = changes; func on() throws { if let rest, !rest() || changes != then { throw Outdated() } }; var out = Remade(stage: new); out.seen = then
    /// The names that lead to each copy in another state and to each scrolled frame, by the frame they are in.
    let tops = [screen] + over.map(\.node); func way(_ n: Node) -> (top: Int, steps: [PlayMemory.Step])? { for (k, t) in tops.enumerated() where PlayMemory.within(n, t) { return PlayMemory.steps(n, from: t).map { (k, $0) } }; return nil }
    let states = turned.compactMap { n in way(n).flatMap { w in state(n).map { (w.top, w.steps, $0) } } }.sorted { $0.1.count < $1.1.count }, slid = moved.compactMap { m in way(m.node).map { ($0.top, $0.steps, m.at) } }
    for (k, steps, to) in states { try on(); let top = k == 0 ? new.screen : new.over[k - 1].node, f = PlayMemory.find(steps, top); guard f.whole, let now = new.state(f.node), scene.setOf(now) == scene.setOf(to) else { continue }; let s = new.fitting(f.node, to); if s != now { _ = try? new.show(f.node, s) } }
    for (k, steps, at) in slid { let f = PlayMemory.find(steps, k == 0 ? new.screen : new.over[k - 1].node); if f.whole { _ = new.scroll(f.node, to: at) } }
    new.hold(like: self)
    if anew {
      for (a, b) in Swift.zip(tops, [new.screen] + new.over.map(\.node)) { out.heirs[ObjectIdentifier(a)] = b }
      for n in keep + sticky.values.compactMap(\.node.node) { try on(); guard out.heirs[ObjectIdentifier(n)] == nil, let (k, steps) = way(n) else { continue }; let f = PlayMemory.find(steps, k == 0 ? new.screen : new.over[k - 1].node); if f.whole { out.heirs[ObjectIdentifier(n)] = f.node } }
      new.learned([], like: self, out.heirs); return out }
    var fresh: [Node] = []
    func pair(_ a: Node, _ b: Node, _ seen: Bool) throws {
      try on(); out.heirs[ObjectIdentifier(a)] = b; new.inherit(a, b, from: self); let was = a.p.visible != false, now = b.p.visible != false, here = seen && was && now
      if seen, was != now { out.areas.append(was ? area(a) : new.area(b)); if now { fresh.append(b) } }
      let same = state(a) == state(b)
      if here, !same { out.areas += [area(a), new.area(b)]; fresh.append(b) } else if here, !a.p.looksLike(b.p) || a.p.words != b.p.words { out.areas += [area(a), new.area(b)] }
      guard same, a.loaded, a.hasChildren || b.hasChildren else { return }; let x = a.children, y = b.children
      if x.count == y.count, Swift.zip(x, y).allSatisfy({ $0.index == $1.index }) { for (p, q) in Swift.zip(x, y) { try pair(p, q, here) }; return }
      if here { out.areas += [area(a), new.area(b)] }; var spare = Dictionary(grouping: x, by: \.index); for q in y { if let p = spare[q.index]?.popLast() { try pair(p, q, here) } else if here { fresh.append(q) } } }
    for (a, b) in Swift.zip(tops, [new.screen] + new.over.map(\.node)) { try pair(a, b, true) }
    out.new = fresh; new.learned(fresh, like: self, out.heirs); return out }
}

extension Stage {
  /// A copy that showed `to` only for as long as the pointer was there goes back to `back`. What changed meanwhile for another reason stays.
  public func returning(_ now: Int, from to: Int, to back: Int) -> Int? {
    if now == to { return back }; let a = Scene.variant(scene.title(back)), b = Scene.variant(scene.title(to)), n = Scene.variant(scene.title(now)), want = a.filter { x in !b.contains { $0 == x } }
    guard !want.isEmpty, want.allSatisfy({ x in n.contains { y in y.0 == x.0 && b.contains { $0 == y } } }), let i = scene.variant(now, want.map { (axis: $0.0, value: $0.1) }), i != now else { return nil }; return i }
}
extension PlayValues {
  /// For tests: "count = 3 (Day)", and the page's modes.
  public func words(_ m: Modes) -> [String] {
    worth.flatMap { g, l in l.map { k, v in "\(m.name(g) ?? "?") = \(m.say(v))" + (m.variable(g)?.set.flatMap { s in m.modes(of: s).count > 1 ? m.modes(of: s).first { $0.id == k }.map { " (\($0.name))" } : nil } ?? "") } }.sorted() + modes.map { s, k in "\(m.name(s) ?? "?"): \(m.modes(of: s).first { $0.id == k }?.name ?? "?")" }.sorted() }
}

extension Painter {
  /// What looks different, with everything blurred that it shows through. Nothing when the screen has another size now: then all of it is drawn again.
  public func widened(_ r: Stage.Remade, from o: Stage) -> Stage.Remade {
    var r = r; guard r.stage.size == o.size else { r.areas = []; return r }; var l = r.areas.filter { !$0.isNull }
    // Looking that up for hundreds of small areas takes longer than drawing one large one.
    if l.count > 32 { l = [l.reduce(CGRect.null) { $0.union($1) }] }; r.areas = affected(l); return r }
}
