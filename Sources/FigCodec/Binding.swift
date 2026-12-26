import Foundation
import CoreGraphics

/// Letting a variable decide a number or a colour of a layer, seeing which one does, and letting go of it.
extension Modes {
  /// What a variable is worth where a layer is: with the modes its page, its frames and the layer itself chose.
  public func worth(_ g: GUID, at n: Node) -> Value? {
    var picks: [GUID: GUID] = [:], k: Node? = n; while let q = k { if let m = q.p.modes { picks.merge(m) { a, _ in a } }; k = q.parent }
    return follow(g, picks) }
}

/// The numbers the format gives to what a variable can decide.
public enum Bound {
  public static let radius = [14, 15, 16, 17], gap = [5], strokeWidth = [4], width = [12], height = [13], opacity = [31], fontSize = [32], spacing = [34], line = [36], crossGap = [23], rowGap = [41], columnGap = [42], visible = [10], words = [11], family = [28], style = [29], paragraphGap = [2], indent = [3]
  /// left, top, right, bottom
  public static let pads = [[6], [7], [8], [9]]
  /// top, right, bottom, left
  public static let sides = [[18], [21], [19], [20]]
  /// top left, top right, bottom right, bottom left
  public static let corner = [[14], [15], [17], [16]]
  static let written: Set<Int> = [2, 3, 11, 28, 29, 32, 34, 36]
  /// What kinds of variables can decide these.
  public static func kinds(_ codes: [Int]) -> [Modes.Kind] { codes == [10] ? [.bool, .text] : codes == [11] ? [.text, .number] : codes == [28] ? [.text] : codes == [29] ? [.text, .number] : [.number] }
  /// The field that holds the value beside a link.
  static let said: [Int: String] = [2: "paragraphSpacing", 3: "paragraphIndent", 4: "strokeWeight", 5: "stackSpacing", 6: "stackHorizontalPadding", 7: "stackVerticalPadding", 8: "stackPaddingRight", 9: "stackPaddingBottom", 10: "visible", 11: "textData", 14: "rectangleTopLeftCornerRadius", 15: "rectangleTopRightCornerRadius",
    16: "rectangleBottomLeftCornerRadius", 17: "rectangleBottomRightCornerRadius", 18: "borderTopWeight", 19: "borderBottomWeight", 20: "borderLeftWeight", 21: "borderRightWeight", 24: "minSize", 25: "maxSize", 26: "minSize", 27: "maxSize", 28: "fontName", 29: "fontName", 31: "opacity", 32: "fontSize", 34: "letterSpacing", 36: "lineHeight"]
  /// Every kind of rounding, when all corners change.
  static let corners: Set<Int> = [1, 14, 15, 16, 17]
  /// A copy's own size is its own. Everything else follows its component until the copy says otherwise.
  static let placed: Set<Int> = [12, 13, 24, 25, 26, 27]
  /// The same with whether it shows. A public file has two copies that show by a variable, both with the link on the copy itself and among its changes.
  static let own: Set<Int> = placed.union([10])
  /// Which of them a field has the last word about.
  static let fields: [String: Set<Int>] = ["cornerRadius": corners, "rectangleTopLeftCornerRadius": [1, 14], "rectangleTopRightCornerRadius": [1, 15], "rectangleBottomLeftCornerRadius": [1, 16], "rectangleBottomRightCornerRadius": [1, 17], "opacity": [31], "visible": [10], "strokeWeight": [4],
    "borderTopWeight": [18], "borderBottomWeight": [19], "borderLeftWeight": [20], "borderRightWeight": [21], "stackSpacing": [5], "stackHorizontalPadding": [6], "stackVerticalPadding": [7], "stackPaddingRight": [8], "stackPaddingBottom": [9], "stackCounterSpacing": [23],
    "minSize": [24, 26], "maxSize": [25, 27], "fontName": [28, 29], "textData": [11], "paragraphSpacing": [2], "paragraphIndent": [3], "fontSize": [32], "letterSpacing": [34], "lineHeight": [36], "gridRowGap": [41], "gridColumnGap": [42]]
}

extension Scene {
  static let maps = ["variableConsumptionMap", "parameterConsumptionMap"]
  /// The entries of one map that lead to a variable. `to` is nil when that variable is not in this file.
  /// `bare`: also those that say that a number follows nothing, though the component's does.
  func leads(_ d: Data?, bare: Bool = false) throws -> [(field: Int, to: GUID?, raw: Data)] {
    guard let d else { return [] }
    return try items("VariableDataMapEntry", fields("VariableDataMap", d)["entries"]).compactMap { e in
      let f = try fields("VariableDataMapEntry", e); guard let k = f["variableField"] else { return nil }; guard let v = f["variableData"] else { return bare ? (try read(k) { try $0.varuint() }, nil, e) : nil }
      guard let any = try fields("VariableData", v)["value"], let a = try styled(fields("VariableAnyValue", any)) else { return nil }
      return (try read(k) { try $0.varuint() }, try read(a) { try self.link(&$0) }, e) } }
  /// The link in a value. For the style of a font it stands one level deeper.
  private func styled(_ f: [String: Data]) throws -> Data? {
    if let a = try f["alias"] ?? asked(f) ?? times(f)?.alias { return a }; guard let s = f["fontStyleValue"], let g = try fields("VariableFontStyle", s)["asString"] ?? fields("VariableFontStyle", s)["asFloat"], let v = try fields("VariableData", g)["value"] else { return nil }; return try fields("VariableAnyValue", v)["alias"] }
  private func links(_ f: [String: Data]) throws -> [Int: GUID?] { var o: [Int: GUID?] = [:]; for m in Self.maps where f[m] != nil { for l in try leads(f[m], bare: true) { o.updateValue(l.to, forKey: l.field) } }; return o }
  /// Which variables decide the numbers of a layer. A copy follows its component, except where it has a value of its own.
  public func bindings(_ n: Node) -> [Int: GUID] {
    func over(_ o: inout [Int: GUID?], _ f: [String: Data]) throws { for k in f.keys { for c in Bound.fields[k] ?? [] { o[c] = nil } }; for (k, v) in try links(f) { o.updateValue(v, forKey: k) } }
    func all() throws -> [Int: GUID?] {
      let own = try own(n.index); var o = try links(own)
      if let s = component(of: n) {
        let mine = o.filter { Bound.own.contains($0.key) }; o = try links(self.own(s)).filter { !Bound.own.contains($0.key) }; let names = try selves(s)
        for e in try overrides(own) where names.contains(e.path) { try over(&o, fields("NodeChange", e.data)) }; o.merge(mine) { $1 } }
      guard n.insideInstance else { return o }
      var path = [try key(n)], k = n.nearest
      while let c = k { for e in try overrides(self.own(c.index)) where e.path == path { try over(&o, fields("NodeChange", e.data)) }; path.insert(try key(c), at: 0); k = c.insideInstance ? c.nearest : nil }
      return o }
    return ((try? all()) ?? [:]).compactMapValues { $0 } }

  // MARK: Writing
  /// How records speak of a variable: by key when it came from a library, by id when it was made in this file.
  func variableID(_ g: GUID) throws -> Data {
    guard let i = byGUID[g], !doc.bytes(i).isEmpty else { throw Refusal(message: "That variable isn't there any more") }; let f = try own(i)
    if let k = f["key"], f["sourceLibraryKey"] != nil, let s = try? read(k, { try $0.string() }), keyed(s, f["version"].flatMap { v in try? read(v) { try $0.string() } }) == g { return try rewrite("VariableID", Data([0]), ["assetRef": rewrite("AssetRef", Data([0]), ["key": k, "version": f["version"] ?? encodedWord("")])]) }
    return try rewrite("VariableID", Data([0]), ["guid": encoded(guid: g)]) }
  private func encodedWord(_ s: String) -> Data { var w = Writer(); w.string(s); return w.d }
  func follows(_ g: GUID, _ kind: String) throws -> Data {
    try rewrite("VariableData", Data([0]), ["value": rewrite("VariableAnyValue", Data([0]), ["alias": variableID(g)]), "dataType": enumeration("VariableDataType", "ALIAS"), "resolvedDataType": enumeration("VariableResolvedDataType", kind)]) }
  /// Takes links away for these numbers and, with `to`, puts new ones in their place.
  /// Every link stands in both lists; where the file has the newer one alone the other is left out in the end, see `lean`. `spelled`: says that these follow nothing, where the component does. Such an entry names the number and nothing else.
  private func relink(_ f: [String: Data], _ codes: Set<Int>, _ to: Data?, spelled: Bool) throws -> [String: Data?] {
    var out: [String: Data?] = [:]; let known = Self.maps.filter { knows("NodeChange", $0) }; guard to == nil || !known.isEmpty else { throw Refusal(message: "This file is too old for variables") }; let f = try both(f)
    for m in known { let d = f[m], all = try d.map { try items("VariableDataMapEntry", fields("VariableDataMap", $0)["entries"]) } ?? [], gone = Set(try leads(d, bare: true).filter { codes.contains($0.field) }.map(\.raw)); var l = all.filter { !gone.contains($0) }
      if to != nil || spelled { for c in codes.sorted() { var e: [String: Data?] = ["variableField": encoded(c)]; if let to { e["variableData"] = to }; l.append(try rewrite("VariableDataMapEntry", Data([0]), e)) } } else if gone.isEmpty { continue }
      if Set(l) == Set(all), l.count == all.count { continue }; out[m] = .some(l.isEmpty ? nil : try rewrite("VariableDataMap", d ?? Data([0]), ["entries": encoded(list: l)])) }
    return out }
  /// What a copy says about variables once it says nothing of its own about these numbers any more. `base` is the layer it copies.
  func untied(_ f: [String: Data], _ codes: Set<Int>, as base: [String: Data]) throws -> [String: Data?] {
    var out: [String: Data?] = [:]; let base = try both(base)
    for m in Self.maps { guard let d = f[m] else { continue }
      let gone = Set(try leads(d, bare: true).filter { codes.contains($0.field) }.map(\.raw)), theirs = try base[m].map { try items("VariableDataMapEntry", fields("VariableDataMap", $0)["entries"]) } ?? []
      let l = try items("VariableDataMapEntry", fields("VariableDataMap", d)["entries"]).filter { !gone.contains($0) } + leads(base[m]).filter { codes.contains($0.field) }.map(\.raw)
      out[m] = .some(l.isEmpty || Set(l) == Set(theirs) ? nil : try rewrite("VariableDataMap", d, ["entries": encoded(list: l)])) }
    return out }
  func link(_ n: Node, _ codes: Set<Int>, _ to: Data?) throws {
    if n.insideInstance { let ch = try relink(merged(n, drawn: false), codes, to, spelled: true); if !ch.isEmpty { try put(n, ch) }; return }
    let f = try own(n.index); guard component(of: n) != nil else { let ch = try relink(f, codes, to, spelled: false); if !ch.isEmpty { try patch(n.index, ch) }; return }
    // The record of a copy holds what is in force. What it has to say for that itself follows from there, see `alsoOwn`.
    let now = try standingLinks(f), new = now.merging(try relink(now, codes, to, spelled: false).compactMapValues { $0 ?? Data() }) { $1 }
    let k = try factor(f), ch = try Self.maps.reduce(into: [String: Data?]()) { o, m in let v = try scaled(ties: new[m].flatMap { $0.isEmpty ? nil : $0 }, k, like: [f[m]]); if v != f[m] { o[m] = .some(v) } }; if !ch.isEmpty { try patch(n.index, ch) } }

  /// Numbers a change gives a value of its own, so no variable decides them any more.
  private func freed(_ e: Edit, from was: CGSize, to now: CGSize) -> Set<Int> {
    switch e {
    case .radius: return Bound.corners
    case .look(.corners(let v)): return Set(zip(v, Bound.corner).filter { $0.0 != nil }.flatMap(\.1)).union([1])
    case .strokeWeight: return [4, 18, 19, 20, 21]
    case .look(.sides(let v)): return Set(zip(v, Bound.sides).filter { $0.0 != nil }.flatMap(\.1)).union([4])
    case .opacity: return [31]
    case .visible: return [10]
    case .resize: return Set((abs(was.width - now.width) > 0.005 ? [12] : []) + (abs(was.height - now.height) > 0.005 ? [13] : []))
    case .flow(let c): switch c {
      case .gap, .between: return [5]
      case .crossGap: return [23]
      case .pads(let v): return Set(zip(v, Bound.pads).filter { $0.0 != nil }.flatMap(\.1))
      case .size(let d, let how): return how == .fixed ? [] : [12 + d]
      case .limits(let d, let least, let most): return Set((least != nil ? [24 + 2 * d] : []) + (most != nil ? [25 + 2 * d] : []))
      case .direction(0): return [5, 6, 7, 8, 9, 23, 41, 42]
      case .gridGap(let r, let c): return Set((r != nil ? [41] : []) + (c != nil ? [42] : []))
      default: return [] }
    default: return [] } }
  /// After a change by hand: the layer lets go of the variables behind what was changed.
  func loosen(_ n: Node, _ e: Edit, from was: CGSize) throws {
    var codes = freed(e, from: was, to: n.p.size ?? .zero); guard !codes.isEmpty else { return }
    let f = try own(n.insideInstance ? (n.outer?.index ?? n.index) : n.index); guard n.insideInstance || component(of: n) != nil || Self.maps.contains(where: { f[$0] != nil }) else { return }
    // What the component follows counts too: a copy has to say that this number of its own doesn't.
    if n.insideInstance || component(of: n) != nil { codes.formIntersection(try beneath(n)); guard !codes.isEmpty else { return } }
    try link(n, codes, nil); if n.p.binds != nil { for c in codes { n.p.binds?[UInt8(c)] = nil } } }

  /// Lets a variable decide numbers of these layers, see `Bound`, and gives them its value. nil lets go: they keep the value they have.
  public func bind(_ l: [Node], _ codes: [Int], to g: GUID?) throws -> Step {
    guard !l.isEmpty, !codes.isEmpty else { return Step() }; let set = Set(codes)
    guard let g else { return try recorded { for n in l { try letGo(n, codes) } } }
    guard let kind = modes.variable(g)?.kind, Bound.kinds(codes).contains(kind) else { throw Refusal(message: "That variable holds something else") }
    let plain = try follows(g, kind == .bool ? "BOOLEAN" : kind == .text ? "STRING" : "FLOAT"), to = codes == Bound.style ? try styled(plain, kind) : plain
    return try recorded {
      for n in l {
        guard let worth = modes.worth(g, at: n) else { throw Refusal(message: "That variable has no value here") }
        try give(n, codes, worth)
        _ = try step { s in note(n, s); try link(n, set, to); if modes.numbers { var b = n.p.binds ?? [:]; for c in codes { b[UInt8(c)] = g }; n.p.binds = b; if !n.insideInstance, set.contains(where: [12, 13].contains), n.p.type == "INSTANCE" { n.p.times = try load(n.index).times } }; if n.insideInstance, let h = n.outer { try renew(h) } } } } }
  /// Gives a layer what a variable is worth, without the link.
  func give(_ n: Node, _ codes: [Int], _ worth: Modes.Value) throws {
    let v: CGFloat = if case .number(let d) = worth { CGFloat(d) } else { 0 }
    if codes.allSatisfy(Bound.written.contains) {
      guard n.p.type == "TEXT" else { throw Refusal(message: "Only text has that") }
      _ = try changeText(n) { s in var m = try s.textModel(n); for c in codes { try s.take(&m, c, worth) }; if let f = m.missingFonts.first { throw Refusal(message: "This Mac doesn't have the font \(f)") }; try s.write(n, m) }
    } else if codes == Bound.visible { if let b = worth.shows { _ = try change([(n, [.visible(b)])]) }
    } else {
      // In a scaled copy everything but its limits is drawn larger than the variable says. The size of a layer in a copy counts as it stands, see `sized`.
      let k = codes == [31] || codes.allSatisfy([24, 25, 26, 27].contains) || n.insideInstance && codes.contains(where: [12, 13].contains) ? 1 : n.enlargement, e = try values(n, codes, v * k); if !e.isEmpty { _ = try change([(n, e)]) } } }
  /// Layers that follow a variable no longer keep what it is worth where they are. In a copy that value is written out, or the component's would count, which goes on following.
  private func letGo(_ n: Node, _ codes: [Int]) throws {
    let now = bindings(n); guard codes.contains(where: { now[$0] != nil }) else { return }
    for (g, l) in Dictionary(grouping: codes.filter { now[$0] != nil }, by: { now[$0]! }).sorted(by: { $0.value[0] < $1.value[0] }) { if let w = modes.worth(g, at: n) { for c in l.contains(where: { !Bound.corners.contains($0) }) && l.count > 1 && !l.allSatisfy(Bound.pads.joined().contains) ? l.map({ [$0] }) : [l] { try give(n, c, w) } } }
    let codes = codes.filter { now[$0] != nil }; _ = try step { s in note(n, s); try link(n, Set(codes), nil); for c in codes { n.p.binds?[UInt8(c)] = nil }
      if n.insideInstance || component(of: n) != nil { let f = try merged(n), names = Set(codes.filter { now[$0] != nil }.compactMap { Bound.said[$0] }), has = Set(try saidFields(n)); let ch = f.filter { names.contains($0.key) && !has.contains($0.key) }.mapValues { Data?.some($0) }
        if !ch.isEmpty { try n.insideInstance ? put(n, atDrawn(ch, n)) : patch(n.index, ch) } }
      if n.insideInstance, let h = n.outer { try renew(h) } } }
  /// A text style whose links lead to variables of this file now takes over what they are worth here. `was`: what the values beside the links came from.
  func catchUp(style i: Int, _ was: [GUID: Modes.Value]) throws {
    // Each link stands in both lists. Taking a value over lets go of all links of the style, so both lists are put back.
    let f = try own(i); var done = Set<Int>(); for l in try Self.maps.flatMap({ try leads(f[$0]) }) { guard done.insert(l.field).inserted, let g = l.to, let v = modes.follow(g, [:]), v != was[g], Bound.written.contains(l.field), l.field != 11 else { continue }
      let n = try layer(i), back = try own(i).filter { Self.maps.contains($0.key) }; var t = try textModel(i); do { try take(&t, l.field, v); if let f = t.missingFonts.first { throw Refusal(message: "This Mac doesn't have the font \(f)") }; try write(n, t); try patch(i, back.mapValues { .some($0) }) }
      // Without the font it keeps the one it came with.
      catch is Refusal { try patch(i, back.mapValues { .some($0) }.merging(relink(back, [l.field], nil, spelled: false)) { $1 }) } } }
  /// What of the links on a record is the copy's own: its size, its limits and what it says in its changes. The rest repeats the component. nil for any other layer.
  func ownLinks(_ d: Data, _ h: Head) throws -> Set<Int>? {
    guard typeNames[h.type] == "INSTANCE" else { return nil }; let f = try fields("NodeChange", d)
    guard let raw = f["symbolData"], let g = try fields("SymbolData", raw)["symbolID"].map({ try read($0) { try $0.guid() } }), let s = byGUID[g] else { return nil }; let names = try selves(s)
    return try overrides(f).filter { names.contains($0.path) }.reduce(into: Bound.own) { o, e in let c = try fields("NodeChange", e.data); for m in Self.maps { let its = Set(try ties(both(own(s))[m]).map(\.raw)); for l in try ties(c[m]) where !l.bare && !l.prop && !its.contains(l.raw) { o.insert(l.field) } } } }
  /// What gives a text this value.
  private func take(_ m: inout TextModel, _ c: Int, _ v: Modes.Value) throws {
    let d: CGFloat = if case .number(let d) = v { CGFloat(d) } else { 0 }, t: String = if case .text(let t) = v { t } else { Modes.plain(Double(d)) }
    switch c {
    case 32: try restyle(&m, nil, .size(max(d, 1))); case 34: try restyle(&m, nil, .spacing(.init(d, 1))); case 36: try restyle(&m, nil, .line(.init(max(d, 0.01), 1)))
    case 2: m.paragraphGap = max(d, 0); m.layer["paragraphSpacing"] = encoded(max(d, 0)); case 3: m.indent = d; m.layer["paragraphIndent"] = encoded(d)
    case 11: if t != m.text { m.replace(0..<m.chars.count, with: t, style: 0) }
    // One of the two may follow a variable without the other one letting go of its own.
    case 28: guard !t.isEmpty else { throw Refusal(message: "This Mac doesn't have the font \(t)") }; try restyle(&m, nil, .font(t, nil)); m.unlinked.remove("FONT_STYLE")
    case 29: let want: String = if case .number(let w) = v { Self.weight(w) } else { t }, family = m.base.family; guard let s = Fonts.nearest(family, to: want, of: family) else { throw Refusal(message: "\(family) has no \(want)") }; try restyle(&m, nil, .font(family, s)); m.unlinked.remove("FONT_FAMILY")
    default: break } }
  /// The usual name of a weight from 1 to 1000.
  static func weight(_ w: Double) -> String { ["Thin", "ExtraLight", "Light", "Regular", "Medium", "SemiBold", "Bold", "ExtraBold", "Black"][min(max(Int((w / 100).rounded()) - 1, 0), 8)] }
  /// The style of a font keeps its link one level deeper.
  private func styled(_ d: Data, _ k: Modes.Kind) throws -> Data {
    try modes.full("VariableData", ["value": modes.full("VariableAnyValue", ["fontStyleValue": modes.full("VariableFontStyle", [k == .text ? "asString" : "asFloat": d])]), "dataType": enumeration("VariableDataType", "FONT_STYLE"), "resolvedDataType": enumeration("VariableResolvedDataType", "FONT_STYLE")]) }
  /// Words typed by hand no longer follow a variable. A property of a component stays.
  func unworded(_ f: [String: Data], _ ch: [String: Data?]) throws -> [String: Data?] { var now = f; for (k, v) in ch { now[k] = v }; return try relink(now, [11], nil, spelled: false) }
  /// What gives a layer this value.
  private func values(_ n: Node, _ codes: [Int], _ v: CGFloat) throws -> [Edit] {
    var out: [Edit] = [], z = n.p.size ?? .zero, sized = false
    for c in codes { switch c {
      case 14...17 where !codes.contains(1) && !Set(Bound.radius).isSubset(of: codes): out.append(.look(.corners(Bound.corner.map { $0 == [c] ? v : nil })))
      case 1, 14, 15, 16, 17: if !out.contains(where: { if case .radius = $0 { true } else { false } }) { out.append(.radius(v)) }
      case 4: out.append(.strokeWeight(v))
      case 18...21: out.append(.look(.sides(Bound.sides.map { $0 == [c] ? v : nil })))
      case 5: out.append(.flow(.gap(v)))
      case 6...9: out.append(.flow(.pads((6...9).map { $0 == c ? v : nil })))
      case 23: out.append(.flow(.crossGap(v)))
      case 41: out.append(.flow(.gridGap(row: v, column: nil)))
      case 42: out.append(.flow(.gridGap(row: nil, column: v)))
      case 12, 13: let d = c - 12; if n.sizing(d) != .fixed, !n.insideInstance { out.append(.flow(.size(d, .fixed))) }; if d == 0 { z.width = v } else { z.height = v }; sized = true
      case 24...27: out.append(.flow(.limits((c - 24) / 2, least: c % 2 == 0 ? v : nil, most: c % 2 == 0 ? nil : v)))
      case 31: out.append(.opacity(v / 100))
      default: throw Refusal(message: "A variable can't decide that yet") } }
    return sized ? out + [.resize(z)] : out }

  // MARK: Colours
  private func tone(_ g: GUID, _ n: Node) throws -> [CGFloat] { guard case .color(let c)? = modes.worth(g, at: n) else { throw Refusal(message: "That variable holds no color") }; return c.count > 3 ? c : c + [1] }
  /// The fields of a solid paint that follows a variable. Its see-through part goes in the paint's opacity, as real files have it.
  func tinted(_ g: GUID?, _ shown: Paint, _ n: Node) throws -> [String: Data?] {
    guard shown.type == 0 else { throw Refusal(message: "Only a plain color can follow a variable") }; let c = try g.map { try tone($0, n) } ?? shown.color
    return ["color": encoded(c[0], c[1], c[2], g == nil ? shown.color[3] : 1), "opacity": encoded(g == nil ? shown.opacity : c[3]), "colorVar": try g.map { try follows($0, "COLOR") }, "authoredColor": nil] }
  /// The same for one colour along a gradient.
  func tinted(stop k: Int, _ g: GUID?, _ raw: Data, _ shown: Paint, _ n: Node) throws -> [String: Data?] {
    guard shown.stops.indices.contains(k) else { throw Refusal(message: "That color isn't there any more") }; var stops = shown.stops
    if let g { stops[k].0 = try tone(g, n) }
    let old = try fields("Paint", raw)["stopsVar"].map { try items("ColorStopVar", $0) } ?? [], same = old.count == stops.count
    let list = try stops.enumerated().map { i, s in let c = s.0.count > 3 ? s.0 : s.0 + [1]; var ch: [String: Data?] = ["color": encoded(c[0], c[1], c[2], c[3]), "position": encoded(s.1)]
      if i == k || !same { ch["colorVar"] = i == k && g != nil ? try follows(g!, "COLOR") : try rewrite("VariableData", Data([0]), ["value": rewrite("VariableAnyValue", Data([0]), ["colorValue": encoded(c[0], c[1], c[2], c[3])]), "dataType": enumeration("VariableDataType", "COLOR"), "resolvedDataType": enumeration("VariableResolvedDataType", "COLOR")]); ch["authoredColor"] = .some(nil) }
      return try rewrite("ColorStopVar", same ? old[i] : Data([0]), ch.filter { knows("ColorStopVar", $0.key) }) }
    return ["stops": encoded(stops.count) + stops.reduce(into: Data()) { let c = $1.0.count > 3 ? $1.0 : $1.0 + [1]; $0.append(encoded(c[0], c[1], c[2], c[3], $1.1)) }, "stopsVar": encoded(list: list), "authoredStops": nil, "gradientVar": nil] }
  /// And for a shadow, whose colour keeps its see-through part to itself.
  func tinted(shadow e: Effect, _ g: GUID?, _ n: Node) throws -> [String: Data?] {
    guard e.type < 2 else { throw Refusal(message: "Only a shadow has a color") }; let c = try g.map { try tone($0, n) } ?? e.color
    return ["color": encoded(c[0], c[1], c[2], c[3]), "colorVar": try g.map { try follows($0, "COLOR") }, "authoredColor": nil] }
}
extension Effect { /// The variable its colour follows.
  public var colorLink: GUID? { vars?.first { $0.0 == 10 }?.1 } }
extension Paint { /// The variable a colour along the gradient follows.
  public func link(stop k: Int) -> GUID? { stopVars?.first { $0.0 == k }?.1 }
  public var colorLink: GUID? { colorVar } }
extension Scene {
  /// What decides a layer without the properties of the component it was in. Links to variables stay: they mean the same everywhere in the file.
  func unowned(_ d: Data?) throws -> Data? {
    guard let d else { return nil }; let all = try items("VariableDataMapEntry", fields("VariableDataMap", d)["entries"])
    let stay = try all.filter { e in try fields("VariableDataMapEntry", e)["variableData"].flatMap { try fields("VariableData", $0)["value"] }.map { try fields("VariableAnyValue", $0)["propRefValue"] == nil } ?? true }
    return stay.count == all.count ? d : stay.isEmpty ? nil : try rewrite("VariableDataMap", d, ["entries": encoded(list: stay)]) }
  /// The links to variables that are in force on a copy, its own and its component's, for when it stops being a copy.
  func standing(_ n: Node, as main: Int) throws -> Data? {
    let now = bindings(n); guard !now.isEmpty, knows("NodeChange", Self.maps[1]) else { return nil }; var out: [Data] = [], seen = Set<Int>()
    for i in [n.index, main] { let f = try own(i); for m in Self.maps.reversed() { for l in try leads(f[m]) where l.to != nil && now[l.field] == l.to && seen.insert(l.field).inserted { out.append(l.raw) } } }
    return out.isEmpty ? nil : try rewrite("VariableDataMap", Data([0]), ["entries": encoded(list: out)]) }
}
