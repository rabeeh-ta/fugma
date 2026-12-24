import Foundation
import CoreGraphics
import FigCodec

/// figtool file fxsurvey : the values that noise, glass, soft blurs, special lines and repeated layers have, with how often and one layer number each. No names.
func effectSurvey(_ doc: FigDocument) throws {
  let nd = doc.schema.index["NodeChange"]!; var seen: [String: (Int, Int)] = [:]
  func say(_ v: Any) -> String {
    if let d = v as? Dict { return "{" + d.keys.sorted().filter { $0 != "id" }.map { "\($0): \(say(d[$0]!))" }.joined(separator: ", ") + "}" }
    if let l = v as? [Any] { return "[" + (l.count > 6 ? "\(l.count) items" : l.map(say).joined(separator: ", ")) + "]" }
    if let n = v as? Double { return String(format: "%g", (n * 1000).rounded() / 1000) }; return "\(v)" }
  func note(_ k: String, _ i: Int) { seen[k] = ((seen[k]?.0 ?? 0) + 1, seen[k]?.1 ?? i) }
  let special = ["transformModifiers", "strokeBrushGuid", "variableWidthPoints", "dynamicStrokeSettings", "scatterStrokeSettings", "stretchStrokeSettings", "scatterBrushTransforms", "brushType", "pathTrim", "strokeOffset", "customEffects", "strokeData", "geoBundleGeometry", "strokeCapSize", "offsetFillMaskGeometry"]
  func look(_ n: Dict, _ i: Int, _ at: String) {
    for e in n.list("effects") { let t = e["type"] as? String ?? "?"; if ["DROP_SHADOW", "INNER_SHADOW"].contains(t) || t.hasSuffix("BLUR") && (e["blurOpType"] as? String ?? "NORMAL") == "NORMAL" { continue }; note("\(at)effect on \(n["type"] ?? "-") \(say(e))", i) }
    for p in n.list("fillPaints") + n.list("strokePaints") { if let t = p["type"] as? String, ["NOISE", "MESH_GRADIENT", "CUSTOM", "SHADER"].contains(t) || t.count > 0 && !["SOLID", "IMAGE", "PATTERN", "EMOJI", "VIDEO"].contains(t) && !t.hasPrefix("GRADIENT") { note("\(at)paint \(say(p))", i) } }
    let have = special.filter { n[$0] != nil }; if !have.isEmpty { note("\(at)\(n["type"] ?? "-") " + have.map { "\($0) \(say(n[$0]!))" }.joined(separator: "; ") + " | w \(say(n["strokeWeight"] ?? "-")) cap \(n["strokeCap"] ?? "-") strokeGeo \(n.list("strokeGeometry").count) strokes \(n.list("strokePaints").count)", i) }
    if let s = n["scrollBehavior"] as? String, s != "SCROLLS" { note("\(at)scroll \(s)", i) }
  }
  for i in doc.nodes.indices { try autoreleasepool {
    let n = try doc.message.withUnsafeBytes { raw in var r = Reader(raw.bindMemory(to: UInt8.self).baseAddress!, count: doc.nodes[i].upperBound, pos: doc.nodes[i].lowerBound); return try plain(doc.schema, nd, &r) as! Dict }
    look(n, i, ""); for o in (n["symbolData"] as? Dict)?.list("symbolOverrides") ?? [] { look(o, i, "copy: ") } } }
  for (k, v) in seen.sorted(by: { $0.key < $1.key }) { print("\(v.0)\t#\(v.1)\t\(k)") }
}
