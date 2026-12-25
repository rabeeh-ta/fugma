import Foundation
import CoreGraphics

/// Everything about a variable besides its name and values: where it is offered, what it is called in code, and whether others get to see it.
extension Modes {
  /// Both are written, as other programs do it.
  static let notes = ["description", "symbolDescription"]
  /// A place where a variable can be offered.
  public struct Use: Sendable { public let code: String, title: String, kinds: [Kind]; /// The wider one that has it too.
    public let within: String?
    /// The words over a few boxes that belong together but have no code of their own.
    public var under: String? = nil }
  public static let everywhere = "ALL_SCOPES"
  public static let places: [Use] = [
    .init(code: "ALL_FILLS", title: "Fill", kinds: [.color], within: nil), .init(code: "FRAME_FILL", title: "Frame fill", kinds: [.color], within: "ALL_FILLS"), .init(code: "SHAPE_FILL", title: "Shape fill", kinds: [.color], within: "ALL_FILLS"), .init(code: "TEXT_FILL", title: "Text fill", kinds: [.color], within: "ALL_FILLS"),
    .init(code: "STROKE", title: "Stroke", kinds: [.color], within: nil), .init(code: "EFFECT_COLOR", title: "Effects", kinds: [.color], within: nil),
    .init(code: "CORNER_RADIUS", title: "Corner radius", kinds: [.number], within: nil), .init(code: "WIDTH_HEIGHT", title: "Width and height", kinds: [.number], within: nil), .init(code: "GAP", title: "Gap and padding", kinds: [.number], within: nil), .init(code: "STROKE_FLOAT", title: "Stroke", kinds: [.number], within: nil), .init(code: "COLOR_OPACITY", title: "Of a color variable", kinds: [.number], within: nil, under: "Opacity"), .init(code: "OPACITY", title: "Of a layer", kinds: [.number], within: nil, under: "Opacity"), .init(code: "EFFECT_FLOAT", title: "Effects", kinds: [.number], within: nil),
    .init(code: "FONT_SIZE", title: "Font size", kinds: [.number], within: nil), .init(code: "LINE_HEIGHT", title: "Line height", kinds: [.number], within: nil), .init(code: "LETTER_SPACING", title: "Letter spacing", kinds: [.number], within: nil), .init(code: "PARAGRAPH_SPACING", title: "Paragraph spacing", kinds: [.number], within: nil), .init(code: "PARAGRAPH_INDENT", title: "Paragraph indent", kinds: [.number], within: nil),
    .init(code: "TEXT_CONTENT", title: "Text content", kinds: [.text, .number], within: nil), .init(code: "FONT_FAMILY", title: "Font family", kinds: [.text], within: nil), .init(code: "FONT_STYLE", title: "Font weight or style", kinds: [.text, .number], within: nil)]
  /// The places a kind can be offered in. Switches only have one use, so there is nothing to choose.
  public static func places(for k: Kind) -> [Use] { places.filter { $0.kinds.contains(k) } }
  /// The names code can go by.
  public static let platforms: [(code: String, title: String)] = [("WEB", "Web"), ("ANDROID", "Android"), ("iOS", "iOS")]

  public struct Details: Equatable, Sendable {
    /// Codes of `places`. Everywhere when it has `everywhere`, nowhere when it is empty.
    public var scopes: [String], code: [String: String], hidden: Bool, note: String
    public var isEverywhere: Bool { scopes.contains(Modes.everywhere) } }
  private func names(_ type: String) -> [Int: String] { scene.doc.schema.index[type].map { Dictionary(scene.doc.schema.defs[$0].fields.map { ($0.id, $0.name) }, uniquingKeysWith: { a, _ in a }) } ?? [:] }
  private func scopes(_ d: Data?) -> [String]? { let n = names("VariableScope"); return d.flatMap { d in (try? scene.read(d) { r in try r.list { try $0.varuint() } })?.compactMap { n[$0] } } }
  public func details(_ g: GUID) -> Details? {
    guard let i = scene.byGUID[g], let v = variable(g), let f = try? scene.own(i) else { return nil }; var code: [String: String] = [:]; let n = names("CodeSyntaxPlatform")
    for e in (try? scene.items("CodeSyntaxMapEntry", f["codeSyntax"].flatMap { try? scene.fields("CodeSyntaxMap", $0)["entries"] })) ?? [] { guard let x = try? scene.fields("CodeSyntaxMapEntry", e), let t = x["value"].flatMap({ try? scene.read($0) { try $0.string() } }) else { continue }; if let k = n[x["platform"].flatMap { try? scene.read($0) { try $0.varuint() } } ?? 0], !t.isEmpty { code[k] = t } }
    return Details(scopes: scopes(f["variableScopes"]) ?? [Self.everywhere], code: code, hidden: f["isPublishable"].map { $0 == Data([0]) } ?? false, note: v.note) }
  /// Fields of a record that go along when it is made again somewhere.
  func extras(_ i: Int) throws -> [String: Data] { try scene.own(i).filter { ["variableScopes", "codeSyntax", "isPublishable"].contains($0.key) } }
  func fields(_ d: Details) throws -> [String: Data] {
    var f: [String: Data] = ["variableScopes": scoped(d.scopes), "isPublishable": Data([d.hidden ? 0 : 1])]; if let c = try syntax(d.code) { f["codeSyntax"] = c }; return f }
  private func scoped(_ l: [String]) -> Data { let on = l.contains(Self.everywhere) ? [Self.everywhere] : l; return encoded(list: on.map { scene.enumeration("VariableScope", $0) }) }
  private func syntax(_ l: [String: String]) throws -> Data? {
    let all = try Self.platforms.compactMap { p in try l[p.code].flatMap { t in t.isEmpty ? nil : try full("CodeSyntaxMapEntry", ["platform": scene.enumeration("CodeSyntaxPlatform", p.code), "value": encoded(text: t)]) } }; return all.isEmpty ? nil : try full("CodeSyntaxMap", ["entries": encoded(list: all)]) }

  /// Whether a variable is offered for one use, such as "STROKE". Everything that asks before offering one asks this.
  public func offered(_ g: GUID, for use: String) -> Bool {
    guard let i = scene.byGUID[g], let d = (try? scene.own(i))?["variableScopes"], let l = scopes(d) else { return true }
    if l.contains(Self.everywhere) || l.contains(use) { return true }; return Self.places.first { $0.code == use }?.within.map(l.contains) ?? false }
  /// Where these are offered. An empty list: nowhere, they are only there for others to follow.
  public func offer(_ l: [GUID], in use: [String]) throws -> Step {
    let all = try l.map { try mine($0) }; for m in all where !use.contains(Self.everywhere) { let had = try scopes(scene.own(m.i)["variableScopes"]) ?? []; for u in use { guard Self.places(for: m.v.kind).contains(where: { $0.code == u }) || had.contains(u) else { throw Refusal(message: "“\(m.v.name)” can't be used for that") } } }
    guard scene.knows("NodeChange", "variableScopes") else { throw Refusal(message: "This file is too old for that") }; return try work { s in for m in all { try amend(m.i, ["variableScopes": scoped(use)], s) }; return l } }
  /// What it is called in code on one platform. Empty takes the name away.
  public func code(_ g: GUID, _ platform: String, _ text: String) throws -> Step {
    let m = try mine(g); guard scene.knows("NodeChange", "codeSyntax"), names("CodeSyntaxPlatform").values.contains(platform) else { throw Refusal(message: "This file is too old for that") }
    var l = details(g)?.code ?? [:]; let t = text.trimmingCharacters(in: .whitespacesAndNewlines); guard l[platform, default: ""] != t else { return Step() }; l[platform] = t; let all = try syntax(l); return try work { s in try amend(m.i, ["codeSyntax": all], s); return [g] } }
  /// Kept out of what others get when the file is published as a library.
  public func hide(_ l: [GUID], _ on: Bool) throws -> Step { let all = try l.map { try mine($0) }; return try work { s in for m in all { try amend(m.i, ["isPublishable": Data([on ? 0 : 1])], s) }; return l } }

  /// The same set again, right behind it, with everything in it. What followed a variable of the set follows the new one.
  public func duplicate(set g: GUID) throws -> (Step, GUID) {
    let all = scene.records(of: "VARIABLE_SET").map { scene.guid(of: $0) }, taken = Set(all.compactMap(name)), base = name(g) ?? "Set", m = modes(of: g), l = members(g); guard !m.isEmpty else { throw Refusal(message: "That collection isn't there any more") }; var n = 2; while taken.contains("\(base) \(n)") { n += 1 }
    var id: GUID = 0
    let s = try scene.recorded { let made = try addSet("\(base) \(n)", modes: unique(m.map(\.name))); id = made.1; let new = Dictionary(uniqueKeysWithValues: l.map { ($0.id, nextID()) })
      func moved(_ v: Value) -> Value { switch v { case .link(let to): .link(new[to] ?? to); case .formula(let f): v.leads.contains { new[$0] != nil } && f.tint != nil ? .formula(.tint(moved(f.tint!.color), moved(f.tint!.percent))) : v; default: v } }
      _ = try add(l.map { x in New(x.v.name, x.v.kind, m.map { q in x.v.values.first { $0.mode == q.id }.map { moved($0.value) } }, note: x.v.note, id: new[x.id]).with(try extras(x.i)) }, to: id)
      let order = scene.records(of: "VARIABLE_SET").filter { !scene.isGone($0) }.sorted { scene.heads[$0].order.utf8.lexicographicallyPrecedes(scene.heads[$1].order.utf8) }.map { scene.guid(of: $0) }.filter { $0 != id }
      if let k = order.firstIndex(of: g), k + 1 < order.count { _ = try move(set: id, before: order[k + 1]) } }
    return (s, id) }
  /// Names of modes, each one only once.
  func unique(_ l: [String]) -> [String] { var seen = Set<String>(); return l.enumerated().map { i, s in let b = s.trimmingCharacters(in: .whitespaces).isEmpty ? "Mode \(i + 1)" : s.trimmingCharacters(in: .whitespaces); var t = b, n = 2; while !seen.insert(t).inserted { t = "\(b) \(n)"; n += 1 }; return t } }
}
extension Modes.New { func with(_ f: [String: Data]) -> Modes.New { var o = self; o.more = f; return o } }
