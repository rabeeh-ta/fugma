import CoreGraphics
import Foundation

/// What a prototype remembers while it plays: the states of its components, and how far its frames were scrolled.
/// A screen opens as it was left. Layers with the same name in the same place of other screens share it: what was done last to one of them counts.
/// https://help.figma.com/hc/en-us/articles/14397859494295 and /360051747774
public final class PlayMemory {
  public init() {}
  /// Which of it the screen that a link opens takes over. What isn't taken over is as the design has it.
  public struct Takes: Equatable {
    /// What was done to the screen itself, and what was done to its matches on others.
    public var ownPlaces = true, sharedPlaces = true, ownStates = true, sharedStates = true
    /// The next screen is scrolled as far as this one, whatever they are called.
    public var anyName = false
    /// The link puts back what the design has, and what was remembered no longer counts.
    public var resetsPlaces = false, resetsStates = false
    public init() {}
    /// Links from before 24 May 2023 share places only when they say so, and never states. What was scrolled on the next screen starts again at the top.
    public init(_ a: Link.Action) {
      if a.older { ownPlaces = false; sharedPlaces = a.keepsPlace; anyName = a.keepsPlace; sharedStates = false; return }
      if a.resetsPlaces { ownPlaces = false; sharedPlaces = false; resetsPlaces = true }; if a.resetsStates { ownStates = false; sharedStates = false; resetsStates = true } } }

  /// The names that lead to a layer, each with its number among those that are called the same. The first screen or frame isn't one of them.
  struct Step: Hashable { let name: String, nth: Int }
  /// The same place on every screen. Screens themselves share only with those of the same kin.
  fileprivate struct Way: Hashable { var root: String?, steps: [Step] }
  fileprivate struct Own: Hashable { let top: Int, steps: [Step] }
  private var states: [Own: GUID] = [:], shared: [Way: GUID] = [:], places: [Own: CGPoint] = [:], sharedPlaces: [Way: CGPoint] = [:]
  /// All of it at one moment, to go back to when something turns out not to have happened.
  public struct Moment { fileprivate let states: [Own: GUID], shared: [Way: GUID], places: [Own: CGPoint], sharedPlaces: [Way: CGPoint] }
  public var moment: Moment { get { Moment(states: states, shared: shared, places: places, sharedPlaces: sharedPlaces) } set { states = newValue.states; shared = newValue.shared; places = newValue.places; sharedPlaces = newValue.sharedPlaces } }
  public func clear() { states = [:]; shared = [:]; places = [:]; sharedPlaces = [:] }

  /// Screens match when they have the same name, or the same words before the first slash.
  static func kin(_ s: String) -> String { s.firstIndex(of: "/").map { s[..<$0].trimmingCharacters(in: .whitespaces) + "/" } ?? s }
  private func way(_ top: Node, _ l: [Step], _ s: Scene) -> Way { Way(root: l.isEmpty ? Self.kin(s.title(top.index)) : nil, steps: l) }
  static func steps(_ n: Node, from top: Node) -> [Step]? {
    var l: [Step] = [], k = n
    while k !== top { guard let p = k.parent, p !== k else { return nil }; let name = k.p.name ?? ""; var nth = 0; for c in p.children { if c === k { break }; if c.p.name == name { nth += 1 } }; l.append(.init(name: name, nth: nth)); k = p }
    return l.reversed() }
  /// The layer there, or how far the names lead.
  static func find(_ l: [Step], _ top: Node) -> (node: Node, whole: Bool) {
    var at = top; for s in l { var nth = 0, next: Node?; if at.hasChildren { for c in at.children where c.p.name == s.name { if nth == s.nth { next = c; break }; nth += 1 } }; guard let next else { return (at, false) }; at = next }
    return (at, true) }
  private func tops(_ st: Stage) -> [Node] { [st.screen] + st.over.map(\.node) }
  private func top(_ n: Node, _ st: Stage) -> Node? { var k = n; while let p = k.parent, p !== k { if p === st.page { return k }; k = p }; return nil }

  // MARK: Noting
  /// A component shows another state now, for longer than the pointer is on it. What only a clock did is shared where somebody did something before.
  public func note(_ st: Stage, _ n: Node, _ to: Int, byHand: Bool = true) {
    guard let t = top(n, st), let l = Self.steps(n, from: t) else { return }; let g = st.scene.guid(of: to), w = way(t, l, st.scene); states[Own(top: t.index, steps: l)] = g; if byHand || shared[w] != nil { shared[w] = g } }
  /// How far everything on a screen is scrolled now. `at` is for the screen as a whole.
  public func leave(_ st: Stage, at: CGPoint) {
    let t = st.screen, o = Own(top: t.index, steps: []), w = way(t, [], st.scene), p = CGPoint(x: max(at.x, 0), y: max(at.y, 0)); if p != .zero || places[o] != nil { places[o] = p }; if p != .zero || sharedPlaces[w] != nil { sharedPlaces[w] = p }
    leave(st) }
  /// The same for the frames that scroll, also in what is open over the screen.
  public func leave(_ st: Stage) {
    var now = st.moved, seen = Set(now.map { ObjectIdentifier($0.node) }); func still(_ n: Node) { if seen.insert(ObjectIdentifier(n)).inserted { now.append((n, .zero)) } }
    // Those that were scrolled once and are back at the start.
    for t in tops(st) { for k in places.keys where k.top == t.index && !k.steps.isEmpty { let f = Self.find(k.steps, t); if f.whole { still(f.node) } }; for w in sharedPlaces.keys where w.root == nil { let f = Self.find(w.steps, t); if f.whole { still(f.node) } } }
    for (n, at) in now { guard let t = top(n, st), let l = Self.steps(n, from: t), !l.isEmpty else { continue }; places[Own(top: t.index, steps: l)] = at; sharedPlaces[Way(root: nil, steps: l)] = at } }

  // MARK: Opening
  public struct Arrived { /// How far the screen as a whole is scrolled.
    public var at = CGPoint.zero
    /// What has to be drawn again, and whether layers were made again.
    public var area = CGRect.null, remade = false }
  /// Brings a screen, or the frame `over` that is open over it, to how it should be now, whatever it was like. `from`: the screen the link is on.
  public func arrive(_ st: Stage, over: Int? = nil, _ t: Takes, from: Int? = nil) -> Arrived {
    var out = Arrived(); let s = st.scene; func root() -> Node? { over == nil ? st.screen : st.over.last { $0.index == over }?.node }
    guard let first = root() else { return out }; let id = first.index
    func wants(_ n: Node, _ r: Node, _ was: Int) -> Int { guard let l = Self.steps(n, from: r) else { return was }
      let g = (t.sharedStates ? shared[way(r, l, s)] : nil) ?? (t.ownStates ? states[Own(top: id, steps: l)] : nil); guard let i = g.flatMap({ s.byGUID[$0] }), !s.isGone(i), let set = s.setOf(i), s.setOf(was) == set else { return st.fitting(n, was) }; return st.fitting(n, i) }
    // From the outside in: another state of a component may be what holds the next one.
    let ways = ((t.sharedStates ? shared.keys.filter { $0.root == nil || $0.root == Self.kin(s.title(id)) }.map(\.steps) : []) + (t.ownStates ? states.keys.filter { $0.top == id }.map(\.steps) : [])).sorted { $0.count < $1.count }
    for _ in 0..<6 { var did = false
      func turn(_ n: Node, _ to: Int) { if st.state(n) != to, let r = (try? st.show(n, to)) ?? nil { out.area = out.area.union(r.area); out.remade = true; did = true } }
      for l in ways { guard let r = root() else { break }; let f = Self.find(l, r); if f.whole, let was = st.design(f.node) { turn(f.node, wants(f.node, r, was)) } }
      for n in st.turned { if let r = root(), Self.within(n, r), let was = st.design(n) { turn(n, wants(n, r, was)) } }
      if !did { break } }
    guard let r = root() else { return out }
    // What nobody remembers isn't there either when a component comes back to the state it is in.
    if !ways.contains(where: { let f = Self.find($0, r); return !f.whole && (f.node.p.type == "INSTANCE" || f.node.insideInstance) }) { st.unseen(in: id) }
    func place(_ n: Node, _ at: CGPoint) { if st.offset(n) != at, let a = st.scroll(n, to: at) { out.area = out.area.union(a) } }
    func goal(_ l: [Step]) -> CGPoint { (t.sharedPlaces ? sharedPlaces[way(r, l, s)] : nil) ?? (t.ownPlaces ? places[Own(top: id, steps: l)] : nil) ?? .zero }
    for (n, _) in st.moved where Self.within(n, r) { if let l = Self.steps(n, from: r), !l.isEmpty { place(n, goal(l)) } }
    for l in (t.sharedPlaces ? sharedPlaces.keys.filter { $0.root == nil }.map(\.steps) : []) + (t.ownPlaces ? places.keys.filter { $0.top == id && !$0.steps.isEmpty }.map(\.steps) : []) { let f = Self.find(l, r); if f.whole { place(f.node, goal(l)) } }
    if over == nil { out.at = t.anyName ? from.flatMap { places[Own(top: $0, steps: [])] } ?? .zero : goal([]) }; return out }
  /// A component on a screen shows another state now: the copies in it are as they were left, here or in a match, and those that nobody touched are as in the design. Returns what has to be drawn again.
  public func inside(_ st: Stage, _ n: Node) -> CGRect {
    var box = CGRect.null; let s = st.scene; guard let t = top(n, st), let at = Self.steps(n, from: t) else { return box }
    let ways = Set(shared.keys.filter { $0.root == nil }.map(\.steps) + states.keys.filter { $0.top == t.index }.map(\.steps)).filter { $0.count > at.count && $0.starts(with: at) }.sorted { $0.count < $1.count }
    for l in ways { let f = Self.find(l, t); guard f.whole, let was = st.design(f.node), let g = shared[Way(root: nil, steps: l)] ?? states[Own(top: t.index, steps: l)], let i = s.byGUID[g], !s.isGone(i), let set = s.setOf(i), s.setOf(was) == set else { continue }; let to = st.fitting(f.node, i); guard st.state(f.node) != to else { continue }
      if let r = (try? st.show(f.node, to)) ?? nil { box = box.union(r.area) } }
    return box }
  static func within(_ n: Node, _ top: Node) -> Bool { var k: Node? = n; while let q = k { if q === top { return true }; if q.parent === q { return false }; k = q.parent }; return false }
  /// A link put this back to what the design has. That is the last thing that happened to it, so it counts for its matches too.
  public func forget(_ st: Stage, in n: Node, places p: Bool, states q: Bool) {
    guard p || q, let t = top(n, st), let at = Self.steps(n, from: t) else { return }; let kin = Self.kin(st.scene.title(t.index))
    // A name may lead into a state that isn't shown now.
    func meant(_ w: Way) -> Bool { if let r = w.root { return at.isEmpty && r == kin }; guard w.steps.starts(with: at) else { return false }; let f = Self.find(w.steps, t); return f.whole || f.node.p.type == "INSTANCE" || f.node.insideInstance }
    func clear<V>(_ own: inout [Own: V], _ all: inout [Way: V]) { let gone = Set(all.keys.filter(meant)), steps = Set(gone.filter { $0.root == nil }.map(\.steps)); all = all.filter { !gone.contains($0.key) }
      own = own.filter { k, _ in !(k.top == t.index && k.steps.starts(with: at)) && !steps.contains(k.steps) && !(k.steps.isEmpty && at.isEmpty && Self.kin(st.scene.title(k.top)) == kin) } }
    if q { clear(&states, &shared) }; if p { clear(&places, &sharedPlaces) } }
}

extension Stage {
  /// Shows another state because a link says so. What scrolls inside stays as far as it was where the new state has it too, unless the link puts that back, or the states of the copies inside.
  public func change(_ n: Node, _ to: Int, _ a: Link.Action?) throws -> (node: Node, area: CGRect)? {
    let was = a.map { $0.older || $0.resetsPlaces } == true ? [] : moved.filter { $0.node !== n && PlayMemory.within($0.node, n) }.compactMap { m in PlayMemory.steps(m.node, from: n).map { (steps: $0, at: m.at) } }
    guard var r = try show(n, to) else { return nil }
    if a?.resetsStates == true { for _ in 0..<6 { let l = turned.filter { $0 !== r.node && PlayMemory.within($0, r.node) }; if l.isEmpty { break }; for k in l where holds(k) { if let to = design(k), let q = try show(k, to) { r.area = r.area.union(q.area) } } } }
    for w in was { let f = PlayMemory.find(w.steps, r.node); if f.whole, let b = scroll(f.node, to: w.at) { r.area = r.area.union(b) } }
    return r }
}
