import CoreGraphics
import Foundation

/// What happens in a prototype when a layer is used.
public struct Link {
  public enum Event: String { case click = "ON_CLICK", wait = "AFTER_TIMEOUT", hover = "ON_HOVER", press = "ON_PRESS", down = "MOUSE_DOWN", up = "MOUSE_UP", enter = "MOUSE_ENTER", leave = "MOUSE_LEAVE", mouseIn = "MOUSE_IN", mouseOut = "MOUSE_OUT", drag = "DRAG", key = "ON_KEY_DOWN" }
  public enum Kind { case go, over, swap, state, scroll, back, close, url(String) }
  public struct Action { public var kind: Kind, target: Int? = nil, move = "INSTANT_TRANSITION", time = 0.0, curve = "OUT_CUBIC", bezier: [CGFloat] = [], offset: CGPoint? = nil, keepsPlace = false }
  public var event: Event, wait = 0.0, keys: [Int] = [], actions: [Action] = []
}
/// A place where a prototype starts.
public struct Start { public let name: String, screen: Int }

extension Scene {
  private typealias Raw = (id: Data?, f: [String: Data])
  private func list(_ d: Data?) throws -> [Raw] { try items("PrototypeInteraction", d).map { let f = try fields("PrototypeInteraction", $0); return (f["id"], f) } }
  private func gone(_ r: Raw) -> Bool { r.f["isDeleted"].map { $0.first != 0 } ?? false }
  /// Adds what a copy changes: links are told apart by their id, and one can be taken away or lead somewhere else.
  private func merge(_ base: inout [Raw], _ d: Data?, not other: Set<Data>) throws {
    for r in try list(d) {
      if let k = base.firstIndex(where: { $0.id != nil && $0.id == r.id }) {
        if gone(r) { base.remove(at: k); continue }
        var f = base[k].f; for (n, v) in r.f { if n == "actions" { f[n] = try joined(f[n], v) } else { f[n] = v } }; base[k].f = f
      } else if !gone(r), r.id.map({ !other.contains($0) }) ?? true, r.f["event"] != nil { base.append(r) } }
  }
  /// Actions that only say what is different keep the rest.
  private func joined(_ a: Data?, _ b: Data) throws -> Data {
    let x = try items("PrototypeAction", a), y = try items("PrototypeAction", b)
    return encoded(list: try y.enumerated().map { k, d in let n = try fields("PrototypeAction", d); guard n["connectionType"] == nil, x.indices.contains(k) else { return d }; return try rewrite("PrototypeAction", x[k], n.mapValues { .some($0) }) }) }
  private func ids(_ i: Int) throws -> [Data] { try list(own(i)["prototypeInteractions"]).compactMap(\.id) }

  /// The links of a layer, with those of its component and what the copies around it change.
  /// `name` gives the id that the copies around a layer know it by.
  func links(_ n: Node, _ name: (Node) throws -> GUID) throws -> [Link] {
    let mine = try own(n.index); var out: [Raw] = [], other = Set<Data>()
    if let s = component(of: n) {
      out = try list(own(s)["prototypeInteractions"]); let here = Set(out.compactMap(\.id))
      // A copy repeats the links of the state it was drawn in. They go when another state is shown.
      for k in setOf(s).map(inside) ?? [] where k != s && kind(k) == "SYMBOL" { other.formUnion(try ids(k)) }; other.subtract(here)
      try merge(&out, mine["prototypeInteractions"], not: other)
      let names = try selves(s) + (try load(n.index).symbol.flatMap { byGUID[$0] }.map(selves) ?? [])
      for e in try overrides(mine) where names.contains(e.path) { try merge(&out, fields("NodeChange", e.data)["prototypeInteractions"], not: other) }
    } else { out = try list(mine["prototypeInteractions"]) }
    if n.insideInstance {
      var path = [try name(n)], k = n.nearest
      while let c = k { for e in try overrides(own(c.index)) where e.path == path { try merge(&out, fields("NodeChange", e.data)["prototypeInteractions"], not: other) }; path.insert(try name(c), at: 0); k = c.insideInstance ? c.nearest : nil } }
    return try out.compactMap { gone($0) ? nil : try link($0.f) }
  }
  private func number(_ d: Data?) throws -> Double { try d.map { Double(try read($0) { try $0.float() }) } ?? 0 }
  private func word(_ type: String, _ d: Data?) throws -> String? { guard let d, let i = doc.schema.index[type] else { return nil }; let v = try read(d) { try $0.varuint() }; return doc.schema.defs[i].fields.first { $0.id == v }?.name }
  private func link(_ f: [String: Data]) throws -> Link? {
    guard let e = try f["event"].map({ try fields("PrototypeEvent", $0) }), let w = try word("InteractionType", e["interactionType"]), let on = Link.Event(rawValue: w) else { return nil }
    var l = Link(event: on); l.wait = try number(e["transitionTimeout"]); if l.wait == 0 { l.wait = try number(e["interactionDuration"]) }
    if let k = e["keyTrigger"] { l.keys = try fields("KeyTrigger", k)["keyCodes"].map { try read($0) { try $0.list { let v = try $0.varuint(); return v >> 1 ^ -(v & 1) } } } ?? [] }
    for d in try items("PrototypeAction", f["actions"]) { let a = try fields("PrototypeAction", d); if let x = try action(a) { l.actions.append(x) } }
    return l.actions.isEmpty ? nil : l
  }
  private func action(_ a: [String: Data]) throws -> Link.Action? {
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
    x.keepsPlace = a["transitionPreserveScroll"]?.first == 1; return x
  }

  /// Where the prototypes of a page start, in the designer's order.
  public func flows(_ page: Int) -> [Start] {
    var out: [(String, Start)] = []
    func look(_ i: Int, _ deep: Int) { for k in inside(i) { if let d = try? own(k)["prototypeStartingPoint"], let f = try? fields("PrototypeStartingPoint", d), let p = f["position"], let o = try? read(p, { try $0.string() }), !o.isEmpty { out.append((o, Start(name: (try? f["name"].map { try read($0) { try $0.string() } }) ?? title(k), screen: k))) }; if kind(k) == "SECTION", deep < 4 { look(k, deep + 1) } } }
    look(pages[page], 0); return out.sorted { $0.0.utf8.lexicographicallyPrecedes($1.0.utf8) }.map(\.1)
  }
  /// The screen that a layer is on, for links that lead to something inside one.
  public func screen(of i: Int) -> Int { var k = i; while let p = parent(k), !["CANVAS", "SECTION"].contains(kind(p)) { k = p }; return k }
}
