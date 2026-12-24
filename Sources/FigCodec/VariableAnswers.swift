import Foundation

/// What agents are told about sets of variables, as plain values. Everything needs the document.
extension UseCount {
  public var plain: [String: Any] { ["layers": layers, "in_instances": changes, "in_library_components": away, "styles": styles, "variables": variables] }
}
extension Modes {
  /// The set meant by an id or a name. Names can stand for several, one in the file and one from a library.
  public func set(called s: String, _ all: [Group]) throws -> Group {
    if let g = Scene.guid(s), let x = all.first(where: { $0.id == g }) { return x }; let l = all.filter { Scene.alike($0.name, s) }; guard let x = l.first else { throw Refusal(message: "There is no set of variables “\(s.prefix(60))”. get_variable_usage lists them") }
    guard l.count == 1 else { throw Refusal(message: "\(l.count) sets are called “\(s.prefix(60))”: " + l.prefix(8).map { "\(Scene.name($0.id)) \($0.library ? "from a library" : "in this file") with \($0.items.count) variables" }.joined(separator: ", ") + ". Use an id") }; return x }
  public func variable(called s: String, _ all: [Group]) throws -> Item {
    let every = all.flatMap(\.items); if let g = Scene.guid(s), let x = every.first(where: { $0.id == g }) { return x }
    let l = all.flatMap { g in g.items.filter { $0.name == s || g.name + "/" + $0.name == s } }; guard let x = l.first else { throw Refusal(message: "There is no variable “\(s.prefix(60))”. list_variables has them") }
    guard l.count == 1 else { throw Refusal(message: "Several sets have a variable “\(s.prefix(60))”: " + l.prefix(8).map { Scene.name($0.id) }.joined(separator: ", ") + ". Use an id") }; return x }
  /// How much every set is used.
  public func usage(_ t: UseTally, _ all: [Group]) -> [[String: Any]] { all.map { g in ["id": Scene.name(g.id), "name": g.name, "from_library": g.library, "modes": g.modes.map(\.name), "variables_in_it": g.items.count, "unused_variables": g.items.filter { t[$0.id].none }.count, "used_by": t.ofSet(g.id).plain] } }
  public func usage(_ t: UseTally, in g: Group, unused: Bool = false) -> [[String: Any]] { g.items.filter { !unused || t[$0.id].none }.map { ["id": Scene.name($0.id), "name": $0.name, "used_by": t[$0.id].plain] } }
  /// The layers that follow a variable themselves.
  public func places(_ l: [VariableUse]) -> [[String: Any]] {
    l.map { u in var o: [String: Any] = ["id": Scene.name(scene.guid(of: u.record)), "name": scene.title(u.record)]; if let p = u.page, scene.pages.indices.contains(p) { o["page"] = Scene.name(scene.guid(of: scene.pages[p])) }; if u.inCopy { o["inside_it"] = true }; return o } }
  /// Both values of what differs, and the names only one of them has.
  public func answer(_ c: SetComparison, limit: Int, from: Int = 0) -> [String: Any] {
    let d = c.different, part = d.dropFirst(from).prefix(limit); func names(_ l: [SetComparison.Row]) -> [String] { l.prefix(200).map(\.name) }
    var o: [String: Any] = ["names_in_both": c.shared, "same": c.rows.filter(\.same).count, "different": d.count, "only_in_from": names(c.rows.filter { $0.b == nil }), "only_in_to": names(c.rows.filter { $0.a == nil }), "modes_compared": c.columns.map(\.name),
      "differences": part.map { r in ["name": r.name, "from_id": r.a.map(Scene.name) ?? "", "to_id": r.b.map(Scene.name) ?? "", "values": Dictionary(zip(c.columns, r.cells).filter { !$1.same }.map { ($0.name, ["from": $1.left, "to": $1.right]) }, uniquingKeysWith: { a, _ in a })] as [String: Any] }]
    if from + part.count < d.count { o["next_cursor"] = "\(from + part.count)" }; return o }
  /// What an exchange did, or would do.
  public func answer(_ w: VariableSwap, page: Bool) -> [String: Any] {
    let m = w.match; var o: [String: Any] = ["from": Scene.name(m.from), "to": Scene.name(m.to), "variables_exchanged": m.count, "with_another_value": m.differ, "not_in_the_other_set": Array(m.missing.prefix(200))]
    o["now_follow_the_new_set"] = w.uses.plain; o["still_follow_the_old_set"] = w.left.plain; if page { o["counted"] = "this page only" }; return o }
}
extension VariableSwap {
  /// From start to end beside the window: only the parts that need the document hold it. `page`: a record, see `init`.
  public static func work(_ g: Engine, _ from: GUID, _ to: GUID, page: Int? = nil) throws -> VariableSwap {
    let s = g.scene, w = try g.shared { p in try VariableSwap(s, s.modes.match(from, to), page: page) { _ = p() } }
    try w.run(); try g.shared { p in try w.finish { _ = p() } }; w.tell(); return w }
}
