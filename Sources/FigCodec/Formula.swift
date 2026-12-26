import Foundation
import CoreGraphics

/// A value that is worked out from others, such as a colour at half its opacity. Kept as the file stores it, whether it can be worked out here or not.
public struct Formula: Equatable, Sendable {
  /// What the format calls it.
  public let name: String, args: [Modes.Value]
  /// The whole value as it was read. Nil for one made here.
  let raw: Data?, whole: Bool
  public static func == (a: Formula, b: Formula) -> Bool { a.name == b.name && a.args == b.args && (a.whole && b.whole || a.raw == b.raw) }
  init(_ name: String, _ args: [Modes.Value], raw: Data? = nil, whole: Bool = true) { self.name = name; self.args = args; self.raw = raw; self.whole = whole }
  /// One of the functions the format has, by its name there.
  public static func of(_ name: String, _ args: [Modes.Value]) -> Formula { Formula(name, args) }
  /// A colour, by itself or another variable's, at an opacity from 0 to 100.
  public static func tint(_ c: Modes.Value, _ percent: Modes.Value) -> Formula { Formula("COMPOSE_COLOR", [c, percent]) }
  /// The colour and the opacity of one of those.
  public var tint: (color: Modes.Value, percent: Modes.Value)? { name == "COMPOSE_COLOR" && args.count == 2 && whole ? (args[0], args[1]) : nil }

  /// The functions that `result` knows.
  static let known: Set = ["COMPOSE_COLOR", "ADDITION", "SUBTRACTION", "MULTIPLY", "DIVIDE", "NEGATE", "EQUALS", "NOT_EQUAL", "LESS_THAN", "LESS_THAN_OR_EQUAL", "GREATER_THAN", "GREATER_THAN_OR_EQUAL", "AND", "OR", "NOT", "IS_TRUTHY", "TERNARY", "STRINGIFY"]
  /// What comes out of known values. Nil for what isn't understood, which then stays as it is.
  func result(_ v: [Modes.Value]) -> Modes.Value? {
    func num(_ i: Int) -> Double? { if v.indices.contains(i), case .number(let d) = v[i] { d } else { nil } }
    func yes(_ i: Int) -> Bool? { if v.indices.contains(i), case .bool(let b) = v[i] { b } else { nil } }
    func truthy(_ x: Modes.Value) -> Bool? { switch x { case .bool(let b): b; case .number(let d): d != 0; case .text(let s): !s.isEmpty; default: nil } }
    // The file keeps numbers with about seven digits, so 0.1 + 0.2 is 0.3.
    func equal(_ a: Modes.Value, _ b: Modes.Value) -> Bool { if case .number(let x) = a, case .number(let y) = b { return Float(x) == Float(y) }; return a == b }
    func fine(_ d: Double) -> Modes.Value? { d.isFinite ? .number(d) : nil }
    func sum(_ f: (Double, Double) -> Double) -> Modes.Value? { guard v.count > 1 else { return nil }; var t: Double?; for i in v.indices { guard let d = num(i) else { return nil }; t = t.map { f($0, d) } ?? d }; return t.flatMap(fine) }
    func than(_ f: (Double, Double) -> Bool) -> Modes.Value? { guard v.count == 2, let a = num(0), let b = num(1) else { return nil }; return .bool(f(a, b)) }
    switch name {
    case "COMPOSE_COLOR": guard v.count == 2, case .color(let c) = v[0], let p = num(1) else { return nil }; return .color([c[0], c[1], c[2], (c.count > 3 ? c[3] : 1) * CGFloat(min(max(p / 100, 0), 1))])
    // A number can be added to a text, in either order. https://help.figma.com/hc/en-us/articles/15253194385943
    case "ADDITION": let words = v.compactMap { switch $0 { case .text(let s): s; case .number(let d): Modes.plain(d); default: nil } }
      return words.count == v.count && v.count > 1 && v.contains { if case .text = $0 { true } else { false } } ? .text(words.joined()) : sum(+)
    case "SUBTRACTION": return sum(-)
    case "MULTIPLY": return sum(*)
    case "DIVIDE": return sum(/)
    case "NEGATE": return v.count == 1 ? num(0).flatMap { fine(-$0) } : nil
    case "EQUALS": return v.count == 2 ? .bool(equal(v[0], v[1])) : nil
    case "NOT_EQUAL": return v.count == 2 ? .bool(!equal(v[0], v[1])) : nil
    case "LESS_THAN": return than(<)
    case "LESS_THAN_OR_EQUAL": return than(<=)
    case "GREATER_THAN": return than(>)
    case "GREATER_THAN_OR_EQUAL": return than(>=)
    case "AND": let l = v.indices.compactMap(yes); return l.count == v.count && l.count > 1 ? .bool(!l.contains(false)) : nil
    case "OR": let l = v.indices.compactMap(yes); return l.count == v.count && l.count > 1 ? .bool(l.contains(true)) : nil
    case "NOT": return v.count == 1 ? yes(0).map { .bool(!$0) } : nil
    case "IS_TRUTHY": return v.count == 1 ? truthy(v[0]).map { .bool($0) } : nil
    case "TERNARY": return v.count == 3 ? truthy(v[0]).map { $0 ? v[1] : v[2] } : nil
    case "STRINGIFY": guard v.count == 1 else { return nil }; switch v[0] { case .text: return v[0]; case .bool(let b): return .text(b ? "true" : "false"); case .number(let d): return .text(Modes.plain(d)); default: return nil }
    default: return nil } }
  private static let signs = ["ADDITION": "+", "SUBTRACTION": "−", "MULTIPLY": "×", "DIVIDE": "÷", "EQUALS": "=", "NOT_EQUAL": "≠", "LESS_THAN": "<", "LESS_THAN_OR_EQUAL": "≤", "GREATER_THAN": ">", "GREATER_THAN_OR_EQUAL": "≥", "AND": "and", "OR": "or"]
  /// "Neutral/9 at 50%", "gap × 2", or just "Formula". `say` writes one of the values in it.
  func text(_ say: (Modes.Value) -> String) -> String {
    guard whole else { return "Formula" }
    if let t = tint { if case .number(let p) = t.percent { return "\(say(t.color)) at \(Modes.plain(p))%" }; return "\(say(t.color)) at \(say(t.percent))" }
    if let s = Self.signs[name], args.count > 1 { return args.map(say).joined(separator: " \(s) ") }
    if name == "NEGATE", args.count == 1 { return "−" + say(args[0]) }; if name == "NOT", args.count == 1 { return "not " + say(args[0]) }
    if name == "TERNARY", args.count == 3 { return "\(say(args[0])) ? \(say(args[1])) : \(say(args[2]))" }
    return "Formula" }
}

extension Modes.Value {
  /// Stands for one in a form that can't be read.
  static let unread = Modes.Value.formula(Formula("", [], whole: false))
  /// Whether all of it can be read and has functions that are known here.
  public var isRead: Bool { if case .formula(let f) = self { return f.whole && Formula.known.contains(f.name) && f.args.allSatisfy(\.isRead) }; return true }
  /// The variables it takes its value from, directly.
  /// Whether a layer that follows this shows: yes or no, or the words "true" and "false". Other words decide nothing.
  public var shows: Bool? { switch self { case .bool(let b): return b; case .text(let s): switch s.trimmingCharacters(in: .whitespaces).lowercased() { case "true": return true; case "false": return false; default: return nil }; default: return nil } }
  public var leads: [GUID] { switch self { case .link(let g): [g]; case .formula(let f): f.args.flatMap(\.leads); default: [] } }
}

extension Modes {
  static func plain(_ d: Double) -> String { let r = d.rounded(); return r == d && abs(d) < 1e15 ? String(Int(d)) : String(format: "%.6g", d) }
  /// Takes apart what an expression holds. `d` is the whole value with its types, kept for writing it back.
  func formula(_ e: Data, _ d: Data, _ depth: Int) -> Formula {
    let f = (try? scene.fields("Expression", e)) ?? [:], code = f["expressionFunction"].flatMap { try? scene.read($0) { try $0.varuint() } }
    let name = scene.doc.schema.index["ExpressionFunction"].flatMap { t in scene.doc.schema.defs[t].fields.first { $0.id == code ?? 0 }?.name } ?? ""
    let raw = (try? scene.items("VariableData", f["expressionArguments"])) ?? [], args = depth < 12 ? raw.compactMap { value($0, depth + 1) } : []
    return Formula(name, args, raw: d, whole: args.count == raw.count && !raw.isEmpty) }
  /// The bytes of a formula: the ones it was read with, or new ones the way other programs write them.
  func stored(_ f: Formula, _ kind: Kind) throws -> Data {
    if let r = f.raw { return r }; guard let t = f.tint, kind == .color else { throw Refusal(message: "That variable holds something else") }
    func has(_ e: String, _ n: String) -> Bool { scene.doc.schema.index[e].flatMap { scene.doc.schema.defs[$0].id(n) } != nil }
    guard has("ExpressionFunction", f.name), has("VariableDataType", "EXPRESSION"), scene.knows("VariableAnyValue", "expressionValue") else { throw Refusal(message: "This file is too old for colors worked out from others") }
    if case .number(let p) = t.percent { guard p.isFinite, p >= 0, p <= 100 else { throw Refusal(message: "An opacity goes from 0 to 100") } }
    let e = try full("Expression", ["expressionFunction": scene.enumeration("ExpressionFunction", f.name), "expressionArguments": encoded(list: [stored(t.color, .color), stored(t.percent, .number)])])
    return try full("VariableData", ["value": full("VariableAnyValue", ["expressionValue": e]), "dataType": scene.enumeration("VariableDataType", "EXPRESSION"), "resolvedDataType": scene.enumeration("VariableResolvedDataType", "COLOR")]) }

  /// Colours whose opacity is worked out from this number, however indirectly.
  func faded(by g: GUID) -> [GUID] { faded(by: [g]) }
  func faded(by l: Set<GUID>) -> [GUID] {
    let all = scene.records(of: "VARIABLE").map { scene.guid(of: $0) }; guard all.contains(where: { variable($0)?.values.contains { if case .formula = $0.value { true } else { false } } == true }) else { return [] }
    var seen = l, more = true
    while more { more = false; for k in all where !seen.contains(k) { if variable(k)?.values.contains(where: { $0.value.leads.contains { seen.contains($0) } }) == true { seen.insert(k); more = true } } }
    return seen.filter { variable($0)?.kind == .color } }

  // MARK: About one variable
  /// What a person wants to know about a variable: where it is, whose it is, and what it is worth.
  public struct About: Sendable {
    public let id: GUID, set: GUID?, kind: Kind
    /// The whole name, its groups, and its last part.
    public let name: String, group: String, short: String
    public let setName: String, library: Bool, gone: Bool
    /// "Theme Tokens", or "Theme Tokens, from a library" when that has to be said.
    public var home: String { Modes.home(setName, library) }
    /// The value where it was asked for, and in words: "#22AA66 50%", "12", "Yes". Empty when it can't be worked out.
    public let value: Value?, text: String
    /// What it takes its value from, when it does: "Neutral/9", "Neutral/9 at 50%".
    public let source: String?
    /// The mode in force there, when its set has several.
    public let mode: String?
    public let note: String
  }
  /// `at`: with the modes in force at this layer. Without it, with the first ones. Needs the document, see `Engine.sync`.
  public func about(_ g: GUID, at n: Node? = nil) -> About? {
    about(g, picks(at: n)) }
  /// The modes in force at a layer.
  func picks(at n: Node?) -> [GUID: GUID] {
    var picks: [GUID: GUID] = [:], k = n
    while let q = k { if let m = q.p.type == "CANVAS" ? (q.p.modes ?? [:]).merging(look, uniquingKeysWith: { $1 }) : q.p.modes { picks.merge(m) { a, _ in a } }; k = q.parent }; return picks }
  func about(_ g: GUID, _ picks: [GUID: GUID]) -> About? {
    guard let v = variable(g) else { return nil }
    let l = v.set.map { modes(of: $0) } ?? [], mode = v.set.flatMap { picks[$0] } ?? l.first?.id, own = (v.values.first { $0.mode == mode } ?? v.values.first { $0.mode == l.first?.id } ?? v.values.first)?.value, worth = follow(g, picks), cut = v.name.lastIndex(of: "/")
    var from: String?; if let own, !own.leads.isEmpty { from = say(own) } else if case .formula? = own { from = "Formula" }
    return About(id: g, set: v.set, kind: v.kind, name: v.name, group: cut.map { String(v.name[..<$0]) } ?? "", short: cut.map { String(v.name[v.name.index(after: $0)...]).trimmingCharacters(in: .whitespaces) } ?? v.name, setName: v.set.flatMap(name) ?? "", library: v.library, gone: v.gone, value: worth, text: worth.map(say) ?? "", source: from, mode: l.count > 1 ? l.first { $0.id == mode }?.name : nil, note: v.note) }
  /// A value in words. Links and formulas are told by the names of the variables in them.
  public func say(_ v: Value) -> String { Self.say(v) { name($0).map(Self.brief) ?? "Missing variable" } }
  /// The last two parts of a path: enough to know it by.
  public static func brief(_ s: String) -> String { s.split(separator: "/").suffix(2).map { $0.trimmingCharacters(in: .whitespaces) }.joined(separator: "/") }
  public static func say(_ v: Value, _ name: (GUID) -> String) -> String {
    switch v {
    case .color(let c): let h = c.prefix(3).map { String(format: "%02X", Int((min(max($0, 0), 1) * 255).rounded())) }.joined(), a = c.count > 3 ? c[3] : 1; return "#" + h + (a < 0.995 ? " \(plain((Double(a) * 1000).rounded() / 10))%" : "")
    case .number(let d): return plain(d)
    case .text(let s): return s
    case .bool(let b): return b ? "Yes" : "No"
    case .motion(let m): return m.text
    case .link(let g): return name(g)
    case .formula(let f): return f.text { say($0, name) } } }
}
extension Modes {
  /// For tests: whether every formula of a variable, made anew from what was read, has the bytes the file has.
  public func rewritesSame(_ g: GUID) throws -> Bool { for x in variable(g)?.values ?? [] { if case .formula(let f) = x.value { guard let r = f.raw, let t = f.tint, try stored(.formula(.tint(t.color, t.percent)), .color) == r else { return false } } }; return true }
}
