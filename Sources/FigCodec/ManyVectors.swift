import Foundation
import CoreGraphics

/// Several vectors changed as one: https://help.figma.com/hc/en-us/articles/360039957634
extension Scene {
  /// Gives each layer its new points, in one step. Boxes, ellipses and stars become vectors, which are then the ones to go on with. Layers in `gone` have no line left and are deleted.
  public func setPoints(_ l: [(node: Node, made: Settled)], without gone: [Node] = []) throws -> (Step, [Node]) {
    if gone.isEmpty, l.count == 1 { let r = try setPoints(l[0].node, l[0].made); return (r.0, [r.1]) }
    var out: [Node] = []; let s = try recorded { for (n, q) in l { out.append(try setPoints(n, q).1) }; if !gone.isEmpty { _ = try delete(gone) } }; return (s, out) }
  /// The same with Multi-edit variants: shapes in the other variants of `set` that had the same points get the new ones too.
  public func setPoints(_ l: [(node: Node, made: Settled)], without gone: [Node], inVariantsOf set: Node?) throws -> (Step, [Node]) {
    guard let set else { return try setPoints(l, without: gone) }
    var out: [Node] = []; let s = try recorded { for (n, q) in l { out.append(variant(around: n, in: set) == nil ? try setPoints(n, q).1 : try setPoints(n, q, inVariantsOf: set).1) }; if !gone.isEmpty { _ = try delete(gone) } }; return (s, out) }

  /// Makes several outlines simpler, or moves them, each by itself. Those of which nothing would be left stay as they are; when that goes for all of them it is refused.
  public func remake(_ l: [Node], _ m: Remake) throws -> (Step, [Node]) {
    if l.count == 1 { let r = try remake(l[0], m); return (r.0, [r.1]) }; guard !l.isEmpty else { throw Refusal(message: "Select a vector layer") }
    let able = try l.map { n in try points(of: n).remade(m) != nil }; guard able.contains(true) else { throw Refusal(message: "Nothing would be left of these shapes") }
    var out: [Node] = []; let s = try recorded { for (n, ok) in Swift.zip(l, able) { out.append(ok ? try remake(n, m).1 : n) } }; return (s, out) }

  /// Cuts several shapes along one straight line on the page. The parts that come loose are layers of their own. nil when the line runs through none of them.
  public func cut(_ l: [Node], from a: CGPoint, to b: CGPoint) throws -> (step: Step, left: [Node], loose: [Node])? {
    if l.count == 1 { return try cut(l[0], from: a, to: b).map { ($0.step, [$0.left], $0.loose.map { [$0] } ?? []) } }
    var left: [Node] = [], loose: [Node] = [], hit = false
    let s = try recorded { for n in l { if let r = try cut(n, from: a, to: b) { hit = true; left.append(r.left); if let k = r.loose { loose.append(k) } } else { left.append(n) } } }
    return hit ? (s, left, loose) : nil }
}
