import AppKit
import AgentKit
import FigCodec

/// Rounded for reading: 12, 12.5 or 12.35.
func tidy(_ v: CGFloat) -> Any {
  let r = (Double(v) * 100).rounded() / 100
  if !r.isFinite { return 0 }; return r == r.rounded() && abs(r) < 1e15 ? Int(r) as Any : NSDecimalNumber(string: String(format: "%.2f", r)) }
func box(_ r: CGRect) -> JSON { ["x": tidy(r.minX), "y": tidy(r.minY), "width": tidy(r.width), "height": tidy(r.height)] }

/// Answers an agent's questions from its own thread, holding the document only for a few milliseconds at a time.
struct AgentReads {
  let agents: Agents, agent: Agent, engine: Engine
  private var scene: Scene { engine.scene }
  init(_ a: Agents, _ who: Agent, _ e: Engine) { agents = a; agent = who; engine = e }

  /// Repeats `step` in short turns until it says it is done, or until `limit` seconds have passed. True when finished.
  @discardableResult private func turns(limit: Double = 8, _ step: () throws -> Bool) throws -> Bool {
    let end = Date().addingTimeInterval(limit)
    while true {
      let more = try engine.sync { try scene.passing { () -> Bool in try autoreleasepool { let t = Date(); while -t.timeIntervalSinceNow < 0.004 { if try !step() { return false } }; return true } } }
      if !more { return true }; if Date() > end { return false }
      usleep(400)     // the lock is not fair, so step aside
    }
  }
  private func once<T>(_ f: () throws -> T) rethrows -> T { try engine.sync { try scene.passing(f) } }
  private func found(_ id: String) throws -> Scene.Found { guard let f = try scene.lookUp(id) else { throw AgentRefusal("There is no layer \(id.prefix(80)). It may have been deleted. Use search or get_tree to find it.") }; return f }
  private func text(_ o: JSON) -> JSON { Wire.text(String(decoding: Wire.encode(o), as: UTF8.self)) }
  private func offset(_ a: JSON) throws -> Int { guard let c = a["cursor"] as? String else { return 0 }; guard let n = Int(c), n >= 0 else { throw AgentRefusal("That cursor is not one \(appName) gave out.") }; return n }

  func run(_ name: String, _ a: JSON) throws -> JSON {
    switch name {
    case "get_file":
      var o = agents.fileInfo(engine); let at = DispatchQueue.main.sync { agents.editor.pageIndex }
      once { o["layers"] = scene.total(); o["pages"] = scene.pages.count; o["current_page"] = page(at) }
      agents.show(agent, "Looking at the file"); return text(o)
    case "list_pages":
      let at = DispatchQueue.main.sync { agents.editor.pageIndex }
      agents.show(agent, "Looking at the pages")
      return text(["pages": once { scene.pages.indices.map { n in var p = page(n); p["layers"] = scene.inside(scene.pages[n]).count; if n == at { p["current"] = true }; return p } }])
    case "get_tree": return try tree(a)
    case "get_layer": return try layers(a["ids"] as? [String] ?? [])
    case "search": return try search(a)
    case "list_variables": return try variables(a)
    case "get_variable_usage": agents.show(agent, "Counting where variables are used"); return text(try usage(a))
    case "compare_variable_sets": agents.show(agent, "Comparing two sets of variables"); return text(try compared(a))
    case "list_styles": return try styles(a)
    case "get_selection": return try selection()
    case "get_screenshot": return try picture(a)
    case "show_user": return try agents.edits.reveal(agent, engine, a["id"] as? String ?? "")
    default: throw AgentRefusal("There is no tool called \(name.prefix(80)).") }
  }
  private func page(_ n: Int) -> JSON { scene.pages.indices.contains(n) ? ["id": Scene.name(scene.guid(of: scene.pages[n])), "name": scene.title(scene.pages[n])] : [:] }

  // Naming things the way design tools do
  static func type(_ raw: String?) -> String { ["CANVAS": "PAGE", "SYMBOL": "COMPONENT", "ROUNDED_RECTANGLE": "RECTANGLE", "REGULAR_POLYGON": "POLYGON"][raw ?? ""] ?? raw ?? "UNKNOWN" }
  private func type(_ i: Int, _ p: Props) -> String {
    guard p.type == "FRAME" else { return Self.type(p.type) }
    if p.resizeToFit == true { return "GROUP" }
    return scene.inside(i).first.map { scene.kind($0) == "SYMBOL" } == true && isSet(i) ? "COMPONENT_SET" : "FRAME" }
  private func isSet(_ i: Int) -> Bool { ((try? scene.fields(i, ["isStateGroup"])) ?? [:])["isStateGroup"] as? Bool == true }
  private func brief(_ id: String, _ i: Int, _ p: Props) -> JSON {
    var o: JSON = ["id": id, "type": type(i, p), "name": p.name ?? ""]
    if p.type != "CANVAS", let s = p.size { let t = p.transform ?? .identity; o["x"] = tidy(t.tx); o["y"] = tidy(t.ty); o["width"] = tidy(s.width); o["height"] = tidy(s.height) }
    if p.visible == false { o["visible"] = false }
    if let t = p.text { o["text"] = String(t.prefix(160)) }
    return o }
  private func path(_ i: Int) -> String { guard let (chain, _) = scene.climb(i) else { return "" }; return chain.dropFirst().dropLast().prefix(3).reversed().map { String(scene.title($0).prefix(60)) }.joined(separator: " / ") }

  // Tree
  private enum Item { case plain(Int), built(Node, keep: Node) }
  private func tree(_ a: JSON) throws -> JSON {
    let depth = a["depth"] as? Int ?? 2, limit = a["limit"] as? Int ?? 100, from = try offset(a), open = a["expand_instances"] as? Bool ?? false, here = DispatchQueue.main.sync { agents.editor.pageIndex }
    var out: [JSON] = [], stack: [(Item, Int)] = [], n = 0, more = false
    let start = try once { () -> Scene.Found in
      let f = try found(a["id"] as? String ?? (page(here)["id"] as? String ?? ""))
      stack = [(f.node.insideInstance ? .built(f.node, keep: f.root) : .plain(f.node.index), 0)]; return f }
    if start.node.p.type == "CANVAS" { agents.show(agent, "Reading “\(start.node.p.name ?? "")”") } else { agents.show(agent, "Reading “\(start.node.p.name ?? "")”", page: start.page, [start.box]) }
    let whole = try turns {
      guard let (item, d) = stack.popLast() else { return false }
      let use = n >= from; n += 1
      if use, out.count == limit { more = true; n -= 1; return false }
      var o: JSON = [:], kids = 0
      switch item {
      case .plain(let i):
        let p = try scene.look(i), instance = p.type == "INSTANCE"; if use { o = brief(Scene.name(scene.guid(of: i)), i, p) }
        if instance {
          if open || d == 0 { let node = try scene.layer(i); let k = node.children; kids = k.count; if d < depth { for q in k.reversed() { stack.append((.built(q, keep: node), d + 1)) } } } else if use { o["instance"] = true }
        } else { let k = scene.inside(i); kids = k.count; if d < depth { for q in k.reversed() { stack.append((.plain(q), d + 1)) } } }
      case .built(let q, let root):
        if use { o = brief(scene.id(q), q.index, q.p) }
        if q.p.type != "INSTANCE" || open { let k = q.children; kids = k.count; if d < depth { for x in k.reversed() { stack.append((.built(x, keep: root), d + 1)) } } } else if use { o["instance"] = true } }
      if use { o["depth"] = d; if kids > 0 { o["children"] = kids }; out.append(o) }
      return true }
    var r: JSON = ["layers": out]; if more || !whole { r["next_cursor"] = "\(n)" }; return text(r)
  }

  // Search
  private func search(_ a: JSON) throws -> JSON {
    let q = (a["query"] as? String ?? "").trimmingCharacters(in: .whitespacesAndNewlines), place = a["where"] as? String ?? "any", want = a["type"] as? String, limit = a["limit"] as? Int ?? 50, from = try offset(a)
    guard !q.isEmpty || want != nil else { throw AgentRefusal("Give some words to look for, a type, or both.") }
    let raw = want.map { t in ["COMPONENT": "SYMBOL", "RECTANGLE": "ROUNDED_RECTANGLE", "POLYGON": "REGULAR_POLYGON", "GROUP": "FRAME", "COMPONENT_SET": "FRAME"][t] ?? t }
    agents.show(agent, q.isEmpty ? "Searching" : "Searching for “\(q.prefix(40))”")
    var stack: [(Int, Int)] = [], n = 0, out: [JSON] = [], more = false, first: (Int, CGRect)?
    try once {
      let all = scene.pages.indices.map { (scene.pages[$0], $0) }
      if let id = a["page"] as? String { guard let p = all.first(where: { Scene.name(scene.guid(of: $0.0)) == id }) else { throw AgentRefusal("There is no page \(id.prefix(80)). Call list_pages.") }; stack = [p] } else { stack = all.reversed() } }
    func has(_ s: String) -> Bool { s.range(of: q, options: [.caseInsensitive, .diacriticInsensitive]) != nil }
    let whole = try turns {
      guard let (i, p) = stack.popLast() else { return false }
      for k in scene.inside(i).reversed() { stack.append((k, p)) }
      n += 1; let kind = scene.kind(i); guard n > from, kind != "CANVAS" else { return true }
      if let raw, raw != kind, !(want == "RECTANGLE" && kind == "RECTANGLE") { return true }
      var hit: String?
      if !q.isEmpty {
        let named = place != "text" && has(scene.title(i))
        if !named { guard place != "name", kind == "TEXT" || kind == "INSTANCE", let t = scene.words(i).first(where: has) else { return true }; hit = t } }
      let props = try scene.look(i); if want == "GROUP" || want == "FRAME" || want == "COMPONENT_SET", type(i, props) != want { return true }
      if out.count == limit { more = true; n -= 1; return false }
      var o = brief(Scene.name(scene.guid(of: i)), i, props); o["page"] = scene.title(scene.pages[p]); let up = path(i); if !up.isEmpty { o["in"] = up }
      if let hit { let at = hit.range(of: q, options: [.caseInsensitive, .diacriticInsensitive])!.lowerBound, s = hit.index(at, offsetBy: -60, limitedBy: hit.startIndex) ?? hit.startIndex; o["text"] = String(hit[s...].prefix(160)) }
      if first == nil, let f = try scene.lookUp(Scene.name(scene.guid(of: i))) { first = (p, f.box) }
      out.append(o); return true }
    if let first { agents.show(agent, "Found \(out.count)\(more ? "+" : "") for “\(q.isEmpty ? want ?? "" : String(q.prefix(40)))”", page: first.0, [first.1]) }
    var r: JSON = ["results": out]; if more || !whole { r["next_cursor"] = "\(n)"; if !more { r["note"] = "The file is large and the search is not finished. Pass next_cursor to carry on." } }
    return text(r)
  }

  // Details
  private func layers(_ ids: [String]) throws -> JSON {
    var out: [JSON] = [], boxes: [CGRect] = [], page = -1, name = ""
    for id in ids { try once { let f = try found(id); if f.node.p.type != "CANVAS" { if page != f.page { boxes = []; page = f.page }; boxes.append(f.box) }; name = f.node.p.name ?? ""; out.append(try details(f)) } }
    agents.show(agent, "Reading “\(name)”", page: page, boxes); return text(["layers": out])
  }
  private func hex(_ c: [CGFloat]) -> String { "#" + c.prefix(3).map { String(format: "%02X", Int((min(max($0, 0), 1) * 255).rounded())) }.joined() }
  private func link(_ g: GUID?) -> JSON? { g.map { g in ["id": Scene.name(g), "name": scene.position(g).map(scene.title) ?? "not in this file"] } }
  private func link(_ v: Any?) -> JSON? {      // a StyleId or VariableID
    let o = v as? JSON; if let s = o?["guid"] as? String, let g = Scene.guid(s) { return g == GUID(UInt32.max) << 32 | GUID(UInt32.max) ? nil : link(g) }
    return (o?["assetRef"] as? JSON).map { ["library_key": $0["key"] ?? ""] } }
  private func paint(_ p: Paint) -> JSON {
    var o: JSON = ["type": [0: "SOLID", 1: "GRADIENT_LINEAR", 2: "GRADIENT_RADIAL", 3: "GRADIENT_ANGULAR", 4: "GRADIENT_DIAMOND", 5: "IMAGE", 7: "VIDEO", 8: "PATTERN"][p.type] ?? "OTHER"]
    if p.type == 0 { o["color"] = hex(p.color) }
    if !p.stops.isEmpty { o["stops"] = p.stops.map { s -> JSON in var q: JSON = ["color": hex(s.0), "position": tidy(s.1)]; if s.0[3] < 0.995 { q["opacity"] = tidy(s.0[3]) }; return q } }
    if p.type == 5 { o["scale_mode"] = ["STRETCH", "FIT", "FILL", "TILE"][min(max(p.scaleMode, 0), 3)] }
    let a = p.opacity * (p.type == 0 ? p.color[3] : 1); if a < 0.995 { o["opacity"] = tidy(a) }
    if !p.visible { o["visible"] = false }
    if let v = link(p.colorVar) { o["variable"] = v }; return o }
  private func effect(_ e: Effect, spread: Any?) -> JSON {
    var o: JSON = ["type": [0: "INNER_SHADOW", 1: "DROP_SHADOW", 2: "LAYER_BLUR", 3: "BACKGROUND_BLUR"][e.type] ?? "OTHER", "radius": tidy(e.radius)]
    if e.type < 2 { o["color"] = hex(e.color); o["opacity"] = tidy(e.color[3]); o["x"] = tidy(e.offset.x); o["y"] = tidy(e.offset.y); if let s = spread as? Double, s != 0 { o["spread"] = tidy(s) } }
    if !e.visible { o["visible"] = false }; return o }
  private static let layout: Set<String> = ["stackHorizontalPadding", "stackVerticalPadding", "stackPaddingRight", "stackPaddingBottom", "stackPrimaryAlignItems", "stackCounterAlignItems", "stackPrimarySizing", "stackCounterSizing", "stackWrap", "stackCounterSpacing", "gridRowGap", "gridColumnGap"]
  private static let more: Set<String> = layout.union(["locked", "strokeAlign", "dashPattern", "textAlignHorizontal", "textAlignVertical", "textAutoResize", "textCase", "textDecoration", "lineHeight", "letterSpacing", "paragraphSpacing", "maxLines", "styleIdForText", "styleIdForEffect", "styleIdForGrid",
    "horizontalConstraint", "verticalConstraint", "stackChildPrimaryGrow", "stackChildAlignSelf", "stackPositioning", "minSize", "maxSize", "variableConsumptionMap", "componentPropAssignments", "symbolDescription", "description", "effects", "blendMode"])
  private func measure(_ v: Any?) -> Any? { guard let o = v as? JSON, let n = o["value"] as? Double else { return nil }; let u = o["units"] as? String; return u == "PIXELS" ? tidy(n) : u == "PERCENT" ? "\(tidy(n))%" : "\(tidy(n * 100))%" }

  private func details(_ f: Scene.Found) throws -> JSON {
    let n = f.node, p = n.p, i = n.index, raw = try scene.fields(i, Self.more)
    var o = brief(scene.id(n), i, p); o["text"] = nil; o["page"] = page(f.page)
    if p.type == "CANVAS" { o["children"] = scene.inside(i).count; return o }
    o["on_page"] = box(f.box)
    if let q = n.parent { o["parent"] = scene.id(q) } else if let q = scene.parent(i) { o["parent"] = Scene.name(scene.guid(of: q)) }
    if !n.insideInstance { let up = path(i); if !up.isEmpty { o["in"] = up } }
    let deg = angle(p.transform ?? .identity); if deg != 0 { o["rotation"] = tidy(deg) }
    if let v = p.opacity, v < 0.995 { o["opacity"] = tidy(v) }
    if let b = raw["blendMode"] as? String, b != "NORMAL", b != "PASS_THROUGH" { o["blend_mode"] = b }
    if raw["locked"] as? Bool == true { o["locked"] = true }
    if let r = p.radii, r.contains(where: { $0 > 0 }) { o["corner_radius"] = Set(r).count == 1 ? tidy(r[0]) : ["top_left": tidy(r[0]), "top_right": tidy(r[1]), "bottom_right": tidy(r[2]), "bottom_left": tidy(r[3])] as JSON }
    if let q = p.fills, !q.isEmpty { o["fills"] = q.map(paint) }
    if let q = p.strokes, !q.isEmpty { o["strokes"] = q.map(paint); o["stroke_weight"] = tidy(p.strokeWeight ?? 1); if let a = p.centred ? "CENTER" as Any? : raw["strokeAlign"] { o["stroke_align"] = a }; if let d = raw["dashPattern"] as? [Double], !d.isEmpty { o["dash"] = d.map { tidy($0) } } }
    if let q = p.effects, !q.isEmpty { let s = raw["effects"] as? [JSON]; o["effects"] = q.enumerated().map { effect($1, spread: s?.count == q.count ? s?[$0]["spread"] : nil) } }
    if let v = link(p.fillStyle) { o["fill_style"] = v }; if let v = link(p.strokeStyle) { o["stroke_style"] = v }
    for (k, t) in [("styleIdForText", "text_style"), ("styleIdForEffect", "effect_style"), ("styleIdForGrid", "grid_style")] { if let v = link(raw[k]) { o[t] = v } }
    if let t = p.text {
      o["text"] = String(t.prefix(20_000)); if t.count > 20_000 { o["text_cut"] = true }
      var s: JSON = [:]; if let q = p.font { s["family"] = q[0]; s["style"] = q[1] }; if let z = p.fontSize { s["size"] = tidy(z) }
      s["line_height"] = measure(raw["lineHeight"]); s["letter_spacing"] = measure(raw["letterSpacing"]); if let v = raw["paragraphSpacing"] as? Double, v != 0 { s["paragraph_spacing"] = tidy(v) }
      s["align"] = raw["textAlignHorizontal"] ?? "LEFT"; s["align_vertical"] = raw["textAlignVertical"] ?? "TOP"; s["resize"] = raw["textAutoResize"]
      if let c = raw["textCase"] as? String, c != "ORIGINAL" { s["case"] = c }; if let c = raw["textDecoration"] as? String, c != "NONE" { s["decoration"] = c }; if let m = raw["maxLines"] as? Int, m > 0 { s["max_lines"] = m }
      o["type_style"] = s }
    let main = (p.type == "INSTANCE" ? p.swapped ?? p.symbol : nil).flatMap(scene.position)
    if let m = p.stack, m > 0 {
      let base = try main.map { try scene.fields($0, Self.layout) } ?? [:], v = base.merging(raw) { $1 }, l = tidy((v["stackHorizontalPadding"] as? Double) ?? 0), t = tidy((v["stackVerticalPadding"] as? Double) ?? 0)
      var s: JSON = ["direction": ["", "HORIZONTAL", "VERTICAL", "GRID"][min(m, 3)], "gap": tidy(p.gap ?? 0), "padding": ["left": l, "top": t, "right": (v["stackPaddingRight"] as? Double).map { tidy($0) } ?? 0, "bottom": (v["stackPaddingBottom"] as? Double).map { tidy($0) } ?? 0] as JSON,
        "align_main": v["stackPrimaryAlignItems"] ?? "MIN", "align_cross": v["stackCounterAlignItems"] ?? "MIN"]
      // Left out, the main direction fits its contents and the other is fixed.
      func sizing(_ k: String) -> String { (v[k] as? String ?? (k == "stackPrimarySizing" ? "RESIZE_TO_FIT" : "FIXED")).hasPrefix("RESIZE_TO_FIT") ? "HUG" : "FIXED" }; s["size_main"] = sizing("stackPrimarySizing"); s["size_cross"] = sizing("stackCounterSizing")
      if v["stackWrap"] as? String == "WRAP" { s["wrap"] = true; if let g = v["stackCounterSpacing"] as? Double { s["cross_gap"] = tidy(g) } }
      if m == 3 { for (k, q) in [("gridRowGap", "row_gap"), ("gridColumnGap", "column_gap")] { if let g = v[k] as? Double { s[q] = tidy(g) } } }
      o["auto_layout"] = s }
    var fit: JSON = [:]; if let g = raw["stackChildPrimaryGrow"] as? Double, g > 0 { fit["main"] = "FILL" }; if raw["stackChildAlignSelf"] as? String == "STRETCH" { fit["cross"] = "FILL" }; if raw["stackPositioning"] as? String == "ABSOLUTE" { fit["position"] = "ABSOLUTE" }; if !fit.isEmpty { o["in_auto_layout"] = fit }
    if let h = raw["horizontalConstraint"], let v = raw["verticalConstraint"] { o["constraints"] = ["horizontal": h, "vertical": v] }
    if let m = main {
      var c: JSON = ["id": Scene.name(scene.guid(of: m)), "name": scene.title(m)]; let owner = scene.parent(m).flatMap { isSet($0) ? $0 : nil }
      if let s = owner { c["set"] = ["id": Scene.name(scene.guid(of: s)), "name": scene.title(s)] }; o["component"] = c
      let set = properties(raw["componentPropAssignments"], of: owner ?? m); if !set.isEmpty { o["properties"] = set } }
    if p.type == "SYMBOL" || type(i, p) == "COMPONENT_SET" {
      if let d = (raw["symbolDescription"] ?? raw["description"]) as? String, !d.isEmpty { o["description"] = String(d.prefix(4000)) }
      if let s = scene.parent(i), p.type == "SYMBOL", isSet(s) { o["set"] = ["id": Scene.name(scene.guid(of: s)), "name": scene.title(s)] }
      let d = (try scene.fields(i, ["componentPropDefs"])["componentPropDefs"] as? [JSON] ?? []).compactMap { $0["name"] as? String }; if !d.isEmpty { o["property_names"] = d } }
    var bound: JSON = [:]
    for e in (raw["variableConsumptionMap"] as? JSON)?["entries"] as? [JSON] ?? [] { if let k = e["variableField"] as? String, let v = link(((e["variableData"] as? JSON)?["value"] as? JSON)?["alias"]) { bound[k.lowercased()] = v } }
    if !bound.isEmpty { o["variables"] = bound }
    let count = n.children.count; if count > 0 { o["children"] = count }
    if n.insideInstance { o["part_of_instance"] = n.outer.map { scene.id($0) } ?? "" }
    let d = scene.differences(n).prefix(60).map { ["layer": $0.layer, "what": $0.what] }; if !d.isEmpty { o["changed_from_component"] = d }; return o
  }
  private func properties(_ v: Any?, of m: Int) -> JSON {
    guard let list = v as? [JSON] else { return [:] }
    let defs = Dictionary(((try? scene.fields(m, ["componentPropDefs"]))?["componentPropDefs"] as? [JSON] ?? []).compactMap { d in (d["id"] as? String).flatMap { id in (d["name"] as? String).map { (id, $0) } } }, uniquingKeysWith: { a, _ in a })
    var o: JSON = [:]
    for a in list { guard let id = a["defID"] as? String, let name = defs[id] else { continue }
      let q = ((a["varValue"] as? JSON)?["value"] as? JSON ?? [:]).merging(a["value"] as? JSON ?? [:]) { a, _ in a }
      if let b = q["boolValue"] { o[name] = b } else if let t = ((q["textDataValue"] ?? q["textValue"]) as? JSON)?["characters"] ?? q["textValue"] as? String { o[name] = t }
      else if let g = ((q["symbolIdValue"] as? JSON)?["guid"] ?? q["guidValue"]) as? String, let l = link(Scene.guid(g)) { o[name] = l } }
    return o }

  // Variables and styles
  private func variables(_ a: JSON) throws -> JSON {
    let from = try offset(a), limit = a["limit"] as? Int ?? 100, q = a["query"] as? String ?? "", want = a["type"] as? String
    agents.show(agent, "Reading variables")
    let all = once { scene.all("VARIABLE") }; var modes: [String: (String, [String: String])] = [:], out: [JSON] = [], n = from, more = false
    func set(_ g: String) -> (String, [String: String]) {
      if let m = modes[g] { return m }
      guard let i = Scene.guid(g).flatMap(scene.position), let f = try? scene.fields(i, ["variableSetModes"]) else { return ("", [:]) }
      let m = (scene.title(i), Dictionary((f["variableSetModes"] as? [JSON] ?? []).map { ($0["id"] as? String ?? "", $0["name"] as? String ?? "") }, uniquingKeysWith: { a, _ in a })); modes[g] = m; return m }
    let whole = try turns {
      guard n < all.count else { return false }; let i = all[n]; n += 1
      let f = try scene.fields(i, ["variableSetID", "variableResolvedType", "variableDataValues", "isSoftDeleted"]), type = f["variableResolvedType"] as? String ?? "BOOLEAN"
      guard f["isSoftDeleted"] as? Bool != true, want == nil || want == type else { return true }
      let s = set((f["variableSetID"] as? JSON)?["guid"] as? String ?? ""), name = scene.title(i); guard !s.0.isEmpty else { return true }
      if !q.isEmpty, !name.localizedCaseInsensitiveContains(q), !s.0.localizedCaseInsensitiveContains(q) { return true }
      if out.count == limit { more = true; n -= 1; return false }
      var values: JSON = [:]
      for e in (f["variableDataValues"] as? JSON)?["entries"] as? [JSON] ?? [] { guard let v = (e["variableData"] as? JSON)?["value"] as? JSON else { continue }
        let id = e["modeID"] as? String ?? "", mode = s.1[id].flatMap { $0.isEmpty ? nil : $0 } ?? id
        if let c = v["colorValue"] as? JSON { let k = ["r", "g", "b", "a"].map { CGFloat(c[$0] as? Double ?? 1) }; values[mode] = hex(k) + (k[3] < 0.995 ? " \(tidy(k[3] * 100))%" : "") }
        else if let x = v["floatValue"] as? Double { values[mode] = tidy(x) } else if let x = v["textValue"] ?? v["boolValue"] { values[mode] = x }
        else if let l = link(v["alias"]) { values[mode] = ["variable": l["name"] ?? l["library_key"] ?? ""] } }
      out.append(["id": Scene.name(scene.guid(of: i)), "name": name, "collection": s.0, "type": type, "values": values]); return true }
    var r: JSON = ["variables": out]; if more || !whole { r["next_cursor"] = "\(n)" }; return text(r)
  }
  private func styles(_ a: JSON) throws -> JSON {
    let from = try offset(a), limit = a["limit"] as? Int ?? 100, q = a["query"] as? String ?? "", want = a["type"] as? String
    agents.show(agent, "Reading styles")
    let all = once { scene.styleRecords() }; var out: [JSON] = [], n = from, more = false
    let whole = try turns {
      guard n < all.count else { return false }; let i = all[n]; n += 1
      let f = try scene.fields(i, ["styleType", "isSoftDeleted", "isSoftDeletedStyle", "lineHeight", "letterSpacing", "effects", "layoutGrids", "styleDescription", "description"]), name = scene.title(i)
      guard let type = f["styleType"] as? String, type != "NONE", want == nil || want == type, f["isSoftDeleted"] as? Bool != true, f["isSoftDeletedStyle"] as? Bool != true, q.isEmpty || name.localizedCaseInsensitiveContains(q) else { return true }
      if out.count == limit { more = true; n -= 1; return false }
      let p = try scene.look(i); var o: JSON = ["id": Scene.name(scene.guid(of: i)), "name": name, "type": type]
      if let d = (f["styleDescription"] ?? f["description"]) as? String, !d.isEmpty { o["description"] = String(d.prefix(500)) }
      switch type {
      case "FILL": o["fills"] = (p.fills ?? []).map(paint)
      case "TEXT": o["family"] = p.font?[0]; o["style"] = p.font?[1]; o["size"] = p.fontSize.map { tidy($0) }; o["line_height"] = measure(f["lineHeight"]); o["letter_spacing"] = measure(f["letterSpacing"])
      case "EFFECT": let s = f["effects"] as? [JSON]; o["effects"] = (p.effects ?? []).enumerated().map { k, e in effect(e, spread: s?.count == p.effects?.count ? s?[k]["spread"] : nil) }
      case "GRID": o["grids"] = (f["layoutGrids"] as? [JSON] ?? []).map { g in g.filter { ["type", "axis", "numSections", "offset", "sectionSize", "gutterSize"].contains($0.key) }.mapValues { ($0 as? Double).map { tidy($0) } ?? $0 } }
      default: break }
      out.append(o); return true }
    var r: JSON = ["styles": out]; if more || !whole { r["next_cursor"] = "\(n)" }; return text(r)
  }

  private func selection() throws -> JSON {
    let (page, view, zoom, all) = DispatchQueue.main.sync { let c = agents.editor.canvas; return (agents.editor.pageIndex, c.visiblePage, c.zoom, c.selection) }
    var o: JSON = ["view": box(view), "zoom_percent": tidy(zoom * 100)]
    try once { o["page"] = self.page(page); let live = all.filter { !scene.isGone($0.index) }; if live.count > 1 { o["selected_ids"] = live.prefix(500).map { scene.id($0) }; o["selected_count"] = live.count }; if let sel = live.last { o["selected"] = try details(found(scene.id(sel))) } else { o["selected"] = NSNull() } }
    agents.show(agent, "Looking at your selection"); return text(o)
  }

  private func picture(_ a: JSON) throws -> JSON {
    let id = a["id"] as? String ?? ""
    let (pic, scale, f) = try once { () -> (StripPicture, CGFloat, Scene.Found) in
      let f = try found(id), isPage = f.node.p.type == "CANVAS", b = isPage ? Painter.bounds(f.node) : f.node.pageFrame, long = max(b.width, b.height)
      if f.node.p.visible == false { throw AgentRefusal("That layer is hidden, so its picture would be empty.") }
      guard !b.isNull, long > 0 else { throw AgentRefusal("There is nothing to draw in \(id.prefix(80)).") }
      let s = min((a["scale"] as? NSNumber).map { CGFloat($0.doubleValue) } ?? min(2, 1568 / long), 4096 / long)
      guard let p = StripPicture(engine.painter, f, scale: s) else { throw AgentRefusal("That layer is too small or too thin to draw at this scale. Try a larger scale.") }; return (p, s, f) }
    agents.show(agent, "Looking at “\(f.node.p.name ?? "")”", page: f.page, f.node.p.type == "CANVAS" ? [] : [f.box])
    // One strip at a time, so the person can keep working while a large layer is drawn.
    while once({ autoreleasepool { pic.step() } }) { pic.fetch(); usleep(400) }
    guard let d = pic.png() else { throw AgentRefusal("\(appName) couldn't make that picture.") }
    return ["content": [["type": "image", "data": d.base64EncodedString(), "mimeType": "image/png"], ["type": "text", "text": String(decoding: Wire.encode(["id": id, "width": pic.width, "height": pic.height, "scale_percent": tidy(scale * 100)]), as: UTF8.self)]], "isError": false]
  }
}
/// Rotation in degrees, anticlockwise, as the inspector shows it.
func angle(_ t: CGAffineTransform) -> Double { let d = -atan2(Double(t.b), Double(t.a)) * 180 / .pi; return abs(d) < 0.005 ? 0 : d }
