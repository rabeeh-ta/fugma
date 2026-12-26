import Foundation
import CoreGraphics

/// A group that shows its contents several times, mirrored or slanted.
public struct Copies: Equatable {
  /// 0 repeated, 1 mirrored, 2 slanted. `axis`: 0 across, 1 down, 2 both. In one direction the step is always in x; `axis` says which way it goes.
  public var kind = 0, count = 1, radial = false, axis = 0, relative = false, backwards = false, step = CGPoint.zero, slant = CGPoint.zero, visible = true
  public init() {}
  /// Where the contents go, the lowest first. They are at least once where they are.
  private func places(_ s: CGSize) -> [CGAffineTransform] {
    guard visible else { return [.identity] }; let mid = CGPoint(x: s.width / 2, y: s.height / 2)
    func around(_ t: CGAffineTransform) -> CGAffineTransform { CGAffineTransform(translationX: -mid.x, y: -mid.y).concatenating(t).concatenating(.init(translationX: mid.x, y: mid.y)) }
    var out: [CGAffineTransform]
    switch kind {
    case 1: let x = CGAffineTransform(scaleX: -1, y: 1), y = CGAffineTransform(scaleX: 1, y: -1); out = [.identity] + (axis == 0 ? [around(x)] : axis == 1 ? [around(y)] : [around(x), around(y), around(x.concatenating(y))])
    case 2: func t(_ d: CGFloat) -> CGFloat { tan(min(max(d, -89), 89) * .pi / 180) }; return [around(CGAffineTransform(a: 1, b: t(slant.y), c: t(slant.x), d: 1, tx: 0, ty: 0))]
    default:
      guard count > 1, count < 1000 else { return [.identity] }
      if radial { out = (0..<count).map { around(CGAffineTransform(rotationAngle: 2 * .pi * CGFloat($0) / CGFloat(count))) } } else {
        // A step in parts is about the size of one copy, while the group is as large as all of them.
        func far(_ d: CGFloat, _ all: CGFloat) -> CGFloat { relative ? d * all / (1 + CGFloat(count - 1) * abs(d)) : d }; let d = CGPoint(x: axis == 1 ? 0 : far(step.x, s.width), y: axis == 0 ? 0 : far(axis == 1 ? step.x : step.y, s.height))
        out = (0..<count).map { CGAffineTransform(translationX: d.x * CGFloat($0), y: d.y * CGFloat($0)) } } }
    return backwards ? out.reversed() : out }
  /// Several of them work one after the other, each on what the ones before it show.
  static func all(_ l: [Copies], _ s: CGSize) -> [CGAffineTransform] {
    var out = [CGAffineTransform.identity]; for m in l { let p = m.places(s); if p.count * out.count > 10_000 { break }; out = p.flatMap { t in out.map { $0.concatenating(t) } } }; return out }
}

extension Scene {
  func copies(_ r: inout Reader) throws -> [Copies]? {
    let all: [Copies] = try r.list { r in var c = Copies()
      try self.each(.TransformModifier, &r) { f, r in switch f {
        case .type: c.kind = try r.varuint(); case .offset: c.step = try r.point(); case .visible: c.visible = try r.bool(); case .count: c.count = try r.varuint(); case .repeatType: c.radial = try r.varuint() == 1
        case .axis: c.axis = try r.varuint(); case .unitType: c.relative = try r.varuint() == 1; case .order: c.backwards = try r.varuint() == 1; case .skewX: c.slant.x = try r.float(); case .skewY: c.slant.y = try r.float(); default: break } }
      // Files this app wrote before had the step down in y.
      if c.axis == 1, !c.radial, c.step.x == 0 { c.step = CGPoint(x: c.step.y, y: 0) }; return c }
    return all.isEmpty ? nil : all }
  private func encode(_ c: Copies) throws -> Data { try rewrite("TransformModifier", Data([0]), ["type": encoded(c.kind), "offset": encoded(c.step.x, c.step.y), "visible": Data([c.visible ? 1 : 0]), "count": encoded(c.count), "repeatType": encoded(c.radial ? 1 : 0), "axis": encoded(c.axis), "unitType": encoded(c.relative ? 1 : 0), "order": encoded(c.backwards ? 1 : 0)]) }

  /// Shows layers several times: around a middle, across or down. They stay layers of their own inside a new group.
  /// `far` is the width of the circle the copies stand on, or how far one copy is from the next. nil finds a fitting one.
  public func repeated(_ nodes: [Node], _ c: Copies, far: CGFloat? = nil) throws -> (Step, Node) {
    guard (try? typeID("TRANSFORM")) != nil, knows("NodeChange", "transformModifiers") else { throw Refusal(message: "This file is too old for repeated layers") }; guard !nodes.isEmpty else { throw Refusal(message: "Select the layers to repeat first") }; var made: Node!
    let s = try recorded { let (_, g) = try group(nodes, frame: false); made = g; let z = g.p.size ?? .zero; var c = c; let d = far ?? (c.radial ? max(z.width, z.height) * 1.6 : (c.axis == 1 ? z.height : z.width) * 1.2)
      c.step = CGPoint(x: d, y: 0)
      _ = try step { s in note(g, s); let t = try typeID("TRANSFORM"); setHeadType(g.index, t); try patch(g.index, ["type": encoded(t), "layoutGrids": nil, "frameMaskDisabled": nil, "strokeWeight": nil, "strokeAlign": nil, "strokeJoin": nil]); g.p = try load(g.index); try edit(g, .rename("Repeat group")); try arrange(g, c, s) } }
    return (s, made) }
  /// Changes how a repeated group repeats. The first copy stays where it is.
  public func change(_ g: Node, repeat c: Copies) throws -> Step {
    guard g.p.type == "TRANSFORM", !g.insideInstance, g.p.copies?.count == 1 else { throw Refusal(message: "Only a repeated group can be changed this way") }; if let o = obstacle(g) { throw o }
    return try step { s in note(g, s); try arrange(g, c, s); try refit([g.parent].compactMap { $0 }, s) } }
  /// Fits repeated groups around these layers to what is in them now.
  func refitRepeats(_ l: [Node], _ s: Step) throws {
    var seen = Set<ObjectIdentifier>(); for g in l where g.p.type == "TRANSFORM" && !g.insideInstance && seen.insert(ObjectIdentifier(g)).inserted { guard let c = g.p.copies, c.count == 1, c[0].kind == 0, c[0].visible, g.p.resizeToFit == true else { continue }
      if g.children.isEmpty { try drop([g], s) } else { try arrange(g, c[0], s) } } }
  /// Measured on real files: copies around a middle stand on a circle that is as wide as the step, the first one on top, and the group is as large as the circle all of them turn in.
  private func arrange(_ g: Node, _ c: Copies, _ s: Step) throws {
    let r = box(g.children); guard !r.isNull, r.width.isFinite, r.height.isFinite else { return }; var c = c; c.count = min(max(c.count, 1), 200)
    var z = r.size, at = CGPoint.zero; let n = CGFloat(c.count - 1)
    if c.radial { let up = c.step.x / 2, half = hypot(r.width / 2, abs(up) + r.height / 2); z = CGSize(width: half * 2, height: half * 2); at = CGPoint(x: half - r.width / 2, y: half - up - r.height / 2) } else {
      let d = CGPoint(x: c.axis == 1 ? 0 : (c.relative ? c.step.x * r.width : c.step.x) * n, y: c.axis == 0 ? 0 : { $0 * (c.relative ? r.height : 1) * n }(c.axis == 1 ? c.step.x : c.step.y)); z = CGSize(width: r.width + abs(d.x), height: r.height + abs(d.y)); at = CGPoint(x: max(-d.x, 0), y: max(-d.y, 0)) }
    let shift = CGPoint(x: at.x - r.minX, y: at.y - r.minY)
    if abs(shift.x) > 1e-4 || abs(shift.y) > 1e-4 { for k in g.children { try setTransform(k, (k.p.transform ?? .identity).concatenating(.init(translationX: shift.x, y: shift.y)), s) }; try setTransform(g, CGAffineTransform(translationX: -shift.x, y: -shift.y).concatenating(g.p.transform ?? .identity), s) }
    note(g, s); try patch(g.index, ["transformModifiers": encoded(list: [try encode(c)]), "size": encoded(z.width, z.height), "resizeToFit": Data([1])]); let t = g.p.transform; g.p = try load(g.index); g.p.transform = t; g.p.size = z; g.dirty() }
}
