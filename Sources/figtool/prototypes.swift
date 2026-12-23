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
