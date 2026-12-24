import AppKit
import AgentKit
import FigCodec

/// Variables for agents: a whole set with its modes and values in one call, and letting one decide a colour or a number of a layer.
extension AgentEdits {
  private static let sorts: [String: Modes.Kind] = ["COLOR": .color, "NUMBER": .number, "TEXT": .text, "BOOLEAN": .bool]
  /// What a layer's numbers are called, and what the format calls them.
  private static let numbers: [String: [Int]] = ["radius": Bound.radius, "gap": Bound.gap, "padding": Bound.pads.flatMap { $0 }, "padding_top": Bound.pads[1], "padding_right": Bound.pads[2], "padding_bottom": Bound.pads[3], "padding_left": Bound.pads[0], "width": Bound.width, "height": Bound.height, "opacity": Bound.opacity, "stroke_weight": Bound.strokeWidth, "font_size": Bound.fontSize, "line_height": Bound.line, "letter_spacing": Bound.spacing,
    "text": Bound.words, "font_family": Bound.family, "font_style": Bound.style, "visible": Bound.visible, "paragraph_spacing": Bound.paragraphGap, "paragraph_indent": Bound.indent]

  /// Makes a set, or adds to one of the file's own. Variables that are there already get the new values.
  func createVariables(_ g: Engine, _ a: JSON) throws -> JSON {
    let s = g.scene, m = s.modes, title = (a["set"] as? String ?? "").trimmingCharacters(in: .whitespaces), list = a["variables"] as? [JSON] ?? [], all = m.groups(items: true, empty: true), old = all.first { !$0.library && (Scene.name($0.id) == title || $0.name == title) }, wanted = a["modes"] as? [String] ?? []
    let set: GUID; if let old { set = old.id; for n in wanted where !m.modes(of: set).contains(where: { $0.name == n }) { _ = try m.addMode(n, to: set) } } else { set = try m.addSet(title, modes: wanted.isEmpty ? ["Mode 1"] : wanted).1 }
    let modes = m.modes(of: set); var known: [String: (id: GUID, kind: Modes.Kind)] = [:], elsewhere: [String: (id: GUID, kind: Modes.Kind)] = [:]
    for g in all { for i in g.items { elsewhere[Scene.name(i.id)] = (i.id, i.kind); if g.id == set { known[i.name] = (i.id, i.kind) } else { elsewhere[g.name + "/" + i.name] = (i.id, i.kind); if elsewhere[i.name] == nil { elsewhere[i.name] = (i.id, i.kind) } } } }
    var plans: [(name: String, kind: Modes.Kind, id: GUID, new: Bool, from: JSON)] = []
    for v in list { let n = (v["name"] as? String ?? "").split(separator: "/").map { $0.trimmingCharacters(in: .whitespaces) }.joined(separator: "/"), k = Self.sorts[v["type"] as? String ?? ""] ?? .color, was = known[n]
      if let was, was.kind != k { throw AgentRefusal("“\(n.prefix(60))” is already there, with another type.") }; guard !plans.contains(where: { $0.name == n }) else { throw AgentRefusal("“\(n.prefix(60))” is in the list twice.") }
      let id = was?.id ?? m.nextID(); plans.append((n, k, id, was == nil, v)); known[n] = (id, k) }
    /// "{name}" follows that variable: one of this set, of this call, or of another set as "{Set/name}".
    func value(_ x: Any, _ k: Modes.Kind, _ n: String) throws -> Modes.Value {
      func no(_ s: String) -> AgentRefusal { AgentRefusal("The value of “\(n.prefix(60))” \(s).") }
      if let t = x as? String, t.hasPrefix("{"), t.hasSuffix("}") { let q = t.dropFirst().dropLast().trimmingCharacters(in: .whitespaces); guard let to = known[q] ?? elsewhere[q] else { throw no("follows “\(q.prefix(60))”, which isn't there") }; guard to.kind == k else { throw no("follows a variable of another type") }; return .link(to.id) }
      let truth = (x as? NSNumber).map { CFGetTypeID($0) == CFBooleanGetTypeID() } ?? false
      switch k { case .color: guard let t = x as? String else { throw no("must be a hex colour or {another variable}") }; return .color(try tint(t))
        case .number: guard !truth, let d = x as? NSNumber else { throw no("must be a number or {another variable}") }; return .number(d.doubleValue)
        case .text: guard let t = x as? String, t.count <= 10_000 else { throw no("must be text") }; return .text(t.replacingOccurrences(of: "\0", with: ""))
        case .bool: guard truth, let b = x as? Bool else { throw no("must be true or false") }; return .bool(b) } }
    func values(_ p: (name: String, kind: Modes.Kind, id: GUID, new: Bool, from: JSON)) throws -> [Modes.Value?] {
      let one = try p.from["value"].map { try value($0, p.kind, p.name) }, by = p.from["values"] as? JSON ?? [:]; for k in by.keys.sorted() where !modes.contains(where: { $0.name == k }) { throw AgentRefusal("There is no mode “\(k.prefix(40))” for “\(p.name.prefix(60))”. The set has: \(modes.map(\.name).joined(separator: ", ")).") }
      if p.new, one == nil, by.isEmpty { throw AgentRefusal("Give “\(p.name.prefix(60))” a value, or values by mode.") }; return try modes.map { m in try by[m.name].map { try value($0, p.kind, p.name) } ?? one } }
    let new = plans.filter(\.new); if !new.isEmpty { _ = try m.add(new.map { .init($0.name, $0.kind, try values($0), note: $0.from["description"] as? String ?? "", id: $0.id) }, to: set) }
    for p in plans where !p.new { for (k, v) in zip(modes, try values(p)) { if let v { _ = try m.assign(v, to: p.id, mode: k.id) } }; if let d = p.from["description"] as? String { _ = try m.describe(p.id, d) } }
    var out: JSON = ["id": Scene.name(set), "set": old?.name ?? title, "modes": modes.map(\.name), "variables": Dictionary(uniqueKeysWithValues: plans.map { ($0.name, Scene.name($0.id)) })]; let n = plans.count - new.count; if n > 0 { out["note"] = "\(n) of them were there already and got the new values." }; return out }

  /// Lets a variable decide a colour or a number, or with "none" lets go of it.
  func useVariable(_ g: Engine, _ n: Node, _ a: JSON, _ made: [Int: JSON]) throws -> Step {
    let s = g.scene, name = a["variable"] as? String ?? "", on = a["on"] as? String ?? "fill"; var id: GUID?
    if name != "none" {
      if name.hasPrefix("$") { let l = name.dropFirst().split(separator: "/", maxSplits: 1).map(String.init); guard let k = l.first.flatMap({ Int($0) }), let v = made[k]?["variables"] as? [String: String] else { throw AgentRefusal("\(name.prefix(40)) is not a create_variables edit made earlier in this batch.") }
        guard l.count == 2, let q = v[l[1]] else { throw AgentRefusal("Edit \(k) made no variable “\((l.last ?? "").prefix(60))”. Write $\(k)/ and its name.") }; id = Scene.guid(q) }
      else if let q = Scene.guid(name), s.modes.name(q) != nil { id = q }
      else { let l = s.modes.groups(items: true).flatMap { g in g.items.filter { $0.name == name || g.name + "/" + $0.name == name } }; guard l.count < 2 else { throw AgentRefusal("Several sets have a variable “\(name.prefix(60))”. Use its id, or put the set in front: Set/name.") }; guard let v = l.first else { throw AgentRefusal("There is no variable \(name.prefix(80)). list_variables has them.") }; id = v.id } }
    if let codes = Self.numbers[on] { return try s.bind([n], codes, to: id) }
    let at = (a["index"] as? NSNumber)?.intValue, stop = (a["stop"] as? NSNumber)?.intValue
    if on == "shadow" { guard let k = at ?? n.p.effects?.firstIndex(where: { $0.type < 2 }), n.p.effects?.indices.contains(k) == true else { throw AgentRefusal("The layer has no shadow there. Use set_shadow first.") }; return try s.change([(n, [.effect(.follow(k, id))])]) }
    let list: PaintList = on == "stroke" ? .strokes : .fills; var paints = (list == .fills ? n.p.fills : n.p.strokes) ?? []
    if paints.isEmpty, id != nil, stop == nil { try s.edit(n, .paint(list, .add)); paints = (list == .fills ? n.p.fills : n.p.strokes) ?? [] }
    if let stop { let k = at ?? paints.firstIndex { $0.isGradient } ?? 0; guard paints.indices.contains(k), paints[k].stops.indices.contains(stop) else { throw AgentRefusal("There is no such colour in a gradient of this layer.") }; return try s.change([(n, [.paint(list, .followStop(k, stop, id))])]) }
    guard let k = at ?? paints.lastIndex(where: { $0.type == 0 }), paints.indices.contains(k) else { throw AgentRefusal("The layer has no plain colour there.") }; return try s.change([(n, [.paint(list, .follow(k, id))])]) }
}
