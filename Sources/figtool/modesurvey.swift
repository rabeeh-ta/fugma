import Foundation
import FigCodec

/// figtool file modes : how variables, their sets and modes are stored and used. Counts and kinds only, no names of the design.
func modeSurvey(_ doc: FigDocument, _ scene: Scene) throws {
  var tally: [String: Int] = [:], sample: [String: String] = [:]
  func add(_ k: String, _ i: Int) { tally[k, default: 0] += 1; if tally[k]! < 4 { sample[k, default: ""] += " #\(i)" } }
  func id(_ v: Any?) -> GUID? { guard let g = v as? Dict else { return nil }; return GUID(UInt64(g["sessionID"] as? Int ?? 0) << 32 | UInt64(g["localID"] as? Int ?? 0)) }
  func name(_ g: GUID) -> String { "\(g >> 32):\(g & 0xffffffff)" }
  func read(_ i: Int, _ want: Set<String>) throws -> Dict { var o: Dict = [:]; try doc.visit(i) { f, r in guard want.contains(f.name) else { return }; if f.isArray { o[f.name] = try (0..<(try r.varuint())).map { _ in try plain(doc.schema, f.type, &r) } } else { o[f.name] = try plain(doc.schema, f.type, &r) } }; return o }
  // Sets
  var keys: [String: GUID] = [:], modes: [GUID: [GUID]] = [:]
  for i in doc.nodes.indices where ["VARIABLE_SET", "VARIABLE"].contains(scene.kind(i)) { if let k = try read(i, ["key"])["key"] as? String { keys[k] = scene.guid(of: i) } }
  for i in doc.nodes.indices where scene.kind(i) == "VARIABLE_SET" { let f = try read(i, ["variableSetModes", "isSoftDeleted", "sourceLibraryKey", "backingVariableSetId", "isPublishable"]), g = scene.guid(of: i)
    let m = f.list("variableSetModes").sorted { ($0["sortPosition"] as? String ?? "").utf8.lexicographicallyPrecedes(($1["sortPosition"] as? String ?? "").utf8) }; modes[g] = m.compactMap { id($0["id"]) }
    print("set", name(g), "modes", m.map { "\(id($0["id"]).map(name) ?? "?")=\($0["name"] ?? "")\($0["parentModeId"] != nil ? " extends" : "")" }, f["isSoftDeleted"] as? Bool == true ? "deleted" : "", f["sourceLibraryKey"] != nil ? "library" : "own", f["backingVariableSetId"] != nil ? "extension" : "", "parent", scene.isGone(i)) }
  func ref(_ v: Any?) -> (GUID?, String) { guard let d = v as? Dict else { return (nil, "none") }; if let g = id(d["guid"]) { return (g, scene.position(g) == nil ? "guid, not here" : "guid") }; if let k = (d["assetRef"] as? Dict)?["key"] as? String { return (keys[k], keys[k] == nil ? "key, not here" : "key") }; return (nil, "empty") }
  var perSet: [GUID: Int] = [:]
  func mark(_ d: Any?, _ at: String, _ i: Int) { for e in (d as? Dict)?.list("entries") ?? [] { let (g, how) = ref(e["variableSetID"]); let m = id(e["variableModeID"]); let l = g.flatMap { modes[$0] } ?? []
    add("mode \(at): set \(how), \(m == nil ? "no mode" : m == l.first ? "first mode" : l.contains(m!) ? "OTHER mode, \(l.firstIndex(of: m!)!)" : "unknown mode")\(e["variableSetExtensionID"] != nil ? " extension" : "")", i) } }
  for i in doc.nodes.indices where scene.kind(i) == "VARIABLE" { let f = try read(i, ["variableSetID", "variableDataValues", "isSoftDeleted", "variableResolvedType"]), (s, how) = ref(f["variableSetID"]); if let s { perSet[s, default: 0] += 1 }
    let v = (f["variableDataValues"] as? Dict)?.list("entries") ?? []; add("variable \(f["variableResolvedType"] ?? "?"), set \(how)\(f["isSoftDeleted"] as? Bool == true ? " deleted" : ""), \(v.count) values of \(s.flatMap { modes[$0]?.count } ?? -1) modes", i)
    for e in v { let d = e["variableData"] as? Dict ?? [:], x = d["value"] as? Dict ?? [:]; add("value \(d["dataType"] ?? "?") \(d["resolvedDataType"] ?? "?") \(x.keys.sorted())\(x["alias"] != nil ? " " + ref(x["alias"]).1 : "")", i) } }
  print("variables per set", perSet.map { "\(name($0.key)) \($0.value)" })
  // Uses
  func walk(_ v: Any, _ at: String, _ i: Int) {
    if let d = v as? Dict {
      if let x = d["value"] as? Dict, d["dataType"] != nil || x["alias"] != nil { add("use \(at): \(d["dataType"] ?? "?") \(d["resolvedDataType"] ?? "?")\(x["alias"] != nil ? " " + ref(x["alias"]).1 : "")", i); return }
      if let f = d["variableField"] as? String { if let x = d["variableData"] { walk(x, at + "." + f, i) }; return }
      for (k, x) in d { walk(x, at + "." + k, i) } } else if let l = v as? [Any] { for x in l { walk(x, at, i) } } }
  let want: Set = ["fillPaints", "strokePaints", "effects", "variableConsumptionMap", "parameterConsumptionMap", "textData", "layoutGrids", "variableModeBySetMap", "componentPropAssignments", "backgroundPaints", "variantPropSpecs"]
  for i in doc.nodes.indices where !["VARIABLE", "VARIABLE_SET"].contains(scene.kind(i)) { try autoreleasepool {
    var f = try read(i, want.union(["symbolData", "derivedSymbolData"])); if let m = f["variableModeBySetMap"] { mark(m, "on \(scene.kind(i))", i); f["variableModeBySetMap"] = nil }
    let over = (f["symbolData"] as? Dict)?.list("symbolOverrides") ?? [], drawn = f.list("derivedSymbolData"); f["symbolData"] = nil; f["derivedSymbolData"] = nil
    for (k, v) in f { walk(v, k, i) }
    for o in over { if let m = o["variableModeBySetMap"] { mark(m, "in a copy's change", i) }; for (k, v) in o where want.contains(k) && k != "variableModeBySetMap" { walk(v, "change " + k, i) } }
    for o in drawn { if let m = o["variableModeBySetMap"] { mark(m, "in what was worked out", i) }; for (k, v) in o where want.contains(k) { walk(v, "worked out " + k, i) } } } }
  for (k, n) in tally.sorted(by: { ($0.key, $1.value) < ($1.key, $0.value) }) { print(n, k, sample[k] ?? "") }
}
