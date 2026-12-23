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
