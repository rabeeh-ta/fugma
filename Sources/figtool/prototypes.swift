import Foundation
import FigCodec

/// figtool file prototypes : how the links between screens are stored in this file
func prototypeSurvey(_ doc: FigDocument, _ scene: Scene) throws {
  var tally: [String: Int] = [:], sample: [String: String] = [:]; let want: Set = ["prototypeInteractions", "prototypeStartingPoint", "transitionNodeID", "prototypeStartNodeID", "scrollDirection", "scrollBehavior", "overlayPositionType", "overlayBackgroundInteraction", "overlayBackgroundAppearance", "prototypeDevice", "objectAnimations", "interactionType"]
  func add(_ k: String, _ v: Any, _ i: Int) { tally[k, default: 0] += 1; if sample[k] == nil { sample[k] = "#\(i) \(v)" } }
  func links(_ v: Any, _ kind: String, _ i: Int, _ prefix: String) { for q in (v as? [Any] ?? []).compactMap({ $0 as? Dict }) { let e = (q["event"] as? Dict)?["interactionType"] ?? "none"
    for a in q.list("actions") { add("\(prefix) \(e) -> \(a["connectionType"] ?? "-") \(a["navigationType"] ?? "-") \(a["transitionType"] ?? "-")", a, i) } ; if q.list("actions").isEmpty { add("\(prefix) \(e) -> nothing", q, i) } } }
  func value(_ f: Field, _ r: inout Reader) throws -> Any { guard f.isArray else { return try plain(doc.schema, f.type, &r) }; return try (0..<(try r.varuint())).map { _ in try plain(doc.schema, f.type, &r) } }
  for i in doc.nodes.indices { try autoreleasepool { let type = scene.kind(i)
    try doc.visit(i) { f, r in
      if want.contains(f.name) { let v = try value(f, &r); if f.name == "prototypeInteractions" { links(v, type, i, "link") } else { add("\(f.name) on \(type)", v, i) } }
      else if f.name == "symbolData", let d = try plain(doc.schema, f.type, &r) as? Dict { for o in d.list("symbolOverrides") { if let v = o["prototypeInteractions"] { links(v, type, i, "in a copy:") } } } } } }
  for (k, n) in tally.sorted(by: { $0.value > $1.value }) { print(n, k, "\n     ", (sample[k] ?? "").prefix(420)) }
  if tally.isEmpty { print("none") }
}

/// figtool file extras : which records hold grids, guides, notes, comments and variable modes, by name of the field and kind of layer
func extras(_ doc: FigDocument, _ scene: Scene) throws {
  let word = ["grid", "guide", "comment", "annotation", "variablemode", "variablesets", "sticky"]
  print("in the format:", doc.schema.defs.flatMap { d in d.fields.filter { f in word.contains { f.name.lowercased().contains($0) } }.map { "\(d.name).\($0.name)" } }.sorted().joined(separator: ", "))
  var tally: [String: Int] = [:]
  for i in doc.nodes.indices { try autoreleasepool { let type = scene.kind(i); if word.contains(where: { type.lowercased().contains($0) }) { tally["layer \(type)", default: 0] += 1 }
    try doc.visit(i) { f, r in guard word.contains(where: { f.name.lowercased().contains($0) }) else { return }
      if f.isArray { let n = try r.varuint(); tally["\(f.name) on \(type), \(n == 0 ? "empty" : "filled")", default: 0] += 1; if n > 0 { for _ in 0..<n { _ = try plain(doc.schema, f.type, &r) } } } else { tally["\(f.name) on \(type)", default: 0] += 1; _ = try plain(doc.schema, f.type, &r) } } } }
  for (k, n) in tally.sorted(by: { $0.value > $1.value }) { print(n, k) }
}

/// figtool file used : how often each kind of layer, each field and each choice in it occurs. Kinds and choices only, no names or words of the design.
func used(_ doc: FigDocument, _ scene: Scene) throws {
  var kinds: [String: Int] = [:], fields: [String: Int] = [:], picks: [String: Int] = [:]
  // A word is only shown when it is one of the format's own choices.
  let known = Set(doc.schema.defs.filter { $0.name.first?.isUppercase == true && !$0.fields.contains { $0.isArray } }.flatMap { $0.fields.map(\.name) })
  func look(_ v: Any, _ at: String, _ deep: Int) {
    if let d = v as? Dict { for (k, x) in d { look(x, at + "." + k, deep + 1) } } else if let l = v as? [Any] { for x in l.prefix(50) { look(x, at, deep) } }
    else if let w = v as? String, w.count > 1, w == w.uppercased(), known.contains(w) { picks[at + "=" + w, default: 0] += 1 }
    else if let b = v as? Bool, b { picks[at + " on", default: 0] += 1 } }
  let skip: Set = ["derivedSymbolData", "derivedTextData", "vectorData", "guid", "parentIndex", "transform", "size", "fillGeometry", "strokeGeometry", "prototypeInteractions"]
  for i in doc.nodes.indices { try autoreleasepool { kinds[scene.kind(i), default: 0] += 1
    try doc.visit(i) { f, r in fields[f.name, default: 0] += 1; guard !skip.contains(f.name) else { return }
      if f.isArray { for _ in 0..<(try r.varuint()) { look(try plain(doc.schema, f.type, &r), f.name, 0) } } else { let v = try plain(doc.schema, f.type, &r); look(v, f.name, 0) } } } }
  func show(_ t: String, _ d: [String: Int]) { print("## " + t); print(d.sorted { $0.value > $1.value }.map { "\($0.key) \($0.value)" }.joined(separator: "; ")) }
  show("kinds", kinds); show("fields", fields); show("choices", picks)
}
