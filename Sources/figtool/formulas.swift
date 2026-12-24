import Foundation
import FigCodec

/// figtool file formulas : how variables that are worked out from others are stored, what layers that follow them hold, and which fields variables have. Counts and kinds only, no names of the design.
func formulaSurvey(_ doc: FigDocument, _ scene: Scene) throws {
  for t in ["VariableAnyValue", "VariableData", "Expression", "ExpressionFunction", "VariableDataType", "VariableResolvedDataType", "VariableScope", "VariableCodeSyntax", "CodeSyntax", "CodeSyntaxMap", "CodeSyntaxMapEntry", "CodeSyntaxPlatform", "VariableField", "VariableID", "VariableSetID", "VariableIdOrVariableOverrideId", "VariableOverrideId", "VariableSetMode", "VariableMap", "VariableMapValue", "VariableFontStyle", "VariableDataMapEntry"] {
    guard let k = doc.schema.index[t] else { print("no", t); continue }; print(t, doc.schema.defs[k].kind, doc.schema.defs[k].fields.map { "\($0.id):\($0.name)\($0.isArray ? "[]" : "")" }.joined(separator: " ")) }
  print("NodeChange", doc.schema.defs[doc.schema.index["NodeChange"]!].fields.filter { let n = $0.name.lowercased(); return n.contains("variab") || n.contains("syntax") || n.contains("publish") || n.contains("hidden") || n.contains("scope") || n.contains("version") || n.contains("key") }.map { "\($0.id):\($0.name)" })
  func read(_ i: Int) throws -> Dict { var o: Dict = [:]; try doc.visit(i) { f, r in if f.isArray { o[f.name] = try (0..<(try r.varuint())).map { _ in try plain(doc.schema, f.type, &r) } } else { o[f.name] = try plain(doc.schema, f.type, &r) } }; return o }
  var tally: [String: Int] = [:]; func add(_ s: String) { tally[s, default: 0] += 1 }
  func shape(_ v: Any) -> String { if let d = v as? Dict { return "{" + d.keys.sorted().map { k in ["guid", "assetRef", "colorValue", "textValue"].contains(k) ? k : "\(k):\(shape(d[k]!))" }.joined(separator: " ") + "}" }; if let l = v as? [Any] { return "[" + l.map(shape).joined(separator: ", ") + "]" }; return "\(v)" }
  for i in doc.nodes.indices where ["VARIABLE", "VARIABLE_SET"].contains(scene.kind(i)) { let f = try read(i), own = f["sourceLibraryKey"] == nil, who = "\(scene.kind(i)) \(own ? "own" : "library")"; add(who)
    for k in f.keys { add("field \(who) \(k)") }; for k in ["variableScopes", "codeSyntax", "isPublishable", "isSoftDeleted", "variableResolvedType", "isPublishableToLibrary"] { if let v = f[k] { add("value \(who) \(k) \(k == "codeSyntax" ? shape(v).replacingOccurrences(of: #"value:[^}]*"#, with: "value", options: .regularExpression) : "\(v)")") } }
    for e in (f["variableDataValues"] as? Dict)?.list("entries") ?? [] { if let d = e["variableData"] as? Dict, let x = d["value"] as? Dict, x["expressionValue"] != nil { add("formula \(who) " + shape(d)) } } }
  for (k, n) in tally.sorted(by: { $0.key < $1.key }) { print(n, k) }
  // What paints that follow a colour with an opacity have stored beside the link: read as the file has it, not as it is drawn.
  var keys: [String: GUID] = [:]; func id(_ v: Any?) -> GUID? { guard let g = v as? Dict else { return nil }; return GUID(UInt64(g["sessionID"] as? Int ?? 0) << 32 | UInt64(g["localID"] as? Int ?? 0)) }
  for i in doc.nodes.indices where scene.kind(i) == "VARIABLE" { if let k = try read(i)["key"] as? String { keys[k] = scene.guid(of: i) } }
  var pairs: [String: Int] = [:]; let m = scene.modes, worked = Set(m.groups(items: true).flatMap(\.items).filter { $0.values.contains { if case .formula? = $0 { true } else { false } } }.map(\.id))
  func through(_ g: GUID, _ n: Int = 0) -> Bool { worked.contains(g) || n < 9 && m.groups(items: false).isEmpty == false && (links[g] ?? []).contains { through($0, n + 1) } }
  let links = Dictionary(m.groups(items: true).flatMap(\.items).map { ($0.id, $0.values.compactMap { $0 }.flatMap(\.leads)) }, uniquingKeysWith: { a, _ in a }); var known: [GUID: Bool] = [:]
  func paints(_ l: [Dict], _ at: String) { for p in l { guard let d = p["colorVar"] as? Dict, let x = d["value"] as? Dict, let a = x["alias"] as? Dict, let g = id(a["guid"]) ?? ((a["assetRef"] as? Dict)?["key"] as? String).flatMap({ keys[$0] }), case .color(let v)? = m.plain(g), v[3] < 0.995, let c = p["color"] as? Dict else { continue }
    let by = known[g] ?? through(g); known[g] = by; func r(_ d: Any?) -> String { String(format: "%.3f", (d as? CGFloat).map(Double.init) ?? (d as? Double) ?? (d as? Float).map(Double.init) ?? -1) }
    let same = Swift.zip(["r", "g", "b"], v).allSatisfy { abs((Double(r(c[$0])) ?? 9) - Double($1)) < 0.004 }
    pairs["\(by ? "formula" : "plain") \(at): worth opacity \(String(format: "%.3f", v[3])), stored colour opacity \(r(c["a"])), paint opacity \(r(p["opacity"])), \(same ? "same colour" : "ANOTHER colour")", default: 0] += 1 } }
  for i in doc.nodes.indices { try autoreleasepool { let f = try read(i); for k in ["fillPaints", "strokePaints"] { paints(f.list(k), "own"); for o in (f["symbolData"] as? Dict)?.list("symbolOverrides") ?? [] { paints(o.list(k), "in a copy") } } } }
  for (k, n) in pairs.sorted(by: { $0.value > $1.value }) { print(n, k) }
  for g in m.groups(items: true) { for v in g.items { for x in v.values { if case .formula(let f)? = x { print("worked out:", f.name, f.args.map { if case .link(let t) = $0 { "link worth \(m.plain(t).map { "\($0)" } ?? "nothing")" } else { "\($0)" } }, "is", m.plain(v.id).map { "\($0)" } ?? "nothing", "written the same way:", try m.rewritesSame(v.id)) } } } }
}
