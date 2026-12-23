import Foundation
import CoreGraphics

func encoded(text s: String) -> Data { var w = Writer(); w.string(s); return w.d }

/// Making components, and putting copies of them on a page.
extension Scene {
  func enumeration(_ type: String, _ name: String) -> Data { encoded(doc.schema.index[type].flatMap { doc.schema.defs[$0].id(name) } ?? 0) }
  /// "Component 3", or the next number that no component has.
  func freeComponentName() -> String {
    let used = Set(heads.indices.lazy.filter { self.kind($0) == "SYMBOL" && !self.isGone($0) }.map(title)); var n = 1; while used.contains("Component \(n)") { n += 1 }; return "Component \(n)" }
  /// A set of variants, on the page.
  public func isVariantSet(_ n: Node) -> Bool { n.p.type == "FRAME" && !n.insideInstance && (try? isSet(n.index)) == true }

  /// Why these layers can't become a component, or nil.
  func unfit(_ l: [Node]) -> Refusal? {
    guard !l.isEmpty else { return Refusal(message: "Select layers to make a component from") }
    for n in l {
      if n.insideInstance { return Refusal(message: "Layers in a component copy can't become a component") }
      if n.p.type == "SYMBOL" { return Refusal(message: "This is a component already") }
      if ["SECTION", "CANVAS"].contains(n.p.type ?? "") { return Refusal(message: "A section can't become a component") }
      if n.ancestor("SYMBOL") != nil { return Refusal(message: "This is inside a component. Move it out first") }
      if holdsMain(n.index) { return Refusal(message: "There is a component inside this already") }
      if n.parent?.p.type == "BOOLEAN_OPERATION" { return .combined } }
    return nil
  }
  /// Turns a frame or a group into a component, where it is. Anything else gets a frame around it first.
  public func makeComponent(_ nodes: [Node]) throws -> (Step, Node) {
    let l = tops(nodes); if let r = unfit(l) { throw r }; var made = l[0]
    let s = try recorded {
      if l.count > 1 || made.p.type != "FRAME" { let name = l.count == 1 ? made.p.name ?? "" : ""; made = try group(l, frame: true).1
        _ = try step { s in note(made, s); try patch(made.index, ["name": encoded(text: name.isEmpty ? freeComponentName() : name)]) } }
      _ = try step { s in try promote(made, s) } }
    return (s, made)
  }
  /// The record keeps its id, so links to the layer stay good.
  private func promote(_ n: Node, _ s: Step) throws {
    let type = try typeID("SYMBOL"), id = encoded(text: Self.name(fresh())); note(n, s); if let p = n.parent { note(list: p, s) }
    var ch: [String: Data?] = ["type": encoded(type), "isSymbolPublishable": Data([1]), "sharedSymbolVersion": id, "userFacingVersion": id].filter { knows("NodeChange", $0.key) }
    // A group is as large as what is in it and never cuts it off.
    if n.isGroup { ch["resizeToFit"] = .some(nil); ch["frameMaskDisabled"] = Data([1]) }
    try patch(n.index, ch); setHeadType(n.index, type); reload(n)
  }
  /// Takes over the values of the record, for a layer whose contents stay.
  func reload(_ n: Node) { if let f = try? layer(n.index) { n.p = f.p }; n.dirty() }

  /// Puts a copy of component `c` with its middle at a point of the page. A set gives its first variant.
  public func placeCopy(of c: Int, in parent: Node, at middle: CGPoint) throws -> (Step, Node) {
    var main = c; if kind(c) == "FRAME" { guard let first = inside(c).first(where: { kind($0) == "SYMBOL" }) else { throw Refusal(message: "This set has no variants") }; main = first }
    guard kind(main) == "SYMBOL", !isGone(main) else { throw Refusal(message: "This component isn't there any more") }
    // Nothing lands inside a set, or where layers can't be added.
    var into = parent; while let up = into.parent, isVariantSet(into) || obstacle(into: into) != nil { into = up }
    if let o = obstacle(into: into) { throw o }
    if let owner = into.p.type == "SYMBOL" ? into : into.ancestor("SYMBOL") { if owner.index == main { throw Refusal.nested }; try notNested([copyRecord(of: main)], in: owner) }
    var made: Node!
    let s = try step { s in try fitted(into, s) {
      let z = try load(main).size ?? .zero, o = middle.applying(into.toPage.inverted()), id = fresh(), home = heads[into.index].guid, key = newOrders(in: into, above: nil, 1)[0], type = try typeID("INSTANCE"), name = componentName(main)
      let b = try rewrite("NodeChange", copyRecord(of: main, named: name), ["guid": encoded(guid: id), "parentIndex": parentField(home, key), "visible": Data([1]), "transform": matrix(.init(translationX: (o.x - z.width / 2).rounded(), y: (o.y - z.height / 2).rounded()))])
      made = try include([insert(b, Head(guid: id, parent: home, order: key, type: type, name: name), s)], in: into, s)[0] } }
    return (s, made)
  }
}
extension FileSearch {
  /// Whether a layer that was added or changed since opening is a set of variants. nil for the others.
  func isSet(_ i: Int) -> Bool? { guard let d = edits[i], !d.isEmpty else { return nil }; return (try? scene.fields("NodeChange", d))?["isStateGroup"] == Data([1]) }
}

extension Scene {
  /// Records of copies of these components anywhere in the file, on several cores. Only the start of each record is read, up to the name of its component.
  func users(of mains: Set<GUID>) -> [GUID: [Int]] {
    guard let def = doc.schema.index["NodeChange"], let data = doc.schema.defs[def].id("symbolData"), let inner = doc.schema.index["SymbolData"], let name = doc.schema.defs[inner].id("symbolID"), let copy = try? typeID("INSTANCE") else { return [:] }
    let plan = doc.schema.plan, type = Int32(truncatingIfNeeded: copy), n = doc.nodes.count, lock = NSLock(); var old: [(GUID, Int)] = [], new: [(GUID, Int)] = []
    func main(_ base: UnsafePointer<UInt8>, _ from: Int, _ to: Int) throws -> GUID? { var r = Reader(base, count: to, pos: from)
      while true { let id = try r.varuint(); if id == 0 { return nil }; guard id == data else { try r.skip(plan, plan.op(def, id)); continue }
        while true { let id = try r.varuint(); if id == 0 { return nil }; if id == name { return try r.guid() }; try r.skip(plan, plan.op(inner, id)) } } }
    func each(_ count: Int, _ step: Int, _ f: @escaping (Int) -> GUID?, _ put: @escaping ([(GUID, Int)]) -> Void) { DispatchQueue.concurrentPerform(iterations: (count + step - 1) / step) { c in
      var out: [(GUID, Int)] = []; for i in c * step..<min(count, (c + 1) * step) { if let g = f(i), mains.contains(g) { out.append((g, i)) } }; if !out.isEmpty { lock.lock(); put(out); lock.unlock() } } }
    let nodes = doc.nodes, types = doc.columns.type, edits = doc.edits, list = edits.filter { !$0.value.isEmpty }.map { ($0.key, $0.value) }
    doc.message.withUnsafeBytes { raw in guard let b = raw.bindMemory(to: UInt8.self).baseAddress else { return }
      each(n, 4096, { i in guard types[i] == type, edits[i] == nil else { return nil }; let r = nodes[i]; return try? main(b, r.lowerBound, r.upperBound) }, { old += $0 }) }
    each(list.count, 256, { k in list[k].1.withUnsafeBytes { try? main($0.bindMemory(to: UInt8.self).baseAddress!, 0, $0.count) } }, { new += $0.map { ($0.0, list[$0.1].0) } })
    let want = Int(type); return Dictionary(grouping: old.sorted { $0.1 < $1.1 } + new.sorted { $0.1 < $1.1 }, by: \.0).mapValues { $0.map(\.1).filter { kindNumber($0) == want } } }
  /// Size and scale of a copy, straight from its record. Keeps nothing, so any thread can ask while nobody writes.
  private func span(_ i: Int) throws -> (CGSize?, CGFloat?) {
    let def = doc.schema.index["NodeChange"]!, plan = doc.schema.plan, a = doc.schema.defs[def].id("size") ?? -1, b = doc.schema.defs[def].id("symbolData") ?? -1, inner = doc.schema.index["SymbolData"], c = inner.flatMap { doc.schema.defs[$0].id("uniformScaleFactor") } ?? -1
    var z: CGSize?, k: CGFloat?
    try record(i) { r in while true { let id = try r.varuint(); if id == 0 { return }
      if id == a { let p = try r.point(); z = CGSize(width: p.x, height: p.y) } else if id == b, let inner { while true { let n = try r.varuint(); if n == 0 { break }; if n == c { k = try r.float() } else { try r.skip(plan, plan.op(inner, n)) } } } else { try r.skip(plan, plan.op(def, id)) } } }
    return (z, k) }
  /// A component got another size: copies that had its size get it too. Ones that were made wider or narrower stay as they are on that side.
  func grown(_ s: Step) throws {
    guard s.records.count <= 5000 else { return }
    let grew = s.props.values.filter { v in guard v.node.p.type == "SYMBOL", !v.node.insideInstance, v.p.type == "SYMBOL", let a = v.p.size, let b = v.node.p.size else { return false }; return abs(a.width - b.width) + abs(a.height - b.height) > 0.01 && !isGone(v.node.index) }
    guard !grew.isEmpty else { return }; let all = users(of: Set(grew.map { guid(of: $0.node.index) })); var pages: [ObjectIdentifier: [Int: Node]] = [:]
    func copies(on top: Node) -> [Int: Node] { if let l = pages[ObjectIdentifier(top)] { return l }; var l: [Int: Node] = [:], todo = [top]
      while let n = todo.popLast() { if n.p.type == "INSTANCE" { l[n.index] = n } else if n.loaded { todo += n.children } }; pages[ObjectIdentifier(top)] = l; return l }
    for v in grew { guard let a = v.p.size, let b = v.node.p.size else { continue }
      let list = (all[guid(of: v.node.index)] ?? []).filter { s.records[$0] == nil }; guard !list.isEmpty else { continue }
      let mine = copies(on: v.node.top), others = shown.flatMap { $0 === v.node.top ? nil : copies(on: $0) }; func seen(_ i: Int) -> Node? { mine[i] ?? others?[i] }
      func size(_ i: Int) throws -> CGSize? { let (own, factor) = try cache[i].map { ($0.size, $0.factor) } ?? span(i), k = factor ?? 1; guard let z = own else { return nil }; let w = abs(z.width - a.width * k) < 0.05 ? b.width * k : z.width, h = abs(z.height - a.height * k) < 0.05 ? b.height * k : z.height; return w == z.width && h == z.height ? nil : CGSize(width: w, height: h) }
      let part = 128; var sizes = [Result<CGSize?, Error>?](repeating: nil, count: list.count)
      sizes.withUnsafeMutableBufferPointer { b in nonisolated(unsafe) let b = b; DispatchQueue.concurrentPerform(iterations: (list.count + part - 1) / part) { c in for k in c * part..<min(list.count, (c + 1) * part) { b[k] = Result { try size(list[k]) } } } }
      let new = try zip(list, sizes).compactMap { i, z in try z!.get().map { (i, $0) } }, were = recorder; recorder = s; defer { recorder = were }; var around: [Node] = [], met = Set<ObjectIdentifier>()
      for (i, _) in new { if let p = seen(i)?.parent, met.insert(ObjectIdentifier(p)).inserted { around.append(p) } }
      // A component can have tens of thousands of copies, so several cores write the records. They only read what is loaded here.
      let i = v.node.index; _ = try load(i); let main = try own(i)
      try fitted(around, s) { var out = [Result<Data, Error>?](repeating: nil, count: new.count)
        out.withUnsafeMutableBufferPointer { b in nonisolated(unsafe) let b = b; DispatchQueue.concurrentPerform(iterations: (new.count + part - 1) / part) { c in autoreleasepool { for k in c * part..<min(new.count, (c + 1) * part) { b[k] = Result { try resized(new[k].0, new[k].1, main) } } } } }
        Memo.of(self)?.forget(); s.records.reserveCapacity(s.records.count + new.count); s.hosts.reserveCapacity(s.hosts.count + new.count); s.props.reserveCapacity(s.props.count + new.count); doc.edits.reserveCapacity(doc.edits.count + new.count)
        for ((i, z), d) in zip(new, out) { let d = try d!.get()
          if let n = seen(i) { note(n, s); hold(n, s); n.p.size = z; n.p.fillGeo = nil; n.p.strokeGeo = nil; n.dirty() } else { note(i, s) }
          doc.edits[i] = d; cache[i] = nil; tables[i] = nil; reshaped[i] = nil } }
    }
  }
  /// The record of a copy that takes over the new size of its component. Changes nothing, so it can run on any thread while nothing else does.
  private func resized(_ i: Int, _ z: CGSize, _ main: [String: Data]) throws -> Data {
    var d = doc.bytes(i); let f = try fields("NodeChange", d)
    // What was worked out for the old size goes; the component's own layers have it right.
    if let list = f["derivedSymbolData"] { var l = try changes(list); let mine = Set(try overrides(f).filter { try fields("NodeChange", $0.data)["textData"] != nil }.map(\.path))
      for k in l.indices where !mine.contains(l[k].path) { l[k].data = try rewrite("NodeChange", l[k].data, ["size": nil as Data?, "transform": nil as Data?, "fillGeometry": nil as Data?, "strokeGeometry": nil as Data?]) }
      d = try rewrite("NodeChange", d, ["derivedSymbolData": encoded(list: l.map(\.data))]) }
    let ch: [String: Data?] = ["size": encoded(z.width, z.height), "fillGeometry": nil as Data?, "strokeGeometry": nil as Data?]
    return try alsoOwn(i, rewrite("NodeChange", d, ch), ch, f, main: main)
  }
}
