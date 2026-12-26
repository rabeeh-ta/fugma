import Foundation
import CoreGraphics

extension Scene {
  /// For tests: the largest width and height as they are written on a layer, where "none" is endless and not 0. Empty when nothing is.
  public func limitsForTests(_ n: Node) -> [CGFloat] {
    guard let d = try? own(n.index)["maxSize"], let v = try? fields("OptionalVector", d)["value"] else { return [] }; var o: [CGFloat] = []
    _ = try? read(v) { r in for _ in 0..<2 { let a = r.pos, x = try r.float(); o.append(x == 0 && r.pos - a > 1 ? .infinity : x) } }; return o }
}
extension Scene {
  /// The names by which copies know the layers that were changed since the file was opened.
  public func editedForTests() -> Set<GUID> { Set(doc.edits.filter { !$0.value.isEmpty }.compactMap { try? key($0.key) }) }
  /// What differs in the record of a copy nobody touched, after writing the file. Each comes with its reason: it repeats its component, which changed here, or it was worked out from a layer
  /// that changed here. "?" where neither is so.
  public func apartForTests(_ was: Data, _ now: Data, edited: Set<GUID>) throws -> [String] {
    let a = try fields("NodeChange", was), b = try fields("NodeChange", now); var out: [String] = []
    let main = try a["symbolData"].flatMap { try fields("SymbolData", $0)["symbolID"] }.flatMap { d in byGUID[try read(d) { try $0.guid() }] }, m = try main.flatMap { doc.edits[$0]?.isEmpty == false ? try fields("NodeChange", doc.bytes($0)) : nil }
    for n in Set(a.keys).union(b.keys).sorted() where a[n] != b[n] {
      if n == "derivedSymbolData" { let x = try changes(a[n]), y = try changes(b[n]); guard x.map(\.path) == y.map(\.path) else { out.append("? other entries worked out: \(x.count) and \(y.count)"); continue }
        for (p, q) in Swift.zip(x, y) where p.data != q.data { let f = try fields("NodeChange", p.data), g = try fields("NodeChange", q.data), other = g.keys.filter { f[$0] != g[$0] }.sorted(), lost = f.keys.filter { g[$0] == nil }.sorted(); let from = p.path.last.map(edited.contains) == true
          out.append("\(from && other.isEmpty ? "" : "? ")worked out before: \(lost.joined(separator: ", "))" + (other.isEmpty ? "" : ", now other: \(other.joined(separator: ", "))")) } }
      else if let m, b[n] == m[n] { out.append("as its component has it now: \(n)") }
      else if let v = number(m?[n]), let w = number(b[n]), let k = try a["symbolData"].flatMap({ try fields("SymbolData", $0)["uniformScaleFactor"] }).flatMap({ number($0) }), k != 1, abs(v * k - w) < 0.001 { out.append("as its component has it now, times its scale: \(n)") }
      else if m != nil, b[n] == nil, ["fillGeometry", "strokeGeometry"].contains(n) { out.append("outline of the component before: \(n)") }
      else { out.append("? \(n)\(m == nil ? ", its component didn't change" : "")") } }
    return out }
  /// Where the words of a text in an instance come from: a change of the instance, a property given there, or the component.
  public func wordsWrittenForTests(_ n: Node) -> String {
    guard n.insideInstance, let at = try? spot(n), let f = try? own(at.host.index), let over = try? overrides(f) else { return "its own" }
    let link = linked(n, "TEXT_DATA"); func has(_ d: Data?) -> Bool { link.map { l in d.flatMap { try? items("ComponentPropAssignment", $0) }?.contains { ((try? fields("ComponentPropAssignment", $0)["defID"]) ?? nil).flatMap { d in try? read(d) { try $0.guid() } } == l } == true } == true }
    let mine = over.filter { $0.path == at.path }.contains { e in ((try? parts("NodeChange", e.data)) ?? []).contains { $0.name == "textData" } }, given = over.filter { has((try? fields("NodeChange", $0.data)["componentPropAssignments"]) ?? nil) }.map { "\($0.path.count) deep" }
    return "path \(at.path.count), linked \(link != nil), change \(mine), given on the instance \(has(f["componentPropAssignments"])), given in it \(given)" }
  /// Takes away what says which variant an instance in this one shows, so that only its variable does, the way Figma leaves it where a mode decides: with the sizes and places of the layers there.
  public func leaveVariantToVariable(in n: Node) throws -> Bool {
    var hit = false; _ = try step { s in note(n, s); try relist(n.index) { a, _ in for i in a.indices where try fields("NodeChange", a[i].data)["overriddenSymbolID"] != nil { a[i].data = try rewrite("NodeChange", a[i].data, ["overriddenSymbolID": nil as Data?]); hit = true } }; let l = below(n).filter { $0.nearest !== n && $0.p.size != nil }; try writeInside(n, l); try renew(n) }; return hit }
  /// The fields of the first export setting of a layer that are a yes or a no, as they are written.
  public func exportFieldsForTests(_ n: Node) throws -> [String: String] {
    let def = doc.schema.index["NodeChange"].flatMap { d in doc.schema.defs[d].fields.first { $0.name == "exportSettings" } }.map { doc.schema.defs[$0.type].name } ?? "ExportSettings"; guard let one = try items(def, own(n.index)["exportSettings"]).first else { return [:] }
    return try fields(def, one).filter { $0.value.count == 1 }.mapValues { "\($0[$0.startIndex])" } }
  public func stuckForTests(_ m: TextModel) -> String? { stuck(nil, m, []) }
}
extension TextModel { public func kindForTests(_ i: Int) -> Int { para(i).kind } }
