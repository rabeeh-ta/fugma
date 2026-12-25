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
        case .bool: guard truth, let b = x as? Bool else { throw no("must be true or false") }; return .bool(b)
        case .timing, .easing: throw no("is a timing or easing variable, which can't be changed here") } }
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

/// Whole sets: how much they are used, how two differ, and one exchanged for the other.
extension AgentReads {
  private func plainly<T>(_ f: () throws -> T) throws -> T { do { return try f() } catch let r as Refusal { throw AgentRefusal(r.message + ".") } }
  private func start(_ a: JSON) throws -> Int { guard let c = a["cursor"] as? String else { return 0 }; guard let n = Int(c), n >= 0 else { throw AgentRefusal("That cursor is not one \(appName) gave out.") }; return n }
  func usage(_ a: JSON) throws -> JSON {
    let g = engine, s = g.scene, from = try start(a), limit = a["limit"] as? Int ?? 200, all = g.shared { p in s.modes.groups(items: true, empty: true) { _ = p() } }, look = g.shared { p in VariableSearch(s) { _ = p() } }, t = look.count(); var o: JSON = [:], l: [JSON]
    func part(_ l: [JSON], _ k: String) { o[k] = Array(l.dropFirst(from).prefix(limit)); if from + limit < l.count { o["next_cursor"] = "\(from + limit)" } }
    if let v = a["variable"] as? String { let x = try plainly { try s.modes.variable(called: v, all) }; o["id"] = Scene.name(x.id); o["name"] = x.name; o["used_by"] = t[x.id].plain; let f = look.find([x.id]); l = g.shared { _ in s.modes.places(Array(f.dropFirst(from).prefix(limit))) }; o["layers"] = l; o["layers_found"] = f.count; if from + limit < f.count { o["next_cursor"] = "\(from + limit)" } }
    else if let n = a["set"] as? String { let x = try plainly { try s.modes.set(called: n, all) }; o["id"] = Scene.name(x.id); o["name"] = x.name; o["used_by"] = t.ofSet(x.id).plain; part(s.modes.usage(t, in: x, unused: a["unused"] as? Bool ?? false), "variables") }
    else { part(s.modes.usage(t, all), "sets") }
    return o }
  func compared(_ a: JSON) throws -> JSON {
    let s = engine.scene, from = try start(a); return try plainly { try engine.shared { p in let all = s.modes.groups(items: true, empty: true) { _ = p() }, x = try s.modes.set(called: a["from"] as? String ?? "", all), y = try s.modes.set(called: a["to"] as? String ?? "", all)
      return s.modes.answer(s.modes.compare(x.id, y.id) { _ = p() }, limit: a["limit"] as? Int ?? 200, from: from) } } }
}
extension AgentEdits {
  /// Worked out beside the window, put in place on it, as one step the person can undo.
  func exchange(_ a: Agent, _ g: Engine, _ args: JSON) throws -> JSON {
    let s = g.scene; func no(_ m: String) -> AgentRefusal { AgentRefusal(m + ". Nothing was changed.") }
    do {
      let (from, to, page) = try g.shared { p -> (Modes.Group, Modes.Group, Int?) in let all = s.modes.groups(items: true, empty: true) { _ = p() }, x = try s.modes.set(called: args["from"] as? String ?? "", all), y = try s.modes.set(called: args["to"] as? String ?? "", all); guard x.id != y.id else { throw Refusal("That is the same set twice") }
        guard let q = args["page"] as? String else { return (x, y, nil) }; guard let i = Scene.guid(q).flatMap(s.position), s.pages.contains(i) else { throw Refusal("There is no page \(q.prefix(80)). list_pages has the ids") }; return (x, y, i) }
      agents.show(a, "Exchanging “\(from.name)” for “\(to.name)”")
      // The person can change something meanwhile. Then it is worked out again.
      for turn in 0..<4 {
        let w = try VariableSwap.work(g, from.id, to.id, page: page), why = try change(g) { [self] () -> Refusal? in
          guard editor.engine === g else { return Refusal("The person closed that file or switched to another") }; guard Access.current == .write else { return Refusal("The person took away the right to change things") }
          if let r = g.sync({ w.refusal(g.scene) }) { return r }
          var done = false; alone { editor.act(sizes: false) { g in let s = try g.scene.apply(w); done = true; return (s, nil) }; if done { editor.undo.setActionName("Use Another Set by \(a.name)") } }; return done ? nil : Refusal("\(appName) couldn't make this change") }
        guard let why else { agents.show(a, "Exchanged “\(from.name)” for “\(to.name)”"); return Wire.text(String(decoding: Wire.encode(g.shared { _ in s.modes.answer(w, page: page != nil) }), as: UTF8.self)) }
        if turn == 3 || !why.message.hasPrefix("Something else") { throw no(why.message) } }
      throw no("The file kept changing")
    } catch let r as Refusal { throw no(r.message) } }
}
