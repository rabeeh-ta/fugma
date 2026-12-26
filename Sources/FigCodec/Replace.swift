import Foundation
import CoreGraphics

/// What to look for in the whole file, and what to put there instead.
public enum Swap: Sendable, Equatable {
  case text(String, with: String, matchCase: Bool, wholeWord: Bool)
  /// Red, green and blue. Each paint keeps its opacity. `linked` also takes in colours that come from a style or a variable, and lets go of the link.
  case color([CGFloat], with: [CGFloat], linked: Bool)
  /// Families. Each stretch of text keeps the closest weight. `linked` also takes in text that follows a text style.
  case font(String, with: String, linked: Bool)
  /// Exact fonts, each with the one to use instead. Also takes in text that follows a style.
  case faces([FontFace: FontFace])
}

/// One layer that has what was looked for. A text or colour that a component copy only repeats is not a place of its own.
public struct Place: Sendable {
  /// The layer, or the component copy on the page that holds the change.
  public let host: Int, page: Int
  /// Where in the copy, by the keys of the layers; the property that holds the text, if one does.
  let path: [GUID], prop: GUID?
  /// Record numbers from the page down to the layer, for going there.
  public internal(set) var trail: [Int] = []
  public internal(set) var text = "", name = "", hits = 1, isText = false
  /// Why it has to stay as it is.
  public internal(set) var reason: String?
  /// Follows a style or variable, and was left out for that.
  public internal(set) var linked = false
  /// Which of the fonts looked for are in it.
  public internal(set) var faces: [FontFace] = []
  /// Has its own words but the component's font: only its lines have to be arranged again. Never shown.
  var follows = false
  public var quiet: Bool { follows }
  public var inCopy: Bool { !path.isEmpty || prop != nil }
  public var id: Int { var h = Hasher(); h.combine(host); h.combine(path); h.combine(prop); return h.finalize() }
}

public struct SwapResult: Sendable {
  public var layers = 0, hits = 0, done: [Int] = []
  public var refused: [Place] = []
  /// Texts that kept their size because their font isn't here.
  public var kept = 0
  /// Texts in copies that only follow, whose lines are left for the next reader to arrange.
  public var loose = 0
}

/// Looks for words the way people expect: letter by letter, whole letters only.
public struct Matcher: Sendable {
  let needle: String, low: [UInt8], options: NSString.CompareOptions, wholeWord: Bool, plain: Bool
  public init(_ s: String, matchCase: Bool, wholeWord: Bool) {
    needle = s; self.wholeWord = wholeWord; options = matchCase ? [.literal] : [.literal, .caseInsensitive]; plain = s.utf8.allSatisfy { $0 < 128 }; low = s.utf8.map(Self.fold) }
  @inline(__always) private static func fold(_ c: UInt8) -> UInt8 { c > 64 && c < 91 ? c + 32 : c }
  /// A quick no for most texts. `s` ends with a zero.
  func may(_ s: UnsafePointer<UInt8>) -> Bool {
    guard plain, let first = low.first else { return s[0] != 0 }; var i = 0
    while s[i] != 0 { if Self.fold(s[i]) == first { var k = 1; while k < low.count, Self.fold(s[i + k]) == low[k] { k += 1 }; if k == low.count { return true } }; i += 1 }
    return false
  }
  /// Matches as places in the text, counted in UTF-16.
  public func ranges(_ text: String) -> [NSRange] {
    let s = text as NSString; guard !needle.isEmpty, s.length > 0 else { return [] }
    var out: [NSRange] = [], from = 0
    func word(_ i: Int) -> Bool { guard i >= 0, i < s.length else { return false }; let r = s.rangeOfComposedCharacterSequence(at: i), c = s.substring(with: r).unicodeScalars.first!; return c == "_" || CharacterSet.alphanumerics.contains(c) }
    while from < s.length {
      let r = s.range(of: needle, options: options, range: NSRange(location: from, length: s.length - from)); guard r.location != NSNotFound, r.length > 0 else { break }
      let whole = s.rangeOfComposedCharacterSequences(for: r) == r, end = r.location + r.length
      let apart = !wholeWord || !(word(r.location) && word(r.location - 1)) && !(word(end - 1) && word(end))
      if whole, apart { out.append(r); from = end } else { from = r.location + 1 } }
    return out
  }
  /// The same matches, counted in Unicode scalars, as text layers do.
  func scalars(_ text: String) -> [Range<Int>] {
    let l = ranges(text); guard !l.isEmpty else { return [] }
    var out: [Range<Int>] = [], at = 0, n = 0, k = 0, start = 0
    for u in text.unicodeScalars {
      if k < l.count, at == l[k].location { start = n }
      at += u.value > 0xffff ? 2 : 1; n += 1
      if k < l.count, at == l[k].location + l[k].length { out.append(start..<n); k += 1 } }
    return out
  }
}

/// Finds places in every page straight from the bytes, several records at a time, and then looks at each one with the document to itself.
public final class SwapFinder: @unchecked Sendable {
  private let scene: Scene, search: FileSearch, edits: [Int: Data], map: GUIDMap, heads: Scene.Heads, count: Int
  private let textType, copyType, mainType, fontField, styleField: Int
  /// Call with the document to yourself. `search` has to be ready when `scan` runs.
  public init(_ s: Scene, _ f: FileSearch) {
    scene = s; search = f; edits = s.doc.edits; map = s.byGUID; heads = s.heads; count = heads.count
    func type(_ n: String) -> Int { s.typeNames.first { $0.value == n }?.key ?? -1 }
    textType = type("TEXT"); copyType = type("INSTANCE"); mainType = type("SYMBOL")
    fontField = (try? s.fieldID("NodeChange", "fontName")) ?? -1; styleField = (try? s.fieldID("NodeChange", "styleIdForText")) ?? -1 }

  struct Raw { var host: Int, path: [GUID], prop: GUID? = nil, linked = false, sure = true, faces: [FontFace] = [] }
  /// How many matches are in components that live in another file or were deleted. They can't be changed here.
  public private(set) var away = 0

  private func kind(_ i: Int) -> Int { i < scene.doc.nodes.count ? Int(scene.doc.columns.type[i]) : heads[i].type }
  private func record(_ i: Int, _ f: (F, inout Reader) throws -> Void) throws {
    if let d = edits[i] { guard !d.isEmpty else { return }; try d.withUnsafeBytes { raw in var r = Reader(raw.bindMemory(to: UInt8.self).baseAddress!, count: raw.count); try scene.each(.NodeChange, &r, f) } }
    else { try scene.node(i, f) } }

  // Font families of layers and shared styles, by record.
  private let lock = NSLock(); private var families: [GUID: FontFace] = [:]
  private func family(of g: GUID) -> String { face(of: g).family }
  private func face(of g: GUID) -> FontFace {
    lock.lock(); if let f = families[g] { lock.unlock(); return f }; lock.unlock()
    var name = FontFace("", ""), style: GUID?
    if let i = map[g] { try? whole(i) { f, r in if f == fontField { name = FontFace(try r.string(), try r.string()) } else if f == styleField { style = try self.scene.style(&r) } } }
    if let style, style != g, map[style] != nil { name = face(of: style) }
    lock.lock(); families[g] = name; lock.unlock(); return name
  }
  /// Goes through a record by the numbers of its fields, for ones the decoder steps over. Each field is read from its start.
  private func whole(_ i: Int, _ f: (Int, inout Reader) throws -> Void) throws {
    let plan = scene.doc.schema.plan, def = scene.doc.schema.index["NodeChange"]!
    func go(_ r: inout Reader) throws { while true { let id = try r.varuint(); if id == 0 { return }; let at = r.pos; if id == fontField || id == styleField { try f(id, &r); r.pos = at }; try r.skip(plan, plan.op(def, id)) } }
    if let d = edits[i] { guard !d.isEmpty else { return }; try d.withUnsafeBytes { raw in var r = Reader(raw.bindMemory(to: UInt8.self).baseAddress!, count: raw.count); try go(&r) } }
    else { try scene.doc.message.withUnsafeBytes { raw in let n = scene.doc.nodes[i]; var r = Reader(raw.bindMemory(to: UInt8.self).baseAddress!, count: n.upperBound, pos: n.lowerBound); try go(&r) } } }

  /// Every place with one of these fonts, with the document to yourself.
  public func all(_ map: [FontFace: FontFace]) -> [Place] { let gate = NSLock(); var raw: [Raw] = []; scan(.faces(map), only: nil, live: { true }) { l in gate.lock(); raw += l; gate.unlock() }; return check(raw.sorted { $0.host < $1.host }, .faces(map)) { true } }
  func way(_ i: Int) -> (page: Int, way: [Int])? { search.page(i).map { ($0, search.path(i)) } }
  private struct Look { var hits = 0, linked = 0; mutating func add(_ o: Look) { hits += o.hits; linked += o.linked } }
  private func paints(_ r: inout Reader, _ c: [Int]) throws -> Look {
    var out = Look()
    for _ in 0..<(try r.varuint()) { var link = false, n = 0, k = 0, type = 0
      try scene.each(.Paint, &r) { f, r in switch f {
        case .color: if Self.same(try r.color(), c) { n += 1 }
        case .colorVar: link = try self.scene.aliased(&r)
        case .stops: for _ in 0..<(try r.varuint()) { let q = try r.color(); _ = try r.float(); if Self.same(q, c) { k += 1 } }
        case .type: type = try r.varuint()
        default: break } }
      n = type == 0 ? n : type < 5 ? k : 0     // pictures have no colour to speak of
      if n > 0 { if link { out.linked += n } else { out.hits += n } } }
    return out
  }
  static func bytes(_ c: [CGFloat]) -> [Int] { c.prefix(3).map { Int((min(max($0, 0), 1) * 255).rounded()) } }
  static func same(_ a: [CGFloat], _ b: [Int]) -> Bool { let q = bytes(a); return q[0] == b[0] && q[1] == b[1] && q[2] == b[2] }

  /// Everything that may match, page by page as they come. `found` runs on any thread.
  func scan(_ what: Swap, only page: Int?, live: @escaping () -> Bool, found: @escaping ([Raw]) -> Void) {
    var match: Matcher?, color: [Int] = [], font: ((FontFace) -> Bool)?
    switch what { case .text(let s, _, let c, let w): guard !s.isEmpty else { return }; match = Matcher(s, matchCase: c, wholeWord: w); case .color(let c, _, _): color = Self.bytes(c); case .font(let f, _, _): font = { $0.family == f }; case .faces(let m): font = { m[$0] != nil } }
    scan(match, color, font, only: page, live: live, found: found) }
  func scan(_ match: Matcher?, _ color: [Int], _ font: ((FontFace) -> Bool)?, only page: Int?, live: @escaping () -> Bool, found: @escaping ([Raw]) -> Void) {
    let step = 2048, parts = (count + step - 1) / step, gate = NSLock(); var lost = 0
    DispatchQueue.concurrentPerform(iterations: parts) { c in
      guard live() else { return }; var out: [Raw] = [], gone = 0
      for i in c * step..<min(count, (c + 1) * step) {
        let at = search.page(i), t = kind(i); if at == nil ? t != textType || match == nil : page != nil && at != page { continue }
        if match != nil || font != nil, t != textType, t != copyType { continue }
        var l: [Raw] = []; try? self.look(i, t, match, color, font, &l)
        if at == nil { if !l.isEmpty, self.inMain(i) { gone += l.count } } else { out += l } }
      gate.lock(); lost += gone; gate.unlock(); if !out.isEmpty, live() { found(out) } }
    away = lost
  }
  private func inMain(_ i: Int) -> Bool { var k: Int? = i, n = 0; while let q = k, n < 200 { if kind(q) == mainType { return true }; k = map[heads[q].parent]; n += 1 }; return false }

  private func look(_ i: Int, _ t: Int, _ m: Matcher?, _ color: [Int], _ font: ((FontFace) -> Bool)?, _ out: inout [Raw]) throws {
    if let font { return try fonts(i, t, font, &out) }
    var entries: [Raw] = []
    /// Words in one piece of text, or colours of its stretches.
    func words(_ r: inout Reader) throws -> Look { var n = Look()
      try scene.each(.TextData, &r) { f, r in
        if f == .characters, let m { if m.may(r.base + r.pos), !m.ranges(try r.string()).isEmpty { n.hits = 1 } }
        else if f == .styleOverrideTable, m == nil { for _ in 0..<(try r.varuint()) { n.add(try self.colours(&r, color).0) } } }
      return n }
    func given(_ r: inout Reader, _ path: [GUID]) throws {
      for _ in 0..<(try r.varuint()) { var def: GUID = 0, a: Look?, b: Look?
        try scene.each(.ComponentPropAssignment, &r) { f, r in switch f {
          case .defID: def = try r.guid()
          case .value: try self.scene.each(.ComponentPropValue, &r) { f, r in if f == .textValue { a = try words(&r) } }
          case .varValue: try self.scene.each(.VariableData, &r) { f, r in if f == .value { try self.scene.each(.VariableAnyValue, &r) { f, r in if f == .textDataValue { b = try words(&r) } } } }
          default: break } }
        if let n = b ?? a, n.hits + n.linked > 0 { entries.append(Raw(host: i, path: path, prop: def, linked: n.hits == 0)) } } }
    var own = Look(), fill = Look(), line = Look(), fillStyle: GUID?, lineStyle: GUID?
    try record(i) { f, r in switch f {
      case .textData: own.add(try words(&r))
      case .fillPaints where m == nil && t != copyType: fill = try paints(&r, color)
      case .strokePaints where m == nil && t != copyType: line = try paints(&r, color)
      case .styleIdForFill where m == nil: fillStyle = try scene.style(&r)
      case .styleIdForStrokeFill where m == nil: lineStyle = try scene.style(&r)
      case .componentPropAssignments where t == copyType: try given(&r, [])
      case .symbolData where t == copyType: try scene.each(.SymbolData, &r) { f, r in if f == .symbolOverrides { for _ in 0..<(try r.varuint()) {
        let start = r.pos; var path: [GUID] = [], n = Look()
        if m == nil { let (l, p) = try self.colours(&r, color); n = l; path = p }
        else { try self.scene.each(.NodeChange, &r) { f, r in if f == .textData { n.add(try words(&r)) } else if f == .guidPath { path = try self.path(&r) } } }
        if n.hits + n.linked > 0 { entries.append(Raw(host: i, path: path, linked: n.hits == 0)) }
        // Values of a copy inside this one.
        var q = Reader(r.base, count: r.count, pos: start), more = false; try self.scene.each(.NodeChange, &q) { f, _ in if f == .componentPropAssignments { more = true } }
        if more { if path.isEmpty { q.pos = start; try self.scene.each(.NodeChange, &q) { f, r in if f == .guidPath { path = try self.path(&r) } } }
          q.pos = start; try self.scene.each(.NodeChange, &q) { f, r in if f == .componentPropAssignments { try given(&r, path) } } } } } }
      default: break } }
    own.add(Self.bound(fill, linked: fillStyle.map { map[$0] != nil } ?? false)); own.add(Self.bound(line, linked: lineStyle.map { map[$0] != nil } ?? false))
    if own.hits + own.linked > 0 { out.append(Raw(host: i, path: [], linked: own.hits == 0)) }
    var seen = Set<[GUID]>(); for e in entries where seen.insert(e.path + (e.prop.map { [0, $0] } ?? [])).inserted { out.append(e) }
  }
  private static func bound(_ l: Look, linked: Bool) -> Look { linked ? Look(hits: 0, linked: l.hits + l.linked) : l }
  private func path(_ r: inout Reader) throws -> [GUID] { var p: [GUID] = []; try scene.each(.GUIDPath, &r) { f, r in if f == .guids { p = try r.list { try $0.guid() } } }; return p }
  /// Colours of one entry: its fills, its strokes, and stretches of its text.
  private func colours(_ r: inout Reader, _ c: [Int]) throws -> (Look, [GUID]) {
    var fill = Look(), line = Look(), rest = Look(), a: GUID?, b: GUID?, p: [GUID] = []
    try scene.each(.NodeChange, &r) { f, r in switch f {
      case .fillPaints: fill = try self.paints(&r, c); case .strokePaints: line = try self.paints(&r, c)
      case .styleIdForFill: a = try self.scene.style(&r); case .styleIdForStrokeFill: b = try self.scene.style(&r)
      case .guidPath: p = try self.path(&r)
      case .textData: try self.scene.each(.TextData, &r) { f, r in if f == .styleOverrideTable { for _ in 0..<(try r.varuint()) { rest.add(try self.colours(&r, c).0) } } }
      default: break } }
    rest.add(Self.bound(fill, linked: a.map { self.map[$0] != nil } ?? false)); rest.add(Self.bound(line, linked: b.map { self.map[$0] != nil } ?? false)); return (rest, p)
  }

  /// Texts with this family in any of their stretches. Copies with their own words are always worth a look: their lines were arranged in the component's font.
  private func fonts(_ i: Int, _ t: Int, _ wanted: (FontFace) -> Bool, _ out: inout [Raw]) throws {
    /// Which of the fonts are in the stretches of a text, and whether letters without a stretch of their own are left. Stretches no letter uses don't count.
    func words(_ r: inout Reader) throws -> (faces: [FontFace], plain: Bool) {
      var hit: [Int: FontFace] = [:], ids: [Int] = [], at = -1, n = 0
      try scene.each(.TextData, &r) { f, r in
        if f == .characters { at = r.pos } else if f == .characterStyleIDs { ids = try r.list { try $0.varuint() } }
        else if f == .styleOverrideTable { for _ in 0..<(try r.varuint()) { var id = -1, face: FontFace?
          try self.scene.each(.NodeChange, &r) { f, r in if f == .styleID { id = try r.varuint() } else if f == .fontName { face = FontFace(try r.string(), try r.string()); try r.skipString() } }
          if let face, wanted(face) { hit[id] = face } } } }
      let used = Set(ids); var plain = ids.isEmpty || used.contains(0)
      if !plain, at >= 0 { var q = Reader(r.base, count: r.count, pos: at); n = try q.string().unicodeScalars.count; plain = n > ids.count }
      return (Array(Set(hit.filter { used.contains($0.key) }.values)), plain) }
    if t == textType {
      var hit: [FontFace] = [], plain = true; try record(i) { f, r in if f == .textData { (hit, plain) = try words(&r) } }
      let own = face(of: heads[i].guid); if plain, wanted(own), !hit.contains(own) { hit.append(own) }
      if !hit.isEmpty { out.append(Raw(host: i, path: [], faces: hit)) }; return }
    var seen = Set<[GUID]>()
    func note(_ p: [GUID], _ d: GUID?, _ sure: [FontFace]) { if seen.insert(p + (d.map { [0, $0] } ?? [])).inserted { out.append(Raw(host: i, path: p, prop: d, sure: !sure.isEmpty, faces: sure)) } }
    func given(_ r: inout Reader, _ path: [GUID]) throws { for _ in 0..<(try r.varuint()) { var def: GUID = 0, text = false
      try scene.each(.ComponentPropAssignment, &r) { f, r in switch f {
        case .defID: def = try r.guid()
        case .value: try self.scene.each(.ComponentPropValue, &r) { f, r in if f == .textValue { text = true } }
        case .varValue: try self.scene.each(.VariableData, &r) { f, r in if f == .value { try self.scene.each(.VariableAnyValue, &r) { f, r in if f == .textDataValue { text = true } } } }
        default: break } }
      if text { note(path, def, []) } } }
    try record(i) { f, r in
      if f == .componentPropAssignments { try given(&r, []) }
      if f == .symbolData { try scene.each(.SymbolData, &r) { f, r in if f == .symbolOverrides { for _ in 0..<(try r.varuint()) {
        let start = r.pos; var path: [GUID] = [], sure: [FontFace] = [], text = false, more = false
        try self.scene.each(.NodeChange, &r) { f, r in switch f {
          case .guidPath: path = try self.path(&r); case .fontName: let a = FontFace(try r.string(), try r.string()); if wanted(a) { sure.append(a) }; try r.skipString()
          case .textData: text = true; sure += try words(&r).faces; case .componentPropAssignments: more = true; default: break } }
        if sure.isEmpty, text, let k = path.last, map[k] != nil, !wanted(face(of: k)) { text = false }
        if !sure.isEmpty || text { note(path, nil, sure) }
        if more { var q = Reader(r.base, count: r.count, pos: start); try self.scene.each(.NodeChange, &q) { f, r in if f == .componentPropAssignments { try given(&r, path) } } } } } } } }
  }

  /// How many texts use each font family, most used first. For choosing what to replace.
  public func families(only page: Int?) -> [(name: String, count: Int)] {
    let step = 2048, parts = (count + step - 1) / step, gate = NSLock(); var all: [String: Int] = [:]
    DispatchQueue.concurrentPerform(iterations: parts) { c in var n: [String: Int] = [:]
      for i in c * step..<min(count, (c + 1) * step) where kind(i) == textType { guard let at = search.page(i), page == nil || at == page else { continue }; let f = family(of: heads[i].guid); if !f.isEmpty { n[f, default: 0] += 1 } }
      gate.lock(); all.merge(n, uniquingKeysWith: +); gate.unlock() }
    return all.map { (name: $0.key, count: $0.value) }.sorted { ($1.count, $0.name) < ($0.count, $1.name) }
  }

  // MARK: Looking at each place
  /// One copy on a page, with its layers by key, so that many places in it are found quickly.
  private struct Copy { let host: Int, node: Node; var names: [ObjectIdentifier: [GUID: Node]] = [:] }

  /// Checks what `scan` found and says what can't be changed. Call with the document to yourself; `pause` is asked now and then.
  func check(_ l: [Raw], _ what: Swap, pause: () -> Bool) -> [Place] {
    var out: [Place] = [], copy: Copy?, n = 0, seen = Set<[Int]>()
    for r in l { n += 1; if n % 8 == 0, !pause() { return out }
      guard !scene.isGone(r.host), let page = search.page(r.host) else { continue }
      var p = Place(host: r.host, page: page, path: r.path, prop: r.prop); let up = search.path(r.host)
      if case .color(let c, let to, let all) = what {
        guard let node = r.path.isEmpty && r.prop == nil ? r.host : (find(r, &copy).first.map { p.trail = up + $0.below; return $0.index }) else { continue }
        if p.trail.isEmpty { p.trail = up }; p.name = scene.title(node); p.isText = scene.kind(node) == "TEXT"; let from = Self.bytes(c)
        p.hits = (try? scene.recolor(r.host, [p], from, to, all).1) ?? 0; if p.hits == 0, !all { p.hits = (try? scene.recolor(r.host, [p], from, to, true).1) ?? 0; p.linked = true }
        if p.hits > 0 { out.append(p) }; continue }
      let nodes: [Node?] = r.path.isEmpty && r.prop == nil ? [nil] : find(r, &copy).map { $0 }
      // A text that a property fills has its words there, not in the change to the text itself.
      if r.prop == nil, let t = nodes.first ?? nil, let d = scene.linked(t, "TEXT_DATA"), let near = t.nearest, let a = try? scene.assigned(near, d), (try? scene.words(a)) ?? nil != nil { continue }
      guard let node = nodes.first, let m = try? node.map({ try scene.textModel(scene.worded($0, drawn: false)) }) ?? scene.textModel(r.host) else { continue }
      p.trail = up + (node?.below ?? []); p.text = m.text; p.name = scene.title(node?.index ?? r.host); p.isText = true
      switch what {
      case .text(let s, _, let c, let w):
        p.hits = Matcher(s, matchCase: c, wholeWord: w).ranges(m.text).count; guard p.hits > 0 else { continue }
        p.reason = scene.stuck(node, m, m.missingFonts)
      case .font(let from, _, let all):
        guard m.used.contains(where: { $0.family == from }) else { continue }
        if node != nil, !r.sure { p.follows = true; out.append(p); continue }
        p.linked = !all && Set(m.ids.isEmpty ? [0] : m.ids).contains { id in m.style(id).family == from && (id != 0 && m.raw[id].map { ((try? scene.parts("NodeChange", $0)) ?? []).contains { ["fontName", "styleIdForText"].contains($0.name) } } == true ? m.raw[id].map { ((try? scene.parts("NodeChange", $0)) ?? []).contains { $0.name == "styleIdForText" } } == true : m.sharesStyle) }
        p.reason = scene.stuck(node, m, m.used.filter { $0.family != from && $0.missing }.map(\.fontName))
      case .faces(let map):
        p.faces = Array(Set(m.used.map(\.face).filter { map[$0] != nil })); guard !p.faces.isEmpty else { continue }
        if node != nil, !r.sure { p.follows = true; out.append(p); continue }
        p.reason = scene.stuck(node, m, m.used.filter { map[$0.face] == nil && $0.missing }.map(\.fontName))
      case .color: break }
      if seen.insert(p.trail).inserted { out.append(p) }
    }
    return out
  }
  private func find(_ r: Raw, _ c: inout Copy?) -> [Node] {
    if c?.host != r.host { guard let n = try? scene.layer(r.host) else { c = nil; return [] }; c = Copy(host: r.host, node: n) }
    return scene.spots(in: c!.node, r.path, r.prop, &c!.names)
  }
  /// Everything together, in order of pages. `found` gets more places as they are known. Runs on the calling thread, which must not be the main one.
  public func find(_ what: Swap, only page: Int?, in g: Engine, live: @escaping () -> Bool, found: @escaping ([Place]) -> Void) {
    let gate = NSLock(); var raw: [Raw] = []
    scan(what, only: page, live: live) { l in gate.lock(); raw += l; gate.unlock() }
    guard live() else { return }
    raw.sort { ($0.host) < ($1.host) }; var i = 0, size = 60
    while i < raw.count, live() { let part = Array(raw[i..<min(raw.count, i + size)]); i += size; size = min(size * 2, 2000)
      let l = g.shared { pause in defer { scene.lighten() }; return live() ? Memo.during(scene) { check(part, what) { pause() && live() } } : [] }; if live(), !l.isEmpty { found(l) } }
  }
}

extension Node {
  /// Record numbers from just inside the copy on the page down to this layer.
  var below: [Int] { var o: [Int] = [], k: Node? = self; while let q = k, q.insideInstance { o.append(q.index); k = q.parent }; return o.reversed() }
}

extension Scene {
  /// Whether a value follows a variable. Reads only the message, so it can run beside editing.
  func aliased(_ r: inout Reader) throws -> Bool {
    var hit = false; try each(.VariableData, &r) { n, r in if n == .value { try self.each(.VariableAnyValue, &r) { n, _ in if n == .alias { hit = true } } } }; return hit }

  /// The layers a change in a copy is about. More than one when a property fills several texts.
  func spots(in host: Node, _ path: [GUID], _ prop: GUID?, _ known: inout [ObjectIdentifier: [GUID: Node]]) -> [Node] {
    func names(_ c: Node) -> [GUID: Node] {
      if let k = known[ObjectIdentifier(c)] { return k }; var out: [GUID: Node] = [:], todo = c.children
      while let n = todo.popLast() { if let k = try? key(n), out[k] == nil { out[k] = n }; if n.p.type != "INSTANCE" { todo += n.children } }
      known[ObjectIdentifier(c)] = out; return out }
    var at = host; let s = component(of: host)
    if !path.isEmpty, !(path.count == 1 && s.map { path[0] == guid(of: $0) || path[0] == (try? key($0)) } == true) {
      for (k, g) in path.enumerated() { guard let n = names(at)[g], k == path.count - 1 || n.p.type == "INSTANCE" else { return [] }; at = n } }
    guard let prop else { return [at] }; guard at.p.type == "INSTANCE" else { return [] }
    return names(at).values.filter { $0.p.type == "TEXT" && linked($0, "TEXT_DATA") == prop }.sorted { $0.index < $1.index }
  }
  /// The words a text property starts with, on the component or on its set. Left alone when they were not the ones that changed.
  func setDefault(_ def: GUID, of text: Int, from was: String, to new: Data) throws {
    guard let f = doc.schema.index["NodeChange"].flatMap({ doc.schema.defs[$0].fields.first { $0.name == "componentPropDefs" } }), doc.schema.defs.indices.contains(f.type) else { return }
    let type = doc.schema.defs[f.type].name; var want = def, at = map(parent: text), n = 0
    while let i = at, !isPage(i), n < 200 { n += 1; at = map(parent: i)
      guard let list = try own(i)["componentPropDefs"] else { continue }; var all = try items(type, list), hit = false
      for k in all.indices { let d = try fields(type, all[k]); guard let g = d["id"], try read(g, { try $0.guid() }) == want else { continue }
        var ch: [String: Data?] = [:]; func same(_ t: Data) throws -> Bool { try fields("TextData", t)["characters"].map { try read($0) { try $0.string() } } == was }
        var some = false
        if let v = d["initialValue"], let t = try fields("ComponentPropValue", v)["textValue"] { some = true; if try same(t) { ch["initialValue"] = try rewrite("ComponentPropValue", v, ["textValue": new]) } }
        if let v = d["varValue"], let a = try fields("VariableData", v)["value"], let t = try fields("VariableAnyValue", a)["textDataValue"] { some = true; if try same(t) { ch["varValue"] = try rewrite("VariableData", v, ["value": try rewrite("VariableAnyValue", a, ["textDataValue": new])]) } }
        if !ch.isEmpty { all[k] = try rewrite(type, all[k], ch); hit = true }
        if some { if hit { if let s = making ?? recorder { note(i, s) }; try patch(i, ["componentPropDefs": encoded(list: all)]) }; return }
        if let u = d["parentPropDefId"] { want = try read(u) { try $0.guid() } } }
    }
  }
  private func map(parent i: Int) -> Int? { byGUID[heads[i].parent] }
  /// Why a text can't be written again, in words for people.
  func stuck(_ n: Node?, _ m: TextModel, _ missing: [String]) -> String? {
    if m.hasLists { return "Text with bullets or numbers can't be edited yet" }; if m.trims { return "Text with trimmed line spacing can't be edited yet" }
    if let n, let why = closed(n) { return why }
    return missing.isEmpty ? nil : missing.count == 1 ? "The font \(missing[0]) isn't on this Mac" : "The fonts \(missing.joined(separator: ", ")) aren't on this Mac"
  }

  // MARK: Replacing
  /// Replaces in all these places as one step. A place that can't be changed stays exactly as it was and is reported. `progress` returning false takes everything back.
  /// Works on layers of its own, not on those in the window, so the step is loose from the start.
  public func swap(_ places: [Place], _ what: Swap, progress: @escaping (Int) -> Bool = { _ in true }) throws -> (step: Step, result: SwapResult) {
    var out = SwapResult(), n = 0; struct Stopped: Error {}
    func lost(_ p: Place, _ why: String) { var q = p; q.reason = why; out.refused.append(q) }
    func tick() throws { n += 1; if !progress(n) { throw Stopped() } }
    // Layers don't hold what is around them. Copies are brought up to date after the last text is written, and need their pages until then.
    var pages: [Int: Node] = [:]; defer { withExtendedLifetime(pages) {} }
    let step: Step
    do { step = try Memo.during(self) { Memo.of(self)?.pulse = { if !progress(n) { throw Stopped() } }; return try recorded { let mine = recorder!; mine.aside = true; if case .color = what { mine.arranged = true }
      if case .color(let from, let to, let all) = what {
        var by: [Int: [Place]] = [:], order: [Int] = []; for p in places where !p.linked || all { if by[p.host] == nil { order.append(p.host) }; by[p.host, default: []].append(p) }
        for i in order { let l = by[i]!; let (ch, k) = try recolor(i, l, SwapFinder.bytes(from), to, all); if k > 0 { try patch(i, ch); out.layers += l.count; out.hits += k; out.done += l.map(\.id) }; try tick() }
        return }
      // Mains before copies, so that a copy is arranged with the component as it will be.
      var changed = Set<Int>(), known: [ObjectIdentifier: [GUID: Node]] = [:]
      let real = places.filter { !$0.follows && ($0.reason == nil) }
      out.refused = places.filter { $0.reason != nil && !$0.linked }
      func open(_ l: [Place]) throws { for (p, l) in Dictionary(grouping: l, by: \.page) { let page = try emptyPage(p).0; let want = Set(l.compactMap(\.trail.first)); page.children = try want.sorted().map { try layer($0) }; pages[p] = page } }
      try open(real + places.filter(\.follows))
      func host(_ p: Place) -> Node? { var n = pages[p.page]; let way = climb(p.host)?.chain.reversed().dropFirst() ?? []; for i in way { n = n?.children.first { $0.index == i } }; return n }
      let all: Bool; if case .font(_, _, let l) = what { all = l } else { all = true }
      let work = Swapping(self, what, recorder!), plan = (real.filter { !$0.inCopy } + real.filter(\.inCopy)).filter { all || !$0.linked }
      func failed(_ p: Place, _ e: Error) throws {
        if let e = e as? Refusal { lost(p, e.message) } else if let e = e as? FigError { if case .badSchema(let w) = e, w.hasPrefix("font") { lost(p, "A font isn't on this Mac") } else { lost(p, "This text can't be arranged here") } } else { throw e } }
      func done(_ p: Place, _ t: Int, _ k: Int) { changed.insert(t); out.layers += 1; out.hits += k; out.done.append(p.id) }
      /// One place by itself, for the ones that have to do with others.
      func alone(_ p: Place) throws {
        guard !isGone(p.host), let h = host(p) else { lost(p, "It isn't in the design any more"); return }
        let l = p.inCopy ? spots(in: h, p.path, p.prop, &known) : [h]; guard let t = l.first else { lost(p, "No layer in this instance shows this text"); return }
        do {
          var m = try textModel(t); let was = m, k = try swapped(&m, what); guard k > 0, !m.same(as: was) else { lost(p, "It has changed since it was found"); return }
          if let why = stuck(t, m, m.missingFonts) { throw Refusal(message: why) }
          _ = try changeText(t) { s in try s.write(t, m); for o in l.dropFirst() { if try !s.relay(o) { throw Refusal(message: "Another text with the same words can't be changed") } }; if l.count > 1, let h = t.outer { try s.renew(h) } }
          done(p, t.index, k)
        } catch { try failed(p, error) }
      }
      // A page is let go of after the last place on it, so that a change to the whole file doesn't hold all of its layers at once.
      var from = 0, last: [Int: Int] = [:]; for (i, p) in plan.enumerated() { last[p.page] = i }; let later = Set(places.filter(\.follows).map(\.page))
      // Copies that arrange a changed text themselves do so now, while their page is still there. By then all texts of components are done.
      let mains = plan.firstIndex(where: \.inCopy) ?? plan.count; var trail: Following??
      func letGo(_ gone: [Int]) throws {
        // Up to this many records, components that got another size are looked at in the end, with their layers.
        guard !gone.isEmpty, mine.records.count > 5000, made > Self.plenty, !Self.followsAlways else { return }
        if !mine.arranged { guard from >= mains else { return }; if trail == nil { trail = .some(try following(mine)) }; if let q = trail! { for p in gone { if let n = pages[p] { try rearrange(copies(of: q.mains, on: n), q, mine) } } } }
        let l = gone.compactMap { pages.removeValue(forKey: $0) }; known = [:]; Leftovers.drop((mine.shed(), l)) }
      while from < plan.count { lighten(); try letGo(pages.keys.filter { last[$0, default: -1] < from && !later.contains($0) }); let part = Array(plan[from..<min(plan.count, from + Swapping.step)]); from += part.count
        // Looking at the layers needs the document, working out the new lines doesn't: that is shared among the cores.
        Memo.of(self)?.fill(part.filter(\.inCopy).map(\.host))
        let jobs = try part.enumerated().map { i, p -> Swapping.Job? in if i % 16 == 0 { try Memo.of(self)?.pulse?() }
          guard !isGone(p.host), let h = host(p) else { return nil }; let l = p.inCopy ? spots(in: h, p.path, p.prop, &known) : [h]; return l.count == 1 ? (try? work.job(l[0])) : nil }
        let ready = work.prepare(jobs)
        /// Writes what is waiting for the copy at hand, and builds it again.
        func flush() throws { for (p, k) in try work.flush() { out.layers -= 1; out.hits -= k; out.done.removeAll { $0 == p.id }; try alone(p) } }
        for (i, p) in part.enumerated() { if p.host != work.host { try flush() }
          try tick(); guard let j = jobs[i], let r = ready[i], work.holds(j) else { try flush(); try alone(p); work.touched(p.host); continue }
          do { switch r {
            case .failure(let e): throw e
            case .success(let r):
              guard let r else { lost(p, "It has changed since it was found"); continue }
              if let why = r.why { throw Refusal(message: why) }
              if p.inCopy { if work.alone(j, r) { try flush()
                // Its lines are known already, unless something else in the copy was written just now.
                if work.holds(j) { let t = j.node; _ = try changeText(t) { s in try s.write(t, r.m, j.f, r.work!) }; done(p, t.index, r.hits) } else { try alone(p) }; work.touched(p.host); continue }; try work.add(p, j, r) } else { let t = j.node; _ = try changeText(t) { s in try s.write(t, r.m, [:], r.work!) } }
              done(p, j.node.index, r.hits) }
          } catch { try failed(p, error) } }
        try flush() }
      // Texts that only follow: all of one copy are worked out first and written once.
      let groups = Dictionary(grouping: places.filter(\.follows), by: \.host).sorted { $0.key < $1.key }; from = 0; last = [:]; for (i, g) in groups.enumerated() { for p in g.value { last[p.page] = i } }
      // Read again, so that they are arranged with the components as they are now.
      let were = mine.records.count > 5000 ? [:] : pages; if !groups.isEmpty, !Self.followsAlways { if were.isEmpty { Leftovers.drop(mine.shed()) }; try open(places.filter(\.follows)); known = [:] }; defer { withExtendedLifetime(were) {} }
      while from < groups.count { lighten(); try letGo(pages.keys.filter { last[$0, default: -1] < from }); var part: [(host: Int, jobs: Range<Int>)] = [], jobs: [Swapping.Job?] = [], nodes: [Node] = [], ahead = 0
        var end = from; while end < groups.count, ahead < Swapping.step { ahead += groups[end].value.count; end += 1 }; Memo.of(self)?.fill(groups[from..<end].map(\.key))
        while from < groups.count, jobs.count < Swapping.step { let g = groups[from], first = jobs.count; from += 1
          for p in g.value { guard !isGone(p.host), let h = host(p) else { continue }
            for t in spots(in: h, p.path, p.prop, &known) where changed.contains(t.index) { try Memo.of(self)?.pulse?(); jobs.append(try? work.job(t)); nodes.append(t) } }
          part.append((g.key, first..<jobs.count)) }
        let ready = work.arrange(jobs)
        for g in part { var write: [Int: [([GUID], [String: Data?])]] = [:]
          for i in g.jobs { let t = nodes[i]; try tick()
            if let j = jobs[i], work.holds(j), let r = ready[i] { if let d = r.draft { write[j.spot!.host.index, default: []].append((j.spot!.path, moved(t, r.old, r.size, r.m, finished(d)))); continue } }
            else if (try? relay(t, into: { write[$0, default: []].append(($1, $2)) })) == true { continue }
            // Where that can't be done here, the old lines go, so that they are arranged again wherever the file is opened.
            if let at = try? spot(t) { write[at.host.index, default: []].append((at.path, ["derivedTextData": nil as Data?, "size": nil as Data?])); out.loose += 1 } }
          for (i, all) in write { try relist(i) { _, b in for (path, ch) in all { try set(&b, path, ch) } }; work.touched(i) } } }
      mine.tops = pages.sorted { $0.key < $1.key }.map(\.value)
    } } } catch is Stopped { throw CancellationError() }
    out.kept = step.kept.count; loosen(step); return (step, out)
  }
  /// Makes the change in a text. Returns how many matches there were.
  func swapped(_ m: inout TextModel, _ what: Swap) throws -> Int {
    switch what {
    case .text(let s, let to, let c, let w):
      let l = Matcher(s, matchCase: c, wholeWord: w).scalars(m.text); for r in l.reversed() { m.replace(r, with: to, style: m.ids[r.lowerBound]) }; return l.count
    case .font(let from, let to, _):
      guard m.used.contains(where: { $0.family == from }) else { return 0 }
      let was = m; try restyle(&m, nil, .font(to, nil))
      // Stretches in other fonts, and the layer's own font if it is another, go back to what they were.
      for (id, x) in was.styles where x.family != from { m.styles[id] = x; m.raw[id] = was.raw[id] }
      if was.base.family != from { (m.base, m.layer, m.sharesStyle, m.shared, m.unlinked) = (was.base, was.layer, was.sharesStyle, was.shared, was.unlinked) }
      return 1
    case .faces(let map):
      let was = m; var hit = Set(was.used.map(\.face).filter { map[$0] != nil }); guard !hit.isEmpty else { return 0 }
      // The layer's own font goes along when no letter shows it, so that nothing asks for it again.
      if map[was.base.face] != nil { hit.insert(was.base.face) }
      for a in hit { let b = map[a]!; var t = was; try restyle(&t, nil, .font(b.family, b.style))
        for (id, x) in was.styles where x.face == a { m.styles[id] = t.styles[id]; m.raw[id] = t.raw[id] }
        if was.base.face == a { (m.base, m.layer, m.sharesStyle, m.shared, m.unlinked) = (t.base, t.layer, t.sharesStyle, t.shared, t.unlinked) } }
      return 1
    case .color: return 0 }
  }

  /// New colours in one record. Only the paints that match are written again; nothing has to be drawn or arranged for it.
  func recolor(_ i: Int, _ l: [Place], _ from: [Int], _ to: [CGFloat], _ all: Bool) throws -> ([String: Data?], Int) {
    guard !isGone(i) else { return ([:], 0) }
    let f = try own(i), copy = kind(i) == "INSTANCE"; var ch: [String: Data?] = [:], n = 0
    if !copy { (ch, n) = try recolored(f, from, to, all, inside: false); return (ch, n) }
    let want = Set(l.filter { $0.prop == nil }.map(\.path)), props = Dictionary(grouping: l.filter { $0.prop != nil }, by: \.path).mapValues { Set($0.compactMap(\.prop)) }
    if let p = props[[]], let d = f["componentPropAssignments"] { let (new, k) = try assigned(d, p, from, to, all); if k > 0 { ch["componentPropAssignments"] = new; n += k } }
    var list = try overrides(f), hit = false; let selves = try f["symbolData"].flatMap { try fields("SymbolData", $0)["symbolID"] }.map { try read($0) { try $0.guid() } }.flatMap { byGUID[$0] }.map(selves) ?? [[]]
    for k in list.indices { let e = try fields("NodeChange", list[k].data); var c: [String: Data?] = [:], m = 0
      if want.contains(list[k].path) { (c, m) = try recolored(e, from, to, all, inside: true)
        // What a copy says about itself is written down twice.
        if m > 0, selves.contains(list[k].path) { for x in ["fillPaints", "strokePaints"] { if let v = c[x] { ch[x] = v }; if x == "fillPaints", c["styleIdForFill"] != nil { ch["styleIdForFill"] = .some(nil) }; if x == "strokePaints", c["styleIdForStrokeFill"] != nil { ch["styleIdForStrokeFill"] = .some(nil) } } } }
      if let p = props[list[k].path], let d = e["componentPropAssignments"] { let (new, q) = try assigned(d, p, from, to, all); if q > 0 { c["componentPropAssignments"] = new; m += q } }
      if m > 0 { list[k].data = try rewrite("NodeChange", list[k].data, c); hit = true; n += m } }
    if hit { ch["symbolData"] = try with(f["symbolData"], list) }
    return (ch, n)
  }
  func recolored(_ f: [String: Data], _ from: [Int], _ to: [CGFloat], _ all: Bool, inside: Bool) throws -> ([String: Data?], Int) {
    var ch: [String: Data?] = [:], n = 0
    for (k, st) in [("fillPaints", "styleIdForFill"), ("strokePaints", "styleIdForStrokeFill")] {
      guard var d = f[k] else { continue }
      let shared = try f[st].flatMap { try read($0) { try self.style(&$0) } }.flatMap { byGUID[$0] }; if let shared { guard all else { continue }; d = try own(shared)["fillPaints"] ?? d }
      var l = try items("Paint", d), hit = 0; for i in l.indices { let (new, c) = try repainted(l[i], from, to, all); if c > 0 { l[i] = new; hit += c } }
      guard hit > 0 else { continue }; n += hit; ch[k] = encoded(list: l)
      if shared != nil { ch[st] = .some(inside ? try rewrite("StyleId", Data([0]), ["guid": encoded(guid: Self.noStyle)]) : nil) } }
    if let t = f["textData"] { let (new, k) = try stretches(t, from, to, all); if k > 0 { ch["textData"] = new; n += k } }
    return (ch, n)
  }
  /// Stretches of text with a colour of their own.
  func stretches(_ d: Data, _ from: [Int], _ to: [CGFloat], _ all: Bool) throws -> (Data, Int) {
    var l = try items("NodeChange", fields("TextData", d)["styleOverrideTable"]), n = 0
    for i in l.indices { let (c, k) = try recolored(fields("NodeChange", l[i]), from, to, all, inside: true); if k > 0 { l[i] = try rewrite("NodeChange", l[i], c); n += k } }
    return n > 0 ? (try rewrite("TextData", d, ["styleOverrideTable": encoded(list: l)]), n) : (d, 0)
  }
  private func assigned(_ d: Data, _ props: Set<GUID>, _ from: [Int], _ to: [CGFloat], _ all: Bool) throws -> (Data, Int) {
    var l = try items("ComponentPropAssignment", d), n = 0
    for i in l.indices { let f = try fields("ComponentPropAssignment", l[i]); guard let g = try f["defID"].map({ try read($0) { try $0.guid() } }), props.contains(g) else { continue }
      var ch: [String: Data?] = [:], most = 0
      if let v = f["value"], let t = try fields("ComponentPropValue", v)["textValue"] { let (new, k) = try stretches(t, from, to, all); if k > 0 { ch["value"] = try rewrite("ComponentPropValue", v, ["textValue": new]); most = k } }
      if let v = f["varValue"], let a = try fields("VariableData", v)["value"], let t = try fields("VariableAnyValue", a)["textDataValue"] { let (new, k) = try stretches(t, from, to, all); if k > 0 { ch["varValue"] = try rewrite("VariableData", v, ["value": try rewrite("VariableAnyValue", a, ["textDataValue": new])]); most = max(most, k) } }
      if most > 0 { l[i] = try rewrite("ComponentPropAssignment", l[i], ch); n += most } }
    return (encoded(list: l), n)
  }
  private func repainted(_ d: Data, _ from: [Int], _ to: [CGFloat], _ all: Bool) throws -> (Data, Int) {
    let p = try read(d) { try self.paint(&$0) }, raw = try fields("Paint", d)["color"].map { try read($0) { try $0.color() } } ?? [0, 0, 0, 1]
    if p.type == 0 {
      guard all || p.colorVar == nil, SwapFinder.same(p.color, from) || SwapFinder.same(raw, from) else { return (d, 0) }
      return (try rewrite("Paint", d, ["color": encoded(to[0], to[1], to[2], raw[3]), "colorVar": nil as Data?, "authoredColor": nil as Data?].filter { (try? fieldID("Paint", $0.key)) != nil }), 1) }
    guard !p.stops.isEmpty else { return (d, 0) }
    let follow = all ? [] : try items("ColorStopVar", fields("Paint", d)["stopsVar"]).filter { try fields("ColorStopVar", $0)["colorVar"].map { try read($0) { try self.aliased(&$0) } } ?? false }.compactMap { try fields("ColorStopVar", $0)["color"].map { try read($0) { try $0.color() } } }
    var n = 0; let stops = p.stops.map { s -> ([CGFloat], CGFloat) in guard SwapFinder.same(s.0, from), !follow.contains(s.0) else { return s }; n += 1; return ([to[0], to[1], to[2], s.0[3]], s.1) }
    return n > 0 ? (try rewrite("Paint", d, try gradient(d, p, .stops(0, stops)).filter { (try? fieldID("Paint", $0.key)) != nil }), n) : (d, 0)
  }
}
