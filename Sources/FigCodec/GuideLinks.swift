import Foundation
import CoreGraphics

/// The numbers of a layout guide that a variable can decide, by the names the format has for them.
public enum GuideNumber: String, CaseIterable, Sendable { case count = "numSections", offset, size = "sectionSize", gutter = "gutterSize"; var link: String { rawValue + "Var" } }

extension LayoutGrid {
  public subscript(_ k: GuideNumber) -> CGFloat {
    get { switch k { case .count: CGFloat(count); case .offset: offset; case .size: size; case .gutter: gutter } }
    set { switch k { case .count: count = Int(min(max(newValue, 1), 1000).rounded()); case .offset: offset = newValue; case .size: size = max(newValue, 0); case .gutter: gutter = max(newValue, 0) } } }
}

extension Modes {
  /// The modes in force on a record: what the page and the frames around it say, and it itself.
  func picks(on i: Int) -> [GUID: GUID] {
    var list: [[GUID: GUID]] = [], k: Int? = i, n = 0
    while let q = k, n < 256 { let page = scene.isPage(q); if let m = (try? scene.load(q))?.modes { list.append(m) }; if page { list.append(look); break }; k = scene.parent(q); n += 1 }
    return list.reversed().reduce([:]) { $0.merging($1) { $1 } } }
  /// The same for a layer that is there. `around` is for one that stands by itself: what is in force where it belongs.
  func picks(at n: Node, around: [GUID: GUID] = [:]) -> [GUID: GUID] {
    var list: [[GUID: GUID]] = [], k: Node? = n; while let q = k { if let m = q.p.modes { list.append(m) }; if q.p.type == "CANVAS" { list.append(look) }; k = q.parent }
    return list.reversed().reduce(around) { $0.merging($1) { $1 } } }
}

extension Scene {
  /// A guide as it is stored, with the variables behind its numbers.
  func guide(_ v: [String: Any]) -> LayoutGrid {
    var g = LayoutGrid(v)
    for k in GuideNumber.allCases { guard let a = ((v[k.link] as? [String: Any])?["value"] as? [String: Any])?["alias"] as? [String: Any] else { continue }
      if let id = (a["guid"] as? String).flatMap(Self.guid) ?? ((a["assetRef"] as? [String: Any])?["key"] as? String).flatMap({ varKeys[$0] }) { g.links[k] = id } }
    return g }
  /// Guides with the numbers their variables are worth in these modes. One whose variable isn't there keeps what is stored beside it.
  func worth(_ l: [LayoutGrid], _ picks: @autoclosure () -> [GUID: GUID]) -> [LayoutGrid] {
    guard l.contains(where: { !$0.links.isEmpty }) else { return l }; let p = picks()
    return l.map { g in var g = g; for (k, id) in g.links { if case .number(let d)? = modes.follow(id, p) { g[k] = CGFloat(d) } }; return g } }
  /// A link that leads to another variable now. Everything else in it stays.
  func led(_ d: Data, to g: GUID) throws -> Data {
    guard modes.variable(g)?.kind == .number else { throw Refusal(message: "That variable holds something else") }
    guard let v = try fields("VariableData", d)["value"], try fields("VariableAnyValue", v)["alias"] != nil else { throw Refusal(message: "A variable can't decide that yet") }
    return try rewrite("VariableData", d, ["value": rewrite("VariableAnyValue", v, ["alias": variableID(g)])]) }
}
