import Foundation
import CoreGraphics

/// All there is to say about a variable to someone who builds the design.
public struct VariableStory: Sendable {
  /// One variable on the way to the value: its name, and the mode it was looked up in when its collection has several.
  public struct Hop: Equatable, Sendable { public let id: GUID, name: String, mode: String? }
  public let id: GUID, name: String, kind: Modes.Kind, note: String, collection: String, library: Bool
  /// The modes of its collection, and the one that is shown.
  public let modes: [(id: GUID, name: String)], mode: GUID?
  /// The variables it follows, one after the other. Empty when the value is its own.
  public let chain: [Hop]
  /// The value at the end, and in words. nil when it can't be worked out here.
  public let value: Modes.Value?, text: String
  /// Where it can be used, in words, and what it is called in code.
  public let scopes: [String], code: [(title: String, text: String)]
}
extension Modes {
  /// `mode`: another one than is in force at `n`. Needs the document.
  public func story(_ g: GUID, mode: GUID? = nil, at n: Node? = nil) -> VariableStory? {
    var way = picks(at: n); guard isVariable(g), let v = variable(g), !v.gone else { return nil }; let l = v.set.map { modes(of: $0) } ?? []; if let s = v.set, let m = mode, l.contains(where: { $0.id == m }) { way[s] = m }
    func now(_ v: Variable) -> (GUID?, Value?) { let l = v.set.map { modes(of: $0) } ?? [], m = v.set.flatMap { way[$0] }.flatMap { m in l.contains { $0.id == m } ? m : nil } ?? l.first?.id; return (m, (v.values.first { $0.mode == m } ?? v.values.first { $0.mode == l.first?.id } ?? v.values.first)?.value) }
    let (m, first) = now(v); var chain: [VariableStory.Hop] = [], next = first, seen: Set<GUID> = [g]
    while case .link(let to)? = next, seen.insert(to).inserted, chain.count < 32 { guard let x = variable(to), !x.gone else { chain.append(.init(id: to, name: "Missing variable", mode: nil)); break }
      let (k, y) = now(x), names = x.set.map { modes(of: $0) } ?? []; chain.append(.init(id: to, name: x.name, mode: names.count > 1 ? names.first { $0.id == k }?.name : nil)); next = y }
    let a = about(g, way), d = details(g), all = d?.scopes ?? [], places = Self.places(for: v.kind); func title(_ c: String) -> String? { places.first { $0.code == c }?.title }
    let scopes = v.kind == .bool ? ["Visibility"] : all.contains(Self.everywhere) ? ["Everywhere"] : all.compactMap(title), code = Self.platforms.compactMap { p in d?.code[p.code].flatMap { $0.isEmpty ? nil : (title: p.title, text: $0) } }
    return VariableStory(id: g, name: v.name, kind: v.kind, note: v.note, collection: a?.setName ?? "", library: v.library, modes: l, mode: m, chain: chain, value: a?.value, text: a?.text ?? "", scopes: scopes.isEmpty ? ["Nowhere"] : scopes, code: code.contains { $0.title == "Web" } ? code : [(title: "Web", text: "var(" + Specs.cssName(v.name) + ")")] + code) }

  /// Variables that are worth exactly this and are offered for the place: the ones that could stand there instead. Those of the file come first.
  public func suggestions(for v: Value, use: String?, at n: Node?, _ pause: () -> Void = {}) -> [Choice] {
    func bytes(_ c: [CGFloat]) -> [Int] { (c + (c.count < 4 ? [1] : [])).map { Int((min(max($0, 0), 1) * 255).rounded()) } }; let kind: Kind; switch v { case .color: kind = .color; case .number: kind = .number; case .text: kind = .text; case .bool: kind = .bool; default: return [] }
    return Self.fitting(choices([kind], at: n, pause), for: use).filter { c in guard !c.about.gone, let w = c.about.value else { return false }
      switch (w, v) { case (.color(let a), .color(let b)): return bytes(a) == bytes(b); case (.number(let a), .number(let b)): return abs(a - b) < 0.0005; case (.text(let a), .text(let b)): return a == b; case (.bool(let a), .bool(let b)): return a == b; default: return false } } }
}
