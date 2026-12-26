import CoreGraphics
import Foundation

/// What happens in a prototype when a layer is used.
public struct Link {
  public enum Event: String { case click = "ON_CLICK", wait = "AFTER_TIMEOUT", hover = "ON_HOVER", press = "ON_PRESS", down = "MOUSE_DOWN", up = "MOUSE_UP", enter = "MOUSE_ENTER", leave = "MOUSE_LEAVE", mouseIn = "MOUSE_IN", mouseOut = "MOUSE_OUT", drag = "DRAG", key = "ON_KEY_DOWN"
    /// Moments of a video, which Fugma shows but can't change or play.
    case hit = "ON_MEDIA_HIT", ended = "ON_MEDIA_END"
    public var video: Bool { self == .hit || self == .ended } }
  public enum Kind { case go, over, swap, state, scroll, back, close, url(String)
    /// A variable gets a value, a set of variables another mode, or something happens only when a condition is met, see `LinkVariables.swift`. These are played, never written.
    case set(GUID, Modes.Value), mode(GUID, GUID), when([Block]) }
  public struct Action { public var kind: Kind, target: Int? = nil, move = "INSTANT_TRANSITION", time = 0.0, curve = "OUT_CUBIC", bezier: [CGFloat] = [], offset: CGPoint? = nil, keepsPlace = false
    /// Puts back how far things were scrolled, the states of components, and videos.
    public var resetsPlaces = false, resetsStates = false, resetsVideos = false
    /// Layers that are on both screens move by themselves, while the rest slides or is pushed.
    public var matches = false
    /// From before prototypes kept states and places by themselves. Then `keepsPlace` counts, else what is put back.
    public var older = false
    public init(kind k: Kind, target t: Int? = nil) { kind = k; target = t } }
  public var event: Event, wait = 0.0, keys: [Int] = [], actions: [Action] = []
  public init(event e: Event) { event = e }
  /// See `Action.older`.
  public var older = false
  /// The keys are buttons of a gamepad, which have numbers of their own.
  public var pad = false
  /// A step that should lead to a screen and can't: the screen is gone from the file, or none was ever chosen.
  public enum Lost { case gone, unset }
  public var lost: Lost?
  /// Whether it does more than change how something looks.
  public var leads: Bool { every.contains { switch $0.kind { case .state, .set, .mode, .when: return false; default: return true } } }
  /// Done with a finger or the mouse button, so someone would try it.
  public var pushed: Bool { [.click, .press, .down, .up, .drag].contains(event) }
}
/// A place where a prototype starts.
public struct Start { public let name: String, screen: Int; public var about = "" }

extension Scene {
  private typealias Raw = (id: Data?, f: [String: Data])
  private func list(_ d: Data?) throws -> [Raw] { try items("PrototypeInteraction", d).map { let f = try fields("PrototypeInteraction", $0); return (f["id"], f) } }
  private func gone(_ r: Raw) -> Bool { r.f["isDeleted"].map { $0.first != 0 } ?? false }
  /// Adds what a copy changes: links are told apart by their id, and one can be taken away or lead somewhere else.
  /// The copy's own ones come before the component's, as in Figma, so that a click does what the copy says.
  private func merge(_ base: inout [Raw], _ d: Data?, not other: Set<Data>) throws {
    var at = 0; for r in try list(d) {
      if let k = base.firstIndex(where: { $0.id != nil && $0.id == r.id }) {
        if gone(r) { base.remove(at: k); if k < at { at -= 1 }; continue }
        var f = base[k].f; for (n, v) in r.f { if n == "actions" { f[n] = try joined(f[n], v) } else if n == "event", let was = f[n] { f[n] = try trigger(was, v) } else { f[n] = v } }; base[k].f = f
      } else if !gone(r), r.id.map({ !other.contains($0) }) ?? true, r.f["event"] != nil { base.insert(r, at: at); at += 1 } }
  }
  /// So does a trigger. An empty one says that nothing about it is different. One of another kind takes nothing over.
  private func trigger(_ a: Data, _ b: Data) throws -> Data {
    let x = try fields("PrototypeEvent", a), y = try fields("PrototypeEvent", b); guard y["interactionType"] == nil || y["interactionType"] == x["interactionType"] else { return b }
    return y.allSatisfy { x[$0.key] == $0.value } ? a : try rewrite("PrototypeEvent", a, y.mapValues { .some($0) }) }
  /// Actions that only say what is different keep the rest.
  private func joined(_ a: Data?, _ b: Data) throws -> Data {
    let x = try items("PrototypeAction", a), y = try items("PrototypeAction", b)
    return encoded(list: try y.enumerated().map { k, d in let n = try fields("PrototypeAction", d); guard n["connectionType"] == nil, x.indices.contains(k) else { return d }; return try rewrite("PrototypeAction", x[k], n.mapValues { .some($0) }) }) }
  private func ids(_ i: Int) throws -> [Data] { try list(own(i)["prototypeInteractions"]).compactMap(\.id) }
  /// What has been read for other layers already. A copy lists its changes for everything inside it, and all states of a component are asked for each copy.
  public final class LinkMemory { public init() {}; fileprivate var changes: [Int: [(path: [GUID], links: Data)]] = [:], states: [Int: [(state: Int, ids: [Data])]] = [:] }
  private func changes(_ i: Int, _ f: [String: Data]?, _ m: LinkMemory) throws -> [(path: [GUID], links: Data)] {
    if let l = m.changes[i] { return l }
    let l = try overrides(f ?? own(i)).compactMap { e in try fields("NodeChange", e.data)["prototypeInteractions"].map { (path: e.path, links: $0) } }; m.changes[i] = l; return l }
  private func states(_ set: Int, _ m: LinkMemory) throws -> [(state: Int, ids: [Data])] {
    if let l = m.states[set] { return l }; let l = try inside(set).filter { kind($0) == "SYMBOL" }.map { (state: $0, ids: try ids($0)) }; m.states[set] = l; return l }

  /// The links of a layer, with those of its component and what the copies around it change.
  /// `name` gives the id that the copies around a layer know it by.
  /// Also those that lead nowhere, which have no actions.
  /// What was added to a copy goes before what its state does by itself with the same trigger. Only keys and drags can each do something else.
  func links(_ n: Node, _ memory: LinkMemory, _ name: (Node) throws -> GUID) throws -> [Link] {
    let l = try rawLinks(n, memory, name).compactMap { r in try link(r.f, empty: true).map { (id: r.id, link: $0) } }; guard l.count > 1, let s = component(of: n), let set = setOf(s) else { return l.map(\.link) }
    let its = Set(try states(set, memory).first { $0.state == s }?.ids ?? []); func isIts(_ d: Data?) -> Bool { d.map(its.contains) ?? false }
    let mine = Set(l.filter { !isIts($0.id) && !$0.link.actions.isEmpty }.map(\.link.event)).subtracting([.key, .drag, .hit]); return l.filter { !isIts($0.id) || !mine.contains($0.link.event) }.map(\.link) }
  /// The same, still encoded, with their ids. For changing them.
  func rawLinks(_ n: Node, _ memory: LinkMemory, _ name: (Node) throws -> GUID) throws -> [(id: Data?, f: [String: Data])] {
    let mine = try own(n.index); var out: [Raw] = [], other = Set<Data>()
    if let s = component(of: n) {
      out = try list(own(s)["prototypeInteractions"]); let here = Set(out.compactMap(\.id))
      // A copy repeats the links of the state it was drawn in. They go when another state is shown.
      if let set = setOf(s) { for k in try states(set, memory) where k.state != s { other.formUnion(k.ids) } }; other.subtract(here)
      let names = try selves(s) + (try load(n.index).symbol.flatMap { byGUID[$0] }.map(selves) ?? []), says = try changes(n.index, mine, memory).filter { names.contains($0.path) }
      // The record repeats what the component had when the copy was last written. Only what the entry of the copy itself names is its own: the component may have changed since, or lost a link.
      let its = Set(try says.flatMap { try list($0.links).filter { $0.f["event"] != nil }.compactMap(\.id) }).subtracting(here); if !its.isEmpty { try merge(&out, encoded(list: items("PrototypeInteraction", mine["prototypeInteractions"]).filter { try linkID($0).map(its.contains) ?? false }), not: other) }
      for e in says { try merge(&out, e.links, not: other) }
    } else { out = try list(mine["prototypeInteractions"]) }
    if n.insideInstance {
      var path = [try name(n)], k = n.nearest
      while let c = k { for e in try changes(c.index, nil, memory) where e.path == path { try merge(&out, e.links, not: other) }; path.insert(try name(c), at: 0); k = c.insideInstance ? c.nearest : nil } }
    return out.filter { !gone($0) }
  }
  private func number(_ d: Data?) throws -> Double { try d.map { Double(try read($0) { try $0.float() }) } ?? 0 }
  private func word(_ type: String, _ d: Data?) throws -> String? { guard let d, let i = doc.schema.index[type] else { return nil }; let v = try read(d) { try $0.varuint() }; return doc.schema.defs[i].fields.first { $0.id == v }?.name }
  /// `empty` also gives links that lead nowhere yet.
  func link(_ f: [String: Data], empty: Bool = false) throws -> Link? {
    guard let e = try f["event"].map({ try fields("PrototypeEvent", $0) }), let w = try word("InteractionType", e["interactionType"]), let on = Link.Event(rawValue: w) else { return nil }
    var l = Link(event: on); l.wait = try number(e["transitionTimeout"]); if l.wait == 0 { l.wait = try number(e["interactionDuration"]) }
    if on == .hit { l.wait = try number(e["mediaHitTime"]) }
    l.older = try isOlder(f)
    if let k = e["keyTrigger"] { l.keys = try fields("KeyTrigger", k)["keyCodes"].map { try read($0) { try $0.list { let v = try $0.varuint(); return v >> 1 ^ -(v & 1) } } } ?? []; l.pad = try word("TriggerDevice", fields("KeyTrigger", k)["triggerDevice"]).map { $0 != "KEYBOARD" } ?? false }
    for d in try items("PrototypeAction", f["actions"]) { let a = try fields("PrototypeAction", d); if var x = try action(a) ?? played(a) { x.older = l.older; l.actions.append(x) } else if l.lost != .gone, let why = try lost(a) { l.lost = why } }
    return l.actions.isEmpty && !empty ? nil : l
  }
  /// Why a step leads nowhere. nil for one that is no link to a screen.
  private func lost(_ a: [String: Data]) throws -> Link.Lost? {
    guard try word("ConnectionType", a["connectionType"]) == "INTERNAL_NODE", try word("NavigationType", a["navigationType"]) != "SWAP_STATE" else { return nil }
    return a["transitionNodeID"] == nil ? .unset : .gone }
  /// The other screens that anything on this one leads to. Reads the records only, builds nothing.
  func goals(of i: Int) -> Set<Int> {
    var out = Set<Int>(), seen = Set<Int>(), todo = [i]
    func add(_ d: Data?) { guard d != nil else { return }; for r in (try? list(d)) ?? [] where !gone(r) { for a in (try? link(r.f))?.every ?? [] { switch a.kind { case .go, .over, .swap: if let t = a.target, case let s = screen(of: t), s != i { out.insert(s) }; default: break } } } }
    while let k = todo.popLast() { guard seen.insert(k).inserted, let f = try? own(k) else { continue }; add(f["prototypeInteractions"])
      if kind(k) == "INSTANCE" { for e in (try? overrides(f)) ?? [] { if let g = try? fields("NodeChange", e.data) { add(g["prototypeInteractions"]) } }
        if let s = (try? load(k)).flatMap({ $0.swapped ?? $0.symbol }).flatMap({ byGUID[$0] }) { todo.append(s) } }
      todo += inside(k) }
    return out }
  /// Whether anything on a screen leads to another one. Reads the records only, builds nothing.
  public func leadsOn(_ i: Int) -> Bool {
    var seen = Set<Int>(), todo = [i]
    func live(_ d: Data?) -> Bool { d != nil && ((try? list(d)) ?? []).contains { r in !gone(r) && (try? link(r.f))?.every.contains { switch $0.kind { case .go, .over, .swap: return $0.target.map { screen(of: $0) != i } ?? false; default: return false } } == true } }
    while let k = todo.popLast() { guard seen.insert(k).inserted, let f = try? own(k) else { continue }; if live(f["prototypeInteractions"]) { return true }
      if kind(k) == "INSTANCE" { for e in (try? overrides(f)) ?? [] { if let g = try? fields("NodeChange", e.data), live(g["prototypeInteractions"]) { return true } }
        if let s = (try? load(k)).flatMap({ $0.swapped ?? $0.symbol }).flatMap({ byGUID[$0] }) { todo.append(s) } }
      todo += inside(k) }
    return false }
  func action(_ a: [String: Data]) throws -> Link.Action? {
    let to = try a["transitionNodeID"].map { try read($0) { try $0.guid() } }.flatMap { byGUID[$0] }.flatMap { isGone($0) ? nil : $0 }; let kind: Link.Kind
    switch try word("ConnectionType", a["connectionType"]) ?? "NONE" {
    case "INTERNAL_NODE": guard to != nil else { return nil }
      switch try word("NavigationType", a["navigationType"]) ?? "NAVIGATE" { case "OVERLAY": kind = .over; case "SWAP": kind = .swap; case "SWAP_STATE": kind = .state; case "SCROLL_TO": kind = .scroll; default: kind = .go }
    case "BACK": kind = .back
    case "CLOSE": kind = .close
    case "URL": guard let u = try a["connectionURL"].map({ try read($0) { try $0.string() } }), !u.isEmpty else { return nil }; kind = .url(u)
    default: return nil }
    var x = Link.Action(kind: kind, target: to); x.move = try word("TransitionType", a["transitionType"]) ?? x.move; x.time = try number(a["transitionDuration"]); x.curve = try word("EasingType", a["easingType"]) ?? x.curve
    x.bezier = try a["easingFunction"].map { try read($0) { try $0.list { try $0.float() } } } ?? []; x.offset = try a["overlayRelativePosition"].map { try read($0) { try $0.point() } }
    func on(_ k: String) -> Bool { a[k]?.first == 1 }; x.resetsPlaces = on("transitionResetScrollPosition"); x.resetsStates = on("transitionResetInteractiveComponents"); x.resetsVideos = on("transitionResetVideoPosition"); x.matches = on("transitionShouldSmartAnimate")
    x.keepsPlace = on("transitionPreserveScroll"); return x
  }

  /// Where the prototypes of a page start, in the designer's order.
  public func flows(_ page: Int) -> [Start] {
    var out: [(String, Start)] = []
    func look(_ i: Int, _ deep: Int) { for k in inside(i) { if let d = try? own(k)["prototypeStartingPoint"], let f = try? fields("PrototypeStartingPoint", d), let p = f["position"], let o = try? read(p, { try $0.string() }), !o.isEmpty { out.append((o, Start(name: (try? f["name"].map { try read($0) { try $0.string() } }) ?? title(k), screen: k, about: (try? f["description"].map { try read($0) { try $0.string() } }) ?? ""))) }; if kind(k) == "SECTION", deep < 4 { look(k, deep + 1) } } }
    look(pages[page], 0); return out.sorted { $0.0.utf8.lexicographicallyPrecedes($1.0.utf8) }.map(\.1)
  }
  /// The screen that a layer is on, for links that lead to something inside one.
  public func screen(of i: Int) -> Int { var k = i, n = 0; while n < 200, let p = parent(k), !["CANVAS", "SECTION"].contains(kind(p)) { k = p; n += 1 }; return k }
}
