import Foundation
import FigCodec

/// figtool file actionshapes : how actions with variables and conditions are stored. Kinds, functions and which fields there are, no names or words of the design.
func actionShapes(_ doc: FigDocument, _ scene: Scene) throws {
  var tally: [String: Int] = [:]
  func shape(_ v: Any) -> String {
    if let d = v as? Dict {
      if d.keys.allSatisfy({ ["sessionID", "localID"].contains($0) }) { return "guid" }
      return "{" + d.sorted { $0.key < $1.key }.map { "\($0.key): \(shape($0.value))" }.joined(separator: ", ") + "}" }
    if let l = v as? [Any] { return "[" + l.map(shape).joined(separator: ", ") + "]" }
    if let b = v as? Bool { return b ? "yes" : "no" }; if v is NSNumber { return "number" }
    if let s = v as? String { return s.count > 2 && s.allSatisfy { $0.isUppercase && $0.isASCII || $0 == "_" } ? s : s.split(separator: ":").count == 2 && s.allSatisfy { $0.isNumber || $0 == ":" } ? "guid" : "text" }
    return "\(Swift.type(of: v))" }
  func short(_ s: String) -> String { s.count > 900 ? String(s.prefix(900)) + " ..." : s }
  func links(_ v: Any, _ at: String) { for q in (v as? [Any] ?? []).compactMap({ $0 as? Dict }) { let l = q.list("actions"); for a in l {
    let k = a["connectionType"] as? String ?? "-"; tally["\(at) \(k)", default: 0] += 1
    if ["SET_VARIABLE", "SET_VARIABLE_MODE", "CONDITIONAL"].contains(k) { tally["\(at) of \(l.count): " + short(shape(a)), default: 0] += 1 } } } }
  func value(_ f: Field, _ r: inout Reader) throws -> Any { guard f.isArray else { return try plain(doc.schema, f.type, &r) }; return try (0..<(try r.varuint())).map { _ in try plain(doc.schema, f.type, &r) } }
  for i in doc.nodes.indices { try autoreleasepool { try doc.visit(i) { f, r in
    if f.name == "prototypeInteractions" { links(try value(f, &r), "link") } else if f.name == "symbolData", let d = try plain(doc.schema, f.type, &r) as? Dict { for o in d.list("symbolOverrides") { if let v = o["prototypeInteractions"] { links(v, "in a copy") } } } } } }
  for (k, n) in tally.sorted(by: { $0.value > $1.value }).prefix(80) { print(n, k) }
}
