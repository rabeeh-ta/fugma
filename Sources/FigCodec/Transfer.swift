import Foundation
import CoreGraphics

/// Copies one value from a file with one schema to a file with another, matching fields and enum values by name.
/// The hooks see every id, outline number and picture on the way.
class Carrier {
  let from: Schema, to: Schema
  private struct Route { let field: Field, to: Int, keep: Bool }
  private var routes: [Int: [Route?]] = [:], enums: [Int: [Int: Int]] = [:], twins: [Int: Int] = [:]
  let guidDef: Int
  /// Fields the other file has no place for.
  var lost = Set<String>()
  init(_ a: Schema, _ b: Schema) { from = a; to = b; guidDef = a.index["GUID"] ?? -100
    for (i, d) in a.defs.enumerated() { if let j = b.index[d.name], b.defs[j].kind == d.kind { twins[i] = j } } }
  func guid(_ g: GUID, _ field: String) throws -> GUID { g }
  func blob(_ i: Int) throws -> Int { i }
  func picture(_ hash: Data) {}
  /// Whether a field of a message is carried at all.
  func keeps(_ def: String, _ f: Field) -> Bool { true }
  /// Handles a whole message itself. Returns false to have it copied field by field.
  func special(_ def: Int, _ r: inout Reader, _ w: inout Writer, _ depth: Int) throws -> Bool { false }

  /// What has plain values beside its links.
  static func dressed(_ s: Schema) -> [Int: String] { Dictionary(["Paint", "Effect", "LayoutGrid"].compactMap { n in s.index[n].map { ($0, n) } }, uniquingKeysWith: { a, _ in a }) }
  /// The matching type in the other file, or nil if it has none.
  private func twin(_ t: Int) -> Int? { t < 0 ? t : twins[t] }
  private func route(_ def: Int) -> [Route?] {
    if let r = routes[def] { return r }
    let d = from.defs[def], e = twins[def].map { to.defs[$0] }
    let r: [Route?] = d.byID.map { f in guard let f else { return nil }
      let g = e?.fields.first { $0.name == f.name && $0.isArray == f.isArray && $0.type == twin(f.type) }
      return Route(field: f, to: g?.id ?? -1, keep: keeps(d.name, f)) }
    routes[def] = r; return r
  }
  func field(_ f: Field, _ r: inout Reader, _ w: inout Writer, _ depth: Int) throws {
    guard f.isArray else { return try value(f.type, f.name, &r, &w, depth) }
    let n = try r.varuint(); w.uint(n)
    if f.type == -2 { let s = r.pos; try r.advance(n); let d = Data(bytes: r.base + s, count: n); if f.name == "hash" { picture(d) }; w.d.append(d); return }
    for _ in 0..<n { try value(f.type, f.name, &r, &w, depth) }
  }
  func value(_ t: Int, _ name: String, _ r: inout Reader, _ w: inout Writer, _ depth: Int) throws {
    guard depth < 200 else { throw FigError.badSchema("nesting") }
    if t == -4, name.hasSuffix("Blob") { w.uint(try blob(r.varuint())); return }
    if t < 0 { let s = r.pos; try from.skipOne(t, &r); w.d.append(r.base + s, count: r.pos - s); return }
    if t == guidDef { let g = try guid(r.guid(), name); w.uint(Int(g >> 32)); w.uint(Int(g & 0xffffffff)); return }
    let d = from.defs[t]
    switch d.kind {
    case .enumeration:
      if enums[t] == nil { let e = twins[t].map { to.defs[$0].fields } ?? []; enums[t] = Dictionary(d.fields.compactMap { f in e.first { $0.name == f.name }.map { (f.id, $0.id) } }, uniquingKeysWith: { a, _ in a }) }
      guard let v = enums[t]![try r.varuint()] else { throw Refusal(message: "That file is too different to paste these layers into") }
      w.uint(v)
    case .structure:
      guard let e = twins[t].map({ to.defs[$0] }), e.fields.count == d.fields.count, zip(e.fields, d.fields).allSatisfy({ $0.name == $1.name && $0.isArray == $1.isArray && $0.type == twin($1.type) }) else { throw Refusal(message: "That file is too different to paste these layers into") }
      for f in d.fields { try field(f, &r, &w, depth + 1) }
    case .message:
      if try special(t, &r, &w, depth) { return }
      try message(t, &r, &w, depth) }
  }
  func message(_ def: Int, _ r: inout Reader, _ w: inout Writer, _ depth: Int) throws {
    let table = route(def)
    while true {
      let id = try r.varuint(); if id == 0 { w.uint(0); return }
      guard id < table.count, let o = table[id] else { throw FigError.unknownField(from.defs[def].name, id) }
      try put(o.field, o.keep ? o.to : -1, o.keep, &r, &w, depth)
    }
  }
  /// The fields of the message that starts here, and where each one's value is.
  func parts(_ def: Int, _ r: inout Reader) throws -> [(f: Field, at: Int)] {
    var out: [(Field, Int)] = []; while true { let id = try r.varuint(); if id == 0 { return out }; let f = try from.field(def, id); out.append((f, r.pos)); try from.skip(f, &r) } }
  /// The bytes of the message that starts here.
  func raw(_ def: Int, _ r: inout Reader) throws -> Data { let s = r.pos; _ = try parts(def, &r); return Data(bytes: r.base + s, count: r.pos - s) }
  func put(_ f: Field, _ to: Int, _ wanted: Bool = true, _ r: inout Reader, _ w: inout Writer, _ depth: Int) throws {
    if to < 0 { if wanted { lost.insert(f.name) }; try from.skip(f, &r); return }
    w.uint(to); try field(f, &r, &w, depth + 1)
  }
}

/// Layers taken out of a file with everything they need, so they can be pasted after that file is closed.
/// Styles and variables have become plain values, and beside them stands what they followed, for files that have the same ones.
public final class Parcel {
  struct Item { let bytes: Data, head: Scene.Head }
  let schema: Schema, types: [Int: String]
  /// What the notes on them are filed under.
  fileprivate(set) var categories: [GUID: Data] = [:]
  fileprivate(set) var layers: [Item] = [], roots: [(guid: GUID, toPage: CGAffineTransform)] = [], components: [Item] = [], blobs: [Int: Data] = [:]
  public fileprivate(set) var images: [String: Data] = [:]
  public var count: Int { roots.count }
  public var componentCount: Int { components.count }
  /// The opened file it came from. Its components are added to another file only once, however often layers are pasted.
  let source: UUID
  /// For components that are known by how they look and not by the file they came from: what stands for that file instead.
  var marks: [GUID: UUID] = [:]; func source(of g: GUID) -> UUID { marks[g] ?? source }
  /// Pictures its layers show that aren't in the file.
  fileprivate(set) var absent = Set<String>()
  /// For styles: the variables they follow, in words another file understands, and what each is worth here.
  /// `hot`: what layers have stored can be something else. `direct`: a layer follows it, not only another variable.
  var ends: [GUID: (end: Modes.End, worth: Modes.Value?, hot: Bool, direct: Bool)] = [:]
  fileprivate(set) var records: [Data] = []
  /// The collections their variables are in, and those a mode was chosen of. With every variable it takes to make them again.
  var homes: [Home] = []
  /// Styles from a library, which another file can have too.
  var worn: [GUID: Worn] = [:]
  /// Numbers and words that were something else than their layer had stored.
  var late: [GUID: [(field: Int, to: GUID, value: Modes.Value)]] = [:]
  /// What variables were worth at a layer, where a mode made that something else than usual.
  var forced: [GUID: [GUID: Modes.Value]] = [:]
  /// Set by a paste that had to leave links to variables behind.
  public internal(set) var unlinked: Unlinked?
  init(_ s: Schema, _ t: [Int: String], from: UUID) { schema = s; types = t; source = from }
}

final class Packer: Carrier {
  let scene: Scene, nodeDef: Int, paintDef: Int, slotDef: Int
  var blobs = Set<Int>(), hashes = Set<String>(), symbols: [Int] = [], seen = Set<Int>(), filed = Set<GUID>()
  /// Whether links to variables come along. Then this has all of them.
  var links = false, tied = Set<GUID>(), looks: ((Int) -> Int)?; private lazy var idDef = from.index["VariableID"] ?? -1
  /// Collections that a mode was chosen of, styles from a library, and the modes in force around the layer that is being packed.
  var chosen = Set<GUID>(), worn = Set<GUID>(), picks: [GUID: GUID] = [:]
  private let setDef: Int, dressed: [Int: String]
  let styles = ["styleIdForFill": ("fillPaints", "fillPaints"), "styleIdForStrokeFill": ("fillPaints", "strokePaints"), "styleIdForEffect": ("effects", "effects"), "styleIdForGrid": ("layoutGrids", "layoutGrids"), "styleIdForText": ("", "")]
  static let words = Set(Scene.textFields)
  static let bound: Set<String> = ["variableConsumptionMap", "variableModeBySetMap", "prototypeInteractions", "ancestorPathBeforeDeletion", "libraryMoveInfo"]
  init(_ s: Scene) { scene = s; nodeDef = s.doc.schema.index["NodeChange"]!; paintDef = s.doc.schema.index["Paint"] ?? -1; slotDef = s.doc.schema.index["SlotContentId"] ?? -1; setDef = s.doc.schema.index["VariableSetID"] ?? -1; dressed = Self.dressed(s.doc.schema); super.init(s.doc.schema, s.doc.schema) }
  override func guid(_ g: GUID, _ field: String) throws -> GUID { if field == "categoryId" { filed.insert(g) }; if let i = scene.byGUID[g], ["SYMBOL", "BRUSH"].contains(scene.typeNames[scene.heads[i].type]), seen.insert(i).inserted { need(i) }; return g }
  override func blob(_ i: Int) throws -> Int { if let looks { return looks(i) }; blobs.insert(i); return i }
  override func picture(_ h: Data) { hashes.insert(h.map { String(format: "%02x", $0) }.joined()) }
  override func keeps(_ def: String, _ f: Field) -> Bool {
    if links, f.name.hasSuffix("Var") || ["variableConsumptionMap", "parameterConsumptionMap", "variableModeBySetMap"].contains(f.name) { return true }
    if def == "NodeChange", Self.bound.contains(f.name) { return false }
    // Whatever is tied to a variable also keeps its value of the moment beside it.
    return !(f.name.hasSuffix("Var") && f.type >= 0 && ["VariableData", "ColorStopVar"].contains(from.defs[f.type].name))
  }
  /// The modes the first copy of each component stands in. The component takes its colors and numbers from there, for a file without the variables.
  private(set) var using: [Int: [GUID: GUID]] = [:]
  private func need(_ i: Int) { symbols.append(i); if !picks.isEmpty { using[i] = picks } }
  /// A color or number as it shows where the layer is, when a mode there makes it another one than usual.
  private func shown(_ type: String, _ d: Data) throws -> Data? {
    guard !picks.isEmpty else { return nil }; var hit = false
    let out = try scene.settled(type, d) { g in guard let a = self.scene.modes.plain(g), let b = self.scene.modes.follow(g, self.picks), a != b else { return nil }; hit = true; self.forced[g] = b; return (a, b) }; return hit ? out : nil }
  /// What variables were worth there, where that was something else than usual.
  var forced: [GUID: Modes.Value] = [:]
  override func special(_ def: Int, _ r: inout Reader, _ w: inout Writer, _ depth: Int) throws -> Bool {
    if links, def == idDef {   // by its id here, whether it came from a library or not. One that is not in this file leaves an empty link.
      let g = try scene.link(&r); if let g, let f = from.defs[def].fields.first(where: { $0.name == "guid" }) { tied.insert(g); w.uint(f.id); w.uint(Int(g >> 32)); w.uint(Int(g & 0xffffffff)) }; w.uint(0); return true }
    if links, def == setDef { let d = try raw(def, &r); if let g = scene.modes.target("VariableSetID", d), let f = from.defs[def].fields.first(where: { $0.name == "guid" }) { chosen.insert(g); w.uint(f.id); w.uint(Int(g >> 32)); w.uint(Int(g & 0xffffffff)) }; w.uint(0); return true }
    if !picks.isEmpty, let type = dressed[def] { var q = r; if let d = try shown(type, raw(def, &q)) { r = q; try d.withUnsafeBytes { b in var x = Reader(b.bindMemory(to: UInt8.self).baseAddress!, count: b.count); try message(def, &x, &w, depth) }; return true } }
    if def == paintDef {
      let all = try parts(def, &r); var color: [CGFloat]?, alpha: CGFloat = 1
      for (f, at) in all { var q = Reader(r.base, count: r.count, pos: at); if f.name == "colorVar", let g = try scene.alias(&q).alias { color = scene.variable(g) }; if f.name == "color" { alpha = try q.color()[3] } }
      for (f, at) in all where keeps("Paint", f) {
        if color != nil, f.name == "color" || f.name == "authoredColor" { continue }
        w.uint(f.id); var q = Reader(r.base, count: r.count, pos: at); try field(f, &q, &w, depth + 1) }
      if let c = color, let f = from.defs[def].fields.first(where: { $0.name == "color" }) { w.uint(f.id); for v in [c[0], c[1], c[2], alpha] { w.float(v) } }
      w.uint(0); return true
    }
    if def == slotDef {   // layers put into a slot of a copy are kept apart from it, on the same hidden page as components
      var q = r; for (f, at) in try parts(def, &q) where f.type == guidDef { var v = Reader(r.base, count: r.count, pos: at); if let i = scene.byGUID[try v.guid()], seen.insert(i).inserted { need(i) } }
      return false }
    guard def == nodeDef else {
      // A property set from a variable: drop the link, its plain value is stored beside it.
      return false }
    let all = try parts(def, &r); var swap: [String: Data] = [:], has = Set(all.map(\.f.name))
    // What a text has stored beside its style can be older than the style. It counts only where the text says that it goes over it.
    var over = false, plain = false; if let (_, at) = all.first(where: { $0.f.name == "isOverrideOverTextStyle" }) { var q = Reader(r.base, count: r.count, pos: at); over = try q.byte() == 1 }
    for (f, at) in all { guard let (src, dst) = styles[f.name] else { continue }
      var q = Reader(r.base, count: r.count, pos: at)
      guard let g = try scene.style(&q), let i = scene.byGUID[g] else { continue }
      let d = scene.doc.bytes(i); if f.name == "styleIdForText", !over { plain = true }
      try d.withUnsafeBytes { raw in var s = Reader(raw.bindMemory(to: UInt8.self).baseAddress!, count: raw.count)
        for (g, at) in try parts(nodeDef, &s) where g.name == src || (f.name == "styleIdForText" && Self.words.contains(g.name) && !(over && has.contains(g.name))) {
          var q = Reader(s.base, count: s.count, pos: at), v = Writer(); try field(g, &q, &v, depth + 1); swap[f.name == "styleIdForText" ? g.name : dst] = v.d } } }
    for (f, at) in all where keeps("NodeChange", f) && swap[f.name] == nil && !(plain && Scene.usual.contains(f.name)) {
      if styles[f.name] != nil {   // by its id here. Only one from a library can be in another file as well.
        var q = Reader(r.base, count: r.count, pos: at); guard links, let g = try scene.style(&q), let i = scene.byGUID[g], try scene.own(i)["key"] != nil, let id = from.defs[f.type].fields.first(where: { $0.name == "guid" }) else { continue }
        worn.insert(g); w.uint(f.id); w.uint(id.id); w.uint(Int(g >> 32)); w.uint(Int(g & 0xffffffff)); w.uint(0); continue }
      w.uint(f.id); var q = Reader(r.base, count: r.count, pos: at); try field(f, &q, &w, depth + 1) }
    for (n, d) in swap.sorted(by: { $0.key < $1.key }) { if let f = from.defs[nodeDef].fields.first(where: { $0.name == n }) { w.uint(f.id); w.d.append(d); has.insert(n) } }
    w.uint(0); return true
  }
  func pack(_ d: Data, as def: Int? = nil) throws -> Data {
    try d.withUnsafeBytes { raw in var r = Reader(raw.bindMemory(to: UInt8.self).baseAddress!, count: raw.count), w = Writer(); try value(def ?? nodeDef, "", &r, &w, 0); return w.d } }
}

/// Which variables a piece of a record leads to. nil for one that isn't in its file.
private final class Leads: Carrier {
  var out: [GUID?] = []; private lazy var idDef = from.index["VariableID"] ?? -1
  override func special(_ def: Int, _ r: inout Reader, _ w: inout Writer, _ depth: Int) throws -> Bool {
    guard def == idDef else { return false }; var g: GUID?; while true { let id = try r.varuint(); if id == 0 { break }; let f = try from.field(def, id); if f.name == "guid" { g = try r.guid() } else { try from.skip(f, &r) } }; out.append(g); w.uint(0); return true }
}

final class Unpacker: Carrier {
  let parcel: Parcel, scene: Scene, s: Step; var names: [GUID: GUID] = [:], blobs: [Int: Int] = [:]
  /// The variables here for those of the other file. A link without one goes, its plain value is stored beside it.
  var twins: [GUID: GUID] { known.variables }
  var known = Known(); private var forced: [GUID: Modes.Value] = [:]
  /// Nothing is added any more: this only looks how a record would be written.
  var looks = false
  private let linkDefs: Set<Int>, mapDef: Int, idDef: Int, modesDef: Int, styleDef: Int, dressed: [Int: String]
  /// The modes a layer chose, of the collections and modes that stand for them here.
  private func modes(_ d: Data) throws -> Data? {
    var out: [Data] = []; func at(_ r: Reader, _ k: Int) -> Reader { Reader(r.base, count: r.count, pos: k) }
    try d.withUnsafeBytes { b in var r = Reader(b.bindMemory(to: UInt8.self).baseAddress!, count: b.count)
      for (f, k) in try parts(modesDef, &r) where f.isArray && f.name == "entries" { var q = at(r, k); for _ in 0..<(try q.varuint()) { var set: GUID?, mode: GUID?
        for (e, k) in try parts(f.type, &q) { var v = at(q, k); if e.name == "variableModeID" { mode = try v.guid() } else if e.name == "variableSetID" { for (g, k) in try parts(e.type, &v) where g.name == "guid" { var x = at(v, k); set = try x.guid() } } }
        // A set without a mode is Auto: what the component chose doesn't count.
        guard let set else { continue }; guard let mode else { for t in known.sets[set] ?? [] { out.append(try scene.rewrite("VariableModeBySetMapEntry", Data([0]), ["variableSetID": scene.modes.reference(t.to)])) }; continue }
        for t in known.sets[set] ?? [] { if let m = t.modes[mode] { out.append(try scene.rewrite("VariableModeBySetMapEntry", Data([0]), ["variableSetID": scene.modes.reference(t.to), "variableModeID": encoded(guid: m)])) } } } } }
    return out.isEmpty ? nil : try scene.rewrite("VariableModeBySetMap", Data([0]), ["entries": encoded(list: out)]) }
  /// The variables behind one field that starts here.
  private func leads(_ f: Field, _ r: Reader) throws -> [GUID?] { let l = Leads(from, from); var q = r, w = Writer(); try l.field(f, &q, &w, 0); return l.out }
  override func put(_ f: Field, _ to: Int, _ wanted: Bool = true, _ r: inout Reader, _ w: inout Writer, _ depth: Int) throws {
    if f.type == modesDef, !f.isArray { let d = try raw(modesDef, &r); if to >= 0, let l = try modes(d) { w.uint(to); w.d.append(l) }; return }
    if f.type == styleDef, f.name.hasPrefix("styleIdFor") { var g: GUID?; for (e, k) in try parts(styleDef, &r) where e.name == "guid" { var q = Reader(r.base, count: r.count, pos: k); g = try q.guid() }; if to >= 0, let d = g.flatMap({ known.styles[$0] }) { w.uint(to); w.d.append(d) }; return }
    if linkDefs.contains(f.type) { let l = try leads(f, r), here = l.filter { $0.flatMap { twins[$0] } != nil }.count, one = !f.isArray && f.type != mapDef
      if !l.isEmpty, one ? here < l.count : here == 0 { try from.skip(f, &r); return } }
    try super.put(f, to, wanted, &r, &w, depth) }
  override func special(_ def: Int, _ r: inout Reader, _ w: inout Writer, _ depth: Int) throws -> Bool {
    if let type = dressed[def], !known.was.isEmpty {   // the values beside the links are what they are worth here
      var q = Writer(); try message(def, &r, &q, depth); w.d.append(try scene.settled(type, q.d) { g in (self.forced[g] ?? self.known.was[g]).flatMap { a in self.scene.modes.follow(g, [:]).map { (a, $0) } } }); return true }
    if def == idDef { let l = Leads(from, from); var none = Writer(); _ = try l.special(def, &r, &none, 0); w.d.append(try l.out[0].flatMap { twins[$0] }.map { try scene.variableID($0) } ?? Data([0])); return true }
    guard def == mapDef else { return false }
    // Of a list only the entries whose variable is here.
    while true { let id = try r.varuint(); if id == 0 { w.uint(0); return true }; let f = try from.field(def, id); guard f.isArray, f.name == "entries", let to = self.to.defs[self.to.index["VariableDataMap"] ?? 0].fields.first(where: { $0.name == "entries" }) else { try from.skip(f, &r); continue }
      let n = try r.varuint(), entry = Field(name: "", type: f.type, isArray: false, id: 0); var kept = Writer(), many = 0
      for _ in 0..<n { let l = try leads(entry, r); if l.contains(where: { $0.flatMap { twins[$0] } == nil }) { try from.skip(entry, &r) } else { try field(entry, &r, &kept, depth + 1); many += 1 } }
      w.uint(to.id); w.uint(many); w.d.append(kept.d) } }
  init(_ p: Parcel, _ to: Scene, _ s: Step) { parcel = p; scene = to; self.s = s
    let at = p.schema.index; linkDefs = Set(["VariableData", "ColorStopVar", "VariableDataMap"].compactMap { at[$0] }); mapDef = at["VariableDataMap"] ?? -1; idDef = at["VariableID"] ?? -1; modesDef = at["VariableModeBySetMap"] ?? -2; styleDef = at["StyleId"] ?? -2
    dressed = Self.dressed(p.schema); super.init(p.schema, to.doc.schema) }
  override func guid(_ g: GUID, _ field: String) throws -> GUID {
    if g >> 32 == 0 || g & 0xffffffff == 0xffffffff || field == "publishID" || field == "sourceNodeId" { return g }
    if let n = names[g] { return n }                  // same id in, same id out, so links inside the parcel keep working
    let from = parcel.source(of: g); if let n = scene.carried[from]?[g] { return n }; if looks { return g }
    let n = scene.fresh(); scene.carried[from, default: [:]][g] = n; return n
  }
  override func blob(_ i: Int) throws -> Int { if let b = blobs[i] { return b }; if looks { return 0xfffffffe }; guard let d = parcel.blobs[i] else { return i == 0xffffffff ? i : try add(i, Data([0])) }; return try add(i, d) }
  private func add(_ i: Int, _ d: Data) throws -> Int { guard !scene.doc.blobSection.isEmpty else { throw Refusal(message: "That file is too different to paste these layers into") }; let n = scene.addBlob(d, s); blobs[i] = n; return n }
  func unpack(_ l: Parcel.Item) throws -> Data {
    for (g, v) in parcel.forced[l.head.guid] ?? [:] { if let t = twins[g] { forced[t] = v } }; defer { forced = [:] }; return try unpack(l.bytes) }
  func unpack(_ d: Data, as def: Int? = nil) throws -> Data {
    try d.withUnsafeBytes { raw in var r = Reader(raw.bindMemory(to: UInt8.self).baseAddress!, count: raw.count), w = Writer(); try value(def ?? from.index["NodeChange"]!, "", &r, &w, 0); return w.d } }
}

extension Scene {
  /// Notes what linked numbers are worth where a layer was. Each once, though both lists have them, and for a copy of a component only its own.
  private func late(_ maps: [String: Data], _ d: Data, _ h: Head, _ picks: [GUID: GUID], _ out: Parcel) throws {
    let own = try ownLinks(d, h); var l = out.late[h.guid] ?? []
    for (_, x) in maps.sorted(by: { $0.key < $1.key }) { for v in try stale(x, picks) where own?.contains(v.field) != false && !l.contains(where: { $0.field == v.field }) { l.append(v) } }
    if !l.isEmpty { out.late[h.guid] = l } }
  /// Makes copied layers independent of this file.
  public func parcel(_ c: Copied, _ a: Archive) throws -> Parcel {
    let out = Parcel(doc.schema, typeNames, from: id), p = Packer(self), around = modes.any ? force(c) : [:]; p.links = true
    // A component that is copied itself comes as a copy of itself, and the component behind it comes along too. The two can't go by one id, or neither could be told from the other.
    let copyType = try typeID("INSTANCE"); var ids: [Int: GUID] = [:]; for r in c.records where r.head.type == copyType && kind(r.index) != "INSTANCE" { ids[r.index] = GUID(0x7ffffff0) << 32 | GUID(ids.count + 1) }
    out.roots = c.roots.map { r in (ids[r.index] ?? c.records.first { $0.index == r.index }!.head.guid, r.toPage) }
    for r in c.records { let r = (head: r.head, bytes: try current(r.bytes, r.head), index: r.index)
      var head = r.head; if let g = ids[r.index] { head.guid = g }
      var ch: [String: Data?] = ["overrideKey": nil as Data?, "componentPropRefs": nil as Data?, "sectionStatusInfo": nil as Data?]; p.picks = around[r.head.guid] ?? [:]
      // Where it was is no longer true, and a component it was in must not come along: its layers have the same ids.
      if c.roots.contains(where: { $0.index == r.index }) { ch["parentIndex"] = .some(nil) }
      let ties = try maps(steady(r.bytes, r.head)); for (k, d) in ties { ch[k] = .some(try unowned(d)) }; if modes.any { try late(ties, r.bytes, head, p.picks, out) }
      let own = try rewrite("NodeChange", besides(steady(r.bytes, r.head), p.picks), ch.filter { knows("NodeChange", $0.key) })
      p.forced = [:]; out.layers.append(.init(bytes: try p.pack(ids[r.index].map { try rewrite("NodeChange", own, ["guid": encoded(guid: $0)]) } ?? own), head: head)); if !p.forced.isEmpty { out.forced[head.guid] = p.forced } }
    var sets = Set<Int>(), k = 0; p.picks = [:]
    while k < p.symbols.count {
      let i = p.symbols[k]; k += 1
      // A variant needs the set that names it, though not the other variants in it.
      if let q = byGUID[heads[i].parent], typeNames[heads[q].type] == "FRAME", try load(q).size != nil, sets.insert(q).inserted, try isSet(q) { out.components.append(.init(bytes: try p.pack(doc.bytes(q)), head: heads[q])) }
      var way: [GUID: [GUID: GUID]] = [:]
      for j in family(i) { let h = heads[j]; var d = try steady(current(doc.bytes(j), h), h)
        if modes.any { p.picks = (j == i ? p.using[i] ?? [:] : way[h.parent] ?? [:]).merging(try load(j).modes ?? [:]) { $1 }; way[h.guid] = p.picks; let m = try maps(d); if !m.isEmpty { d = try rewrite("NodeChange", d, m.mapValues { $0 }) }
          try late(m, d, h, p.picks, out) }
        d = try besides(d, p.picks); p.forced = [:]; out.components.append(.init(bytes: try p.pack(d), head: h)); if !p.forced.isEmpty { out.forced[h.guid] = p.forced } }
      p.picks = [:]
      guard out.components.count + out.layers.count < 40_000 else { throw Refusal(message: "That's too much to copy to another file at once") }
    }
    try pack(links: p, into: out, modes: around.values.contains { !$0.isEmpty })
    if !p.filed.isEmpty, let def = doc.schema.index["AnnotationCategory"] { for d in try categoryRecords() ?? [] { if let g = category(d)?.id, p.filed.contains(g) { out.categories[g] = try p.pack(d, as: def) } } }
    for b in p.blobs { if let d = doc.blobRecord(b) { out.blobs[b] = Data(d) } }
    for h in p.hashes { if let d = try? a.view("images/" + h) { out.images["images/" + h] = d } else { out.absent.insert(h) } }
    return out
  }
  /// Records of styles by themselves, with what they need. Their links to variables stay, so that a file with the same ones can go on using them.
  func parcel(styles l: [Data], _ a: Archive) throws -> Parcel {
    let out = Parcel(doc.schema, typeNames, from: id), p = Packer(self); p.links = true; out.records = try l.map { try p.pack($0) }
    for g in p.tied { if let v = modes.variable(g), !v.gone { out.ends[g] = (Modes.End(key: modes.key(g), set: v.set.flatMap(modes.name) ?? "", name: v.name, kind: v.kind), modes.follow(g, [:]), false, true) } }
    for b in p.blobs { if let d = doc.blobRecord(b) { out.blobs[b] = Data(d) } }
    for h in p.hashes { if let d = try? a.view("images/" + h) { out.images["images/" + h] = d } }
    return out }
  /// Those records as this file would write them, with their pictures. `twins`: which variable here stands for one of theirs. Only while a step is recorded.
  func unpacked(styles c: Parcel, twins: [GUID: GUID], _ a: Archive) throws -> [Data] {
    guard let s = recorder else { throw Refusal(message: "That couldn't be read") }; let u = Unpacker(c, self, s); u.known.variables = twins
    let l = try c.records.map { try u.unpack($0) }; for (n, d) in c.images { addImage(n, d, s, a) }; return l }
  func isSet(_ i: Int) throws -> Bool {
    guard let f = doc.schema.defs[doc.schema.index["NodeChange"]!].fields.first(where: { $0.name == "isStateGroup" }) else { return false }
    let d = doc.bytes(i), def = doc.schema.index["NodeChange"]!
    return try d.withUnsafeBytes { raw in var r = Reader(raw.bindMemory(to: UInt8.self).baseAddress!, count: raw.count); while true { let id = try r.varuint(); if id == 0 { return false }; if id == f.id { return try r.bool() }; try doc.schema.skip(doc.schema.field(def, id), &r) } }
  }
  /// The hidden page where files keep components that came from elsewhere. Made if there is none.
  func attic(_ s: Step) throws -> GUID {
    if let i = heads.indices.first(where: { heads[$0].name == "Internal Only Canvas" && typeNames[heads[$0].type] == "CANVAS" && doc.edits[$0]?.isEmpty != true }) { return heads[i].guid }
    let id = fresh(), root: GUID = 0, key = newOrders(inRecord: root, 1)[0], type = try typeID("CANVAS")
    var g = Writer(), ty = Writer(), nm = Writer(), one = Writer(); g.uint(Int(id >> 32)); g.uint(Int(id & 0xffffffff)); ty.uint(type); nm.string("Internal Only Canvas"); one.float(1)
    let b = try rewrite("NodeChange", Data([0]), ["guid": g.d, "phase": Data([0]), "parentIndex": parentField(root, key), "type": ty.d, "name": nm.d, "visible": Data([0]), "opacity": one.d, "transform": matrix(.identity), "internalOnly": Data([1])])
    listRecords([insert(b, Head(guid: id, parent: root, order: key, type: type, name: "Internal Only Canvas"), s)]); return id
  }
  /// One packed record as this file would write it, with the pictures it needs. Only while a step is recorded.
  func unpacked(_ c: Parcel, _ a: Archive) throws -> Data {
    guard let s = recorder, let l = c.layers.first else { throw Refusal(message: "That couldn't be read") }
    let d = try Unpacker(c, self, s).unpack(l.bytes); for (n, d) in c.images { addImage(n, d, s, a) }; return d }
  /// Pastes layers from another file. `place` is where each layer goes on the page.
  public func paste(_ c: Parcel, into p: Node, above: Node?, _ a: Archive, place: (CGAffineTransform) -> CGAffineTransform) throws -> (Step, [Node]) {
    if let o = obstacle(into: p) { throw o }
    var made: [Node] = [], used: Unpacker!; let known = try known(c); c.unlinked = nil; twinned = []; defer { twinned = nil }
    let types = Dictionary(typeNames.map { ($0.value, $0.key) }, uniquingKeysWith: { a, _ in a })
    let s = try recorded(a) { let s = recorder!
      try mark(c, known, s); try fill(p, itself: true); let u = Unpacker(c, self, s), down = p.toPage.inverted(), home = holder(p), keys = newOrders(in: p, above: above, c.roots.count), places = c.roots.map { place($0.toPage).concatenating(down) }
      u.known = known; used = u; for l in c.layers { u.names[l.head.guid] = fresh() }
      if let def = c.schema.index["AnnotationCategory"], doc.schema.index["AnnotationCategory"] != nil, !c.categories.isEmpty { note(0, s); for (g, d) in c.categories.sorted(by: { $0.key < $1.key }) { u.names[g] = try settle(category: u.unpack(d, as: def)) } }
      func add(_ l: Parcel.Item, parent: GUID?, order: String, own: Bool = false, change: ((Data) throws -> Data)? = nil) throws -> Int {
        guard let t = c.types[l.head.type].flatMap({ types[$0] }) else { throw Refusal(message: "That file is too different to paste these layers into") }
        let id = try u.guid(l.head.guid, ""), up = try parent ?? u.guid(l.head.parent, ""); var b = try u.unpack(l)
        b = try rewrite("NodeChange", b, ["parentIndex": parentField(up, order)]); if let change { b = try change(b) }; if own { b = try ownSlots(b, s) }     // pasting twice must not make two copies share a slot
        return insert(b, Head(guid: id, parent: up, order: order, type: t, name: l.head.name), s)
      }
      // Components first. Ones added by an earlier paste are used again if they are still there.
      let there = Set(c.components.compactMap { l in carried[c.source(of: l.head.guid)]?[l.head.guid].flatMap { g in byGUID[g].flatMap { doc.edits[$0]?.isEmpty == false ? l.head.guid : nil } } })
      let new = c.components.filter { !there.contains($0.head.guid) }
      if !new.isEmpty {
        let own = Set(c.components.map(\.head.guid)), top = new.filter { !own.contains($0.head.parent) }, attic = try attic(s), spots = Dictionary(uniqueKeysWithValues: zip(top.map(\.head.guid), newOrders(inRecord: attic, top.count)))
        listRecords(try new.map { l in try spots[l.head.guid].map { try add(l, parent: attic, order: $0) } ?? add(l, parent: nil, order: l.head.order) })
        if !c.late.isEmpty { var ids: [GUID: GUID] = [:]; for l in new { ids[l.head.guid] = try u.guid(l.head.guid, "") }; freshen(c, known, ids, top.compactMap { l in ids[l.head.guid].flatMap { byGUID[$0] }.flatMap { try? layer($0) } }) }
      }
      let roots = Dictionary(uniqueKeysWithValues: c.roots.enumerated().map { ($1.guid, $0) })
      let at = try c.layers.map { l in
        guard let k = roots[l.head.guid] else { return try add(l, parent: nil, order: l.head.order, own: true) }
        return try add(l, parent: home, order: keys[k], own: true) { try self.rewrite("NodeChange", $0, ["transform": self.matrix(places[k])]) }
      }
      for (n, d) in c.images { addImage(n, d, s, a) }
      try fitted(p, s) { made = try include(at, in: p, s); if modes.numbers { made.forEach { modes.settle($0) } } }
      freshen(c, known, u.names, made)
    }
    if c.ends.contains(where: { known.variables[$0.key] == nil && $0.value.direct }) { c.unlinked = Unlinked(c, used, made, twinned ?? []) }
    return (s, made)
  }
}
