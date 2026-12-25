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
  func put(_ f: Field, _ to: Int, _ wanted: Bool = true, _ r: inout Reader, _ w: inout Writer, _ depth: Int) throws {
    if to < 0 { if wanted { lost.insert(f.name) }; try from.skip(f, &r); return }
    w.uint(to); try field(f, &r, &w, depth + 1)
  }
}

/// Layers taken out of a file with everything they need, so they can be pasted after that file is closed.
/// Styles and variables have become plain values.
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
  /// For styles: the variables they follow, in words another file understands, and what each is worth here.
  fileprivate(set) var ends: [GUID: (end: Modes.End, worth: Modes.Value?)] = [:], records: [Data] = []
  init(_ s: Schema, _ t: [Int: String], from: UUID) { schema = s; types = t; source = from }
}

private final class Packer: Carrier {
  let scene: Scene, nodeDef: Int, paintDef: Int, slotDef: Int
  var blobs = Set<Int>(), hashes = Set<String>(), symbols: [Int] = [], seen = Set<Int>(), filed = Set<GUID>()
  /// Whether links to variables come along. Then this has all of them.
  var links = false, tied = Set<GUID>(); private lazy var idDef = from.index["VariableID"] ?? -1
  let styles = ["styleIdForFill": ("fillPaints", "fillPaints"), "styleIdForStrokeFill": ("fillPaints", "strokePaints"), "styleIdForEffect": ("effects", "effects"), "styleIdForGrid": ("layoutGrids", "layoutGrids"), "styleIdForText": ("", "")]
  static let words: Set<String> = ["fontName", "fontSize", "lineHeight", "letterSpacing", "textCase", "textDecoration", "paragraphSpacing", "paragraphIndent"]
  static let bound: Set<String> = ["variableConsumptionMap", "variableModeBySetMap", "prototypeInteractions", "ancestorPathBeforeDeletion", "libraryMoveInfo"]
  init(_ s: Scene) { scene = s; nodeDef = s.doc.schema.index["NodeChange"]!; paintDef = s.doc.schema.index["Paint"] ?? -1; slotDef = s.doc.schema.index["SlotContentId"] ?? -1; super.init(s.doc.schema, s.doc.schema) }
  override func guid(_ g: GUID, _ field: String) throws -> GUID { if field == "categoryId" { filed.insert(g) }; if let i = scene.byGUID[g], ["SYMBOL", "BRUSH"].contains(scene.typeNames[scene.heads[i].type]), seen.insert(i).inserted { symbols.append(i) }; return g }
  override func blob(_ i: Int) throws -> Int { blobs.insert(i); return i }
  override func picture(_ h: Data) { hashes.insert(h.map { String(format: "%02x", $0) }.joined()) }
  override func keeps(_ def: String, _ f: Field) -> Bool {
    if links, f.name.hasSuffix("Var") || f.name == "variableConsumptionMap" || f.name == "parameterConsumptionMap" { return true }
    if def == "NodeChange", Self.bound.contains(f.name) { return false }
    // Whatever is tied to a variable also keeps its value of the moment beside it.
    return !(f.name.hasSuffix("Var") && f.type >= 0 && ["VariableData", "ColorStopVar"].contains(from.defs[f.type].name))
  }
  private func parts(_ def: Int, _ r: inout Reader) throws -> [(f: Field, at: Int)] {
    var out: [(Field, Int)] = []; while true { let id = try r.varuint(); if id == 0 { return out }; let f = try from.field(def, id); out.append((f, r.pos)); try from.skip(f, &r) } }
  override func special(_ def: Int, _ r: inout Reader, _ w: inout Writer, _ depth: Int) throws -> Bool {
    if links, def == idDef {   // by its id here, whether it came from a library or not. One that is not in this file leaves an empty link.
      let g = try scene.link(&r); if let g, let f = from.defs[def].fields.first(where: { $0.name == "guid" }) { tied.insert(g); w.uint(f.id); w.uint(Int(g >> 32)); w.uint(Int(g & 0xffffffff)) }; w.uint(0); return true }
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
      var q = r; for (f, at) in try parts(def, &q) where f.type == guidDef { var v = Reader(r.base, count: r.count, pos: at); if let i = scene.byGUID[try v.guid()], seen.insert(i).inserted { symbols.append(i) } }
      return false }
    guard def == nodeDef else {
      // A property set from a variable: drop the link, its plain value is stored beside it.
      return false }
    let all = try parts(def, &r); var swap: [String: Data] = [:], has = Set(all.map(\.f.name))
    for (f, at) in all { guard let (src, dst) = styles[f.name] else { continue }
      var q = Reader(r.base, count: r.count, pos: at)
      guard let g = try scene.style(&q), let i = scene.byGUID[g] else { continue }
      let d = scene.doc.bytes(i)
      try d.withUnsafeBytes { raw in var s = Reader(raw.bindMemory(to: UInt8.self).baseAddress!, count: raw.count)
        for (g, at) in try parts(nodeDef, &s) where g.name == src || (f.name == "styleIdForText" && Self.words.contains(g.name) && !has.contains(g.name)) {
          var q = Reader(s.base, count: s.count, pos: at), v = Writer(); try field(g, &q, &v, depth + 1); swap[f.name == "styleIdForText" ? g.name : dst] = v.d } } }
    for (f, at) in all where keeps("NodeChange", f) && styles[f.name] == nil && swap[f.name] == nil {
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

private final class Unpacker: Carrier {
  let parcel: Parcel, scene: Scene, s: Step; var names: [GUID: GUID] = [:], blobs: [Int: Int] = [:]
  /// The variables here for those of the other file. A link without one goes, its plain value is stored beside it.
  var twins: [GUID: GUID] = [:]
  /// Only styles carry their links. Everything else goes on as it is.
  var links = false; private let linkDefs: Set<Int>, mapDef: Int, idDef: Int
  /// The variables behind one field that starts here.
  private func leads(_ f: Field, _ r: Reader) throws -> [GUID?] { let l = Leads(from, from); var q = r, w = Writer(); try l.field(f, &q, &w, 0); return l.out }
  override func put(_ f: Field, _ to: Int, _ wanted: Bool = true, _ r: inout Reader, _ w: inout Writer, _ depth: Int) throws {
    if links, linkDefs.contains(f.type) { let l = try leads(f, r), here = l.filter { $0.flatMap { twins[$0] } != nil }.count, one = !f.isArray && f.type != mapDef
      if !l.isEmpty, one ? here < l.count : here == 0 { try from.skip(f, &r); return } }
    try super.put(f, to, wanted, &r, &w, depth) }
  override func special(_ def: Int, _ r: inout Reader, _ w: inout Writer, _ depth: Int) throws -> Bool {
    guard links else { return false }
    if def == idDef { let l = Leads(from, from); var none = Writer(); _ = try l.special(def, &r, &none, 0); w.d.append(try l.out[0].flatMap { twins[$0] }.map { try scene.variableID($0) } ?? Data([0])); return true }
    guard def == mapDef else { return false }
    // Of a list only the entries whose variable is here.
    while true { let id = try r.varuint(); if id == 0 { w.uint(0); return true }; let f = try from.field(def, id); guard f.isArray, f.name == "entries", let to = self.to.defs[self.to.index["VariableDataMap"] ?? 0].fields.first(where: { $0.name == "entries" }) else { try from.skip(f, &r); continue }
      let n = try r.varuint(), entry = Field(name: "", type: f.type, isArray: false, id: 0); var kept = Writer(), many = 0
      for _ in 0..<n { let l = try leads(entry, r); if l.contains(where: { $0.flatMap { twins[$0] } == nil }) { try from.skip(entry, &r) } else { try field(entry, &r, &kept, depth + 1); many += 1 } }
      w.uint(to.id); w.uint(many); w.d.append(kept.d) } }
  init(_ p: Parcel, _ to: Scene, _ s: Step) { parcel = p; scene = to; self.s = s
    let at = p.schema.index; linkDefs = Set(["VariableData", "ColorStopVar", "VariableDataMap"].compactMap { at[$0] }); mapDef = at["VariableDataMap"] ?? -1; idDef = at["VariableID"] ?? -1; super.init(p.schema, to.doc.schema) }
  override func guid(_ g: GUID, _ field: String) throws -> GUID {
    if g >> 32 == 0 || g & 0xffffffff == 0xffffffff || field == "publishID" || field == "sourceNodeId" { return g }
    if let n = names[g] { return n }                  // same id in, same id out, so links inside the parcel keep working
    if let n = scene.carried[parcel.source]?[g] { return n }
    let n = scene.fresh(); scene.carried[parcel.source, default: [:]][g] = n; return n
  }
  override func blob(_ i: Int) throws -> Int { if let b = blobs[i] { return b }; guard let d = parcel.blobs[i] else { return i == 0xffffffff ? i : try add(i, Data([0])) }; return try add(i, d) }
  private func add(_ i: Int, _ d: Data) throws -> Int { guard !scene.doc.blobSection.isEmpty else { throw Refusal(message: "That file is too different to paste these layers into") }; let n = scene.addBlob(d, s); blobs[i] = n; return n }
  func unpack(_ d: Data, as def: Int? = nil) throws -> Data {
    try d.withUnsafeBytes { raw in var r = Reader(raw.bindMemory(to: UInt8.self).baseAddress!, count: raw.count), w = Writer(); try value(def ?? from.index["NodeChange"]!, "", &r, &w, 0); return w.d } }
}

extension Scene {
  /// Makes copied layers independent of this file.
  public func parcel(_ c: Copied, _ a: Archive) throws -> Parcel {
    let out = Parcel(doc.schema, typeNames, from: id), p = Packer(self)
    out.roots = c.roots.map { r in (c.records.first { $0.index == r.index }!.head.guid, r.toPage) }
    for r in c.records {
      let own = try rewrite("NodeChange", steady(r.bytes, r.head), ["overrideKey": nil as Data?, "componentPropRefs": nil as Data?, "parameterConsumptionMap": nil as Data?, "sectionStatusInfo": nil as Data?])
      out.layers.append(.init(bytes: try p.pack(own), head: r.head)) }
    var sets = Set<Int>(), k = 0
    while k < p.symbols.count {
      let i = p.symbols[k]; k += 1
      // A variant needs the set that names it, though not the other variants in it.
      if let q = byGUID[heads[i].parent], typeNames[heads[q].type] == "FRAME", try load(q).size != nil, sets.insert(q).inserted, try isSet(q) { out.components.append(.init(bytes: try p.pack(doc.bytes(q)), head: heads[q])) }
      for j in family(i) { out.components.append(.init(bytes: try p.pack(steady(doc.bytes(j), heads[j])), head: heads[j])) }
      guard out.components.count + out.layers.count < 40_000 else { throw Refusal(message: "That's too much to copy to another file at once") }
    }
    if !p.filed.isEmpty, let def = doc.schema.index["AnnotationCategory"] { for d in try categoryRecords() ?? [] { if let g = category(d)?.id, p.filed.contains(g) { out.categories[g] = try p.pack(d, as: def) } } }
    for b in p.blobs { if let d = doc.blobRecord(b) { out.blobs[b] = Data(d) } }
    for h in p.hashes { if let d = try? a.view("images/" + h) { out.images["images/" + h] = d } }
    return out
  }
  /// Records of styles by themselves, with what they need. Their links to variables stay, so that a file with the same ones can go on using them.
  func parcel(styles l: [Data], _ a: Archive) throws -> Parcel {
    let out = Parcel(doc.schema, typeNames, from: id), p = Packer(self); p.links = true; out.records = try l.map { try p.pack($0) }
    for g in p.tied { if let v = modes.variable(g), !v.gone { out.ends[g] = (Modes.End(key: modes.key(g), set: v.set.flatMap(modes.name) ?? "", name: v.name, kind: v.kind), modes.follow(g, [:])) } }
    for b in p.blobs { if let d = doc.blobRecord(b) { out.blobs[b] = Data(d) } }
    for h in p.hashes { if let d = try? a.view("images/" + h) { out.images["images/" + h] = d } }
    return out }
  /// Those records as this file would write them, with their pictures. `twins`: which variable here stands for one of theirs. Only while a step is recorded.
  func unpacked(styles c: Parcel, twins: [GUID: GUID], _ a: Archive) throws -> [Data] {
    guard let s = recorder else { throw Refusal(message: "That couldn't be read") }; let u = Unpacker(c, self, s); u.links = true; u.twins = twins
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
    var made: [Node] = []
    let types = Dictionary(typeNames.map { ($0.value, $0.key) }, uniquingKeysWith: { a, _ in a })
    let s = try step(a) { s in
      try fill(p, itself: true); let u = Unpacker(c, self, s), down = p.toPage.inverted(), home = holder(p), keys = newOrders(in: p, above: above, c.roots.count), places = c.roots.map { place($0.toPage).concatenating(down) }
      for l in c.layers { u.names[l.head.guid] = fresh() }
      if let def = c.schema.index["AnnotationCategory"], doc.schema.index["AnnotationCategory"] != nil, !c.categories.isEmpty { note(0, s); for (g, d) in c.categories.sorted(by: { $0.key < $1.key }) { u.names[g] = try settle(category: u.unpack(d, as: def)) } }
      func add(_ l: Parcel.Item, parent: GUID?, order: String, own: Bool = false, change: ((Data) throws -> Data)? = nil) throws -> Int {
        guard let t = c.types[l.head.type].flatMap({ types[$0] }) else { throw Refusal(message: "That file is too different to paste these layers into") }
        let id = try u.guid(l.head.guid, ""), up = try parent ?? u.guid(l.head.parent, ""); var b = try u.unpack(l.bytes)
        b = try rewrite("NodeChange", b, ["parentIndex": parentField(up, order)]); if let change { b = try change(b) }; if own { b = try ownSlots(b, s) }     // pasting twice must not make two copies share a slot
        return insert(b, Head(guid: id, parent: up, order: order, type: t, name: l.head.name), s)
      }
      // Components first. Ones added by an earlier paste are used again if they are still there.
      let there = Set(c.components.compactMap { l in carried[c.source]?[l.head.guid].flatMap { g in byGUID[g].flatMap { doc.edits[$0]?.isEmpty == false ? l.head.guid : nil } } })
      let new = c.components.filter { !there.contains($0.head.guid) }
      if !new.isEmpty {
        let own = Set(c.components.map(\.head.guid)), top = new.filter { !own.contains($0.head.parent) }, attic = try attic(s), spots = Dictionary(uniqueKeysWithValues: zip(top.map(\.head.guid), newOrders(inRecord: attic, top.count)))
        listRecords(try new.map { l in try spots[l.head.guid].map { try add(l, parent: attic, order: $0) } ?? add(l, parent: nil, order: l.head.order) })
      }
      let roots = Dictionary(uniqueKeysWithValues: c.roots.enumerated().map { ($1.guid, $0) })
      let at = try c.layers.map { l in
        guard let k = roots[l.head.guid] else { return try add(l, parent: nil, order: l.head.order, own: true) }
        return try add(l, parent: home, order: keys[k], own: true) { try self.rewrite("NodeChange", $0, ["transform": self.matrix(places[k])]) }
      }
      for (n, d) in c.images { addImage(n, d, s, a) }
      try fitted(p, s) { made = try include(at, in: p, s) }
    }
    return (s, made)
  }
}
