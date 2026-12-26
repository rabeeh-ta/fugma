import Foundation
import CoreGraphics

/// Components, styles and variables of a file, as plain lists. Reads only the few records it needs.
public struct Library: Sendable {
  public struct Component: Sendable { public let node: Int, name: String, page: Int, place: String, variants: Int, picture: Int
    /// The sections it lies in, from the page inward, and after them the frame at the top. The way to it in a list of components.
    public var rooms: [Room] = [] }
  public struct Room: Sendable, Equatable { public let node: Int, name: String }
  public enum Value: Sendable { case color([CGFloat], CGFloat), gradient([[CGFloat]]), text(family: String, style: String, size: CGFloat, line: String), effect(String), number(Double), string(String), bool(Bool), image }
  /// `id` is only there for shared styles.
  public struct Style: Sendable { public let name: String, value: Value; public var id: GUID = 0 }
  public struct Variables: Sendable { public let name: String, mode: String, modes: Int; public var items: [Style] }
  public var components: [Component] = [], colors: [Style] = [], texts: [Style] = [], effects: [Style] = [], grids: [Style] = [], variables: [Variables] = []
  public init() {}
}
extension Scene {
  /// Every main component on a visible page. Variants of one component are a single entry. Needs no lock beyond the one `search` was made with.
  public func components(_ s: FileSearch) -> [Library.Component] {
    let all = heads, symbol = Set(typeNames.filter { $0.value == "SYMBOL" }.map(\.key)); var sets: [Int: (first: Int, count: Int)] = [:], out: [Library.Component] = [], isSet: [Int: Bool] = [:]
    func place(_ i: Int) -> String { s.path(i).dropLast().first.map(s.name) ?? "" }
    func rooms(_ i: Int) -> [Library.Room] { var out: [Library.Room] = []; for k in s.path(i).dropLast() { out.append(.init(node: k, name: s.name(k))); if s.type(k) != "SECTION" { break } }; return out }
    for i in all.indices where symbol.contains(all[i].type) {
      guard let p = s.page(i) else { continue }
      if let up = s.parent(i) {
        if isSet[up] == nil { var v = false; if let k = s.isSet(up) { v = k } else if up < doc.nodes.count { try? doc.visit(up) { f, r in if f.name == "isStateGroup" { v = try r.bool() } } }; isSet[up] = v }
        if isSet[up] == true { if let q = sets[up] { sets[up] = (q.first, q.count + 1) } else { sets[up] = (i, 1) }; continue } }
      out.append(.init(node: i, name: s.name(i), page: p, place: place(i), variants: 0, picture: i, rooms: rooms(i)))
    }
    for (up, q) in sets { if let p = s.page(up) { out.append(.init(node: up, name: s.name(up), page: p, place: place(up), variants: q.count, picture: q.first, rooms: rooms(up))) } }
    return out.sorted { a, b in a.page != b.page ? a.page < b.page : a.name.localizedStandardCompare(b.name) == .orderedAscending }
  }
  /// Styles and variables. Call with the document to yourself.
  public func library() -> Library {
    var out = Library(); let all = heads
    let canvases = Set(all.indices.filter { typeNames[all[$0].type] == "CANVAS" && !pages.contains($0) }.map { all[$0].guid })
    var sets: [GUID: (order: String, i: Int)] = [:], members: [GUID: [(order: String, style: Library.Style)]] = [:], seen = Set<String>()
    for i in all.indices {
      let type = typeNames[Int(i < doc.columns.type.count ? Int(doc.columns.type[i]) : all[i].type)]
      if type == "VARIABLE_SET" { sets[all[i].guid] = (all[i].order, i); continue }
      if type == "VARIABLE" { if let v = variableEntry(i) { members[v.set, default: []].append((v.order, v.style)) }; continue }
      guard canvases.contains(i < doc.nodes.count ? doc.columns.parent[i] : all[i].parent) else { continue }
      var kind = 0, gone = false, line = "", tall: (Double, Int)?
      if doc.edits[i] != nil { guard let t = style(at: i) else { continue }; kind = t.kind.rawValue; if t.kind == .text { tall = (Double(t.text.line.value), t.text.line.units) } }
      else { try? doc.visit(i) { f, r in switch f.name {
        case "styleType": kind = try r.varuint()
        case "isSoftDeletedStyle", "isSoftDeleted": gone = try r.bool()
        case "lineHeight": tall = try self.measure(&r)
        default: break } } }
      guard kind > 0, !gone, let p = try? load(i) else { continue }
      let name = p.name ?? ""; guard seen.insert("\(kind)|\(name)").inserted else { continue }
      if let t = tall { line = t.1 == 1 ? num(t.0) : t.1 == 2 ? (t.0 == 100 ? "" : num(t.0) + "%") : t.1 == 0 ? num(t.0 * 100) + "%" : "" }
      switch kind {
      case 1: guard let f = p.fills?.last(where: \.visible) ?? p.fills?.last else { continue }
        out.colors.append(.init(name: name, value: f.type == 0 ? .color(f.color, f.opacity) : f.type == 5 ? .image : .gradient(f.stops.map(\.0)), id: all[i].guid))
      case 3: out.texts.append(.init(name: name, value: .text(family: p.font?[0] ?? "", style: p.font?[1] ?? "", size: p.fontSize ?? 12, line: line), id: all[i].guid))
      case 4: let e = p.effects ?? [], names = [0: "Inner shadow", 1: "Drop shadow", 2: "Layer blur", 3: "Background blur"]
        out.effects.append(.init(name: name, value: .effect(e.map { x in (names[x.type] ?? "Effect") + " " + (x.type < 2 ? "\(num(x.offset.x)) \(num(x.offset.y)) \(num(x.radius))" : num(x.radius)) }.joined(separator: ", ")), id: all[i].guid))
      default: break }
    }
    out.grids = sharedGrids().filter { seen.insert("5|\($0.name)").inserted }.map { g in
      let l = byGUID[g.id].map { gridsOf($0) } ?? []; return .init(name: g.name, value: .string(l.map { x in x.shape == .squares ? "Squares \(num(x.size))" : (x.shape == .columns ? "Columns" : "Rows") + (x.isAuto ? "" : " \(x.count)") }.joined(separator: ", ")), id: g.id) }
    func byName(_ a: Library.Style, _ b: Library.Style) -> Bool { a.name.localizedStandardCompare(b.name) == .orderedAscending }
    out.colors.sort(by: byName); out.texts.sort(by: byName); out.effects.sort(by: byName)
    out.colors = inOrder(out.colors, .fill); out.texts = inOrder(out.texts, .text); out.effects = inOrder(out.effects, .effect)
    for (g, s) in sets.sorted(by: { ($0.value.order, $0.value.i) < ($1.value.order, $1.value.i) }) {
      guard let m = members[g], !m.isEmpty else { continue }
      let md = modes(g); out.variables.append(.init(name: all[s.i].name, mode: md.first?.name ?? "", modes: md.count, items: m.sorted { $0.order.utf8.lexicographicallyPrecedes($1.order.utf8) }.map(\.style)))
    }
    return out
  }
  private func num(_ v: Double) -> String { let r = (v * 100).rounded() / 100; return r == r.rounded() && abs(r) < 1e12 ? String(Int(r)) : String(r) }
  private func num(_ v: CGFloat) -> String { num(Double(v)) }
  private func measure(_ r: inout Reader) throws -> (Double, Int) { (Double(try r.float()), try r.varuint()) }   // Number: value, units
  /// Modes of a variable collection in their own order.
  func modes(_ g: GUID) -> [(id: GUID, name: String)] {
    guard let i = byGUID[g], i < doc.nodes.count else { return [] }; var out: [(id: GUID, name: String, order: String)] = []
    try? node(i) { f, r in if f == .variableSetModes { for _ in 0..<(try r.varuint()) { var m: (id: GUID, name: String, order: String) = (0, "", "")
      try self.each(.VariableSetMode, &r) { f, r in if f == .id { m.id = try r.guid() } else if f == .name { m.name = try r.string() } else if f == .sortPosition { m.order = try r.string() } }; out.append(m) } } }
    return out.sorted { $0.order.utf8.lexicographicallyPrecedes($1.order.utf8) }.map { ($0.id, $0.name) }
  }
  private func variableEntry(_ i: Int) -> (set: GUID, order: String, style: Library.Style)? {
    guard i < doc.nodes.count else { return nil }; var gone = false, order = "", v = Raw()
    try? doc.visit(i) { f, r in if f.name == "isSoftDeleted" { gone = try r.bool() } else if f.name == "sortPosition" || f.name == "variableSortPosition" { order = try r.string() } }
    v = raw(i); guard !gone, let s = v.set, let x = literal(i, 0) else { return nil }
    return (s, order.isEmpty ? heads[i].order : order, .init(name: heads[i].name, value: x))
  }
  private struct Raw { var set: GUID?, values: [(mode: GUID, value: Library.Value?, link: GUID?)] = [] }
  private func raw(_ i: Int) -> Raw {
    var out = Raw(); let float = (try? fieldID("VariableAnyValue", "floatValue")) ?? -1, any = doc.schema.index["VariableAnyValue"] ?? 0
    try? node(i) { f, r in
      if f == .variableSetID { try self.each(.VariableSetID, &r) { n, r in if n == .guid { out.set = try r.guid() } } }
      if f == .variableDataValues { try self.each(.VariableDataValues, &r) { n, r in if n == .entries { for _ in 0..<(try r.varuint()) {
        var m: GUID = 0, v: Library.Value?, link: GUID?
        try self.each(.VariableDataValuesEntry, &r) { n, r in
          if n == .modeID { m = try r.guid() }
          if n == .variableData { try self.each(.VariableData, &r) { n, r in if n == .value {
            while true { let id = try r.varuint(); if id == 0 { break }; let fd = try self.doc.schema.field(any, id), at = r.pos
              if id == float { v = .number(Double(try r.float())) }
              else if fd.name == "boolValue" { v = .bool(try r.bool()) } else if fd.name == "textValue" { v = .string(try r.string()) } else if fd.name == "colorValue" { let c = try r.color(); v = .color([c[0], c[1], c[2], 1], c[3]) }
              else if fd.name == "alias" { try self.each(.VariableID, &r) { n, r in if n == .guid { link = try r.guid() }; if n == .assetRef { link = try self.asset(&r) } } }
              if r.pos == at { try self.doc.schema.skip(fd, &r) } } } } } }
        out.values.append((m, v, link)) } } } } }
    return out
  }
  /// The value in the collection's first mode, following links.
  private func literal(_ i: Int, _ depth: Int) -> Library.Value? {
    guard depth < 16, i < doc.nodes.count else { return nil }; let r = raw(i), first = r.set.flatMap { modes($0).first?.id }
    guard let v = r.values.first(where: { $0.mode == first }) ?? r.values.first else { return nil }
    return v.value ?? v.link.flatMap { byGUID[$0] }.flatMap { literal($0, depth + 1) }
  }
}
extension FileSearch { func parent(_ i: Int) -> Int? { let p = path(i); return p.count > 1 ? p[p.count - 2] : nil } }
