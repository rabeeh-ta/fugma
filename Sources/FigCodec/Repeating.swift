import Foundation
import CoreGraphics

/// What copies repeat of their component. In real files the record of a copy holds everything its component looks like, and what differs is among the changes of the copy as well.
extension Scene {
  // MARK: Names
  /// A component or a set got another name: copies that carry it take the new one, unless they have a name of their own. In real files 6,452 of 6,544 copies that say nothing about
  /// their name are called like their component or its set. "Change the layer name" is one of the changes an instance can have: https://help.figma.com/hc/en-us/articles/360039150733
  func named(_ s: Step) throws {
    guard s.records.count <= 5000 else { return }; var todo: [(mains: [Int], old: String, new: String)] = []
    func before(_ i: Int) -> String? { (s.records[i]?.bytes ?? (inFile(i) ? doc.message.subdata(in: doc.nodes[i]) : nil)).flatMap { $0.isEmpty ? nil : (try? fields("NodeChange", $0))?["name"].flatMap { try? read($0) { try $0.string() } } } }
    // One that came into a set is known by the name of that from now on, and one that left it by its own.
    for (i, r) in s.records where !isGone(i) && r.type == heads[i].type && r.parent != heads[i].parent && kind(i) == "SYMBOL" && r.bytes?.isEmpty != true && mainPlace(i) != .deleted {
      let from = byGUID[r.parent].flatMap { kind($0) == "FRAME" && (try? isSet($0)) == true ? $0 : nil }; guard setOf(i) != from, from != nil || setOf(i) != nil, let old = before(i) else { continue }; let new = componentName(i)
      for t in Set([old, from.flatMap { before($0) ?? title($0) }].compactMap { $0 }) where t != new { todo.append(([i], t, new)) } }
    for (i, r) in s.records where !isGone(i) && (r.type ?? heads[i].type) == heads[i].type && r.parent == heads[i].parent && ["SYMBOL", "FRAME"].contains(kind(i)) {
      guard let was = r.bytes ?? (inFile(i) ? doc.message.subdata(in: doc.nodes[i]) : nil), !was.isEmpty, let d = try? fields("NodeChange", was), d["type"] == encoded(heads[i].type), let old = try? d["name"].map({ try read($0) { try $0.string() } }), old != title(i) else { continue }
      if kind(i) == "SYMBOL" { todo.append(([i], old, title(i))) } else if try isSet(i) { todo.append((inside(i).filter { kind($0) == "SYMBOL" }, old, title(i))) } }
    guard !todo.isEmpty else { return }; let were = recorder; recorder = s; defer { recorder = were }; var seen: [Int: Node]?
    for (mains, old, new) in todo { for main in mains { let names = try selves(main); for u in users(of: main) where title(u) == old {
      if try overrides(own(u)).contains(where: { e in try names.contains(e.path) && parts("NodeChange", e.data).contains { $0.name == "name" } }) { continue }
      if seen == nil { seen = inView(s) }; if let n = seen![u] { note(n, s) } else { note(u, s) }; try patch(u, ["name": encoded(text: new)]); if let n = seen![u] { n.p.name = new; n.dirty() } } } } }

  /// A variable decides the width, the height or a limit of a component now, or no longer: the same goes for copies that have no size of their own. They read that from their own record.
  func tiedAlong(_ s: Step) throws {
    guard s.records.count <= 5000 else { return }; let sized = Bound.placed; var seen: [Int: Node]?; let were = recorder; recorder = s; defer { recorder = were }
    for (i, r) in s.records where kind(i) == "SYMBOL" && !isGone(i) && (r.type ?? heads[i].type) == heads[i].type {
      guard let was = r.bytes ?? (inFile(i) ? doc.message.subdata(in: doc.nodes[i]) : nil), !was.isEmpty else { continue }; let main = try handed(own(i)), old = try handed(fields("NodeChange", was))
      func placed(_ f: [String: Data]) throws -> Set<Data> { Set(try ties(both(f)[Self.maps[0]]).filter { sized.contains($0.field) && !$0.bare }.map(\.raw)) }
      guard try placed(old) != placed(main) else { continue }; let names = try selves(i)
      for u in users(of: i) { guard let d = try restated(doc.bytes(u), main, Set(Self.maps), names, before: old, gained: Set(ties(both(main)[Self.maps[0]]).map(\.field)).subtracting(ties(both(old)[Self.maps[0]]).map(\.field))) else { continue }; if seen == nil { seen = inView(s) }; if let n = seen![u] { note(n, s); hold(n, s) } else { note(u, s) }; doc.edits[u] = d; cache[u] = nil; tables[u] = nil; reshaped[u] = nil } } }

  // MARK: Looks, when the file is written
  /// Copies of components that were changed here still repeat how those looked before. They get what the component has now, but for what they say themselves.
  /// Only reads what never changes, so it can run beside editing.
  func restated(_ c: FigDocument.Changes) throws -> FigDocument.Changes {
    let n = doc.nodes.count, one = typeNames.first { $0.value == "SYMBOL" }?.key, copy = typeNames.first { $0.value == "INSTANCE" }?.key; guard let one, let copy else { return c }
    func number(_ d: Data?) -> Int? { d.flatMap { try? read($0) { try $0.varuint() } } }; func id(_ d: Data?) -> GUID? { d.flatMap { try? read($0) { try $0.guid() } } }
    struct Main { let f: [String: Data], fields: Set<String>?, names: [[GUID]], gained: Set<Int>, redrawn: Bool }     // no fields: all of them
    var mains: [GUID: Main] = [:]
    for (i, d) in c.edits where !d.isEmpty { let f = try handed(fields("NodeChange", d)); guard number(f["type"]) == one, let g = id(f["guid"]) else { continue }
      let was = i < n ? try handed(fields("NodeChange", doc.message.subdata(in: doc.nodes[i]))) : [:], fresh = number(was["type"]) != one
      let l = Set(f.keys).union(was.keys).filter { Self.repeated($0) && f[$0] != was[$0] }
      let codes = { (q: [String: Data]) throws -> Set<Int> in Set(try self.ties(self.both(q)[Self.maps[0]]).filter { !$0.bare && !$0.prop }.map(\.field)) }
      if fresh || !l.isEmpty { mains[g] = Main(f: f, fields: fresh ? nil : l, names: [[g], [id(f["overrideKey"]).flatMap { $0 == .max ? nil : $0 } ?? g], []], gained: try codes(f).subtracting(fresh ? [] : codes(was)), redrawn: fresh || ["fillGeometry", "strokeGeometry"].contains { f[$0] != was[$0] }) } }
    guard !mains.isEmpty else { return c }
    let kinds = doc.columns.type, all = (0..<n).filter { kinds[$0] == Int32(truncatingIfNeeded: copy) && c.edits[$0] == nil } + c.edits.keys.filter { c.edits[$0]!.isEmpty == false }, step = 256; var out = [(Int, Data)?](repeating: nil, count: all.count)
    out.withUnsafeMutableBufferPointer { b in nonisolated(unsafe) let b = b, s = self; DispatchQueue.concurrentPerform(iterations: (all.count + step - 1) / step) { p in autoreleasepool { for k in p * step..<min(all.count, (p + 1) * step) {
      let i = all[k], d = c.edits[i] ?? s.doc.message.subdata(in: s.doc.nodes[i]); guard let g = (try? s.read(d) { try s.shownSymbol(&$0) }) ?? nil, let m = mains[g], let r = try? s.restated(d, m.f, m.fields, m.names, gained: m.gained, redrawn: m.redrawn) else { continue }; b[k] = (i, r) } } } }
    var edits = c.edits; for case let (i, d)? in out { edits[i] = d }; return FigDocument.Changes(edits: edits, added: c.added, blobs: c.blobs) }
  /// Whether a copy's record says the same about this as its component.
  private static func repeated(_ n: String) -> Bool { (!placed.contains(n) || maps.contains(n) || n == "prototypeInteractions") && !mainOnly.contains(n) && !["fillGeometry", "strokeGeometry", "developerRelatedLinks", "detachedSymbolId"].contains(n) }
  private func shownSymbol(_ r: inout Reader) throws -> GUID? {
    guard let def = doc.schema.index["NodeChange"], let at = doc.schema.defs[def].id("symbolData"), let type = doc.schema.index["SymbolData"], let want = doc.schema.defs[type].id("symbolID") else { return nil }; let plan = doc.schema.plan
    while true { let id = try r.varuint(); if id == 0 { return nil }; guard id == at else { try r.skip(plan, plan.op(def, id)); continue }
      while true { let k = try r.varuint(); if k == 0 { return nil }; if k == want { return try r.guid() }; try r.skip(plan, plan.op(type, k)) } } }
  /// The record of a copy as it would be written to the file now, with what its component has become since. Any other record is what it is.
  func current(_ d: Data, _ h: Head) throws -> Data {
    guard typeNames[h.type] == "INSTANCE", let g = try read(d, { try shownSymbol(&$0) }), let s = byGUID[g], doc.edits[s]?.isEmpty == false else { return d }
    let main = try own(s), was = inFile(s) ? try fields("NodeChange", doc.message.subdata(in: doc.nodes[s])) : [:]; func codes(_ f: [String: Data]) throws -> Set<Int> { Set(try ties(both(f)[Self.maps[0]]).filter { !$0.bare && !$0.prop }.map(\.field)) }
    return try restated(d, main, nil, selves(s), gained: codes(main).subtracting(codes(was)), redrawn: ["fillGeometry", "strokeGeometry"].contains { main[$0] != was[$0] }) ?? d }
  /// The sides on which a copy is as large as it says, and not as its component.
  private func own(size f: [String: Data], _ main: [String: Data], _ k: CGFloat) -> [Int] {
    guard let a = f["size"].flatMap({ try? read($0) { try $0.point() } }), let b = main["size"].flatMap({ try? read($0) { try $0.point() } }) else { return [] }; return (abs(a.x - b.x * k) > 0.05 ? [12] : []) + (abs(a.y - b.y * k) > 0.05 ? [13] : []) }
  /// One record. nil when it says all of this already.
  private func restated(_ d: Data, _ main: [String: Data], _ some: Set<String>?, _ names: [[GUID]], before: [String: Data]? = nil, gained: Set<Int>? = nil, redrawn: Bool = false) throws -> Data? {
    let f = try fields("NodeChange", d); guard let raw = f["symbolData"] else { return nil }; let sd = try fields("SymbolData", raw), k = sd["uniformScaleFactor"].flatMap { self.number($0) } ?? 1; var said: [String: Data] = [:], links: [Data] = []
    for e in try changes(sd["symbolOverrides"]) where names.contains(e.path) { let g = try fields("NodeChange", e.data); said.merge(g) { $1 }; if let v = g["prototypeInteractions"] { links += try items("PrototypeInteraction", v) } }
    said = try both(said); let main = try both(main); var want: [String: Data?] = [:], l = some ?? Set(main.keys).union(f.keys).filter(Self.repeated); if !l.isDisjoint(with: Self.maps) { l.formUnion(Self.maps.filter { knows("NodeChange", $0) }) }
    // A number the copy has a value of its own for follows nothing, though the component got a variable for it since. Real files say that each time for widths and heights (608 of 608);
    // for other numbers there is no example, and they are taken to be the same. What the file already had stays as it was: there are 11 widths that keep the link beside an own value.
    if l.contains(Self.maps[0]) { let known = Set(try ties(said[Self.maps[0]]).map(\.field)), mine = Set(said.keys.flatMap { Bound.fields[$0] ?? [] }).union(said["size"] == nil ? [] : own(size: f, before ?? main, k)), mute = Set(try ties(main[Self.maps[0]]).filter { !$0.bare && !$0.prop }.map(\.field)).intersection(mine).intersection(gained ?? Set(0..<200)).subtracting(known)
      if !mute.isEmpty { var list = try changes(sd["symbolOverrides"]), ch: [String: Data?] = [:]
        for m in Self.maps where knows("NodeChange", m) { let now = try self.list(ties(inForce(main[m], said[m])).filter { !mute.contains($0.field) }.map(\.raw), like: []); said[m] = try toSay(now, over: main[m], said[m]); ch[m] = .some(said[m]) }
        try set(&list, list.first { names.contains($0.path) }?.path ?? names[1], ch); want["symbolData"] = try with(raw, list) } }
    for n in l { switch n {
      case Self.maps[0]: want[n] = .some(try inForce(main[n], said[n])); case Self.maps[1]: want[n] = .some(try inForce(main[n], said[n], f[n])); case "variableModeBySetMap": want[n] = .some(try modesInForce(main[n], said[n]))
      case "prototypeInteractions": want[n] = .some(try played(f, items("PrototypeInteraction", main[n]), links))
      case "styleIdForFill" where said["fillPaints"] != nil, "styleIdForStrokeFill" where said["strokePaints"] != nil, "styleIdForEffect" where said["effects"] != nil: break
      default: if said[n] == nil { want[n] = .some(main[n]) } } }
    if abs(k - 1) > 1e-6 { for (n, v) in try grow(want.filter { !Self.linkLists.contains($0.key) && $0.key != "symbolData" }.compactMapValues { $0 }, by: k) { want[n] = .some(v) } }
    if abs(k - 1) > 1e-6 { for n in Self.maps { if let v = want[n] { want[n] = .some(try scaled(ties: v, k, like: [f[n]])) } } }
    want = try lean(want, f)
    // Outlines drawn for the component as it was. Without them they are drawn from the size, the corners and the stroke.
    if redrawn { for n in ["fillGeometry", "strokeGeometry"] where f[n] != nil && f[n] != main[n] { want[n] = .some(nil) } }
    want = want.filter { f[$0.key] != $0.value }; return want.isEmpty ? nil : try rewrite("NodeChange", d, want) }
}
