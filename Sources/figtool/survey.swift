import Foundation
import CoreGraphics
import FigCodec

/// figtool file schema Name... : the fields of a type, as the file itself describes them
func showSchema(_ doc: FigDocument, _ names: [String]) {
  let base = [-1: "bool", -2: "byte", -3: "int", -4: "uint", -5: "float", -6: "string", -7: "int64", -8: "uint64"]
  for n in names { guard let i = doc.schema.index[n] else { print(n, "absent"); continue }; let d = doc.schema.defs[i]
    print(n, d.kind, d.fields.map { "\($0.id):\($0.name)" + (d.kind == .enumeration ? "" : " \(base[$0.type] ?? ($0.type >= 0 ? doc.schema.defs[$0.type].name : "?"))\($0.isArray ? "[]" : "")") }.joined(separator: ", "), "\n") }
}

/// Reads any value into dictionaries, arrays, strings and numbers.
func plain(_ s: Schema, _ t: Int, _ r: inout Reader) throws -> Any {
  switch t {
  case -1: return try r.byte() != 0
  case -2: return Int(try r.byte())
  case -3: return try r.varint()
  case -4: return try r.varuint()
  case -5: let b0 = try r.byte(); if b0 == 0 { return 0.0 }
    let v = UInt32(b0) | UInt32(try r.byte()) << 8 | UInt32(try r.byte()) << 16 | UInt32(try r.byte()) << 24; return Double(Float(bitPattern: v << 23 | v >> 9))
  case -6: return try r.string()
  case -7, -8: while try r.byte() & 128 != 0 {}; return 0
  default: break }
  let d = s.defs[t]
  if d.kind == .enumeration { let v = try r.varuint(); return d.fields.first { $0.id == v }?.name ?? "\(v)" }
  var o: [String: Any] = [:]
  func one(_ f: Field, _ r: inout Reader) throws {
    if !f.isArray { o[f.name] = try plain(s, f.type, &r); return }
    let n = try r.varuint(); if f.type == -2 { try r.advance(n); o[f.name] = n; return }
    o[f.name] = try (0..<n).map { _ in try plain(s, f.type, &r) } }
  if d.kind == .structure { for f in d.fields { try one(f, &r) } } else { while true { let id = try r.varuint(); if id == 0 { break }; try one(s.field(t, id), &r) } }
  return o
}
typealias Dict = [String: Any]
extension Dictionary where Key == String, Value == Any {
  func num(_ k: String) -> Double { (self[k] as? Double) ?? (self[k] as? Int).map(Double.init) ?? 0 }
  func list(_ k: String) -> [Dict] { self[k] as? [Dict] ?? [] }
}
/// Everything about one layer record that changes how it is drawn, as short labels.
func traits(_ n: Dict) -> Set<String> {
  var o = Set<String>(); let type = n["type"] as? String ?? "-"
  func paints(_ k: String, _ list: [Dict]) { for p in list where p["visible"] as? Bool != false && (p["opacity"] as? Double ?? 1) > 0 {
    let t = p["type"] as? String ?? "SOLID"; o.insert("\(k) \(t)")
    if let b = p["blendMode"] as? String, b != "NORMAL", b != "PASS_THROUGH" { o.insert("\(k) blend \(b)") }
    if t == "IMAGE" || t == "VIDEO" { let m = p["imageScaleMode"] as? String ?? "default"; o.insert("\(k) image \(m)\(p.num("rotation") != 0 ? " rotated" : "")")
      if let t = p["transform"] as? Dict, m == "STRETCH", abs(t.num("m00") - 1) + abs(t.num("m11") - 1) + abs(t.num("m02")) + abs(t.num("m12")) > 0.001 { o.insert("\(k) image cropped") } }
    if let f = p["paintFilter"] as? Dict, f.values.contains(where: { ($0 as? Double ?? 0) != 0 }) { o.insert("\(k) image adjustments") }
    if let f = p["filterColorAdjust"] as? Dict, f.values.contains(where: { ($0 as? Double ?? 0) != 0 }) { o.insert("\(k) old image adjustments") }
    if p["interpolationColorSpace"] != nil { o.insert("\(k) interpolation \(p["interpolationColorSpace"]!)") }
    if let v = p["opacityVar"] as? Dict, !v.isEmpty { o.insert("\(k) opacity variable") }
    if let v = p["stopsVar"] as? [Dict], !v.isEmpty { o.insert("\(k) stop variables") } } }
  paints("fill", n.list("fillPaints")); paints("stroke", n.list("strokePaints"))
  let stroked = n.list("strokePaints").contains { $0["visible"] as? Bool != false }
  if stroked {
    o.insert("stroke align \(n["strokeAlign"] ?? "unset")"); o.insert("stroke cap \(n["strokeCap"] ?? "unset")"); o.insert("stroke join \(n["strokeJoin"] ?? "unset")")
    if let d = n["dashPattern"] as? [Any], !d.isEmpty { o.insert("stroke dashed") }
    if n["borderStrokeWeightsIndependent"] as? Bool == true { o.insert("stroke per side") }
    o.insert(n["strokeGeometry"] == nil ? "stroke without outline \(type)" : "stroke with outline"); if type == "TEXT" { o.insert("text stroke") } }
  for e in n.list("effects") where e["visible"] as? Bool != false {
    let t = e["type"] as? String ?? "?"; o.insert("effect \(t)"); if type == "TEXT" { o.insert("effect \(t) on text") }
    if e.num("spread") != 0 { o.insert("effect \(t) spread") }
    if t == "DROP_SHADOW" { o.insert(e["showShadowBehindNode"] as? Bool == true ? "shadow shown behind" : "shadow cut out") }
    if let b = e["blendMode"] as? String, b != "NORMAL", b != "PASS_THROUGH" { o.insert("effect blend \(b)") }
    if let v = e["blurOpType"] as? String, v != "NORMAL" { o.insert("effect \(v) blur") } }
  if n.list("effects").filter({ $0["visible"] as? Bool != false && $0["type"] as? String == "DROP_SHADOW" }).count > 1 { o.insert("several drop shadows") }
  if let b = n["blendMode"] as? String, b != "NORMAL", b != "PASS_THROUGH" { o.insert("layer blend \(b)") }
  if n["blendMode"] as? String == "PASS_THROUGH" { o.insert("layer pass through") }
  if n["mask"] as? Bool == true { o.insert("mask \(n["maskType"] ?? "type unset") outline=\(n["maskIsOutline"] ?? "unset") \(type)") }
  if n.num("cornerSmoothing") > 0 { o.insert("corner smoothing\(n["fillGeometry"] == nil ? " without outline" : "")") }
  if n["fillGeometry"] == nil, !n.list("fillPaints").isEmpty, type != "TEXT" { o.insert("fill without outline \(type)") }
  if type == "TEXT" {
    let d = n["derivedTextData"] as? Dict; if d == nil { o.insert("text without outlines") }
    for g in d?.list("glyphs") ?? [] { if let e = g["emojiCodePoints"] as? [Any], !e.isEmpty { o.insert("text emoji") }; if g.num("rotation") != 0 { o.insert("text rotated letters") } }
    for k in ["decorations", "blockquotes", "checklistMarkers", "mentionBoxes"] { if !(d?.list(k) ?? []).isEmpty { o.insert("text \(k)") } }
    if let v = n["textDecoration"] as? String, v != "NONE" { o.insert("text \(v)") }
    if n["textDecorationFillPaints"] != nil { o.insert("text decoration own colour") }
    if let v = n["textDecorationStyle"] as? String { o.insert("text decoration style \(v)") }
    if n["textTruncation"] as? String == "ENDING" { o.insert("text truncated") }
    if ((n["textData"] as? Dict)?.list("styleOverrideTable") ?? []).contains(where: { !$0.list("fillPaints").isEmpty || $0["styleIdForFill"] != nil }) { o.insert("text mixed colours") } }
  if type == "CANVAS" { o.insert("page background \(n["backgroundColor"].map { v in let c = v as! Dict; return ["r", "g", "b", "a"].map { String(format: "%.2f", c.num($0)) }.joined(separator: ",") } ?? "none") enabled \(n["backgroundEnabled"] ?? "unset") opacity \(n["backgroundOpacity"] ?? "unset") paints \(n.list("backgroundPaints").count)") }
  if let s = n["strokeBrushGuid"] { _ = s; o.insert("stroke brush") }
  for k in ["dynamicStrokeSettings", "pathTrim", "strokeOffset", "customEffects", "geoBundleGeometry"] where n[k] != nil { o.insert("has \(k)") }
  if n["styleIdForEffect"] != nil { o.insert("effect style") }
  o.insert("type \(type)"); return o
}
/// figtool file survey : how many layers use each visual feature. "drawn" counts visible layers on all pages, with components expanded.
func survey(_ doc: FigDocument, _ scene: Scene) throws {
  var stored: [String: Int] = [:], drawn: [String: Int] = [:], over: [String: Int] = [:], example: [String: String] = [:], known: [Int: Set<String>] = [:]
  let nd = doc.schema.index["NodeChange"]!
  func record(_ i: Int) throws -> Dict { try doc.message.withUnsafeBytes { raw in var r = Reader(raw.bindMemory(to: UInt8.self).baseAddress!, count: doc.nodes[i].upperBound, pos: doc.nodes[i].lowerBound); return try plain(doc.schema, nd, &r) as! Dict } }
  for i in doc.nodes.indices { try autoreleasepool { let n = try record(i), t = traits(n); known[i] = t; for k in t { stored[k, default: 0] += 1 }
    for o in (n["symbolData"] as? Dict)?.list("symbolOverrides") ?? [] { for k in traits(o) { over[k, default: 0] += 1 } } } }
  for p in scene.pages.indices { try autoreleasepool {
    func walk(_ n: Node, _ path: String) { guard n.p.visible != false, (n.p.opacity ?? 1) > 0 else { return }
      for k in known[n.index] ?? [] { drawn[k, default: 0] += 1; if example[k] == nil { example[k] = path } }
      for (j, c) in n.children.enumerated() { walk(c, path + " \(j)") } }
    let (page, ids) = try scene.emptyPage(p); for k in known[page.index] ?? [] { drawn[k, default: 0] += 1; if example[k] == nil { example[k] = "\(p)" } }
    for (j, i) in ids.enumerated() { try autoreleasepool { walk(try scene.layer(i), "\(p) \(j)") } }; scene.trim() } }
  for k in Set(stored.keys).union(over.keys).sorted() { print([k, "\(drawn[k] ?? 0)", "\(stored[k] ?? 0)", "\(over[k] ?? 0)", example[k] ?? "-"].joined(separator: "\t")) }
}
/// figtool file gaps : visible layers, with overrides applied, that end up with nothing to draw or that need a fallback
func gaps(_ doc: FigDocument, _ scene: Scene) throws {
  var c: [String: (Int, String)] = [:]
  func add(_ k: String, _ p: String) { c[k] = ((c[k]?.0 ?? 0) + 1, c[k]?.1 ?? p) }
  let painter = Painter(scene, try Archive(URL(fileURLWithPath: CommandLine.arguments[1])))
  for p in scene.pages.indices { try autoreleasepool {
    func walk(_ n: Node, _ path: String) { guard n.p.visible != false, (n.p.opacity ?? 1) > 0, let s = n.p.size, max(s.width, s.height) > 0 else { return }
      let t = n.p.type ?? "?", fills = (n.p.fills ?? []).contains { $0.visible && $0.opacity > 0 }, strokes = (n.p.strokes ?? []).contains { $0.visible && $0.opacity > 0 } && (n.p.strokeWeight ?? 1) > 0
      let path = path + " #\(n.index)"
      if fills, t != "TEXT" { if n.p.fillGeo == nil { add("no fill outline \(t)", path) } else if n.p.fillGeo!.isEmpty, !["LINE", "VECTOR"].contains(t) { add("empty fill outline \(t)", path) } }
      if strokes { if n.p.strokeGeo == nil { add("no stroke outline \(t)", path) } else if n.p.strokeGeo!.isEmpty { add("empty stroke outline \(t)", path) } }
      if t != "TEXT", n.p.fillGeo?.isEmpty == false, let b = painter.outlineBox(n), !b.isNull {
        let box = Painter.boxes.contains(t), off = box ? max(abs(b.minX), abs(b.minY), abs(b.maxX - s.width), abs(b.maxY - s.height)) : max(-b.minX, -b.minY, b.maxX - s.width, b.maxY - s.height), small = !box && max(b.width / max(s.width, 1), b.height / max(s.height, 1)) < 0.7
        if off > 1.5 || small { add("\(box ? "box" : "shape") outline does not fit \(fills ? "" : "(no fill) ")\(n.insideInstance ? "in instance" : "plain")", path) } else { add("outline fits", path) } }
      if t == "TEXT" { let txt = n.p.text ?? ""; if n.p.glyphs == nil, !txt.isEmpty { add("text without letters", path) }
        if txt.unicodeScalars.contains(where: { $0.properties.isEmojiPresentation }) { add("text with emoji", path) } }
      if n.p.type == "INSTANCE", !n.hasChildren, !fills { add("instance with no contents", path) }
      let fx = (n.p.effects ?? []).filter(\.visible)
      if fx.contains(where: { $0.type == 1 }) { if !fills { add(strokes ? "shadow on stroke only \(t)" : n.hasChildren ? "shadow on contents \(t)" : "shadow on nothing \(t)", path) }
        if strokes, fills { add("shadow on fill and stroke \(t)", path) } }
      if fx.contains(where: { $0.type == 0 }), !fills { add("inner shadow without fill \(t)", path) }
      if fx.contains(where: { $0.type == 3 }), !fills { add("background blur without fill \(t)", path) }
      if let b = n.p.blend { add("blend \(b) \(n.hasChildren ? "container" : "leaf")", path) }
      for k in n.children { walk(k, path) } }
    let (_, ids) = try scene.emptyPage(p)
    for (j, i) in ids.enumerated() { try autoreleasepool { walk(try scene.layer(i), "\(p) \(j)") } }; scene.trim() } }
  for (k, v) in c.sorted(by: { $0.value.0 > $1.value.0 }) { print("\(v.0)\t\(k)\t\(v.1)") }
}
/// figtool file find "label" : layer records that carry one of the survey's labels
func find(_ doc: FigDocument, _ label: String) throws {
  let nd = doc.schema.index["NodeChange"]!
  for i in doc.nodes.indices { try autoreleasepool { let n = try doc.message.withUnsafeBytes { raw in var r = Reader(raw.bindMemory(to: UInt8.self).baseAddress!, count: doc.nodes[i].upperBound, pos: doc.nodes[i].lowerBound); return try plain(doc.schema, nd, &r) as! Dict }
    if traits(n).contains(label) { print(i) } } }
}
