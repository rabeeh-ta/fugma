import Foundation
import CoreGraphics

extension Scene {
  private func choice(_ type: String, _ names: [String]) throws -> Data {
    guard let i = doc.schema.index[type] else { throw FigError.badSchema(type) }
    for n in names { if let v = doc.schema.defs[i].id(n) { return encoded(v) } }; throw Refusal(message: "This file can't keep that export setting") }
  private func plain(_ s: String) -> Data { var w = Writer(); w.string(s); return w.d }
  /// The type of a field, by its name.
  private func type(_ def: String, _ field: String) throws -> Definition {
    guard let i = doc.schema.index[def], let f = doc.schema.defs[i].fields.first(where: { $0.name == field }), f.type >= 0 else { throw FigError.badSchema(field) }; return doc.schema.defs[f.type] }

  /// One export setting in the file's own words. What `old` says besides stays.
  private func written(_ e: ExportSpec, over old: Data?) throws -> Data {
    let def = try type("NodeChange", "exportSettings").name, c = try type(def, "constraint"), kind = try type(c.name, "type").name
    let way: String, v: CGFloat; switch e.size { case .times(let k): way = "SCALE"; v = k; case .width(let k): way = "WIDTH"; v = k; case .height(let k): way = "HEIGHT"; v = k }
    let parts = ["type": try choice(kind, ["CONTENT_" + way, way]), "value": encoded(v)]
    // Some versions of the format write this pair without field numbers.
    let limit = c.kind == .structure ? c.fields.reduce(into: Data()) { $0.append(parts[$1.name] ?? Data([0])) } : try rewrite(c.name, Data([0]), parts.mapValues { .some($0) })
    var ch: [String: Data?] = ["suffix": plain(e.suffix), "imageType": try choice(try type(def, "imageType").name, [e.format == .jpg ? "JPEG" : e.format.rawValue]), "constraint": limit]
    let was = try old.flatMap { try export($0, def) }; if was?.alone != e.alone { ch["contentsOnly"] = Data([e.alone ? 1 : 0]) }; if was?.box != e.box { ch["useAbsoluteBounds"] = Data([e.box ? 1 : 0]) }
    if was == nil || was?.profile != e.profile { let w = switch e.profile { case .design: "DOCUMENT"; case .srgb: "SRGB"; case .p3: "DISPLAY_P3_V4"; case .print: "CMYK" }, v = try? choice(try type(def, "colorProfile").name, [w]); if v == nil, e.profile != .design { throw Refusal(message: "This file can't keep that export setting") }; ch["colorProfile"] = v }
    if e.format == .svg, was?.format != .svg { ch["svgOutlineText"] = Data([e.outline ? 1 : 0]); ch["svgForceStrokeMasks"] = Data([e.simple ? 0 : 1]); ch["svgIDMode"] = try? choice(try type(def, "svgIDMode").name, [e.ids ? "ALWAYS" : "IF_NEEDED"]) }
    if was == nil || was?.smooth != e.smooth { ch["useBicubicSampler"] = e.smooth.map { Data([$0 ? 1 : 0]) } }
    if was?.ids ?? false != e.ids { ch["svgIDMode"] = try choice(try type(def, "svgIDMode").name, [e.ids ? "ALWAYS" : "IF_NEEDED"]) }
    if was?.format == .svg, was?.outline != e.outline { ch["svgOutlineText"] = Data([e.outline ? 1 : 0]) }; if was?.format == .svg, was?.simple != e.simple { ch["svgForceStrokeMasks"] = Data([e.simple ? 0 : 1]) }
    return try rewrite(def, old ?? Data([0]), ch.filter { (try? fieldID(def, $0.key)) != nil })
  }
  /// Keeps export settings with layers, as other programs that read the file expect them. Settings that didn't change keep their bytes, and kinds Fugma can't make stay.
  public func keep(exports l: [ExportSpec], on nodes: [Node]) throws -> Step {
    try step { s in
      let def = try type("NodeChange", "exportSettings").name
      for n in nodes {
        let raw = try items(def, (n.insideInstance ? merged(n) : own(n.index))["exportSettings"]); var known: [(ExportSpec, Data)] = [], other: [Data] = []
        for d in raw { if let e = try export(d, def) { known.append((e, d)) } else { other.append(d) } }
        let was = known.map(\.0); if was == l { continue }
        var left: [(ExportSpec, Data)?] = known, out = [Data?](repeating: nil, count: l.count)
        for (i, e) in l.enumerated() { if let k = left.firstIndex(where: { $0?.0 == e }) { out[i] = left[k]!.1; left[k] = nil } }
        for (i, e) in l.enumerated() where out[i] == nil { let k = left.indices.contains(i) && left[i] != nil && l.count == known.count ? i : nil; out[i] = try written(e, over: k.map { left[$0]!.1 }); if let k { left[k] = nil } }
        let all = out.compactMap { $0 } + other; note(n, s)
        // A copy says "none" itself, or the component's own would show.
        let gone = all.isEmpty && !n.insideInstance && n.p.type != "INSTANCE", new: Data? = gone ? nil : encoded(list: all); try put(n, ["exportSettings": new]) } }
  }
  private func export(_ d: Data, _ def: String) throws -> ExportSpec? { 
    guard let i = doc.schema.index[def] else { return nil }; return try read(d) { r in try self.value(Field(name: def, type: i, isArray: false, id: 0), &r) as? [String: Any] }.flatMap { ExportSpec(raw: $0) } }
  /// Whether the layer's own fill stays out of files made from it.
  public func hidesFill(_ n: Node) -> Bool { (try? shown(n, ["exportBackgroundDisabled"]))?["exportBackgroundDisabled"] as? Bool == true }
  public var canHideFill: Bool { knows("NodeChange", "exportBackgroundDisabled") }
  /// Shows the fills of frames in files made from them, or not. On the canvas nothing changes.
  public func show(fills on: Bool, inExportsOf l: [Node]) throws -> Step {
    try step { s in for n in l where hidesFill(n) == on { note(n, s); try put(n, ["exportBackgroundDisabled": on && !n.insideInstance && n.p.type != "INSTANCE" ? nil : Data([on ? 0 : 1])]) } } }
  /// Every layer on a page that has export settings of its own, in the order they lie. Call through `Engine.shared`. nil if `pause` ended it.
  public func exportable(on page: Node, _ pause: @escaping () -> Bool) -> [(node: Node, specs: [ExportSpec])]? {
    var out: [(Node, [ExportSpec])] = [], ended = false
    walk(page.children, { if !pause() { ended = true }; return !ended }) { n in
      if n.p.visible == false { return false }; let l = n.insideInstance ? [] : exports(n); if !l.isEmpty { out.append((n, l)) }; return n.p.type != "INSTANCE" }
    return ended ? nil : out.map { (node: $0.0, specs: $0.1) }
  }
}
extension Scene {
  /// One export setting of a layer that is only being made.
  func newRecord(_ e: ExportSpec) throws -> Data { try written(e, over: nil) }
}
