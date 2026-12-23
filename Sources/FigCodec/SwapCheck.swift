import Foundation

/// For the checks of replacing: what really changed, compared with the file that was opened.
extension Scene {
  /// Every record that differs from how it was with the edits `before`, with the fields that do. A new record says "new".
  public func differences(since before: [Int: Data]) throws -> [Int: Set<String>] {
    var out: [Int: Set<String>] = [:]
    for (i, d) in doc.edits { guard let was = before[i] ?? (i < doc.nodes.count ? doc.message.subdata(in: doc.nodes[i]) : nil), !was.isEmpty, !d.isEmpty else { out[i] = ["new"]; continue }
       if was == d { continue }
      let a = try fields("NodeChange", was), b = try fields("NodeChange", d); out[i] = Set(Set(a.keys).union(b.keys).filter { a[$0] != b[$0] }) }
    return out
  }
  /// The file as it would be written, opened again from memory. Returns how many records are the same byte for byte, how many were changed on purpose,
  /// how many copies were only relieved of old lines, and any others.
  public func reopened() throws -> (scene: Scene, same: Int, changed: Int, tidied: Int, wrong: [Int]) {
    let c = try tidied(doc.changes), again = try Scene(FigDocument(canvas: doc.encodeCanvas(c))); var same = 0, changed = 0, tidy = 0, wrong: [Int] = []
    guard again.doc.nodes.count >= doc.nodes.count else { return (again, 0, 0, 0, [-1]) }
    try doc.message.withUnsafeBytes { a in try again.doc.message.withUnsafeBytes { b in
      for i in 0..<doc.nodes.count { let x = doc.nodes[i], y = again.doc.nodes[i], equal = x.count == y.count && memcmp(a.baseAddress! + x.lowerBound, b.baseAddress! + y.lowerBound, x.count) == 0
        if equal { same += 1 } else if let d = doc.edits[i] { if d == again.doc.message.subdata(in: y) { changed += 1 } else { wrong.append(i) } }
        else { let p = try fields("NodeChange", doc.message.subdata(in: x)), q = try fields("NodeChange", again.doc.message.subdata(in: y)); if Set(p.keys).union(q.keys).allSatisfy({ $0 == "derivedSymbolData" || p[$0] == q[$0] }) { tidy += 1 } else { wrong.append(i) } } } } }
    for k in doc.blobs.indices { let x = doc.blobs[k], y = again.doc.blobs[k]; if doc.message.subdata(in: x) != again.doc.message.subdata(in: y) { wrong.append(-2); break } }
    return (again, same, changed, tidy, wrong)
  }
  /// The words shown in every `every`th copy on the pages, by record and way down. What replacing must keep in the copies it was not about.
  public func shownWords(every: Int = 1) throws -> [[Int]: String] {
    var out: [[Int]: String] = [:], n = 0
    for i in heads.indices where kind(i) == "INSTANCE" && !isGone(i) { n += 1; guard n % every == 0 else { continue }
      try autoreleasepool { var todo = [try layer(i)]; while let k = todo.popLast() { if k.p.type == "TEXT", let t = k.p.text { out[[i] + k.below] = t }; todo += k.children } } }
    return out }
  /// Gives a text of a component a text property, the way newer files keep it, and one copy its own words for it.
  public func addTextProperty(_ text: Node, of main: Node, own words: String, in copy: Node) throws -> Int {
    let i = text.index, def: GUID = 0x7fff_0000_0001, d = encoded(guid: def), schema = doc.schema, was = try own(i)["textData"] ?? Data([0])
    func type(_ t: String, _ f: String) -> String { schema.defs[schema.defs[schema.index[t]!].fields.first { $0.name == f }!.type].name }
    let ref = try rewrite("VariableData", Data([0]), ["value": try rewrite("VariableAnyValue", Data([0]), ["propRefValue": try rewrite("PropRefValue", Data([0]), ["defId": d])])])
    let entry = try rewrite("VariableDataMapEntry", Data([0]), ["variableField": encoded(11), "variableData": ref])
    try patch(i, ["parameterConsumptionMap": try rewrite("VariableDataMap", Data([0]), ["entries": encoded(list: [entry])])])
    var name = Writer(); name.string("Label")
    try patch(main.index, ["componentPropDefs": encoded(list: [try rewrite(type("NodeChange", "componentPropDefs"), Data([0]), ["id": d, "name": name.d, "initialValue": try rewrite("ComponentPropValue", Data([0]), ["textValue": was])])])])
    try assign(copy, def, .text(words)); return i }
  public func defaultWords(_ main: Int) throws -> String? { ((try fields(main, ["componentPropDefs"])["componentPropDefs"] as? [[String: Any]])?.first?["initialValue"] as? [String: Any]).flatMap { ($0["textValue"] as? [String: Any])?["characters"] as? String } }
  public func hasTextProperty(_ i: Int) -> Bool { (try? load(i))?.refs?.contains { $0.field == "TEXT_DATA" } == true }
  /// A copy whose size changed says so a second time, in the entry about itself. True when that is all that changed in its list.
  public func onlyResized(_ i: Int, since before: [Int: Data]) throws -> Bool {
    guard let was = before[i] ?? (i < doc.nodes.count ? doc.message.subdata(in: doc.nodes[i]) : nil) else { return false }
    func list(_ d: Data) throws -> [Change] { try overrides(fields("NodeChange", d)) }
    let f = try own(i), a = try list(was), b = try overrides(f), names = try f["symbolData"].flatMap { try fields("SymbolData", $0)["symbolID"] }.map { try read($0) { try $0.guid() } }.flatMap { byGUID[$0] }.map(selves) ?? []
    guard a.count <= b.count else { return false }
    for (k, y) in b.enumerated() { let x = k < a.count ? a[k].data : Data([0]); if x == y.data { continue }
      guard names.contains(y.path), k >= a.count || a[k].path == y.path else { return false }; let p = try fields("NodeChange", x), q = try fields("NodeChange", y.data)
      for n in Set(p.keys).union(q.keys) where p[n] != q[n] && !["size", "transform", "guidPath"].contains(n) { return false } }
    return true }
  /// The copy and its own list of changes, for comparing.
  public func changesOwn(_ i: Int) throws -> Int { try overrides(own(i)).count }
}
