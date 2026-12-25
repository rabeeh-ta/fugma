import Foundation
import CoreGraphics

/// JSON with its keys in the order they stand in, which is the order of the variables. Only what files of design tokens need.
public indirect enum TokenValue: Equatable, Sendable {
  case object([(String, TokenValue)]), list([TokenValue]), text(String), number(Double), bool(Bool), null
  public static func == (a: TokenValue, b: TokenValue) -> Bool { switch (a, b) { case (.object(let x), .object(let y)): x.count == y.count && zip(x, y).allSatisfy { $0.0 == $1.0 && $0.1 == $1.1 }; case (.list(let x), .list(let y)): x == y; case (.text(let x), .text(let y)): x == y; case (.number(let x), .number(let y)): x == y; case (.bool(let x), .bool(let y)): x == y; case (.null, .null): true; default: false } }
  subscript(k: String) -> TokenValue? { if case .object(let l) = self { l.last { $0.0 == k }?.1 } else { nil } }
  var text: String? { if case .text(let s) = self { s } else { nil } }
  var number: Double? { if case .number(let d) = self { d } else { nil } }
  var bool: Bool? { if case .bool(let b) = self { b } else { nil } }
  var list: [TokenValue]? { if case .list(let l) = self { l } else { nil } }
  var object: [(String, TokenValue)]? { if case .object(let l) = self { l } else { nil } }

  public init(_ d: Data) throws {
    let b = [UInt8](d.starts(with: [0xEF, 0xBB, 0xBF]) ? d.dropFirst(3) : d); var i = 0
    func bad() -> Refusal { Refusal(message: "This isn't a JSON file, or it is damaged near line \(b.prefix(i).reduce(1) { $0 + ($1 == 10 ? 1 : 0) })") }
    func space() { while i < b.count, [32, 9, 10, 13].contains(b[i]) { i += 1 } }
    func word(_ s: String) throws { guard b[i...].starts(with: Array(s.utf8)) else { throw bad() }; i += s.utf8.count }
    func hex() throws -> UInt32 { guard i + 4 <= b.count, b[i..<i + 4].allSatisfy({ ($0 >= 48 && $0 <= 57) || ($0 | 32 >= 97 && $0 | 32 <= 102) }), let v = UInt32(String(decoding: b[i..<i + 4], as: UTF8.self), radix: 16) else { throw bad() }; i += 4; return v }
    func string() throws -> String {
      guard i < b.count, b[i] == 34 else { throw bad() }; i += 1; var o: [UInt8] = []
      while true { guard i < b.count else { throw bad() }; let c = b[i]; i += 1; if c == 34 { return String(decoding: o, as: UTF8.self) }; guard c == 92 else { o.append(c); continue }; guard i < b.count else { throw bad() }; let e = b[i]; i += 1
        switch e { case 110: o.append(10); case 116: o.append(9); case 114: o.append(13); case 98: o.append(8); case 102: o.append(12); case 34, 92, 47: o.append(e)
        case 117: var v = try hex(); if v >= 0xD800, v < 0xDC00, i + 1 < b.count, b[i] == 92, b[i + 1] == 117 { i += 2; let w = try hex(); guard w >= 0xDC00, w < 0xE000 else { throw bad() }; v = 0x10000 + (v - 0xD800) << 10 + (w - 0xDC00) }; o += Array(String(Unicode.Scalar(v) ?? "\u{FFFD}").utf8)
        default: throw bad() } } }
    func value(_ deep: Int) throws -> TokenValue {
      guard deep < 100 else { throw bad() }; space(); guard i < b.count else { throw bad() }
      switch b[i] {
      case 123: i += 1; var l: [(String, TokenValue)] = []; space(); if i < b.count, b[i] == 125 { i += 1; return .object(l) }
        while true { space(); let k = try string(); space(); guard i < b.count, b[i] == 58 else { throw bad() }; i += 1; l.append((k, try value(deep + 1))); space(); guard i < b.count else { throw bad() }; i += 1; if b[i - 1] == 125 { return .object(l) }; guard b[i - 1] == 44 else { throw bad() } }
      case 91: i += 1; var l: [TokenValue] = []; space(); if i < b.count, b[i] == 93 { i += 1; return .list(l) }
        while true { l.append(try value(deep + 1)); space(); guard i < b.count else { throw bad() }; i += 1; if b[i - 1] == 93 { return .list(l) }; guard b[i - 1] == 44 else { throw bad() } }
      case 34: return .text(try string())
      case 116: try word("true"); return .bool(true)
      case 102: try word("false"); return .bool(false)
      case 110: try word("null"); return .null
      default: let from = i; while i < b.count, [43, 45, 46, 69, 101].contains(b[i]) || b[i] >= 48 && b[i] <= 57 { i += 1 }; guard i > from, let d = Double(String(decoding: b[from..<i], as: UTF8.self)), d.isFinite else { throw bad() }; return .number(d) } }
    self = try value(0); space(); guard i == b.count else { throw bad() } }

  /// Written out with two spaces a level, short lists on one line.
  public var data: Data { Data((written(long: false) + "\n").utf8) }
  /// The same as other programs write it: every entry of a list on its own line, and nothing after the end.
  public var long: Data { Data(written(long: true).utf8) }
  /// As short as it can be without losing anything.
  static func number(_ d: Double) -> String { let r = d.rounded(); return r == d && abs(d) < 1e15 ? String(Int(d)) : "\(d)" }
  private func written(long: Bool) -> String {
    var o = ""
    func quote(_ s: String) { o += "\""; for c in s.unicodeScalars { switch c { case "\"": o += "\\\""; case "\\": o += "\\\\"; case "\n": o += "\\n"; case "\t": o += "\\t"; case "\r": o += "\\r"; default: if c.value < 32 { o += String(format: "\\u%04x", c.value) } else { o.unicodeScalars.append(c) } } }; o += "\"" }
    func put(_ v: TokenValue, _ pad: String) {
      switch v { case .null: o += "null"; case .bool(let b): o += b ? "true" : "false"; case .text(let s): quote(s); case .number(let d): o += Self.number(d)
      case .list(let l) where long && !l.isEmpty: o += "[\n"; for (i, x) in l.enumerated() { o += pad + "  "; put(x, pad + "  "); o += i + 1 < l.count ? ",\n" : "\n" }; o += pad + "]"
      case .list(let l): o += "["; for (i, x) in l.enumerated() { if i > 0 { o += ", " }; put(x, pad) }; o += "]"
      case .object(let l): if l.isEmpty { o += "{}"; return }; o += "{\n"; for (i, x) in l.enumerated() { o += pad + "  "; quote(x.0); o += ": "; put(x.1, pad + "  "); o += i + 1 < l.count ? ",\n" : "\n" }; o += pad + "}" } }
    put(self, ""); return o }
}

/// Variables as a file of design tokens, in the format of the W3C community group: groups with `$type`, `$value` and `$description`.
/// That format knows one value for each token. The other modes, and what only variables have, stand in `$extensions`.
extension Modes {
  static let mark = "app.fugma"
  private static let kinds: [(Kind, String)] = [(.color, "color"), (.number, "number"), (.text, "string"), (.bool, "number")]
  /// Names in that format can't have these. A path of ours has none, but the name of a set can.
  private static func part(_ s: String) -> String { let t = s.map { ".{}".contains($0) ? " " : String($0) }.joined(); return t.hasPrefix("$") ? "_" + t.dropFirst() : t.isEmpty ? "Variables" : t }

  /// Each of these sets is a group at the top. Links between them stay links; a link to any other set is written as the value it has now, with its name beside it.
  public func tokens(of sets: [GUID], _ pause: () -> Void = {}) throws -> TokenValue {
    let all = groups(items: true, empty: true, pause).map { g in var g = g; g.items.removeAll(where: \.kind.isMotion); return g }, out = sets.compactMap { g in all.first { $0.id == g } }; guard !out.isEmpty else { throw Refusal(message: "There are no variables to save") }
    var tops: [GUID: String] = [:], used = Set<String>(); for g in out { let b = Self.part(g.name); var t = b, n = 2; while !used.insert(t).inserted { t = "\(b) \(n)"; n += 1 }; tops[g.id] = t }
    var of: [GUID: (set: GUID, name: String)] = [:], groupsAt: [GUID: Set<String>] = [:]
    // Some libraries have two variables of one name. The second one gets a number, or it would take the place of the first.
    for g in all { var seen = Set<String>(); for v in g.items { let b = v.name.split(separator: "/").map { $0.trimmingCharacters(in: .whitespaces) }.filter { !$0.isEmpty }.joined(separator: "/"); var t = b, n = 2; while !seen.insert(t).inserted { t = "\(b) \(n)"; n += 1 }; of[v.id] = (g.id, t) }; var paths = Set<String>(); for v in g.items { var p = of[v.id]!.name; while let c = p.lastIndex(of: "/") { p = String(p[..<c]); paths.insert(p) } }; groupsAt[g.id] = paths }
    /// A variable with the name of a group is the root of that group.
    func way(_ g: GUID) -> [String]? { guard let v = of[g], let top = tops[v.set] else { return nil }; return [top] + v.name.split(separator: "/").map(String.init) + (groupsAt[v.set]!.contains(v.name) ? ["$root"] : []) }
    func plain(_ v: Value) -> TokenValue { Self.token(v) }
    /// What the format can say, and what we say beside it when that is less than the whole truth.
    func both(_ v: Value?, _ id: GUID, _ g: Group, _ mode: GUID) -> (std: TokenValue, own: TokenValue, same: Bool) {
      let worth = shown(id, set: g.id, mode: mode).map(plain) ?? .null; guard let v else { return (worth, worth, true) }
      func far(_ to: GUID) -> TokenValue { .text("{" + (way(to) ?? of[to].map { t in [Self.part(all.first { $0.id == t.set }?.name ?? "")] + t.name.split(separator: "/").map(String.init) } ?? ["Missing"]).joined(separator: ".") + "}") }
      func deep(_ v: Value) -> TokenValue { if case .link(let to) = v { far(to) } else { plain(v) } }
      switch v { case .link(let to): if way(to) != nil { return (far(to), far(to), true) }; return (worth, far(to), false)
      case .formula(let f): if let t = f.tint { return (worth, .object([("color", deep(t.color)), ("opacity", deep(t.percent))]), false) }; return (worth, worth, true)
      default: return (plain(v), plain(v), true) } }
    final class Branch { var kids: [(String, Branch)] = [], token: TokenValue?
      func at(_ p: [String]) -> Branch { guard let f = p.first else { return self }; if let k = kids.first(where: { $0.0 == f }) { return k.1.at(Array(p.dropFirst())) }; let b = Branch(); kids.append((f, b)); return b.at(Array(p.dropFirst())) }
      var value: TokenValue { token ?? .object(kids.map { ($0.0, $0.1.value) }) } }
    var top: [(String, TokenValue)] = [("$schema", .text("https://www.designtokens.org/schemas/2025.10/format.json"))], n = 0
    for g in out { let root = Branch(); var index: [String: Branch] = [:]
      for v in g.items { n += 1; if n % 32 == 0 { pause() }; let path = Array(way(v.id)!.dropFirst()), up = path.dropLast().joined(separator: "/"); let home = index[up] ?? root.at(Array(path.dropLast())); index[up] = home
        let l = g.modes.enumerated().map { k, m in both(v.values.indices.contains(k) ? v.values[k] : nil, v.id, g, m.id) }; var t: [(String, TokenValue)] = [("$type", .text(Self.kinds.first { $0.0 == v.kind }!.1)), ("$value", l.first?.std ?? .null)], x: [(String, TokenValue)] = []
        if !v.note.isEmpty { t.append(("$description", .text(v.note))) }; if g.modes.count > 1 || l.contains(where: { !$0.same }) { x.append(("modes", .object(zip(unique(g.modes.map(\.name)), l).map { ($0, $1.own) }))) }
        if let d = details(v.id) { if !d.isEverywhere { x.append(("scopes", .list(d.scopes.map { .text($0) }))) }; if !d.code.isEmpty { x.append(("code", .object(Self.platforms.compactMap { p in d.code[p.code].map { (p.code, .text($0)) } }))) }; if d.hidden { x.append(("hidden", .bool(true))) } }
        var e: [(String, TokenValue)] = v.kind == .bool ? [("com.figma.type", .text("boolean"))] : []
        if case .link(let to)? = v.values.first ?? nil, way(to) == nil, let o = of[to] { e.append(("com.figma.aliasData", alias(to, name: o.name, set: o.set, all.first { $0.id == o.set }?.name ?? ""))) }; if !x.isEmpty { e.append((Self.mark, .object(x))) }; if !e.isEmpty { t.append(("$extensions", .object(e))) }; let b = Branch(); b.token = .object(t); home.kids.append((path.last!, b)) }
      top.append((tops[g.id]!, .object([("$extensions", .object([(Self.mark, .object([("set", .text(g.name)), ("modes", .list(unique(g.modes.map(\.name)).map { .text($0) }))]))]))] + root.kids.map { ($0.0, $0.1.value) }))) }
    return .object(top) }
}

/// Variables read from files of design tokens, before any of them is made.
public struct TokenFile: Sendable {
  struct One { var path: [String], set: Int, kind: Modes.Kind, values: [TokenValue?], note: String, more: Modes.Details?; var name: String { path.joined(separator: "/") } }
  struct Home { var name: String, top: String?, modes: [String] }
  private(set) var sets: [Home] = [], list: [One] = []
  /// Tokens variables can't hold, such as whole shadows or text styles.
  public private(set) var skipped: [String] = []
  public var count: Int { list.count }
  public var names: [String] { sets.map(\.name) }

  /// One file, or several that each hold one mode of the same set and are named after it: "Light.tokens.json", "Dark.tokens.json".
  public init(_ files: [(name: String, data: Data)]) throws {
    guard !files.isEmpty else { throw Refusal(message: "There is nothing to open") }
    for f in files { let short = Self.short(f.name), root = try TokenValue(f.data); guard case .object(let l) = root else { throw Refusal(message: "“\(f.name)” has no design tokens in it") }
      func set(_ v: TokenValue) -> TokenValue? { v["$extensions"]?[Modes.mark].flatMap { $0["set"] == nil ? nil : $0 } }
      let named = l.filter { set($0.1) != nil }
      if !named.isEmpty { for (k, v) in named { let x = set(v)!, k0 = sets.count; sets.append(Home(name: x["set"]?.text ?? k, top: k, modes: x["modes"]?.list?.compactMap(\.text) ?? [])); if sets[k0].modes.isEmpty { sets[k0].modes = ["Mode 1"] }; try read(v, k0, 0) }
        for (k, v) in l where !k.hasPrefix("$") && set(v) == nil { let k0 = sets.count; sets.append(Home(name: k, top: k, modes: ["Mode 1"])); try read(v, k0, 0) } }
      else { let mode = root["$extensions"]?["com.figma.modeName"]?.text ?? (files.count > 1 ? short : "Mode 1"); if sets.isEmpty { sets.append(Home(name: files.count > 1 ? "Variables" : short, top: nil, modes: [])) }; sets[0].modes.append(mode); try read(root, 0, sets[0].modes.count - 1) } }
    guard !list.isEmpty else { throw Refusal(message: skipped.isEmpty ? "There are no design tokens in this file" : "These tokens are of kinds variables can't hold") }; settleKinds() }
  static func short(_ s: String) -> String { var t = s; for e in [".json", ".tokens"] where t.lowercased().hasSuffix(e) { t = String(t.dropLast(e.count)) }; return t.isEmpty ? "Variables" : t }
  private mutating func read(_ root: TokenValue, _ set: Int, _ mode: Int) throws {
    var at = Dictionary(list.indices.filter { list[$0].set == set }.map { (list[$0].name, $0) }, uniquingKeysWith: { a, _ in a }), seen = Set<String>()
    func go(_ v: TokenValue, _ path: [String], _ type: String?, _ deep: Int) {
      guard let l = v.object, deep < 60 else { return }; let type = v["$type"]?.text ?? type
      if let x = v["$value"] {
        let own = v["$extensions"]?[Modes.mark], fig = v["$extensions"]; let clean = path.map(Self.clean).filter { !$0.isEmpty }, name = clean.joined(separator: "/"); guard !clean.isEmpty, seen.insert(name).inserted else { return }     // of two with one name the first counts
        guard let k = kind(fig?["com.figma.type"]?.text == "boolean" ? "boolean" : type, x) else { if !skipped.contains(name) { skipped.append(name) }; return }
        let i: Int; if let j = at[name] { i = j } else { i = list.count; at[name] = i; list.append(One(path: clean, set: set, kind: k, values: [], note: v["$description"]?.text ?? "", more: nil)) }
        func put(_ m: Int, _ x: TokenValue) { while list[i].values.count <= m { list[i].values.append(nil) }; list[i].values[m] = x }
        if let l = own?["modes"]?.object { for (n, x) in l { let m = sets[set].modes.firstIndex(of: n) ?? { sets[set].modes.append(n); return sets[set].modes.count - 1 }(); put(m, x) }
          // Another program may have changed the value it knows. That one counts, unless ours says more than it could.
          if let f = l.first, let m = sets[set].modes.firstIndex(of: f.0), f.1["color"] == nil, Self.link(f.1) == nil || Self.link(x) != nil { put(m, x) } }
        else { put(mode, fig?["com.figma.aliasData"].map { .object([("$alias", $0), ("$plain", x)]) } ?? x) }
        let scopes = (own?["scopes"] ?? fig?["com.figma.scopes"] ?? (own == nil && fig?["com.figma.variableId"] != nil ? .list([]) : nil))?.list?.compactMap(\.text).map(Modes.scope(in:)), code = (own?["code"] ?? fig?["com.figma.codeSyntax"])?.object, hidden = (own?["hidden"] ?? fig?["com.figma.hiddenFromPublishing"])?.bool
        if scopes != nil || code != nil || hidden != nil { let known = Set(Modes.places(for: k).map(\.code)), s = scopes.map { l in l.contains(Modes.everywhere) ? [Modes.everywhere] : l.filter(known.contains) } ?? [Modes.everywhere]
          list[i].more = .init(scopes: s, code: Dictionary((code ?? []).compactMap { k, v in v.text.flatMap { t in Modes.platforms.first { $0.code.lowercased() == k.lowercased() }.map { ($0.code, t) } } }, uniquingKeysWith: { a, _ in a }), hidden: hidden ?? false, note: "") }
        return }
      for (k, x) in l where !k.hasPrefix("$") || k == "$root" { go(x, k == "$root" ? path : path + [k], type, deep + 1) } }
    go(root, [], nil, 0) }
  /// Marks names of variables can't have.
  static func clean(_ s: String) -> String { s.map { "/.{}".contains($0) ? "-" : String($0) }.joined().trimmingCharacters(in: .whitespaces) }
  static func link(_ v: TokenValue) -> [String]? { guard let s = v.text, s.hasPrefix("{"), s.hasSuffix("}"), s.count > 2 else { return nil }; return s.dropFirst().dropLast().split(separator: ".").map { clean(String($0)) }.filter { $0 != "$root" } }
  /// What a token becomes. For a bare link without a type it is a colour until `settleKinds` has looked where it leads.
  private func kind(_ type: String?, _ v: TokenValue) -> Modes.Kind? {
    switch type { case "color": return .color; case "number", "dimension", "duration": return .number; case "string", "fontFamily": return .text; case "boolean": return .bool
    case "fontWeight": return v.number != nil ? .number : .text
    case nil: if Self.link(v) != nil { return .color }; switch v { case .number: return .number; case .bool: return .bool; case .text(let s): return Self.colour(v) != nil && s.hasPrefix("#") ? .color : Self.size(v) != nil ? .number : .text; case .object: return Self.colour(v) != nil ? .color : Self.size(v) != nil ? .number : nil; default: return nil }
    default: return nil } }
  private mutating func settleKinds() {
    let by = Dictionary(list.indices.map { ("\(list[$0].set) " + list[$0].name, $0) }, uniquingKeysWith: { a, _ in a })
    for i in list.indices { var k = i, n = 0; while n < 32, let l = list[k].values.compactMap({ $0 }).first.flatMap(Self.link), let to = find(l, list[k].set, by) { k = to; n += 1 }; if k != i { list[i].kind = list[k].kind } } }
  private func find(_ l: [String], _ set: Int, _ by: [String: Int]) -> Int? {
    if let f = l.first, l.count > 1 { for (k, s) in sets.enumerated() where s.top.map(Self.clean) == f { if let i = by["\(k) " + l.dropFirst().joined(separator: "/")] { return i } } }; return by["\(set) " + l.joined(separator: "/")] ?? sets.indices.lazy.compactMap { by["\($0) " + l.joined(separator: "/")] }.first }

  // MARK: Values
  /// Red, green and blue of a hue in degrees, and saturation and lightness in percent.
  private static func hsl(_ c: [CGFloat]) -> [CGFloat] {
    let h = (c[0].truncatingRemainder(dividingBy: 360) + 360).truncatingRemainder(dividingBy: 360) / 30, s = min(max(c[1] / 100, 0), 1), l = min(max(c[2] / 100, 0), 1), a = s * min(l, 1 - l)
    return [0, 8, 4].map { n in let k = (n + h).truncatingRemainder(dividingBy: 12); return min(max(l - a * max(-1, min(k - 3, 9 - k, 1)), 0), 1) } }
  static func colour(_ v: TokenValue) -> [CGFloat]? {
    func hex(_ s: String) -> [CGFloat]? { var h = s.hasPrefix("#") ? String(s.dropFirst()) : ""; if h.count == 3 || h.count == 4 { h = h.map { "\($0)\($0)" }.joined() }; guard h.count == 6 || h.count == 8, let n = UInt64(h, radix: 16) else { return nil }; let w = h.count == 8 ? n : n << 8 | 255; return [24, 16, 8, 0].map { CGFloat(w >> $0 & 255) / 255 } }
    if let s = v.text { if let c = hex(s) { return c }; guard let a = s.firstIndex(of: "("), s.hasSuffix(")"), s.lowercased().hasPrefix("rgb") else { return nil }; let l = s[s.index(after: a)...].dropLast().split { ", /".contains($0) }; guard l.count == 3 || l.count == 4 else { return nil }
      let n = l.enumerated().compactMap { i, x in x.hasSuffix("%") ? Double(x.dropLast()).map { $0 / 100 } : Double(x).map { i < 3 ? $0 / 255 : $0 } }; return n.count == l.count ? (n + (n.count == 3 ? [1] : [])).map { CGFloat(min(max($0, 0), 1)) } : nil }
    let a = CGFloat(min(max(v["alpha"]?.number ?? 1, 0), 1)), spare = v["hex"]?.text.flatMap(hex); guard let l = v["components"]?.list else { return spare.map { Array($0.prefix(3)) + [a] } }; let n = l.map { CGFloat($0.number ?? 0) }; guard n.count == 3 else { return spare.map { Array($0.prefix(3)) + [a] } }
    if v["colorSpace"]?.text == "srgb" { return n.map { min(max($0, 0), 1) } + [a] }; if v["colorSpace"]?.text == "hsl" { return hsl(n) + [a] }; if let spare { return Array(spare.prefix(3)) + [a] }
    let names: [String: CFString] = ["display-p3": CGColorSpace.displayP3, "srgb-linear": CGColorSpace.linearSRGB, "rec2020": CGColorSpace.itur_2020, "a98-rgb": CGColorSpace.adobeRGB1998, "prophoto-rgb": CGColorSpace.rommrgb]
    guard let s = v["colorSpace"]?.text.flatMap({ names[$0] }).flatMap(CGColorSpace.init(name:)), let to = CGColorSpace(name: CGColorSpace.sRGB), let c = CGColor(colorSpace: s, components: n + [a])?.converted(to: to, intent: .defaultIntent, options: nil)?.components, c.count == 4 else { return nil }; return c.map { min(max($0, 0), 1) } }
  /// 12, "12px", "1.5rem" or { value, unit }. One rem is 16, and times are in seconds.
  static func size(_ v: TokenValue) -> Double? {
    if let d = v.number { return d }; if let d = v["value"]?.number { return d * (v["unit"]?.text == "rem" ? 16 : v["unit"]?.text == "ms" ? 0.001 : 1) }
    guard let s = v.text?.trimmingCharacters(in: .whitespaces) else { return nil }; for (u, k) in [("rem", 16.0), ("px", 1), ("ms", 0.001), ("s", 1), ("%", 1), ("", 1)] where s.hasSuffix(u) { if let d = Double(s.dropLast(u.count)) { return d * k } }; return nil }

  /// Makes the variables, in sets of their own or in one that is there. There, variables with the same names take the new values, and modes with the same names go together.
  public func apply(to m: Modes, into: GUID? = nil) throws -> (step: Step, sets: [GUID], made: Int, changed: Int, lost: Int) {
    let scene = m.scene, old = m.groups(items: true, empty: true); if into != nil, sets.count > 1 { throw Refusal(message: "This file has \(sets.count) collections, so they come in as collections of their own") }
    let look = Modes.Finder(m); var ids: [GUID] = [], made = 0, changed = 0, lost = 0
    let step = try scene.recorded {
      var homes: [GUID] = [], modes: [[GUID]] = [], known: [String: GUID] = [:], all: [GUID?] = Array(repeating: nil, count: list.count), taken = Set(old.map(\.name)), fresh: [(set: GUID, l: [Modes.New])] = [], later: [(GUID, Modes.Value, GUID)] = [], touched = Set<GUID>()
      for h in sets { var id = into ?? 0
        if into == nil { var n = h.name.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty ? "Variables" : h.name, k = 2; while !taken.insert(n).inserted { n = "\(h.name) \(k)"; k += 1 }; id = try m.addSet(n, modes: m.unique(h.modes)).1; modes.append(m.modes(of: id).map(\.id)) }
        // One mode without a name of its own goes to the first one.
        else { modes.append(try h.modes.enumerated().map { i, n in if let x = m.modes(of: id).first(where: { Scene.alike($0.name, n) }) { return x.id }; if h.modes.count == 1, n == "Mode 1" { return m.modes(of: id)[0].id }; return try m.addMode(n, to: id).1 }) }
        homes.append(id); ids.append(id) }
      for (k, h) in homes.enumerated() { for x in m.members(h) { known["\(k) " + x.v.name] = x.id } }; let there = Set(known.values)
      for i in list.indices { all[i] = known["\(list[i].set) " + list[i].name] ?? m.nextID() }
      let by = Dictionary(list.indices.map { ("\(list[$0].set) " + list[$0].name, $0) }, uniquingKeysWith: { a, _ in a })
      /// In these files first, then among the variables of the design: with the name of the set in front, or in the same set.
      func target(_ l: [String], _ set: Int) -> (id: GUID, kind: Modes.Kind)? {
        if let i = find(l, set, by) { return (all[i]!, list[i].kind) }; let rest = l.dropFirst().joined(separator: "/"), whole = l.joined(separator: "/")
        for g in old where TokenFile.clean(g.name) == l.first { if let v = g.items.first(where: { $0.name == rest }) { return (v.id, v.kind) } }; if let into, let v = old.first(where: { $0.id == into })?.items.first(where: { $0.name == whole }) { return (v.id, v.kind) }; return nil }
      func value(_ x: TokenValue?, _ kind: Modes.Kind, _ set: Int) -> Modes.Value? {
        guard let x, x != .null else { return nil }; if let a = x["$alias"] { if let g = look.find(a, kind) { return .link(g) }; return value(x["$plain"], kind, set) }; if let l = TokenFile.link(x) { guard let t = target(l, set), t.kind == kind else { lost += 1; return nil }; return .link(t.id) }
        switch kind { case .color: if let c = x["color"], let o = x["opacity"], let a = value(c, .color, set), let b = value(o, .number, set) { return .formula(.tint(a, b)) }; return TokenFile.colour(x).map { .color($0) }
        case .number: return TokenFile.size(x).map { .number($0) }; case .bool: return (x.bool ?? x.number.map { $0 != 0 }).map { .bool($0) }
        case .text: return (x.text ?? x.list?.first?.text ?? x.number.map(Modes.plain)).map { .text($0) }
        case .timing, .easing: return nil } }
      for (k, h) in homes.enumerated() {
        let place = m.modes(of: h).map(\.id); var new: [Modes.New] = [], late: [(GUID, Modes.Value, GUID)] = []
        for i in list.indices where list[i].set == k { let t = list[i], id = all[i]!; var v = [Modes.Value?](repeating: nil, count: place.count); for (n, x) in t.values.enumerated() where n < modes[k].count { if let p = place.firstIndex(of: modes[k][n]) { v[p] = value(x, t.kind, k) } }
          if there.contains(id) { guard m.variable(id)?.kind == t.kind else { throw Refusal(message: "“\(t.name)” holds something else in this collection") }; for (p, x) in v.enumerated() { if let x { late.append((id, x, place[p])) } } }
          else { new.append(Modes.New(t.name, t.kind, v, note: t.note, id: id).with(try t.more.map(m.fields) ?? [:])) } }
        made += new.count; if !new.isEmpty { fresh.append((h, new)) }; later += late }
      // They may follow each other from set to set, so that is looked at once all of them are there.
      for f in fresh { _ = try m.add(f.l, to: f.set, check: false) }; for v in fresh.flatMap(\.l) { for case let x? in v.values { try m.allow(v.id!, v.kind, x) } }
      for mode in Set(later.map(\.2)) { let r = try m.assign(later.filter { $0.2 == mode }.map { x in (x.0, x.1, x.1.leads.isEmpty ? nil : m.variable(x.0)?.set.flatMap { m.shown(x.0, set: $0, mode: mode) }) }, mode: mode); touched.formUnion(r.changed); lost += r.lost }; changed = touched.count }
    return (step, ids, made, changed, lost) }
}
