import Foundation
import CoreGraphics

/// Components that go into a set of variants, and variants that leave one.
/// "Drag other components into the component set to add them as variants. Dragging in other components won't reflow existing variants." "Component sets can only contain components."
/// https://help.figma.com/hc/en-us/articles/360056440594
extension Scene {
  /// Whether moving these crosses the edge of a set, so that names and properties change along with the place.
  func crosses(_ l: [Node], _ parent: Node) -> Bool { let set = isVariantSet(parent); return l.contains { n in n.parent !== parent && (set || n.p.type == "SYMBOL" && n.parent.map(isVariantSet) == true) } }
  /// Why these can't be in a set of variants, or nil.
  public func unwelcome(_ l: [Node], in set: Node) -> Refusal? {
    guard isVariantSet(set) else { return nil }; return l.contains { $0.parent !== set && ($0.p.type != "SYMBOL" || $0.insideInstance) } ? Refusal(message: "Component sets can only contain components") : nil }
  /// Moves layers in or out of sets. They stay the same layers, so their instances follow them.
  func cross(_ l: [Node], into parent: Node, at: Int, _ s: Step) throws {
    if let o = unwelcome(l, in: parent) { throw o }
    let set = isVariantSet(parent), new = l.filter { $0.parent !== parent }, old = unique(l.compactMap(\.parent)), left = old.filter { $0 !== parent && isVariantSet($0) }
    var g = set ? try grid(parent.index) : nil; let top = set ? standard(parent.index) : -1, first = g?.variants.first { $0.index == top }?.values
    var names: [(Node, String)] = []
    for n in new where n.p.type == "SYMBOL" { if let from = n.parent, isVariantSet(from) { if !set { names.append((n, outsideName(n))) }; try release(n, from, s) } }
    let around = unique((old + [parent]).flatMap { q in isVariantSet(q) ? [q, q.parent].compactMap { $0 } : [q] })
    watch(around, s); try put(l, in: parent, at: at, s); for (n, t) in names { note(n, s); _ = try edit(n, .rename(t)) }
    if set, !new.isEmpty { try adopt(new, parent, s); for n in new { seat(n, in: &g!, like: first, of: title(parent.index)) }; try write(g!, parent, s); reload(parent) }
    for q in left where !isGone(q.index) { try thinned(q, s) }
    try refit(around.filter { !isGone($0.index) }, s) }

  /// What a variant is called without its set: the name of the set, then its values, as "Button/Large/Hover".
  func outsideName(_ n: Node) -> String {
    guard let set = n.parent, isVariantSet(set), let row = (try? grid(set.index))?.variants.first(where: { $0.index == n.index })?.values else { return title(n.index) }
    return ([title(set.index)] + row.filter { !$0.isEmpty }).joined(separator: "/") }

  /// What a variant had from its set becomes its own: each property is written in full under the number its layers and instances know. The values it had stay in the file, as Figma leaves them.
  private func release(_ n: Node, _ set: Node, _ s: Step) throws {
    let kind = try enumeration("ComponentPropType", "VARIANT"), above = try items("ComponentPropDef", own(set.index)["componentPropDefs"]).map { (try fields("ComponentPropDef", $0), $0) }
    let l = try items("ComponentPropDef", own(n.index)["componentPropDefs"]).compactMap { d -> Data? in let f = try fields("ComponentPropDef", d); guard let u = f["parentPropDefId"] else { return d }
      guard let (a, whole) = above.first(where: { $0.0["id"] == u }), a["type"] != kind else { return nil }
      var ch = f.mapValues { Optional($0) }; ch["parentPropDefId"] = .some(nil); return try rewrite("ComponentPropDef", whole, ch) }
    note(n, s); try patch(n.index, ["componentPropDefs": l.isEmpty ? nil : encoded(list: l)]); n.dirty() }

  /// The properties of components that come in: one the set has with the same name and kind becomes that one, any other becomes a property of the set, for every variant.
  private func adopt(_ l: [Node], _ set: Node, _ s: Step) throws {
    let variant = try enumeration("ComponentPropType", "VARIANT"), had = try items("ComponentPropDef", own(set.index)["componentPropDefs"])
    var all: [(name: Data, type: Data, id: Data)] = [], more: [Data] = [], last = defs(set.index).filter { $0.type != "VARIANT" }.map(\.order).max { $0.utf8.lexicographicallyPrecedes($1.utf8) } ?? ""
    for d in had { let f = try fields("ComponentPropDef", d); if let n = f["name"], let t = f["type"], let id = f["id"], t != variant, f["isDeleted"] ?? Data([0]) == Data([0]) { all.append((n, t, id)) } }
    let before = all.count, here = set.children.filter { k in k.p.type == "SYMBOL" && !l.contains { $0 === k } }
    func child(_ up: Data, _ id: Data? = nil) throws -> Data { try rewrite("ComponentPropDef", Data([0]), ["id": id ?? encoded(guid: fresh()), "parentPropDefId": up]) }
    for n in l { var mine: [Data] = [], taken = Set<Data>()
      for d in try items("ComponentPropDef", own(n.index)["componentPropDefs"]) { let f = try fields("ComponentPropDef", d); guard let id = f["id"], let name = f["name"], let type = f["type"] else { mine.append(d); continue }; if type == variant { continue }
        let k: Int; if let q = all.firstIndex(where: { $0.name == name && $0.type == type && !taken.contains($0.id) }) { k = q } else {
          last = last.utf8.count == 1 && last.utf8.first! < 125 ? String(UnicodeScalar(last.utf8.first! + 1)) : last.isEmpty ? "\"" : Self.between(last, nil)
          k = all.count; let g = encoded(guid: fresh()); all.append((name, type, g)); more.append(try rewrite("ComponentPropDef", d, ["id": g, "sortPosition": encoded(text: last)])) }
        taken.insert(all[k].id); mine.append(try child(all[k].id, id)) }
      for q in all where !taken.contains(q.id) { mine.append(try child(q.id)) }
      note(n, s); try patch(n.index, ["componentPropDefs": mine.isEmpty ? nil : encoded(list: mine)]); n.dirty() }
    guard !more.isEmpty else { return }
    // An earlier newcomer doesn't have what a later one brought.
    for (i, n) in (l + here).enumerated() { let own = try items("ComponentPropDef", own(n.index)["componentPropDefs"]), has = Set(try own.compactMap { try fields("ComponentPropDef", $0)["parentPropDefId"] }), miss = all[before...].filter { !has.contains($0.id) }
      if !miss.isEmpty { if i >= l.count { note(n, s) }; try patch(n.index, ["componentPropDefs": encoded(list: own + miss.map { try child($0.id) })]); n.dirty() } }
    note(set, s); try patch(set.index, ["componentPropDefs": encoded(list: had + more)]) }

  /// Which values a newcomer gets. "Size=Small" by the names of the properties; "Button/Small" by the order of its parts, without the name of the set. What its name doesn't say is as in the first variant.
  private func seat(_ n: Node, in g: inout Grid, like first: [String]?, of set: String) {
    let name = title(n.index), pairs = Self.variant(name).map { (Self.plainName($0), Self.plainName($1)) }.filter { !$0.0.isEmpty && !$0.1.isEmpty }; if g.axes.isEmpty { g.axes = [("Property 1", [])] }
    var row = first ?? g.axes.map { $0.values.first ?? "Default" }, said = 0; while row.count < g.axes.count { row.append("Default") }
    for (a, v) in pairs {
      if let k = g.axes.firstIndex(where: { $0.name == a }) { row[k] = v; said = k } else { said = row.count; row.append(v); g.axes.append((a, g.variants.isEmpty ? [] : ["Default"])); for i in g.variants.indices { g.variants[i].values.append("Default") } } }
    if pairs.isEmpty {
      func split(_ t: String) -> [String] { t.split(separator: "/").map { Self.plainName(String($0)) }.filter { !$0.isEmpty } }
      var parts = split(name); let home = split(set); if parts.count > home.count, Array(parts.prefix(home.count)) == home { parts.removeFirst(home.count) }
      for (k, v) in parts.suffix(g.axes.count).enumerated() { row[k] = v; said = k } }
    // No two variants may be the same.
    let was = row[said]; var k = 2; while g.variants.contains(where: { $0.values == row }) { row[said] = "\(was) \(k)"; k += 1 }
    for (k, v) in row.enumerated() where !g.axes[k].values.contains(v) { g.axes[k].values.append(v) }
    g.variants.append((n.index, row)) }

  /// Moves layers in the list. A component that comes into a set from somewhere else on the page is placed below the variants, where it can be seen.
  public func place(_ nodes: [Node], into parent: Node, at: Int) throws -> Step {
    let new = tops(nodes).filter { $0.parent !== parent }; guard isVariantSet(parent), !parent.arranges, !new.isEmpty else { return try move(nodes, into: parent, at: at) }
    return try recorded { _ = try move(nodes, into: parent, at: at)
      _ = try step { s in try fitted([parent, parent.parent].compactMap { $0 }, s) { let gap: CGFloat = 16
        func box(_ n: Node) -> CGRect { CGRect(origin: .zero, size: n.p.size ?? .zero).applying(n.p.transform ?? .identity) }
        for n in new where !CGRect(origin: .zero, size: parent.p.size ?? .zero).contains(box(n)) {
          let others = parent.children.filter { k in k !== n && !new.contains { $0 === k && !CGRect(origin: .zero, size: parent.p.size ?? .zero).contains(box(k)) } }.map(box), b = box(n), x = others.map(\.minX).min() ?? gap, y = (others.map(\.maxY).max() ?? 0) + gap
          var t = n.p.transform ?? .identity; t.tx += x - b.minX; t.ty += y - b.minY; note(n, s); try patch(n.index, ["transform": matrix(t)]); n.p.transform = t; n.dirty()
          let z = parent.p.size ?? .zero, need = CGSize(width: max(z.width, x + b.width + gap), height: max(z.height, y + b.height + gap)); if need != z { try setSize(parent, need, s) } } } } } }

  /// Copies of variants are variants of the same set, with a value of their own. Without a distance they go below, as with the button; otherwise that far from the ones they came from.
  /// "Duplicate existing variant using the keyboard shortcut": https://help.figma.com/hc/en-us/articles/360056440594
  func twins(_ l: [Node], by d: CGPoint?) throws -> (Step, [Node]) {
    var made: [Node] = []; let s = try recorded { for n in l { var up = n.parent!.toPage; up.tx = 0; up.ty = 0; made.append(try addVariant(n, by: d?.applying(up.inverted())).1) } }; return (s, made) }
  /// Copies in the same place, for a drag with Option. A variant that lands in its set gives another variant; anywhere else it gives an instance.
  /// "Hold Option and drag the variant to create an instance": https://help.figma.com/hc/en-us/articles/18892560291351
  func copies(_ l: [Node], into p: Node) throws -> [Node] {
    guard allVariants(l) else { return try duplicate(l, by: .zero).1 }; if isVariantSet(p) { return try twins(l, by: .zero).1 }
    try copyable(l); return try duplicateMains(l, by: .zero).1 }
  /// Whether all of these are variants of sets.
  func allVariants(_ l: [Node]) -> Bool { !l.isEmpty && l.allSatisfy { $0.p.type == "SYMBOL" && !$0.insideInstance && $0.parent.map(isVariantSet) == true } }
}
