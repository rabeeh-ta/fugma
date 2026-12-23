import Foundation
import CoreGraphics

func encoded(text s: String) -> Data { var w = Writer(); w.string(s); return w.d }

/// Making components, and putting copies of them on a page.
extension Scene {
  func enumeration(_ type: String, _ name: String) -> Data { encoded(doc.schema.index[type].flatMap { doc.schema.defs[$0].fields.first { $0.name == name }?.id } ?? 0) }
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
  /// Records of copies of a component anywhere in the file. A copy names its component in its record, so the bytes are searched for the id, on several cores.
  func users(of main: Int) -> [Int] {
    let id = encoded(guid: guid(of: main)), type = Int32(truncatingIfNeeded: (try? typeID("INSTANCE")) ?? -1), n = doc.nodes.count, step = 8192, parts = (n + step - 1) / step, lock = NSLock(); var found: [Int] = []
    if main < n { let nodes = doc.nodes, types = doc.columns.type; doc.message.withUnsafeBytes { raw in id.withUnsafeBytes { want in guard let b = raw.baseAddress, let w = want.baseAddress else { return }
      DispatchQueue.concurrentPerform(iterations: parts) { c in var out: [Int] = []; for i in (c * step)..<min(n, (c + 1) * step) where types[i] == type { let r = nodes[i]; if memmem(b + r.lowerBound, r.count, w, want.count) != nil { out.append(i) } }; if !out.isEmpty { lock.lock(); found += out; lock.unlock() } } } } }
    let old = found.filter { doc.edits[$0] == nil }.sorted(), new = doc.edits.filter { !$0.value.isEmpty && $0.value.range(of: id) != nil }.map(\.key).sorted()
    return (old + new).filter { kind($0) == "INSTANCE" && (try? load($0))?.symbol == guid(of: main) } }
  /// A component got another size: copies that had its size get it too. Ones that were made wider or narrower stay as they are on that side.
  func grown(_ s: Step) throws {
    guard s.records.count <= 5000 else { return }
    for v in s.props.values where v.node.p.type == "SYMBOL" && !v.node.insideInstance && v.p.type == "SYMBOL" {
      guard let a = v.p.size, let b = v.node.p.size, abs(a.width - b.width) + abs(a.height - b.height) > 0.01, !isGone(v.node.index) else { continue }
      let list = users(of: v.node.index).filter { s.records[$0] == nil }; guard !list.isEmpty else { continue }; var seen: [Int: Node] = [:], todo = [v.node.top] + (shown.map { $0 === v.node.top ? [] : [$0] } ?? [])
      while let n = todo.popLast() { if n.p.type == "INSTANCE" { seen[n.index] = n } else if n.loaded { todo += n.children } }
      func size(_ i: Int) throws -> CGSize? { let p = try load(i), k = p.factor ?? 1; guard let z = p.size else { return nil }; let w = abs(z.width - a.width * k) < 0.05 ? b.width * k : z.width, h = abs(z.height - a.height * k) < 0.05 ? b.height * k : z.height; return w == z.width && h == z.height ? nil : CGSize(width: w, height: h) }
      let new = try list.compactMap { i in try size(i).map { (i, $0) } }, were = recorder; recorder = s; defer { recorder = were }; var around: [Node] = [], met = Set<ObjectIdentifier>()
      for (i, _) in new { if let p = seen[i]?.parent, met.insert(ObjectIdentifier(p)).inserted { around.append(p) } }
      try fitted(around, s) { for (i, z) in new {
        // What was worked out for the old size goes; the component's own layers have it right.
        if var d = try own(i)["derivedSymbolData"].map(changes) { note(i, s); let mine = Set(try overrides(own(i)).filter { try fields("NodeChange", $0.data)["textData"] != nil }.map(\.path))
          for k in d.indices where !mine.contains(d[k].path) { d[k].data = try rewrite("NodeChange", d[k].data, ["size": nil as Data?, "transform": nil as Data?, "fillGeometry": nil as Data?, "strokeGeometry": nil as Data?]) }; try patch(i, ["derivedSymbolData": encoded(list: d.map(\.data))]) }
        if let n = seen[i] { try setSize(n, z, s); hold(n, s) } else { note(i, s); try patch(i, ["size": encoded(z.width, z.height), "fillGeometry": nil as Data?, "strokeGeometry": nil as Data?]) } } }
    }
  }
}
