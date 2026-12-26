import Foundation

/// The settings that several instances have in common: variant properties and other properties of the same name and kind. Those that differ are named apart, so the panel can say Mixed.
public struct SharedSettings {
  /// As on the first instance. Of a variant property only the values that every one of them has.
  public var axes: [VariantAxis] = [], properties: [ComponentProperty] = []
  public var mixedAxes: Set<String> = [], mixed: Set<GUID> = []
  public var isEmpty: Bool { axes.isEmpty && properties.isEmpty } }

extension Scene {
  public func shared(_ l: [Node]) -> SharedSettings {
    var out = SharedSettings(); guard !l.isEmpty, l.allSatisfy({ $0.p.type == "INSTANCE" }) else { return out }; let axes = l.map(variantAxes), props = l.map(properties)
    for a in axes[0] {
      let all = axes.compactMap { $0.first { $0.name == a.name } }; guard all.count == l.count else { continue }; let v = a.values.filter { x in all.allSatisfy { $0.values.contains(x) } }; guard !v.isEmpty else { continue }
      out.axes.append(VariantAxis(name: a.name, values: v, now: a.now)); if all.contains(where: { $0.now != a.now }) { out.mixedAxes.insert(a.name) } }
    var seen = Set<String>()
    for p in props[0] where p.kind != .slot && seen.insert("\(p.kind) \(p.name)").inserted {
      let all = props.compactMap { $0.first { $0.name == p.name && $0.kind == p.kind } }; guard all.count == l.count else { continue }
      // Where they differ no value is the present one, so any of them can be chosen for all.
      let differ = all.contains { $0.value != p.value }; if differ { out.mixed.insert(p.id) } else if p.value == nil, p.kind != .component { continue }
      out.properties.append(differ ? ComponentProperty(id: p.id, name: p.name, kind: p.kind, value: p.kind == .text ? .text("") : p.kind == .bool ? .bool(false) : nil, changed: p.changed) : p) }
    return out }
  /// The instances inside these that show their properties outside, those of one name together, as far as every one of them has it.
  public func sharedInside(_ l: [Node]) -> [(name: String, nodes: [Node])] {
    let all = l.map(exposed); guard let first = all.first else { return [] }; var seen = Set<String>()
    return first.compactMap { k in let name = k.p.name ?? ""; guard seen.insert(name).inserted else { return nil }; let same = all.compactMap { $0.first { $0.p.name == name } }; return same.count == l.count ? (name, same) : nil } }

  /// Sets a variant property on all of them, each within its own component set.
  public func turn(_ l: [Node], _ axis: String, _ value: String) throws -> Step {
    let to = try l.map { n in guard let i = variant(n, axis, value) else { throw Refusal(message: "No variant has \(axis) set to \(value)") }; return i }
    return try recorded { for (n, i) in Swift.zip(l, to) where component(of: n) != i { _ = try swap(n, to: i) } } }
  /// Sets a property on all of them. `p` is that of the first one; the others have it under its name.
  public func setShared(_ l: [Node], _ p: ComponentProperty, _ v: Value) throws -> Step {
    try recorded { for n in l { if let q = properties(n).first(where: { $0.name == p.name && $0.kind == p.kind }), q.value != v { _ = try setProperty(n, q.id, v) } } } }
}
