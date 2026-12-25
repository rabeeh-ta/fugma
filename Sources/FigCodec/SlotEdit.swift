import Foundation
import CoreGraphics

/// What a copy has in a slot is kept beside the pages: a frame with the layers, on the page that files keep out of sight, and the copy names it as the
/// value of the slot. A slot nobody filled shows what the component has there. Before such layers are moved, added or taken away, the copy gets its own.
extension Node {
  /// A frame that copies of the component around it can fill with their own layers.
  public var isSlot: Bool { p.type != "INSTANCE" && p.refs?.contains { $0.field == "SLOT_CONTENT_ID" } == true }
  /// The slot of a copy, seen from the copy: whether that copy has put its own layers in.
  public var isFilled: Bool { slotted >= 0 }
  /// The slot this layer lies in, when nothing but the slot stands between it and being an ordinary layer.
  public var slot: Node? { var n = self; while let q = n.parent, q.p.type != "INSTANCE", q.p.type != "SYMBOL" { if q.isSlot, q.insideInstance { return q }; n = q }; return nil }
  /// Whether this layer can be moved, taken away or renamed: it is no part of a copy, or it is in one of its slots.
  public var isLoose: Bool { !insideInstance || slot != nil }
}
extension Scene {
  /// The record that layers directly in `p` belong to.
  func holder(_ p: Node) -> GUID { heads[p.slotted >= 0 ? p.slotted : p.index].guid }
  /// Whether layers can be put in this slot of a copy.
  public func canFill(_ p: Node) -> Bool { p.insideInstance && p.isSlot && (p.slotted >= 0 || p.outer != nil) }
  /// Like `obstacle`, for layers in slots too: those can be changed once the copy has its own.
  public func hindrance(_ n: Node) -> Refusal? {
    guard n.insideInstance, let q = n.slot else { return obstacle(n) }
    if let p = n.parent, p.arranges, n.p.absolute != true { return Solver.agrees(p) ? nil : .grid }; return q.outer == nil ? .instance : nil }

  // MARK: Records that name what is in a slot
  /// Rewrites which contents a record names. `f` gets each one; nil leaves it.
  func slots(_ d: Data, _ f: (GUID) throws -> GUID?) throws -> Data? {
    let v = try fields("NodeChange", d); var ch: [String: Data?] = [:]
    func list(_ l: Data) throws -> Data? { var hit = false
      let out = try items("ComponentPropAssignment", l).map { a -> Data in
        guard let x = try fields("ComponentPropAssignment", a)["varValue"], let y = try fields("VariableData", x)["value"], let z = try fields("VariableAnyValue", y)["slotContentIdValue"], let g = try fields("SlotContentId", z)["guid"].map({ try read($0) { try $0.guid() } }), let new = try f(g) else { return a }
        hit = true; return try rewrite("ComponentPropAssignment", a, ["varValue": try rewrite("VariableData", x, ["value": try rewrite("VariableAnyValue", y, ["slotContentIdValue": try rewrite("SlotContentId", z, ["guid": encoded(guid: new)])])])]) }
      return hit ? encoded(list: out) : nil }
    if let l = v["componentPropAssignments"], let n = try list(l) { ch["componentPropAssignments"] = n }
    if let sd = v["symbolData"], let l = try fields("SymbolData", sd)["symbolOverrides"] { var hit = false
      let out = try items("NodeChange", l).map { e -> Data in guard let a = try fields("NodeChange", e)["componentPropAssignments"], let n = try list(a) else { return e }; hit = true; return try rewrite("NodeChange", e, ["componentPropAssignments": n]) }
      if hit { ch["symbolData"] = try rewrite("SymbolData", sd, ["symbolOverrides": encoded(list: out)]) } }
    return ch.isEmpty ? nil : try rewrite("NodeChange", d, ch) }
  /// Whether any instance of this file has something of its own in a slot.
  var usesSlots: Bool { guard let a = heads.indices.first(where: { heads[$0].name == "Internal Only Canvas" && kind($0) == "CANVAS" && !isGone($0) }) else { return false }; return inside(a).contains { kind($0) == "FRAME" && (try? fields("NodeChange", doc.bytes($0)))?["isSlotContent"] == Data([1]) } }
  /// The contents a record names.
  func slotContents(_ d: Data) -> [GUID] { var out: [GUID] = []; _ = try? slots(d) { out.append($0); return nil }; return out.filter { $0 != Self.noStyle } }
  /// A record for a new copy: what its slots hold is copied too, so that no two copies ever share it.
  func ownSlots(_ d: Data, _ s: Step) throws -> Data {
    guard kindOf(d) == "INSTANCE" else { return d }
    return try slots(d) { g in guard let i = self.byGUID[g], !self.isGone(i) else { return nil }; return try self.twin(i, s) } ?? d }
  private func kindOf(_ d: Data) -> String? { (try? fields("NodeChange", d))?["type"].flatMap { try? read($0) { try $0.varuint() } }.flatMap { typeNames[$0] } }
  /// Copies the frame that holds the contents of a slot, with everything in it.
  private func twin(_ i: Int, _ s: Step) throws -> GUID {
    let away = try attic(s), all = family(i), names = Dictionary(uniqueKeysWithValues: all.map { (heads[$0].guid, fresh()) }), key = newOrders(inRecord: away, 1)[0]; var made: [Int] = []; if twinned != nil { for (o, n) in names { twinned!.append((new: n, of: o)) } }
    for k in all { var h = heads[k]; h.guid = names[h.guid]!; h.parent = k == i ? away : names[h.parent]!; if k == i { h.order = key }
      var ch: [String: Data?] = ["guid": encoded(guid: h.guid), "parentIndex": parentField(h.parent, h.order)]; if k != i { ch["overrideKey"] = .some(nil) }
      made.append(insert(try ownSlots(rewrite("NodeChange", doc.bytes(k), ch), s), h, s)) }
    listRecords(made); return names[heads[i].guid]! }

  // MARK: Filling a slot
  /// Gives the copy its own layers in the slots around `n`, or in `n` itself when it is one, so that they can be changed like any others.
  /// Layers in the window stay the same objects.
  func fill(_ n: Node, itself: Bool = false) throws {
    // From the outside in: a slot in a copy that is itself in a slot comes after the one around it.
    for _ in 0..<16 { guard n.insideInstance else { return }; var k: Node? = itself ? n : n.parent, p: Node?
      while let q = k, q.insideInstance { if q.isSlot, q.slotted < 0 { p = q }; k = q.parent }
      guard let p else { return }; try fillOne(p) } }
  private func fillOne(_ p: Node) throws {
    guard let s = making ?? recorder, let def = linked(p, "SLOT_CONTENT_ID"), let near = p.nearest, let host = p.outer else { throw Refusal.instance }
    guard abs((near.p.factor ?? 1) - 1) < 1e-4, abs((host.p.factor ?? 1) - 1) < 1e-4 else { throw Refusal(message: "Slots in a scaled instance can't be filled yet") }
    note(p, s); note(seat: p, s); note(list: p, s)
    let away = try attic(s), key = newOrders(inRecord: away, 1)[0], b = try baked(p, into: away, key, s)
    listRecords(b.made); for (n, i) in b.new { note(n, s); note(seat: n, s) }; for (n, i) in b.new { n.index = i; n.insideInstance = false }; p.slotted = b.made[0]
    try assignSlot(near, def, guid(of: b.made[0])); try renew(host) }
  /// Which record a layer in the window stands for, for undo.
  func note(seat n: Node, _ s: Step) { let id = ObjectIdentifier(n); if s.seats[id] == nil { s.seats[id] = (n, n.index, n.slotted, n.insideInstance) }; if let r = recorder, r !== s { note(seat: n, r) } }
  /// Makes the value of a slot. nil takes the copy's own layers away, so that it shows the component's.
  private func assignSlot(_ near: Node, _ def: GUID, _ g: GUID?) throws {
    guard let g else { return try assign(near, def, raw: nil) }
    func code(_ t: String) throws -> Data { try enumeration(t, "SLOT_CONTENT_ID") }
    let v = try rewrite("VariableData", Data([0]), ["value": try rewrite("VariableAnyValue", Data([0]), ["slotContentIdValue": try rewrite("SlotContentId", Data([0]), ["guid": encoded(guid: g)])]), "dataType": code("VariableDataType"), "resolvedDataType": code("VariableResolvedDataType")])
    try assign(near, def, raw: try rewrite("ComponentPropAssignment", Data([0]), ["defID": encoded(guid: def), "value": Data([0]), "varValue": v])) }
  /// The slot of a copy shows what its component has there again.
  public func resetSlot(_ p: Node) throws -> Step {
    guard p.insideInstance, p.isSlot, let def = linked(p, "SLOT_CONTENT_ID"), let near = p.nearest, let host = p.outer else { throw Refusal(message: "Select a slot in an instance") }
    return try step { s in watch([p], s); note(p, s); let old = p.slotted
      try assignSlot(near, def, nil); if old >= 0 { let all = family(old); for i in all { note(i, s) }; unlist([old]); for i in all { doc.edits[i] = Data(); cache[i] = nil; tables[i] = nil } }
      try renew(host); try refit([p], s) } }
  /// Runs `f` after the copies around these layers got their own contents for the slots they lie in. All of it is one step.
  public func filling<T>(_ l: [Node], _ f: () throws -> (Step, T)) throws -> (Step, T) {
    var out: T!; let s = try recorded { for n in l { try fill(n) }; out = try f().1 }; return (s, out) }
  /// Whether a change that was refused can be made once these layers belong to the copy.
  public func canTake(_ l: [Node]) -> Bool { l.contains { n in
    guard n.insideInstance else { return false }; var k = n.parent, hit = false
    while let q = k, q.insideInstance { if q.isSlot, q.slotted < 0 { guard let a = q.nearest, abs((a.p.factor ?? 1) - 1) < 1e-4 else { return false }; hit = true }; k = q.parent }
    return hit && k.map { abs(($0.p.factor ?? 1) - 1) < 1e-4 } != false } }

  /// The slots of a copy that can be filled from outside, in the order of its layers. Slots of copies inside it count when they are shown outside.
  public func slots(of n: Node) -> [Node] {
    guard n.p.type == "INSTANCE" else { return [] }; var out: [Node] = []
    func go(_ k: Node, _ d: Int) { guard d < 40 else { return }; for c in k.children { if c.p.type == "INSTANCE" { if c.insideInstance, shows(c) { go(c, d + 1) }; continue }; if c.isSlot, c.insideInstance { out.append(c); continue }; if c.insideInstance { go(c, d + 1) } } }
    go(n, 0); return out }
}
/// For tests: whether records stayed exactly as they were.
extension Scene {
  public func digest(_ n: Node) -> [Data] { family(n.index).map { doc.bytes($0) } }
  public func slotDigest(_ n: Node) -> [Data] { slotContents(doc.bytes(n.index)).compactMap { byGUID[$0] }.flatMap(family).map { doc.bytes($0) } }
}
extension Scene { public func fillForTest(_ n: Node) throws { try fill(n) } }
