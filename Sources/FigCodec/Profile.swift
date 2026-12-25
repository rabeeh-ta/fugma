import Foundation
import CoreGraphics

/// What the numbers of a color mean. Every design has one of these.
public enum ColorProfile: String, Sendable, CaseIterable {
  case srgb = "SRGB", p3 = "DISPLAY_P3"
  public var title: String { self == .p3 ? "Display P3" : "sRGB" }
  public var other: ColorProfile { self == .p3 ? .srgb : .p3 }
  public var space: CGColorSpace { self == .p3 ? Self.wide : Self.usual }
  private static let usual = CGColorSpace(name: CGColorSpace.sRGB)!, wide = CGColorSpace(name: CGColorSpace.displayP3)!
  /// What files count as that don't say anything themselves. The app sets it from its settings.
  nonisolated(unsafe) public static var preferred = ColorProfile.srgb
  /// The profile of a picture: Display P3, or sRGB for everything else.
  public static func of(_ s: CGColorSpace?) -> ColorProfile { s?.name == CGColorSpace.displayP3 ? .p3 : .srgb }
  /// The same color in the numbers of the other profile. What doesn't exist there becomes the nearest, each part by itself. Opacity and grays stay exactly as they are.
  public func turned(_ c: [CGFloat], into o: ColorProfile) -> [CGFloat] {
    guard o != self, c.count > 2, c[0] != c[1] || c[1] != c[2] else { return c }; let l = c.prefix(3).map(Double.init); return (o == .srgb ? ColourCode.p3(toSRGB: l) : ColourCode.srgb(toP3: l)) + c.dropFirst(3) }
}

extension Scene {
  /// The record that stands for the whole file.
  var sheet: Int? { if let i = sheetAt { return i }; sheetAt = records(of: "DOCUMENT").first; return sheetAt }
  /// The profile the file names. nil in files from before there were profiles.
  public var ownProfile: ColorProfile? {
    guard let i = sheet, canHaveProfile else { return nil }; let e = doc.edits[i]; if let k = profileKnown, k.edit == e { return k.value }
    let v = (try? own(i))?["documentColorProfile"].flatMap { try? read($0) { try $0.varuint() } }, name = v.flatMap { v in doc.schema.index["DocumentColorProfile"].flatMap { doc.schema.defs[$0].fields.first { $0.id == v }?.name } }
    let p = name.flatMap(ColorProfile.init); profileKnown = (e, p); return p }
  /// The one its colors are drawn in.
  public var profile: ColorProfile { ownProfile ?? .preferred }
  public var canHaveProfile: Bool { knows("NodeChange", "documentColorProfile") && doc.schema.index["DocumentColorProfile"] != nil }
}

/// Another profile for a design. Either its numbers stay and it looks a little different, or it keeps its look and the numbers change.
/// Made with the document, `run` without it, and put in place by `Scene.apply`.
///
/// Colors that come from a style or a variable stay as they are, and so do the styles, the variables and the pictures.
public final class ProfileChange: @unchecked Sendable {
  public let from: ColorProfile, to: ColorProfile, keepsLook: Bool
  /// How many colors became others, in how many records.
  public private(set) var colors = 0
  public var records: Int { made.count }
  private(set) var made: [Int: Data] = [:]
  private unowned let scene: Scene; private let message: Data, starts: Spans, types: [Int32], edits: [Int: Data], extra: [Int: Int], left: Set<Int>, walk: ColorWalk

  /// `keepsLook`: the colors get the numbers that look the same in the new profile.
  public init(_ s: Scene, to p: ColorProfile, keepsLook: Bool) throws {
    guard s.canHaveProfile, s.sheet != nil else { throw Refusal(message: "This file is too old to have a color profile") }
    guard s.ownProfile != p else { throw Refusal(message: "This file is in \(p.title) already") }
    scene = s; to = p; from = s.profile; self.keepsLook = keepsLook; message = s.doc.message; starts = s.doc.nodes; types = s.doc.columns.type; edits = s.doc.edits
    var more: [Int: Int] = [:]; for i in edits.keys where i >= starts.count { more[i] = s.heads[i].type }; extra = more
    left = Set(s.typeNames.filter { ["VARIABLE", "VARIABLE_SET", "VARIABLE_OVERRIDE"].contains($0.value) }.map(\.key)); walk = try ColorWalk(s.doc.schema) }

  /// Works out the new numbers, on all cores. Nothing is to be done when the numbers stay.
  public func run() throws {
    guard keepsLook, from != to else { return }; let n = starts.count, lots = min(max(n / 512, 1), 64); typealias Lot = (l: [(Int, Data)], colors: Int, wrong: Error?); var out = [Lot](repeating: ([], 0, nil), count: lots)
    func one(_ i: Int, _ base: Plan.Ptr, _ r: Range<Int>, _ type: Int, _ o: inout Lot) {
      guard o.wrong == nil, !left.contains(type) else { return }
      do { let t = try walk.cuts(base, r) { [from, to] c in let n = from.turned(c, into: to); return Swift.zip(n, c).allSatisfy { abs($0 - $1) < 1e-6 } ? nil : n }; if t.colors > 0 { o.l.append((i, VariableSwap.splice(base, r, t.cuts))); o.colors += t.colors } } catch { o.wrong = error } }
    message.withUnsafeBytes { raw in guard let b = raw.bindMemory(to: UInt8.self).baseAddress else { return }
      out.withUnsafeMutableBufferPointer { o in nonisolated(unsafe) let o = o, b = b
        DispatchQueue.concurrentPerform(iterations: lots) { k in autoreleasepool { var t: Lot = ([], 0, nil); for i in n * k / lots..<n * (k + 1) / lots where self.edits[i] == nil { one(i, b, self.starts[i], Int(self.types[i]), &t) }; o[k] = t } } } }
    var last: Lot = ([], 0, nil); for (i, d) in edits where !d.isEmpty { d.withUnsafeBytes { raw in one(i, raw.bindMemory(to: UInt8.self).baseAddress!, 0..<raw.count, i < n ? Int(types[i]) : extra[i] ?? -1, &last) } }; out.append(last)
    if let e = out.lazy.compactMap(\.wrong).first { throw e }
    var all: [Int: Data] = [:]; for o in out { colors += o.colors; for (i, d) in o.l { all[i] = d } }; made = Packing.packed(all) }
  /// The file is still the one this was worked out for.
  func fits(_ s: Scene) -> Bool { s === scene && s.profile == from && s.doc.edits.count == edits.count && made.keys.allSatisfy { s.doc.edits[$0] == edits[$0] } }
}

extension Scene {
  /// Gives the file another profile, as one step. On the page shown, layers take their new colors when it is looked at again, see `Relook`.
  public func apply(_ w: ProfileChange) throws -> Step {
    guard w.fits(self), let at = sheet, let e = doc.schema.index["DocumentColorProfile"], let v = doc.schema.defs[e].id(w.to.rawValue) else { throw Refusal(message: "Something else changed meanwhile. Try again") }
    return try step { s in
      if !w.made.isEmpty { s.wide = true; s.plain.reserveCapacity(w.made.count); for (i, d) in w.made { s.plain[i] = .some(doc.edits[i]); doc.edits[i] = d; cache[i] = nil; tables[i] = nil; reshaped[i] = nil }
        if let r = recorder, r !== s { r.wide = true; r.plain.merge(s.plain) { a, _ in a } } }
      try modes.amend(at, ["documentColorProfile": encoded(v)], s) } }
}

/// Finds the colors that a record says itself: in its paints, effects and grids, in parts of its text, and in what a copy changes about its layers.
final class ColorWalk: @unchecked Sendable {
  typealias Cut = (at: Range<Int>, new: Data)
  private enum Way { case none, paint, effect, grid, color, into, link, bound }
  /// `slot`: which list of a layer this is, or which list a link to a style decides: 1 fills, 2 strokes, 3 effects, 4 grids, 5 background, 6 a moment of a motion.
  private struct Turn { var op = Plan.Op(), way = Way.none, into = -1, slot = 0, style = false, known = false }
  private struct Found { var at: Range<Int>, new: Data, depth: Int, slot: Int, counts: Bool }
  private let plan: Plan, table: [[Turn]], node: Int
  private let paint: [Int: String], effect: [Int: String], stopVar: [Int: String], data: Int, any: Int, literal: Int, dataValue: Int, paintDef: Int, effectDef: Int, stopVarDef: Int, gridDef: Int, gridColor: Int, colorOp: Plan.Op, styleGuid: Int, styleRef: Int, styleDef: Int
  /// Things that hold colors which are not the look of a layer: values of variables, what a prototype does, finished pictures, notes.
  private static let others: Set<String> = ["VariableData", "VariableAnyValue", "VariableDataMap", "VariableDataValues", "PrototypeInteraction", "PrototypeAction", "CodeSnapshot", "CodeSnapshotLayers", "PreviewRasterSnapshot", "AnnotationCategories", "GeoBundle", "GeoBundleParamBinding", "CooperRevertData", "Message", "UserChange", "DiffPayload", "DiffChunk", "MeshGradient"]
  private static let lists: [String: (Way, Int)] = ["fillPaints": (.paint, 1), "strokePaints": (.paint, 2), "strokePaint": (.paint, 2), "backgroundPaints": (.paint, 5), "effects": (.effect, 3), "layoutGrids": (.grid, 4), "keyframeValue": (.into, 6)]
  private static let links: [String: Int] = ["styleIdForFill": 1, "inheritFillStyleID": 1, "styleIdForStrokeFill": 2, "inheritFillStyleIDForStroke": 2, "styleIdForEffect": 3, "inheritEffectStyleID": 3, "styleIdForGrid": 4, "inheritGridStyleID": 4, "inheritFillStyleIDForBackground": 5]

  init(_ s: Schema) throws {
    func def(_ n: String) throws -> Int { guard let i = s.index[n] else { throw FigError.badSchema(n) }; return i }
    plan = s.plan; node = try def("NodeChange"); paintDef = try def("Paint"); effectDef = try def("Effect"); let color = try def("Color"); colorOp = s.plan.one(color); gridDef = s.index["LayoutGrid"] ?? -1; stopVarDef = s.index["ColorStopVar"] ?? -1
    data = s.index["VariableData"] ?? -1; any = s.index["VariableAnyValue"] ?? -1; literal = any < 0 ? -1 : s.defs[any].id("colorValue") ?? -1; dataValue = data < 0 ? -1 : s.defs[data].id("value") ?? -1
    styleDef = s.index["StyleId"] ?? -1; styleGuid = styleDef < 0 ? -1 : s.defs[styleDef].id("guid") ?? -1; styleRef = styleDef < 0 ? -1 : s.defs[styleDef].id("assetRef") ?? -1; gridColor = gridDef < 0 ? -1 : s.defs[gridDef].id("color") ?? -1
    func words(_ i: Int) -> [Int: String] { i < 0 ? [:] : Dictionary(s.defs[i].fields.map { ($0.id, $0.name) }, uniquingKeysWith: { a, _ in a }) }; paint = words(paintDef); effect = words(effectDef); stopVar = words(stopVarDef)
    let atoms: Set<Int> = [paintDef, effectDef, gridDef, color], shut = Set(Self.others.compactMap { s.index[$0] }); var holds = atoms.union([node]), more = true
    while more { more = false; for (i, d) in s.defs.enumerated() where !holds.contains(i) && !shut.contains(i) && d.kind == .message && d.fields.contains(where: { holds.contains($0.type) }) { holds.insert(i); more = true } }
    let node = node, paintDef = paintDef, effectDef = effectDef, gridDef = gridDef, styleDef = styleDef, data = data
    table = s.defs.enumerated().map { i, d in guard d.kind == .message else { return [] }
      return d.byID.map { f in guard let f else { return Turn() }; var t = Turn(op: s.plan.one(f.type), into: f.type, known: true); t.op.array = f.isArray; guard holds.contains(i), !atoms.contains(i) else { return t }
        if let k = Self.links[f.name] { t.way = .link; t.slot = k; t.style = f.type == styleDef; return t }; if i == node, f.name == "keyframeValueRef", f.type == data { t.way = .bound; t.slot = 6; return t }
        guard f.type >= 0, holds.contains(f.type) else { return t }; let own = Self.lists[f.name]; t.slot = own?.1 ?? 0
        t.way = f.type == paintDef ? .paint : f.type == effectDef ? .effect : f.type == gridDef ? .grid : f.type == color ? .color : .into; return t } }
    style = s.defs[node].id("styleType") ?? -1 }
  private let style: Int

  /// What has to be put where. `turn` gives the new numbers of a color, or nil when it stays.
  func cuts(_ base: Plan.Ptr, _ r: Range<Int>, _ turn: ([CGFloat]) -> [CGFloat]?) throws -> (cuts: [Cut], colors: Int) {
    var l: [Found] = [], p = base + r.lowerBound; guard try message(node, &p, base + r.upperBound, base, 0, turn, &l) else { return ([], 0) }; return (l.map { ($0.at, $0.new) }, l.reduce(0) { $0 + ($1.counts ? 1 : 0) }) }
  /// False for a style: those stay.
  private func message(_ def: Int, _ p: inout Plan.Ptr, _ end: Plan.Ptr, _ base: Plan.Ptr, _ depth: Int, _ turn: ([CGFloat]) -> [CGFloat]?, _ out: inout [Found]) throws -> Bool {
    guard depth < Plan.maxDepth else { throw FigError.badSchema("nesting") }; let t = table[def], first = out.count; var linked = 0
    while true {
      let id = try Plan.varuint(&p, end); if id == 0 { break }; guard id < t.count, t[id].known else { throw FigError.unknownField("", id) }; let f = t[id]
      if depth == 0, id == style { var q = p; if try Plan.varuint(&q, end) != 0 { return false } }
      switch f.way {
      case .none: p = try plan.skip(f.op, p, end)
      case .link: let from = p; p = try plan.skip(f.op, p, end); if try chosen(from, p, f.style) { linked |= 1 << f.slot }
      case .bound: let from = p; p = try plan.skip(f.op, p, end); if try bound(from, p, base).bound { linked |= 1 << f.slot }
      default:
        let n = f.op.array ? try Plan.varuint(&p, end) : 1; guard n <= end - p else { throw FigError.truncated }
        for _ in 0..<n { let from = p
          if f.way == .into { _ = try message(f.into, &p, end, base, depth + 1, turn, &out); if f.slot > 0 { for k in out.indices.reversed() { guard out[k].at.lowerBound >= from - base else { break }; if out[k].depth > depth { out[k].depth = depth; out[k].slot = f.slot } } }; continue }
          p = try plan.value(plan.one(f.into), p, end, 0); let to = p; var got: [(Range<Int>, Data, Bool)] = []
          switch f.way { case .color: if let c = turn(try tone(from, to)) { got.append((from - base..<to - base, encoded(c[0], c[1], c[2], c[3]), true)) }
          case .paint: try fill(from, to, base, turn, &got); case .effect: try cast(from, to, base, turn, &got); default: try lines(from, to, base, turn, &got) }
          for g in got { out.append(Found(at: g.0, new: g.1, depth: depth, slot: f.slot, counts: g.2)) } } } }
    // A list that a style decides keeps what the style says. The link can stand before or after the list.
    if linked != 0 { var k = first; while k < out.count { if out[k].depth == depth, out[k].slot > 0, linked & 1 << out[k].slot != 0 { out.remove(at: k) } else { k += 1 } } }
    return true }
  private func tone(_ a: Plan.Ptr, _ z: Plan.Ptr) throws -> [CGFloat] { var r = Reader(a, count: z - a); return try r.color() }
  /// A link that leads to a style. None is written as the largest id there is, or left empty.
  private func chosen(_ a: Plan.Ptr, _ z: Plan.Ptr, _ whole: Bool) throws -> Bool {
    func own(_ p: inout Plan.Ptr) throws -> Bool { let s = try Plan.varuint(&p, z), l = try Plan.varuint(&p, z); return s & 0xffffffff != 0xffffffff && (s != 0 || l != 0) }
    var p = a; guard whole else { return try own(&p) }
    while true { let id = try Plan.varuint(&p, z); if id == 0 { return false }; if id == styleRef { return true }; if id == styleGuid { if try own(&p) { return true } } else { p = try plan.skip(plan.op(styleDef, id), p, z) } } }
  /// Whether something decides a value, and where a plain color stands in it otherwise.
  private func bound(_ a: Plan.Ptr, _ z: Plan.Ptr, _ base: Plan.Ptr) throws -> (bound: Bool, plain: Range<Int>?) {
    guard data >= 0 else { return (false, nil) }; var p = a, plain: Range<Int>?
    while true { let id = try Plan.varuint(&p, z); if id == 0 { return (false, plain) }; guard id == dataValue else { p = try plan.skip(plan.op(data, id), p, z); continue }
      while true { let k = try Plan.varuint(&p, z); if k == 0 { break }; guard k == literal else { return (true, nil) }; let from = p; p = try plan.skip(plan.op(any, k), p, z); plain = from - base..<p - base } } }

  private typealias Got = [(Range<Int>, Data, Bool)]
  private typealias Piece = (tag: Plan.Ptr, from: Plan.Ptr, to: Plan.Ptr)
  /// The fields of a message by their names.
  private func pieces(_ def: Int, _ words: [Int: String], _ a: Plan.Ptr, _ z: Plan.Ptr) throws -> [String: Piece] {
    var p = a, out: [String: Piece] = [:]; while true { let tag = p, id = try Plan.varuint(&p, z); if id == 0 { return out }; let from = p; p = try plan.skip(plan.op(def, id), p, z); if let w = words[id] { out[w] = (tag, from, p) } } }
  /// One color with the link that may decide it, and what was typed for it. That goes with the old numbers, as after any other change of a color.
  private func one(_ f: [String: Piece], _ color: String, _ link: String, _ typed: String, _ base: Plan.Ptr, _ turn: ([CGFloat]) -> [CGFloat]?, _ out: inout Got) throws {
    guard let c = f[color] else { return }; let l = try f[link].map { try bound($0.from, $0.to, base) }; if l?.bound == true { return }; guard let n = turn(try tone(c.from, c.to)) else { return }
    out.append((c.from - base..<c.to - base, encoded(n[0], n[1], n[2], n[3]), true)); if let r = l?.plain, let m = turn(try tone(base + r.lowerBound, base + r.upperBound)) { out.append((r, encoded(m[0], m[1], m[2], m[3]), false)) }; if let t = f[typed] { out.append((t.tag - base..<t.to - base, Data(), false)) } }
  private func fill(_ a: Plan.Ptr, _ z: Plan.Ptr, _ base: Plan.Ptr, _ turn: ([CGFloat]) -> [CGFloat]?, _ out: inout Got) throws {
    let f = try pieces(paintDef, paint, a, z); for k in ["paintVar", "gradientVar"] { if let v = f[k], try bound(v.from, v.to, base).bound { return } }
    try one(f, "color", "colorVar", "authoredColor", base, turn, &out); guard let s = f["stops"] else { return }
    // Along a gradient every color can have a variable of its own.
    var held = Set<Int>(), changed = false; if let v = f["stopsVar"] { var p = v.from; let n = try Plan.varuint(&p, v.to); guard n <= v.to - p else { throw FigError.truncated }
      for k in 0..<n { let from = p; p = try plan.value(plan.one(stopVarDef), p, v.to, 0); let q = try pieces(stopVarDef, stopVar, from, p), was = out.count; if let l = q["colorVar"], try bound(l.from, l.to, base).bound { held.insert(k); continue }
        try one(q, "color", "colorVar", "authoredColor", base, turn, &out); for i in was..<out.count { out[i].2 = false } } }
    var p = s.from; let n = try Plan.varuint(&p, s.to); guard n <= s.to - p else { throw FigError.truncated }
    for k in 0..<n { let from = p; p = try plan.value(colorOp, p, s.to, 0); if !held.contains(k), let c = turn(try tone(from, p)) { out.append((from - base..<p - base, encoded(c[0], c[1], c[2], c[3]), true)); changed = true }; p = try plan.value(plan.one(-5), p, s.to, 0) }
    if changed, let t = f["authoredStops"] { out.append((t.tag - base..<t.to - base, Data(), false)) } }
  private func cast(_ a: Plan.Ptr, _ z: Plan.Ptr, _ base: Plan.Ptr, _ turn: ([CGFloat]) -> [CGFloat]?, _ out: inout Got) throws {
    let f = try pieces(effectDef, effect, a, z); try one(f, "color", "colorVar", "authoredColor", base, turn, &out); try one(f, "secondaryColor", "secondaryColorVar", "secondaryAuthoredColor", base, turn, &out) }
  private func lines(_ a: Plan.Ptr, _ z: Plan.Ptr, _ base: Plan.Ptr, _ turn: ([CGFloat]) -> [CGFloat]?, _ out: inout Got) throws {
    var p = a; while true { let id = try Plan.varuint(&p, z); if id == 0 { return }; let from = p; p = try plan.skip(plan.op(gridDef, id), p, z); if id == gridColor, let c = turn(try tone(from, p)) { out.append((from - base..<p - base, encoded(c[0], c[1], c[2], c[3]), true)) } } }
}
