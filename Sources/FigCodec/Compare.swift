import Foundation
import CoreGraphics

/// One layer that differs between two versions of a design.
public struct Differing: Sendable {
  public enum Kind: UInt8, Sendable { case added, removed, changed }
  /// In which ways a layer changed. Only its own fields count, not those of the layers around or inside it.
  public struct What: OptionSet, Sendable, Hashable {
    public let rawValue: UInt32; public init(rawValue: UInt32) { self.rawValue = rawValue }
    private init(_ bit: UInt32) { rawValue = 1 << bit }
    public static let moved = What(0), turned = What(1), size = What(2), text = What(3), fill = What(4), stroke = What(5), effects = What(6), state = What(7), corners = What(8), opacity = What(9)
    public static let shown = What(10), layout = What(11), shape = What(12), name = What(13), parent = What(14), order = What(15), links = What(16), value = What(17), other = What(18)
    private static let all: [(What, String)] = [(moved, "moved"), (parent, "in another frame"), (turned, "turned"), (size, "resized"), (text, "text"), (fill, "fill"), (stroke, "stroke"), (effects, "effects"), (state, "component state"), (corners, "corners"), (opacity, "opacity"),
      (shown, "visibility"), (layout, "layout"), (shape, "shape"), (value, "value"), (name, "renamed"), (order, "order"), (links, "prototype links"), (other, "other settings")]
    /// "Moved, text, fill"
    public var words: String { let s = Self.all.filter { contains($0.0) }.map(\.1).joined(separator: ", "); return s.prefix(1).uppercased() + s.dropFirst() }
  }
  public let kind: Kind
  /// Its number in the open design and in the other version, -1 where it does not exist.
  public let new: Int, old: Int
  public let what: What
  /// Its page in each version, counted as people see them. -1 for things that are on no page, such as colour variables and styles.
  public let page: Int, oldPage: Int
  /// The screen it is in, by its number in the version `side` tells. -1 when it is a screen itself.
  public internal(set) var screen = -1
  /// For added and removed layers: how many more came or went with it.
  public internal(set) var inside = 0
  /// Removed layers can only be looked up in the other version.
  public var onlyOld: Bool { kind == .removed }
}

/// Finds what differs between two versions of one design. Layers keep their ids from one export to the next, and one that nobody touched usually
/// has exactly the same bytes, so only the others are taken apart. Neither version is changed, and no layer is built.
public final class Versions: @unchecked Sendable {
  private let new: Side, old: Side, rules: Rules
  public private(set) var layers = 0
  /// Layers in both versions. Two files that share almost nothing are not versions of the same design.
  public private(set) var shared = 0
  public var related: Bool { shared * 20 >= min(new.count, old.count) }
  private let lock = NSLock()

  /// `new` is the open design, with the changes made to it so far. Call with that document to yourself; everything after that needs no lock.
  public init(new n: Scene, old o: Scene) {
    rules = Rules(n.doc.schema, o.doc.schema); new = Side(n, rules, 0); old = Side(o, rules, 1)
  }

  /// Calls `found` first with what differs on page `first`, then with everything. False when `live` said to stop.
  public func find(first: Int? = nil, live: @escaping () -> Bool = { true }, found: ([Differing], _ done: Bool) -> Void) -> Bool {
    DispatchQueue.concurrentPerform(iterations: 2) { k in (k == 0 ? new : old).findPages() }
    guard live() else { return false }
    let start = first.flatMap { new.pages.indices.contains($0) ? $0 : nil }
    shared = 0; layers = new.count
    if let start {
      let was = oldPage(for: start)
      found(sorted(run({ $0 == start }, { $0 == (was ?? -9) }, live)), false); guard live() else { return false }
      let rest = run({ $0 != start }, { $0 != (was ?? -9) }, live); guard live() else { return false }
      found(sorted(rest), true)
    } else { let all = run({ _ in true }, { _ in true }, live); guard live() else { return false }; found(sorted(all), true) }
    return live()
  }
  /// The same page in the other version, as people count them there.
  public func oldPage(for p: Int) -> Int? { guard new.pages.indices.contains(p), let i = old.find(new.guid(new.pages[p])) else { return nil }; return old.pages.firstIndex(of: i) }
  public var pageCount: Int { new.pages.count }
  public func pageTitle(_ p: Int, old o: Bool = false) -> String { let s = o ? old : new; return s.pages.indices.contains(p) ? s.name(s.pages[p]) : "" }

  // Showing a difference
  private func side(_ d: Differing) -> (Side, Int) { d.onlyOld ? (old, d.old) : (new, d.new) }
  public func title(_ d: Differing) -> String { let (s, i) = side(d); return s.name(i) }
  /// The name it had in the other version.
  public func oldTitle(_ d: Differing) -> String? { d.old < 0 ? nil : old.name(d.old) }
  public func type(_ d: Differing) -> String { let (s, i) = side(d); return s.type(i) }
  public func screen(_ d: Differing) -> String? { d.screen < 0 ? nil : side(d).0.name(d.screen) }
  /// Its place on the page in one of the versions, and whether it can be seen there. nil when it isn't there.
  public func frame(_ d: Differing, old o: Bool) -> (rect: CGRect, shown: Bool)? {
    let s = o ? old : new, i = o ? d.old : d.new, p = o ? d.oldPage : d.page; guard i >= 0, p >= 0, i != s.pages[p] else { return nil }
    return s.frame(i) }

  // MARK: Going through both
  private struct Found { var list: [Differing] = [], inside: [Int: Int] = [:], shared = 0 }

  private func run(_ onNew: @escaping (Int) -> Bool, _ onOld: @escaping (Int) -> Bool, _ live: @escaping () -> Bool) -> [Differing] {
    let step = 4096, a = (new.count + step - 1) / step, b = (old.count + step - 1) / step
    var list: [Differing] = [], more: [Int: Int] = [:], gone: [Int: Int] = [:]
    new.reading { nb in old.reading { ob in
      DispatchQueue.concurrentPerform(iterations: a + b) { c in
        guard live() else { return }
        let f = autoreleasepool { c < a ? self.forward((c * step)..<min(self.new.count, (c + 1) * step), onNew, nb, ob) : self.backward(((c - a) * step)..<min(self.old.count, (c - a + 1) * step), onOld) }
        self.lock.lock(); defer { self.lock.unlock() }
        list += f.list; self.shared += f.shared; if c < a { more.merge(f.inside) { $0 + $1 } } else { gone.merge(f.inside) { $0 + $1 } }
      } } }
    for k in list.indices { switch list[k].kind { case .added: list[k].inside = more[list[k].new] ?? 0; case .removed: list[k].inside = gone[list[k].old] ?? 0; case .changed: break } }
    return list
  }
  /// Whether a layer that is on page `p` here counts as being in the other version too. Moving to where nobody can see it is the same as leaving.
  @inline(__always) private static func stays(_ p: Int16, _ q: Int16?) -> Bool { guard let q, q > Side.nowhere else { return false }; return p < 0 || q >= 0 }

  /// Added and changed layers.
  private func forward(_ r: Range<Int>, _ wanted: (Int) -> Bool, _ nb: Plan.Ptr, _ ob: Plan.Ptr) -> Found {
    var out = Found(), pa: [Part] = [], pb: [Part] = []; pa.reserveCapacity(64); pb.reserveCapacity(64)
    let n = new, o = old, map = o.map, at = o.pageOf, mine = n.pageOf, guids = n.columns.guid, plain = n.edits.isEmpty, vectors = rules.vectors
    func twin(_ i: Int) -> Int? { let g = i < guids.count ? guids[i] : n.guid(i); return map[g].flatMap { Self.stays(mine[i], at[$0]) ? $0 : nil } }
    for i in r where mine[i] > Side.nowhere && wanted(Int(mine[i])) {
      guard let j = twin(i) else {
        if let top = n.climb(i, while: { twin($0) == nil }) { out.inside[top, default: 0] += 1 }
        else { out.list.append(Differing(kind: .added, new: i, old: -1, what: [], page: Int(mine[i]), oldPage: -1, screen: n.screen(i))) }
        continue }
      if mine[i] < 0, at[j] >= 0 { continue }     // out of sight now, so it is among the removed ones
      out.shared += 1
      let x = n.span(i), y = o.span(j), edited = !plain && n.edits[i] != nil, type = i < guids.count ? n.columns.type[i] : -1
      // Most layers end here. The points of a drawn shape are kept apart from its record, so they are looked at as well.
      if !edited, x.count == y.count, memcmp(nb + x.lowerBound, ob + y.lowerBound, x.count) == 0, !vectors.contains(type) || sameNetwork(nb + x.lowerBound, ob + y.lowerBound, x.count) { continue }
      let what: Differing.What
      if edited, let d = n.edits[i] { what = d.withUnsafeBytes { raw in raw.bindMemory(to: UInt8.self).baseAddress.map { compare($0, raw.count, ob + y.lowerBound, y.count, &pa, &pb) } ?? [] } }
      else { what = compare(nb + x.lowerBound, x.count, ob + y.lowerBound, y.count, &pa, &pb) }
      if !what.isEmpty { out.list.append(Differing(kind: .changed, new: i, old: j, what: what, page: Int(mine[i]), oldPage: Int(at[j]), screen: n.screen(i))) }
    }
    return out
  }
  /// Removed layers.
  private func backward(_ r: Range<Int>, _ wanted: (Int) -> Bool) -> Found {
    var out = Found(); let n = new, o = old, map = n.map, at = n.pageOf, mine = o.pageOf, guids = o.columns.guid
    func stays(_ j: Int) -> Bool { Self.stays(mine[j], map[guids[j]].map { at[$0] }) }
    for j in r where mine[j] > Side.nowhere && wanted(Int(mine[j])) && !stays(j) {
      if let top = o.climb(j, while: { !stays($0) }) { out.inside[top, default: 0] += 1; continue }
      let home = mine[j] < 0 ? nil : map[o.guid(o.pages[Int(mine[j])])].map { Int(at[$0]) }     // the same page in the open design
      out.list.append(Differing(kind: .removed, new: -1, old: j, what: [], page: max(home ?? -1, -1), oldPage: Int(mine[j]), screen: o.screen(j)))
    }
    return out
  }
  /// Page by page, and what is in one screen together.
  private func sorted(_ l: [Differing]) -> [Differing] {
    func key(_ d: Differing) -> (Int, Int, Int, Int) { let i = d.onlyOld ? d.old : d.new, p = d.page >= 0 ? d.page : d.oldPage >= 0 ? 1 << 20 + d.oldPage : 1 << 40
      // A removed layer goes with the screen it was in, if that is still there.
      let s = d.screen < 0 ? i : d.screen, home = d.onlyOld ? new.map[old.guid(s)] ?? s : s
      return (p, home, d.screen < 0 ? 0 : 1, Int(d.kind.rawValue) << 40 | i) }
    return l.map { (key($0), $0) }.sorted { $0.0 < $1.0 }.map(\.1)
  }

  // MARK: Two records
  private struct Part { var key: Int32, at: Int32, end: Int32, id: Int32 }

  private func split(_ s: Side, _ p: Plan.Ptr, _ n: Int, _ out: inout [Part]) throws {
    out.removeAll(keepingCapacity: true); var q = p; let end = p + n
    while true {
      let id = try Plan.varuint(&q, end); if id == 0 { return }
      let from = q; q = try s.plan.skip(s.plan.op(s.record, id), q, end)
      let k = s.keys[id]; if k > 0 { out.append(Part(key: k, at: Int32(from - p), end: Int32(q - p), id: Int32(id))) }
    }
  }
  private func compare(_ a: Plan.Ptr, _ an: Int, _ b: Plan.Ptr, _ bn: Int, _ pa: inout [Part], _ pb: inout [Part]) -> Differing.What {
    do {
      try split(new, a, an, &pa); try split(old, b, bn, &pb)
      // What a copy's record says about its looks is only what its component looked like when the file was saved.
      func type(_ s: Side, _ l: [Part], _ p: Plan.Ptr) throws -> String { guard let t = l.first(where: { $0.key == rules.type }) else { return "" }; var q = p + Int(t.at); let v = try Plan.varuint(&q, p + Int(t.end)); return s.scene.typeNames[v] ?? "" }
      let ta = try type(new, pa, a), tb = try type(old, pb, b), copy = ta == "INSTANCE" && tb == ta
      var out: Differing.What = []
      func value(_ s: Side, _ x: Part, _ p: Plan.Ptr) throws -> Value { var r = Reader(p, count: Int(x.end), pos: Int(x.at)); return try s.value(try s.doc.schema.field(s.record, Int(x.id)), &r) }
      for (k, x) in pa.enumerated() where !copy || rules.list[Int(x.key)].copy {
        guard let y = k < pb.count && pb[k].key == x.key ? pb[k] : pb.first(where: { $0.key == x.key }) else { out.formUnion(differ(rules.list[Int(x.key)], try value(new, x, a), nil)); continue }
        // The points of a shape are given by number, and the numbers of two files don't mean the same.
        if x.end - x.at == y.end - y.at, x.key != rules.points, memcmp(a + Int(x.at), b + Int(y.at), Int(x.end - x.at)) == 0 { continue }
        out.formUnion(differ(rules.list[Int(x.key)], try value(new, x, a), try value(old, y, b)))
      }
      for y in pb where (!copy || rules.list[Int(y.key)].copy) && !pa.contains(where: { $0.key == y.key }) { out.formUnion(differ(rules.list[Int(y.key)], nil, try value(old, y, b))) }
      // A text layer is usually named after its words.
      if ta == "TEXT", out.contains(.text) { out.remove(.name) }
      return out
    } catch { return .other }
  }
  private func sameNetwork(_ a: Plan.Ptr, _ b: Plan.Ptr, _ n: Int) -> Bool {
    guard let x = try? network(new, a, n), let y = try? network(old, b, n) else { return true }
    return new.blob(x) { p, k in old.blob(y) { q, m in k == m && (k == 0 || memcmp(p, q, k) == 0) } }
  }
  /// The number of the list of points in a shape's record.
  private func network(_ s: Side, _ p: Plan.Ptr, _ n: Int) throws -> Int? {
    var q = p; let end = p + n
    while true { let id = try Plan.varuint(&q, end); if id == 0 { return nil }
      guard id < s.keys.count, s.keys[id] == rules.points else { q = try s.plan.skip(s.plan.op(s.record, id), q, end); continue }
      while true { let f = try Plan.varuint(&q, end); if f == 0 { return nil }; if f == s.network { return try Plan.varuint(&q, end) }; q = try s.plan.skip(s.plan.op(s.shape, f), q, end) } }
  }

  private func differ(_ r: Rules.Rule, _ a: Value?, _ b: Value?) -> Differing.What {
    switch r.name {
    case "transform":
      let x = a?.fields ?? [:], y = b?.fields ?? [:]; func same(_ l: [String]) -> Bool { l.allSatisfy { Value.same(x[$0], y[$0], $0) } }
      return !same(["m00", "m01", "m10", "m11"]) ? .turned : same(["m02", "m12"]) ? [] : .moved
    case "parentIndex": return !Value.same(a?.fields["guid"], b?.fields["guid"], "guid") ? .parent : Value.same(a?.fields["position"], b?.fields["position"], "position") ? [] : .order
    case "symbolData":
      let x = a?.fields ?? [:], y = b?.fields ?? [:]; var out: Differing.What = []
      if !Value.same(x["symbolID"], y["symbolID"], "symbolID") { out.insert(.state) }
      if !Value.same(x["uniformScaleFactor"] ?? .number(1), y["uniformScaleFactor"] ?? .number(1), "uniformScaleFactor") { out.insert(.size) }
      // What a copy changes inside its component, layer by layer.
      func table(_ v: Value?) -> [String: [String: Value]] { var o: [String: [String: Value]] = [:]; for e in v?.list ?? [] { var f = e.fields; let k = f.removeValue(forKey: "guidPath")?.word ?? ""; o[k, default: [:]].merge(f) { $1 } }; return o }
      let l = table(x["symbolOverrides"]), m = table(y["symbolOverrides"])
      for k in Set(l.keys).union(m.keys) { let p = l[k] ?? [:], q = m[k] ?? [:]
        for f in Set(p.keys).union(q.keys) { if let i = rules.byName[f] { out.formUnion(differ(rules.list[Int(i)], p[f], q[f])) } } }
      return out
    case "componentPropAssignments":
      func table(_ v: Value?) -> [String: Value] { Dictionary((v?.list ?? []).map { e in var f = e.fields; let k = f.removeValue(forKey: "defID")?.word ?? ""; return (k, .fields(f)) }, uniquingKeysWith: { $1 }) }
      let x = table(a), y = table(b); var out: Differing.What = []
      for k in Set(x.keys).union(y.keys) where !Value.same(x[k], y[k], "value") { out.insert(x[k]?.hasWords == true || y[k]?.hasWords == true ? .text : .state) }
      return out
    default: return Value.same(a, b, r.name) ? [] : r.what }
  }
}

/// Which fields matter, and what a change in each is called. Everything not named here is worked out from other fields, or is only of use to the program that wrote it.
private struct Rules {
  struct Rule { let name: String, what: Differing.What, copy: Bool }
  /// The first is no rule.
  let list: [Rule], byName: [String: Int32], type: Int32, points: Int32, vectors: Set<Int32>
  private static let names: [(Differing.What, String)] = [
    (.moved, "transform"), (.parent, "parentIndex"), (.size, "size"), (.name, "name"), (.shown, "visible"), (.opacity, "opacity blendMode"),
    (.text, "textData fontSize fontName lineHeight letterSpacing paragraphIndent paragraphSpacing textAlignHorizontal textAlignVertical textCase textDecoration textDecorationFillPaints textDecorationSkipInk textUnderlineOffset textDecorationThickness textDecorationStyle textAutoResize textTruncation maxLines leadingTrim hangingPunctuation hangingList listSpacing styleIdForText hyperlink fontVariations toggledOnOTFeatures toggledOffOTFeatures fontVariantCommonLigatures fontVariantContextualLigatures fontVariantDiscretionaryLigatures fontVariantHistoricalLigatures fontVariantOrdinal fontVariantSlashedZero fontVariantNumericFigure fontVariantNumericSpacing fontVariantNumericFraction fontVariantCaps fontVariantPosition"),
    (.fill, "fillPaints styleIdForFill backgroundPaints backgroundColor backgroundOpacity backgroundEnabled"),
    (.stroke, "strokePaints styleIdForStrokeFill strokeWeight strokeAlign strokeCap strokeCapSize strokeJoin dashPattern miterLimit borderTopWeight borderRightWeight borderBottomWeight borderLeftWeight borderTopHidden borderRightHidden borderBottomHidden borderLeftHidden borderStrokeWeightsIndependent strokeBrushGuid variableWidthPoints dynamicStrokeSettings scatterStrokeSettings stretchStrokeSettings strokeOffset"),
    (.effects, "effects styleIdForEffect"), (.state, "symbolData overriddenSymbolID componentPropAssignments"),
    (.corners, "cornerRadius rectangleTopLeftCornerRadius rectangleTopRightCornerRadius rectangleBottomLeftCornerRadius rectangleBottomRightCornerRadius rectangleCornerRadiiIndependent cornerSmoothing"),
    (.layout, "stackMode stackSpacing stackPadding stackHorizontalPadding stackVerticalPadding stackPaddingRight stackPaddingBottom stackPrimaryAlignItems stackCounterAlignItems stackPrimarySizing stackCounterSizing stackChildPrimaryGrow stackChildAlignSelf stackPositioning stackReverseZIndex stackWrap stackCounterSpacing stackCounterAlignContent stackJustify stackAlign stackCounterAlign minSize maxSize bordersTakeSpace horizontalConstraint verticalConstraint frameMaskDisabled gridRows gridColumns gridRowGap gridColumnGap gridRowAnchor gridColumnAnchor gridRowSpan gridColumnSpan gridColumnsSizing gridRowsSizing gridChildVerticalAlign gridChildHorizontalAlign scrollDirection scrollBehavior"),
    (.shape, "vectorData arcData count starInnerScale booleanOperation transformModifiers mask maskType maskIsOutline"),
    (.links, "prototypeInteractions prototypeStartingPoint transitionNodeID"), (.value, "variableDataValues variableSetModes"),
    (.other, "type locked exportSettings layoutGrids styleIdForGrid guides componentPropDefs componentPropRefs variantPropSpecs stateGroupPropertyValueOrders isStateGroup description symbolDescription styleDescription annotations measurements variableModeBySetMap proportionsConstrained sectionStatusInfo codeSyntax variableScopes")]
  private static let ofCopies = Set("type transform parentIndex size name visible locked lockMode symbolData overriddenSymbolID componentPropAssignments mask stackChildPrimaryGrow stackChildAlignSelf stackPositioning horizontalConstraint verticalConstraint minSize maxSize gridRowAnchor gridColumnAnchor gridRowSpan gridColumnSpan gridChildVerticalAlign gridChildHorizontalAlign prototypeInteractions variableModeBySetMap annotations measurements exportSettings".split(separator: " ").map(String.init))

  init(_ a: Schema, _ b: Schema) {
    func has(_ s: Schema) -> Set<String> { Set(s.index["NodeChange"].map { s.defs[$0].fields.map(\.name) } ?? []) }
    let both = has(a).intersection(has(b)); var l = [Rule(name: "", what: [], copy: false)]     // a field only one format knows says nothing about the design
    for (w, n) in Self.names { for f in n.split(separator: " ").map(String.init) where both.contains(f) { l.append(Rule(name: f, what: w, copy: Self.ofCopies.contains(f))) } }
    list = l; byName = Dictionary(l.enumerated().dropFirst().map { ($1.name, Int32($0)) }, uniquingKeysWith: { x, _ in x }); type = byName["type"] ?? -1; points = byName["vectorData"] ?? -1
    vectors = Set((a.index["NodeType"].map { a.defs[$0].fields } ?? []).filter { ["VECTOR", "LINE", "STAR", "REGULAR_POLYGON", "BOOLEAN_OPERATION"].contains($0.name) }.map { Int32(truncatingIfNeeded: $0.id) })
  }
  /// Inside other fields: what is worked out again whenever the design is laid out or saved.
  static let derived: [String: Set<String>] = [
    "TextData": ["layoutVersion", "fallbackFonts", "minContentHeight", "layoutSize", "baselines", "glyphs", "decorations", "blockquotes", "fontMetaData", "hyperlinkBoxes", "truncationStartIndex", "truncatedHeight", "logicalIndexToCharacterOffsetMap", "mentionBoxes", "derivedLines"],
    "TextLineData": ["sourceDirectionality", "directionality", "styleId", "downgradeStyleId", "consistencyStyleId", "isFirstLineOfList"],
    "AssetRef": ["version"], "ComponentPropAssignment": ["legacyDerivedTextData"], "Image": ["name", "dataBlob"],
    "Paint": ["imageThumbnail", "animationFrame", "thumbHash", "thumbHashBase64", "originalImageWidth", "originalImageHeight", "authoredColor", "authoredStops", "id", "altText", "imageShouldColorManage"],
    "Effect": ["id", "authoredColor", "secondaryAuthoredColor"]]
  /// Fields of the records inside other records: the ones above, and those that say which layer or letters they are about.
  static let within = Set(names.flatMap { $0.1.split(separator: " ").map(String.init) }).union(["guidPath", "styleID"])
}

/// A field taken apart, the same whichever format it came from.
private enum Value {
  case number(Double), text(String), choice(String, zero: Bool), bytes(Data), list([Value]), fields([String: Value])
  var fields: [String: Value] { if case .fields(let f) = self { return f }; return [:] }
  var list: [Value] { if case .list(let l) = self { return l }; return [] }
  /// For use as a key.
  var word: String { switch self { case .number(let v): return String(Int64(v)); case .text(let s): return s; case .choice(let s, _): return s; case .bytes: return ""; case .list(let l): return l.map(\.word).joined(separator: "/"); case .fields(let f): return f.sorted { $0.key < $1.key }.map(\.value.word).joined(separator: ":") } }
  var hasWords: Bool { fields.contains { ["characters", "textValue"].contains($0.key) && !$0.value.isDefault($0.key) || $0.value.hasWords } }

  /// Whether leaving the field out would have meant the same.
  func isDefault(_ name: String) -> Bool {
    if case .number(let v) = self, ["visible", "opacity", "strokeWeight", "scale"].contains(name) { return v == 1 }
    switch self {
    case .number(let v): return v == 0
    case .text(let s): return s.isEmpty
    case .choice(let s, let zero): return zero || name == "blendMode" && s == "NORMAL"
    case .bytes(let d): return d.isEmpty
    case .list(let l): return l.isEmpty
    case .fields(let f):
      if case .number(let v)? = f["sessionID"], v == 4294967295 { return true }     // the largest id stands for none
      if f["m00"] != nil { return f.allSatisfy { k, v in Value.same(v, .number(k == "m00" || k == "m11" ? 1 : 0), k) } }
      return f.allSatisfy { $1.isDefault($0) } }
  }
  static func same(_ a: Value?, _ b: Value?, _ name: String) -> Bool {
    guard let a else { return b?.isDefault(name) ?? true }; guard let b else { return a.isDefault(name) }
    switch (a, b) {
    case (.number(let x), .number(let y)): return x == y || abs(x - y) <= 0.0005 + abs(x) * 1e-6     // less than anybody could see
    case (.text(let x), .text(let y)): return x == y
    case (.choice(let x, _), .choice(let y, _)): return x == y
    case (.bytes(let x), .bytes(let y)): return x == y
    case (.list(let x), .list(let y)): return x.count == y.count && zip(x, y).allSatisfy { same($0, $1, "") }
    case (.fields(let x), .fields(let y)): return x.allSatisfy { same($1, y[$0], $0) } && y.allSatisfy { x[$0] != nil || $1.isDefault($0) }
    default: return false }
  }
}

/// One of the two versions, as it was when the comparison began.
private final class Side {
  static let nowhere: Int16 = -2
  let scene: Scene, doc: FigDocument, columns: Columns, heads: Scene.Heads, parents: [Int: GUID], edits: [Int: Data], pages: [Int], map: GUIDMap, count: Int
  let plan: Plan, record: Int, keys: [Int32], shape: Int, network: Int
  private let quiet: [Int: Set<Int>]
  /// The page every layer is on: -1 for one nobody sees, -2 for none.
  private(set) var pageOf: [Int16] = []
  private var places: [Int: (CGAffineTransform, Bool)] = [:]; private let lock = NSLock()

  init(_ s: Scene, _ rules: Rules, _ k: Int) {
    scene = s; doc = s.doc; columns = s.doc.columns; heads = s.heads; parents = heads.parents; edits = s.doc.edits; pages = s.pages; map = s.byGUID; count = heads.count; plan = s.doc.schema.plan
    let schema = s.doc.schema; record = schema.index["NodeChange"]!; keys = schema.defs[record].byID.map { $0.flatMap { rules.byName[$0.name] } ?? 0 }
    shape = schema.index["VectorData"] ?? -1; network = shape < 0 ? -1 : schema.defs[shape].fields.first { $0.name == "vectorNetworkBlob" }?.id ?? -1
    var q: [Int: Set<Int>] = [:]
    for (name, l) in Rules.derived { if let d = schema.index[name] { q[d] = Set(schema.defs[d].fields.filter { l.contains($0.name) }.map(\.id)) } }
    q[record] = Set(schema.defs[record].fields.filter { !Rules.within.contains($0.name) }.map(\.id)); quiet = q
  }
  func reading<T>(_ f: (Plan.Ptr) -> T) -> T { doc.message.withUnsafeBytes { f($0.bindMemory(to: UInt8.self).baseAddress!) } }
  func guid(_ i: Int) -> GUID { i < columns.guid.count ? columns.guid[i] : heads[i].guid }
  func find(_ g: GUID) -> Int? { map[g].flatMap { edits[$0]?.isEmpty == true ? nil : $0 } }
  /// Where a record is in the message. Nothing for layers added since the file was opened.
  func span(_ i: Int) -> Range<Int> { i < doc.nodes.count ? doc.nodes[i] : 0..<0 }
  private func parent(_ i: Int) -> GUID { i < columns.parent.count ? (parents.isEmpty ? nil : parents[i]) ?? columns.parent[i] : heads[i].parent }
  func type(_ i: Int) -> String { scene.typeNames[i < columns.type.count ? Int(columns.type[i]) : heads[i].type] ?? "" }
  func name(_ i: Int) -> String {
    if let d = edits[i], let n = try? scene.read(d, { r in var s = ""; try scene.each(.NodeChange, &r) { f, r in if f == .name { s = try r.string() } }; return s }) { return n }
    return i < columns.name.count ? doc.text(at: columns.name[i]) : heads[i].name }

  func findPages() {
    var out = [Int16](repeating: -3, count: count)
    for (i, d) in edits where d.isEmpty { out[i] = Self.nowhere }
    for (k, p) in pages.enumerated() where out[p] == -3 { out[p] = Int16(clamping: k) }
    let canvas = Set(scene.typeNames.filter { $0.value == "CANVAS" }.map(\.key)), root = Set(scene.typeNames.filter { $0.value == "DOCUMENT" }.map(\.key))
    for i in 0..<count where out[i] == -3 { let t = i < columns.type.count ? Int(columns.type[i]) : heads[i].type; if canvas.contains(t) { out[i] = -1 } else if root.contains(t) { out[i] = Self.nowhere } }
    var way: [Int] = [], last: GUID?, up = -1
    for i in 0..<count where out[i] == -3 {
      var k = i; way.removeAll(keepingCapacity: true)
      while k >= 0, out[k] == -3, way.count < 4096 { way.append(k); let g = parent(k); if g != last { last = g; up = map[g] ?? -1 }; k = up }     // siblings are often written together
      let p = k >= 0 && out[k] != -3 ? out[k] : Self.nowhere; for w in way { out[w] = p }
    }
    pageOf = out
  }
  /// The outermost of the layers around `i` for which `held` is true without a break. nil if the one around it already isn't.
  func climb(_ i: Int, while held: (Int) -> Bool) -> Int? {
    var k = i, top: Int?, n = 0; while n < 512, let u = map[parent(k)], pageOf[u] > Self.nowhere, held(u) { top = u; k = u; n += 1 }; return top }
  /// The screen a layer is in, skipping sections, or -1 when it is one itself.
  func screen(_ i: Int) -> Int {
    guard pageOf[i] >= 0 else { return -1 }
    var way: [Int] = [], k = i; while way.count < 512, let u = map[parent(k)], !isPage(u) { way.append(u); k = u }
    return way.last { type($0) != "SECTION" } ?? -1 }
  private func isPage(_ i: Int) -> Bool { let p = Int(pageOf[i]); return p < 0 || pages[p] == i }

  func frame(_ i: Int) -> (rect: CGRect, shown: Bool)? {
    lock.lock(); defer { lock.unlock() }
    guard let own = look(i) else { return nil }; let around = map[parent(i)].map { place($0, 0) } ?? (.identity, true)
    return (CGRect(origin: .zero, size: own.size).applying(own.t.concatenating(around.0)), own.shown && around.1) }
  private func place(_ i: Int, _ deep: Int) -> (CGAffineTransform, Bool) {
    if let p = places[i] { return p }; guard deep < 512, !isPage(i), let own = look(i) else { return (.identity, true) }
    let up = map[parent(i)].map { place($0, deep + 1) } ?? (.identity, true), out = (own.t.concatenating(up.0), own.shown && up.1); places[i] = out; return out }
  private func look(_ i: Int) -> (t: CGAffineTransform, size: CGSize, shown: Bool)? {
    var t = CGAffineTransform.identity, z = CGSize.zero, shown = true
    func read(_ r: inout Reader) throws { try scene.each(.NodeChange, &r) { f, r in switch f { case .transform: t = try r.matrix(); case .size: let p = try r.point(); z = CGSize(width: p.x, height: p.y); case .visible: shown = try r.bool(); default: break } } }
    do { if let d = edits[i] { guard !d.isEmpty else { return nil }; try scene.read(d, read) } else { let s = span(i); try reading { b -> Result<Void, Error> in Result { var r = Reader(b, count: s.upperBound, pos: s.lowerBound); try read(&r) } }.get() } } catch { return nil }
    return (t, z, shown) }

  func blob<T>(_ i: Int?, _ f: (Plan.Ptr, Int) -> T) -> T {
    let none = [UInt8](repeating: 0, count: 1)
    guard let i, i >= 0 else { return f(none, 0) }
    if i < doc.blobs.count { let s = doc.blobs[i]; return reading { f($0 + s.lowerBound, s.count) } }
    guard let d = doc.blobRecord(i), !d.isEmpty else { return f(none, 0) }; return d.withUnsafeBytes { f($0.bindMemory(to: UInt8.self).baseAddress!, d.count) } }

  func value(_ f: Field, _ r: inout Reader, _ deep: Int = 0) throws -> Value {
    guard f.isArray else { return try one(f, &r, deep) }
    let n = try r.varuint(); guard n <= r.count - r.pos else { throw FigError.truncated }
    if f.type == -2 { let s = r.pos; try r.advance(n); return .bytes(Data(bytes: r.base + s, count: n)) }
    var o: [Value] = []; o.reserveCapacity(min(n, 4096)); for _ in 0..<n { o.append(try one(f, &r, deep)) }; return .list(o)
  }
  private func one(_ f: Field, _ r: inout Reader, _ deep: Int) throws -> Value {
    switch f.type {
    case -1, -2: return .number(Double(try r.byte()))
    case -3: return .number(Double(try r.varint()))
    case -4: let v = try r.varuint(); return f.name.hasSuffix("Blob") ? .bytes(blob(v) { Data(bytes: $0, count: $1) }) : .number(Double(v))
    case -5: return .number(Double(try r.float()))
    case -6: return .text(try r.string())
    case -7, -8: let s = r.pos; try doc.schema.skipOne(f.type, &r); return .bytes(Data(bytes: r.base + s, count: r.pos - s))
    default: break }
    let d = doc.schema.defs[f.type]; guard deep < Plan.maxDepth else { throw FigError.badSchema("nesting") }
    var o: [String: Value] = [:]
    switch d.kind {
    case .enumeration: let v = try r.varuint(); return .choice(d.fields.first { $0.id == v }?.name ?? "\(v)", zero: v == 0)
    case .structure: for x in d.fields { o[x.name] = try value(x, &r, deep + 1) }
    case .message:
      let skip = quiet[f.type]
      while true { let id = try r.varuint(); if id == 0 { break }; let x = try doc.schema.field(f.type, id)
        if skip?.contains(id) == true { try doc.schema.skip(x, &r) } else { o[x.name] = try value(x, &r, deep + 1) } } }
    return .fields(o)
  }
}
