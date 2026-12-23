import Foundation

/// What the checks for making components need to know about a file.
extension Scene {
  /// Whether the ids in a set and its variants are the ones worked out from its names.
  public func idsFit(_ set: Int) -> Bool {
    guard let g = try? grid(set) else { return false }; let want = Set(g.axes.map { Self.variantID($0.name) }), have = Set(defs(set).filter { $0.type == "VARIANT" }.map(\.id)); guard want == have else { return false }
    return g.variants.allSatisfy { v in let l = (try? fields(v.index, ["variantPropSpecs"]))?["variantPropSpecs"] as? [[String: Any]] ?? []; return zip(g.axes, v.values).allSatisfy { a, x in l.contains { $0["value"] as? String == x && $0["propDefId"] as? String == Self.name(Self.variantID(a.name)) } } } }
  public func setSurvey() -> (sets: Int, ids: Int, fit: Int, variants: Int, named: Int) {
    var o = (sets: 0, ids: 0, fit: 0, variants: 0, named: 0)
    for i in heads.indices where kind(i) == "FRAME" && (try? isSet(i)) == true { o.sets += 1; for d in defs(i) where d.type == "VARIANT" { o.ids += 1; if d.id == Self.variantID(d.name) { o.fit += 1 } }
      if let g = try? grid(i) { for v in g.variants { o.variants += 1; if title(v.index) == zip(g.axes, v.values).map({ "\($0.name)=\($1)" }).joined(separator: ", ") { o.named += 1 } } } }
    return o }
  public func fileMain(_ i: Int) -> Int? { (try? load(i))?.symbol.flatMap { byGUID[$0] } }
  public func recordsDiffering(from d: FigDocument) -> Int { let n = min(doc.nodes.count, d.nodes.count); var o = abs(doc.nodes.count - d.nodes.count); for i in 0..<n where doc.message.subdata(in: doc.nodes[i]) != d.message.subdata(in: d.nodes[i]) { o += 1 }; return o }
}
