import Foundation
import FigCodec


private extension Dictionary where Key == String, Value == Any {
  func part(_ k: String) -> Dict? { self[k] as? Dict }
}
/// figtool file parts : how real copies of components store their changes.
func parts(_ scene: Scene) throws {
  var tally: [String: [String: Int]] = [:], ex: [String: [String]] = [:]
  func add(_ t: String, _ k: String, _ e: String = "") { tally[t, default: [:]][k, default: 0] += 1; if !e.isEmpty, (ex[t + "/" + k] ?? []).count < 4 { ex[t + "/" + k, default: []].append(e) } }
  func steps(_ d: Dict) -> [String] { (d.part("guidPath")?["guids"] as? [Any] ?? []).compactMap { $0 as? String } }
  func shape(_ v: Any?) -> String { guard let d = v as? Dict else { return v is [Any] ? "[]" : "\(type(of: v ?? 0))" }; return "{" + d.keys.sorted().map { k in d[k] is Dict ? k + shape(d[k]) : k }.joined(separator: ",") + "}" }
  let textish = Set(["fontName", "fontSize", "lineHeight", "letterSpacing", "styleIdForText", "textData"])
  var defType: [String: String] = [:]
  for i in scene.all("SYMBOL") + scene.all("FRAME") {
    let f = try scene.fields(i, ["componentPropDefs", "isStateGroup", "variantPropSpecs", "stateGroupPropertyValueOrders", "overrideKey"])
    for d in f.list("componentPropDefs") { add("defs", scene.kind(i) + " " + (d["type"] as? String ?? "?") + " " + d.keys.sorted().joined(separator: ","), "#\(i)"); defType[d["id"] as? String ?? ""] = d["type"] as? String }
    if f["isStateGroup"] != nil { add("sets", f.keys.sorted().joined(separator: ","), "#\(i)") }
    if scene.kind(i) == "SYMBOL" { add("symbols", f.keys.sorted().joined(separator: ","), "#\(i)") } }
  for i in scene.all("INSTANCE") {
    let f = try scene.fields(i, ["symbolData", "derivedSymbolData", "componentPropAssignments", "derivedSymbolDataLayoutVersion", "overriddenSymbolID", "size", "derivedTextData", "overrideKey", "componentPropRefs", "parameterConsumptionMap", "variantPropSpecs", "fillPaints"])
    let sd = f.part("symbolData") ?? [:], main = sd["symbolID"] as? String ?? "?", key = Scene.guid(main).flatMap(scene.position).flatMap { try? scene.fields($0, ["overrideKey"])["overrideKey"] as? String } ?? main
    add("instance", f.keys.sorted().joined(separator: ","), "#\(i)"); add("symbolData", sd.keys.sorted().joined(separator: ","), "#\(i)")
    let derived = Dictionary(f.list("derivedSymbolData").map { (steps($0).joined(separator: ";"), $0) }, uniquingKeysWith: { a, _ in a })
    for d in f.list("derivedSymbolData") { add("derived fields", d.keys.filter { $0 != "guidPath" }.sorted().joined(separator: ","), "#\(i)") }
    var seen = Set<String>()
    for o in sd.list("symbolOverrides") {
      let p = steps(o), ks = Set(o.keys).subtracting(["guidPath"]), name = p.joined(separator: ";")
      if !seen.insert(name).inserted { add("path twice", "yes", "#\(i) \(name)") }
      let own = p.count == 1 && (p[0] == main || p[0] == key); add("depth", own ? "self" : "\(p.count)")
      for k in ks { add(own ? "self fields" : "override fields", k, "#\(i) \(name)") }
      if !ks.isDisjoint(with: textish), !own { let d = derived[name]; add("text override", (ks.contains("textData") ? "words " : "look ") + (d == nil ? "no derived" : d!["derivedTextData"] != nil ? "derived text" : "derived without text"), "#\(i) \(name)") }
      if let t = o.part("textData") { add("override textData", t.keys.sorted().joined(separator: ","), "#\(i) \(name)") }
      for a in o.list("componentPropAssignments") { add("nested assign " + (defType[a["defID"] as? String ?? ""] ?? "?"), shape(a), "#\(i) \(name)") }
    }
    for a in f.list("componentPropAssignments") { add("assign " + (defType[a["defID"] as? String ?? ""] ?? "?"), shape(a), "#\(i)") }
  }
  for i in 0..<scene.total() where !["SYMBOL", "CANVAS", "VARIABLE"].contains(scene.kind(i)) {
    let f = try scene.fields(i, ["componentPropRefs", "parameterConsumptionMap"])
    for r in f.list("componentPropRefs") { add("refs", (r["componentPropNodeField"] as? String ?? "?") + " " + r.keys.sorted().joined(separator: ",") + " on " + scene.kind(i), "#\(i)") }
    if let m = f.part("parameterConsumptionMap") { for e in m.list("entries") { add("links", (e["variableField"] as? String ?? "?") + " " + shape(e) + " on " + scene.kind(i), "#\(i)") } } }
  for (t, v) in tally.sorted(by: { $0.key < $1.key }) { print("==", t, v.values.reduce(0, +)); for (k, n) in v.sorted(by: { $0.value > $1.value }).prefix(45) { print("  ", n, k, ex[t + "/" + k]?.joined(separator: " | ") ?? "") } }
}
/// figtool file parts2 : what copies repeat from their main component, and what happens to deleted ones.
func partsMore(_ scene: Scene) throws {
  var tally: [String: [String: Int]] = [:], ex: [String: [String]] = [:]
  func add(_ t: String, _ k: String, _ e: String = "") { tally[t, default: [:]][k, default: 0] += 1; if !e.isEmpty, (ex[t + "/" + k] ?? []).count < 4 { ex[t + "/" + k, default: []].append(e) } }
  func same(_ a: Any?, _ b: Any?) -> Bool { (a as? NSObject) == (b as? NSObject) }
  let names = Set(scene.doc.schema.defs[scene.doc.schema.index["NodeChange"]!].fields.map(\.name))
  print("schema:", names.filter { $0.lowercased().contains("detach") || $0.lowercased().contains("deletion") || $0.lowercased().contains("override") || $0.lowercased().contains("symbol") }.sorted())
  let heavy: Set<String> = ["derivedSymbolData", "fillGeometry", "strokeGeometry", "derivedTextData", "vectorData", "pluginData"], wanted = names.subtracting(heavy)
  var mains: [String: [String: Any]] = [:]
  for i in scene.all("SYMBOL") {
    let f = try scene.fields(i, wanted); mains[f["guid"] as? String ?? ""] = f
    let up = scene.parent(i), hidden = scene.climb(i) == nil
    add("symbols", (hidden ? "hidden" : "shown") + " in " + (up.map { scene.kind($0) + ((try? scene.fields($0, ["isStateGroup"])["isStateGroup"]) != nil ? " set" : "") } ?? "nothing") + (f["ancestorPathBeforeDeletion"] != nil ? " deleted" : "") + (f["sourceLibraryKey"] != nil ? " library" : ""), "#\(i)")
  }
  for i in scene.all("FRAME") { let f = try scene.fields(i, ["isStateGroup", "ancestorPathBeforeDeletion", "sourceLibraryKey", "detachedSymbolId"]); if f["isStateGroup"] != nil { add("sets", (scene.climb(i) == nil ? "hidden" : "shown") + (f["ancestorPathBeforeDeletion"] != nil ? " deleted" : "") + (f["sourceLibraryKey"] != nil ? " library" : ""), "#\(i)") }; if let d = f["detachedSymbolId"] { add("detached", "\(d)".count > 0 ? "yes" : "", "#\(i)") } }
  var keys: [String: Int] = [:]
  for i in 0..<scene.total() { if let k = try scene.fields(i, ["overrideKey"])["overrideKey"] as? String { keys[k, default: 0] += 1 } }
  print("override keys", keys.count, "used more than once", keys.values.filter { $0 > 1 }.count)
  for i in scene.all("INSTANCE") {
    let f = try scene.fields(i, wanted), sd = f["symbolData"] as? [String: Any] ?? [:], id = sd["symbolID"] as? String ?? ""
    guard let m = mains[id] else { add("instance of", "missing main", "#\(i)"); continue }
    let list = sd.list("symbolOverrides"), key = m["overrideKey"] as? String ?? id
    func steps(_ d: [String: Any]) -> [String] { ((d["guidPath"] as? [String: Any])?["guids"] as? [Any] ?? []).compactMap { $0 as? String } }
    var own = Set<String>(); var by: [String: Set<String>] = [:]
    for o in list { let p = steps(o), n = p.joined(separator: ";"); if p.count == 1, p[0] == id || p[0] == key { own.formUnion(o.keys) }
      let k = Set(o.keys).subtracting(["guidPath", "overrideLevel"]); if let was = by[n], !was.isDisjoint(with: k) { add("same path, same field", was.intersection(k).sorted().joined(separator: ","), "#\(i) \(n)") }; by[n, default: []].formUnion(k) }
    let scaled = (sd["uniformScaleFactor"] as? Double ?? 1) != 1
    for k in Set(f.keys).union(m.keys) { let a = f[k], b = m[k]; if a == nil { if !own.contains(k) { add("only on main", k, "#\(i)") } } else if b == nil { add("only on copy", k + (own.contains(k) ? " (own)" : ""), "#\(i)") } else { add(same(a, b) ? "copy same as main" : "copy differs" + (scaled ? " scaled" : ""), k + (own.contains(k) ? " (own)" : ""), "#\(i)") } }
  }
  for (t, v) in tally.sorted(by: { $0.key < $1.key }) { print("==", t, v.values.reduce(0, +)); for (k, n) in v.sorted(by: { $0.value > $1.value }).prefix(70) { print("  ", n, k, ex[t + "/" + k]?.joined(separator: " | ") ?? "") } }
}
/// figtool file under page name depth : every shown layer with this name, and what is in it
func under(_ scene: Scene, _ a: [String]) throws {
  let page = try scene.page(Int(a[0])!), want = a[1], deep = Int(a[2])!, most = a.count > 3 ? Int(a[3])! : 3; var n = 0
  func show(_ k: Node, _ d: Int) { let s = k.p.size ?? .zero, t = k.p.transform ?? .identity
    print(String(repeating: "  ", count: d) + "\(scene.id(k)) #\(k.index) \(k.p.type ?? "") '\((k.p.name ?? "").prefix(40))'\(k.p.visible == false ? " HIDDEN" : "") \(Int(s.width))x\(Int(s.height)) at \(Int(t.tx)),\(Int(t.ty)) stack \(k.p.stack ?? 0) fills \(k.p.fills?.count ?? 0) opacity \(k.p.opacity ?? 1) \(k.p.text?.debugDescription ?? "") glyphs \(k.p.glyphs?.count ?? -1)")
    if d < deep { for c in k.children { show(c, d + 1) } } }
  func walk(_ k: Node) { if k.p.name == want { n += 1; if n <= most { print("page frame", k.pageFrame, "in", k.parent?.p.name ?? ""); show(k, 0) } }; if k.p.visible != false { for c in k.children { walk(c) } } }
  walk(page); print(n, "of them")
}
/// figtool file loose page : small labelled copies whose box is wider than what is in it
func loose(_ scene: Scene, _ p: Int) throws {
  var by: [String: (n: Int, ex: String)] = [:], all = 0
  func walk(_ k: Node) { guard k.p.visible != false else { return }
    if k.p.type == "INSTANCE", k.p.stack == 1, let s = k.p.size, s.height < 50, s.width < 300 { let kids = k.children.filter { $0.p.visible != false }, texts = kids.filter { $0.p.type == "TEXT" }
      if let a = kids.first, let t = texts.first { all += 1; let lo = a.p.transform?.tx ?? 0, hi = kids.map { ($0.p.transform?.tx ?? 0) + ($0.p.size?.width ?? 0) }.max()!, slack = s.width - hi - lo
        if abs(slack) > 2 { let key = "\(k.p.name ?? "") \(Int(slack))"; by[key] = ((by[key]?.n ?? 0) + 1, by[key]?.ex ?? "\(scene.id(k)) #\(k.index) \(Int(s.width))x\(Int(s.height)) text \(t.p.text ?? "") at \(Int(lo)) to \(Int(hi)) in \(k.parent?.p.name ?? "") page \(k.pageFrame.origin)") } } }
    for c in k.children { walk(c) } }
  walk(try scene.page(p)); print("labelled copies:", all); for (k, v) in by.sorted(by: { $0.value.n > $1.value.n }).prefix(60) { print(v.n, k, "|", v.ex) }
}
/// figtool file draw scale out.png id ... : pictures of layers by id
func drawIDs(_ scene: Scene, _ zip: Archive, _ a: [String]) throws {
  let painter = Painter(scene, zip)
  for (k, id) in a.dropFirst(2).enumerated() { guard let f = try scene.lookUp(id) else { print("no", id); continue }
    guard let im = painter.picture(f.node, scale: CGFloat(Double(a[0])!)) else { print("cannot draw", id); continue }; save(im, k == 0 ? a[1] : a[1].replacingOccurrences(of: ".png", with: "-\(k).png")); print(id, "#\(f.node.index)", f.node.p.name ?? "", im.width, im.height) }
}
/// figtool file rootlook : where a copy's record looks different from its component plus the copy's own changes
func rootLook(_ scene: Scene) throws {
  var n = 0, by: [String: (n: Int, ex: String)] = [:]
  func say(_ k: String, _ i: Int) { by[k] = ((by[k]?.n ?? 0) + 1, by[k]?.ex ?? "#\(i)") }
  for i in scene.all("INSTANCE") { autoreleasepool { guard let r = try? scene.look(i), let q = (try? scene.layer(i))?.p else { return }; n += 1
    func d<T>(_ k: String, _ a: T?, _ b: T?) { if let a, "\(a)" != b.map({ "\($0)" }) { say(k + (b == nil ? " only on record" : ""), i) } }
    func colors(_ p: [Paint]?) -> String? { p?.map { "\($0.type) \($0.color.map { Int(($0 * 255).rounded()) }) \($0.visible) \(Int($0.opacity * 100)) \($0.image ?? "")" }.joined() }
    if r.fillStyle == nil { d("fills", colors(r.fills), colors(q.fills)) }; if r.strokeStyle == nil { d("strokes", colors(r.strokes), colors(q.strokes)) }
    d("radii", r.radii, q.radii); d("weight", r.strokeWeight, q.strokeWeight); d("opacity", r.opacity, q.opacity); d("stack", r.stack, q.stack); d("effects", r.effects?.map { "\($0.type)\($0.radius)\($0.visible)" }, q.effects?.map { "\($0.type)\($0.radius)\($0.visible)" }); d("noClip", r.noClip, q.noClip); d("sided", r.sided, q.sided); d("dash", r.dash, q.dash); d("blend", r.blend, q.blend); d("mask", r.mask, q.mask) }; if n % 5000 == 0 { scene.trim() } }
  print("copies", n); for (k, v) in by.sorted(by: { $0.value.n > $1.value.n }) { print(v.n, k, v.ex) }
}
/// figtool file styledfill : how changed paints say that they no longer follow a style
func styledFill(_ scene: Scene) throws {
  var c: [String: (Int, String)] = [:]
  for i in scene.all("INSTANCE") { let f = try scene.fields(i, ["symbolData"]); guard let l = (f["symbolData"] as? Dict)?["symbolOverrides"] as? [Dict] else { continue }
    for o in l where o["fillPaints"] != nil || o["strokePaints"] != nil { let k = "fill \(o["fillPaints"] != nil) style \((o["styleIdForFill"] as? Dict)?["guid"] as? String == "4294967295:4294967295" ? "none" : o["styleIdForFill"] != nil ? "yes" : "-") stroke \(o["strokePaints"] != nil) style \((o["styleIdForStrokeFill"] as? Dict)?["guid"] as? String == "4294967295:4294967295" ? "none" : o["styleIdForStrokeFill"] != nil ? "yes" : "-")"; c[k] = ((c[k]?.0 ?? 0) + 1, "#\(i)") } }
  for (k, v) in c.sorted(by: { $0.value.0 > $1.value.0 }) { print(v, k) }
}
