import Foundation

/// Styles on their way to another file, with the pictures they show and the names of the variables they follow.
public final class CopiedStyles {
  public let kind: StyleKind; let raw: [Data]; private weak var scene: Scene?; private var parcel: Parcel?
  init(_ k: StyleKind, _ r: [Data], _ s: Scene) { kind = k; raw = r; scene = s }
  public var count: Int { raw.count }
  public func isFrom(_ s: Scene) -> Bool { scene === s }
  /// Makes them ready for another file. Call with the file they are from to yourself, before it is closed.
  public func pack(_ a: Archive) throws {
    guard parcel == nil else { return }; guard let s = scene else { throw Refusal(message: "That file is closed. Open it and copy again") }; parcel = try s.parcel(styles: raw, a) }
  /// Their records as `s` would write them, and how many of the variables they follow are not there.
  fileprivate func moved(to s: Scene, _ a: Archive) throws -> (records: [Data], was: [GUID: Modes.Value], lost: Int) {
    if scene === s { return (raw, [:], 0) }; guard let p = parcel else { throw Refusal(message: "That file is closed. Open it and copy again") }
    let twins = s.modes.twins(p.ends.mapValues { $0.end }); var was: [GUID: Modes.Value] = [:]; for (g, t) in twins { was[t] = p.ends[g]?.worth }
    return (try s.unpacked(styles: p, twins: twins, a), was, p.ends.count - twins.count) }
}

extension Modes {
  /// The variables here that stand for those of another file: the same one of a library, or one with the same name in a collection with the same name.
  func twins(_ l: [GUID: End]) -> [GUID: GUID] {
    guard !l.isEmpty else { return [:] }; var keys: [String: GUID] = [:], names: [String: GUID] = [:]
    for i in scene.records(of: "VARIABLE") { let g = scene.guid(of: i); guard let v = variable(g), !v.gone else { continue }; if let k = key(g) { keys[k] = g }; let n = (v.set.flatMap(name) ?? "") + "\n" + v.name + "\n\(v.kind)"; if names[n] == nil { names[n] = g } }
    return l.compactMapValues { e in (e.key.flatMap { keys[$0] } ?? names[e.set + "\n" + e.name + "\n\(e.kind)"]).flatMap { variable($0)?.kind == e.kind ? $0 : nil } } }
}

extension Scene {
  /// What is chosen in the list of styles, to paste in this file or another one.
  public func copied(styles l: [StylePick], _ k: StyleKind) throws -> CopiedStyles {
    let some = styles(l, k); guard !some.isEmpty else { throw Refusal(message: "Those styles aren't there any more") }; return CopiedStyles(k, some.map { doc.bytes($0.node) }, self) }
  /// Puts copied styles at the end of the list, under the names they have. `lost` is how many variables they followed that this file doesn't have: they keep what those were worth.
  public func paste(styles c: CopiedStyles, _ a: Archive) throws -> (step: Step, new: [SharedStyle], lost: Int) {
    var made: [Int] = [], lost = 0
    let s = try recorded(a) { let s = recorder!, (records, was, gone) = try c.moved(to: self, a), home = try attic(s), keys = newOrders(inRecord: home, records.count); lost = gone
      var last = sharedStyles(c.kind).filter(\.isOwn).map(\.order).max { $0.utf8.lexicographicallyPrecedes($1.utf8) } ?? ""
      for (r, key) in zip(records, keys) {
        let id = fresh(), mark = encoded(text: "\(id >> 32):\(id & 0xffffffff)"); var f: [String: Data?] = try fields("NodeChange", r).mapValues { .some($0) }; last = Self.between(last, nil)
        for k in ["key", "sourceLibraryKey", "publishID", "publishedVersion", "sharedStyleReference", "sharedStyleMasterData", "libraryMoveInfo"] { f[k] = .some(nil) }
        for (k, v) in f { if let v, let type = ["fillPaints": "Paint", "effects": "Effect", "layoutGrids": "LayoutGrid"][k] { f[k] = encoded(list: try items(type, v).map { was.isEmpty ? $0 : try settled(type, $0) { g in was[g].flatMap { a in self.modes.follow(g, [:]).map { (a, $0) } } } }) } }
        f["guid"] = encoded(guid: id); f["parentIndex"] = parentField(home, key); f["version"] = mark; f["userFacingVersion"] = mark; f["sortPosition"] = encoded(text: last)
        guard let type = try f["type"]??.isEmpty == false ? read(f["type"]!!, { try $0.varuint() }) : nil else { throw Refusal(message: "This file is too different to paste these styles into") }
        let i = insert(try rewrite("NodeChange", Data([0]), f.filter { knows("NodeChange", $0.key) && $0.value != nil }), Head(guid: id, parent: home, order: key, type: type, name: f["name"].flatMap { $0 }.flatMap { try? read($0) { try $0.string() } } ?? ""), s); made.append(i) }
      listRecords(made); if c.kind == .text, !was.isEmpty { for i in made { try catchUp(style: i, was) } } }
    let new = sharedStyles(c.kind).filter { made.contains($0.node) }; guard new.count == made.count else { throw Refusal(message: "The styles couldn't be pasted") }; return (s, new, lost) }

  /// The plain values beside links to variables, brought up to date. `worth`: what the variable was worth when they were written, and is now.
  func settled(_ type: String, _ d: Data, _ worth: (GUID) -> (was: Modes.Value, now: Modes.Value)?) throws -> Data {
    let f = try fields(type, d); var ch: [String: Data?] = [:]
    /// What the variable was worth there and is here, when that differs.
    func pair(_ v: Data?) throws -> (was: Modes.Value, now: Modes.Value)? { guard let v, let g = try read(v, { try alias(&$0).alias }), let w = worth(g), w.was != w.now else { return nil }; return w }
    func mixed(_ v: Data?, _ c: [CGFloat], _ o: inout CGFloat) throws -> [CGFloat]? { guard case (.color(let a), .color(let b))? = try pair(v) else { return nil }; return Modes.mix(c, a.count > 3 ? a : a + [1], b.count > 3 ? b : b + [1], &o) }
    func tone(_ v: Data?) throws -> [CGFloat] { try v.map { try read($0) { try $0.color() } } ?? [0, 0, 0, 1] }
    func number(_ v: String, _ at: String) throws { if case .number(let n)? = try pair(f[v])?.now { ch[at] = encoded(CGFloat(n)) } }
    var o = try f["opacity"].map { try read($0) { try $0.float() } } ?? 1
    if let c = try mixed(f["colorVar"], tone(f["color"]), &o) { ch["color"] = encoded(c[0], c[1], c[2], c[3]); if type == "Paint" { ch["opacity"] = encoded(o) } }
    if let l = f["stopsVar"], let g = f["stops"] {
      var vars = try items("ColorStopVar", l), stops = try read(g) { r in try r.list { (try $0.color(), try $0.float()) } }
      for k in vars.indices { let v = try fields("ColorStopVar", vars[k]); var one: CGFloat = 1; let old = stops.indices.contains(k) ? stops[k].0 : try tone(v["color"]), c = try mixed(v["colorVar"], old, &one) ?? old
        if stops.indices.contains(k) { stops[k].0 = c }; var e: [String: Data?] = ["color": encoded(c[0], c[1], c[2], c[3])]; if v["colorVar"] == nil { e["colorVar"] = try modes.stored(.color(c), .color) }; vars[k] = try rewrite("ColorStopVar", vars[k], e) }
      ch["stopsVar"] = encoded(list: vars); ch["stops"] = encoded(stops.count) + stops.reduce(into: Data()) { $0.append(encoded($1.0[0], $1.0[1], $1.0[2], $1.0[3], $1.1)) } }
    if type == "Effect" { try number("radiusVar", "radius"); try number("spreadVar", "spread"); try number("startRadiusVar", "startRadius")
      var p = try f["offset"].map { try read($0) { (try $0.float(), try $0.float()) } } ?? (0, 0); let a = try pair(f["xVar"])?.now, b = try pair(f["yVar"])?.now; if case .number(let n)? = a { p.0 = CGFloat(n) }; if case .number(let n)? = b { p.1 = CGFloat(n) }; if a != nil || b != nil { ch["offset"] = encoded(p.0, p.1) } }
    if type == "LayoutGrid" { try number("offsetVar", "offset"); try number("sectionSizeVar", "sectionSize"); try number("gutterSizeVar", "gutterSize"); if case .number(let n)? = try pair(f["numSectionsVar"])?.now { ch["numSections"] = encoded(max(Int(n.rounded()), 0) * 2) } }
    return ch.isEmpty ? d : try rewrite(type, d, ch.filter { knows(type, $0.key) }) }
}
