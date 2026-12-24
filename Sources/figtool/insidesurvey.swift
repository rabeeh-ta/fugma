import Foundation
import FigCodec

/// figtool file insidesurvey : how a design uses the parts of components, text and styles. Only counts are told.
func insideSurvey(_ s: Scene) throws {
  var t: [String: Int] = [:], ex: [String: [Int]] = [:]; func add(_ k: String, _ i: Int) { t[k, default: 0] += 1; if ex[k, default: []].count < 3 { ex[k, default: []].append(i) } }
  let names: Set<String> = ["type", "propsAreBubbled", "componentPropDefs", "componentPropRefs", "componentPropAssignments", "symbolDescription", "description", "symbolLinks", "isSlot", "isSlotContent", "simplifyInstancePanels", "styleType", "styleIdForGrid", "layoutGrids", "fontVariations", "leadingTrim", "listSpacing", "paragraphSpacing", "paragraphIndent", "stackCounterAlignItems", "stackCounterAlignContent", "textCase", "textTruncation", "hangingPunctuation", "hangingList", "textDecorationStyle", "textUnderlineOffset", "textPathStart", "textWrapStyle", "symbolData", "variantPropSpecs", "sortPosition"]
  for i in 0..<s.total() { try autoreleasepool {
    let f = try s.fields(i, names), k = f["type"] as? String ?? "?"
    for (n, v) in f { switch n {
      case "type", "componentPropRefs", "sortPosition": break
      case "componentPropDefs": for d in v as? [[String: Any]] ?? [] { let w = d["type"] as? String ?? (d["parentPropDefId"] != nil ? "child" : "?"); add("def \(w)", i); if w != "child" { for x in d.keys where !["id", "name", "type", "sortPosition"].contains(x) { if x == "preferredValues" { let l = ((d[x] as? [String: Any])?["instanceSwapValues"] as? [Any])?.count ?? 0; add("def \(w) preferred \(l == 0 ? "none" : "some")", i) } else { add("def \(w) has \(x)", i) } } } }
      case "componentPropAssignments": for a in v as? [[String: Any]] ?? [] { let x = ((a["varValue"] as? [String: Any])?["value"] as? [String: Any])?.keys.sorted().joined(separator: ",") ?? "old"; add("set \(x)", i) }
      case "symbolData": for o in (v as? [String: Any])?["symbolOverrides"] as? [[String: Any]] ?? [] { let d = ((o["guidPath"] as? [String: Any])?["guids"] as? [Any])?.count ?? 0; for x in o.keys where x != "guidPath" { add("over \(d > 1 ? "deep " : "")\(x)", i) } }
      case "symbolDescription", "description": if (v as? String)?.isEmpty == false { add("\(n) of \(k)", i) }
      case "symbolLinks", "variantPropSpecs", "layoutGrids", "fontVariations": if (v as? [Any])?.isEmpty == false { add("\(n) of \(k)", i) }
      case "styleType", "leadingTrim", "stackCounterAlignItems", "stackCounterAlignContent", "textCase", "textTruncation", "textDecorationStyle", "textWrapStyle", "isSlot", "isSlotContent", "propsAreBubbled", "simplifyInstancePanels", "hangingPunctuation", "hangingList": add("\(n) \(v) of \(k)", i)
      default: add("\(n) of \(k)", i) } } } }
  // Which field the preferred parts are named by, and how slots are kept.
  var byKey: [String: [String: String]] = [:], wanted: [(String, String)] = []; let more: Set<String> = ["type", "key", "componentKey", "componentPropDefs", "isStateGroup", "isSlot", "isSlotContent", "componentPropAssignments", "parentIndex"]
  var slots = 0; func shape(_ v: Any) -> String { if let d = v as? [String: Any] { return "{" + d.keys.sorted().map { "\($0): \(shape(d[$0]!))" }.joined(separator: ", ") + "}" }; if let l = v as? [Any] { return "[\(l.count)" + (l.first.map { " " + shape($0) } ?? "") + "]" }; return v is String ? "s" : "\(v)" }
  for i in 0..<s.total() { try autoreleasepool { let f = try s.fields(i, more); let k = f["type"] as? String ?? "?"
    for n in ["key", "componentKey"] { if let v = f[n] as? String, !v.isEmpty { byKey[n, default: [:]][v] = k + (f["isStateGroup"] != nil ? " set" : "") } }
    if f["isSlot"] != nil || f["isSlotContent"] != nil { slots += 1; if slots < 6 { print("slot", i, k, f.keys.sorted(), "in", s.parent(i).map { s.kind($0) } ?? "-") } }
    for d in f["componentPropDefs"] as? [[String: Any]] ?? [] { if d["type"] as? String == "SLOT", slots < 40 { slots += 10; print("slot property", i, shape(d)) }
      for x in (d["preferredValues"] as? [String: Any])?["instanceSwapValues"] as? [[String: Any]] ?? [] { wanted.append((x["key"] as? String ?? "", x["type"] as? String ?? "?")) } }
    for a in f["componentPropAssignments"] as? [[String: Any]] ?? [] { if let v = (a["varValue"] as? [String: Any])?["value"] as? [String: Any], v["slotContentIdValue"] != nil, slots < 90 { slots += 10; print("slot set", i, shape(a)) } } } }
  var hit: [String: Int] = [:]; for (k, w) in wanted { for (n, m) in byKey { hit["\(w) in \(n): \(m[k] ?? "not here")", default: 0] += 1 } }; for (k, v) in hit.sorted(by: { $0.key < $1.key }) { print(v, k) }
  for (k, v) in t.sorted(by: { $0.key < $1.key }) { print(v, k, ex[k] ?? []) }
}
