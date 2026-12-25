import Foundation
import CoreGraphics

/// The style or variable a color in the design comes from.
public struct ColorOrigin {
  public enum Kind { case variable(GUID), style(SharedStyle) }
  public let kind: Kind, name: String
  public var isStyle: Bool { if case .style = kind { return true }; return false }
}

extension Scene {
  /// What the color `c`, seen on a layer, comes from. `path` is that layer and the ones it lies in. The topmost plain paint of just that color decides: in the layer, or else in what lies behind it.
  /// nil when nothing has the color, as in a picture or where something see-through lies over it, or when it has it by itself.
  public func origin(of c: [CGFloat], in path: [Node]) -> ColorOrigin? {
    func same(_ p: Paint) -> Bool { p.visible && p.type == 0 && p.opacity > 0.995 && zip(p.color, c).prefix(3).allSatisfy { abs($0 - $1) < 0.006 } }
    for n in path { for l in [PaintList.strokes, .fills] {
      guard let p = ((l == .fills ? n.p.fills : n.p.strokes) ?? []).last(where: same) else { continue }
      if let g = p.colorLink, let t = modes.name(g) { return ColorOrigin(kind: .variable(g), name: t) }
      if case .one(let t)? = styleUses(n)[l == .fills ? .fill : .stroke] { return ColorOrigin(kind: .style(t), name: t.name) }; return nil } }
    return nil }
  /// Gives layers a color that was picked: into their first plain fill, or with what it comes from. A style takes the place of all their fills.
  public func fill(_ l: [Node], picked c: [CGFloat], from o: ColorOrigin?) throws -> Step {
    switch o?.kind {
    case .style(let t)?: return try wear(l, .fill, t)
    case .variable(let g)?: return try recorded { _ = try change(l.map { ($0, [.fill(c)]) }); _ = try change(l.map { n in (n, (n.p.fills ?? []).firstIndex { $0.type == 0 }.map { [.paint(.fills, .follow($0, g))] } ?? []) }) }
    case nil: return try change(l.map { ($0, [.fill(c)]) }) } }
  /// Makes a fill style of one color, which the layers then wear, as one step.
  public func newStyle(_ name: String, _ note: String, color c: [CGFloat], for l: [Node]) throws -> (Step, SharedStyle) {
    var d = try draft(.fill); d = try draft(d, .paint(.color(0, c))); d.name = name; d.note = note; return try newStyle(d, for: l, .fill) }
}

extension Engine {
  /// Asks the document something, or gives nil at once when it is busy. For the main thread.
  public func now<T>(_ f: () -> T) -> T? { guard access.try() else { return nil }; defer { access.unlock() }; return f() }
}
