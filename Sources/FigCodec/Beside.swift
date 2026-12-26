import Foundation
import CoreGraphics

/// A new frame right beside another one: the frames there move over, and a section around them grows.
/// https://help.figma.com/hc/en-us/articles/360041539473
extension Scene {
  /// Frames that get a plus on their left and right: on the page or in a section, standing straight.
  public func canAddBeside(_ n: Node) -> Bool {
    guard n.p.type == "FRAME", !n.isGroup, n.p.visible != false, let p = n.parent, ["CANVAS", "SECTION"].contains(p.p.type ?? ""), n.p.size != nil, let t = n.p.transform else { return false }
    return abs(t.b) < 1e-6 && abs(t.c) < 1e-6 && t.a > 0 && t.d > 0 && obstacle(into: p) == nil }

  /// Where the new frame goes, in the coordinates of its parent, and how far each neighbor moves.
  public struct BesidePlan { public let gap: CGFloat, frame: CGRect; public internal(set) var moved: [(node: Node, by: CGFloat)] }
  public func beside(_ n: Node, left: Bool) -> BesidePlan? {
    guard canAddBeside(n), let p = n.parent else { return nil }; let f = box(n)
    let others = p.children.filter { $0 !== n && $0.p.size != nil && $0.p.visible != false }.map { (node: $0, box: box($0)) }
    func level(_ a: CGRect, _ b: CGRect) -> Bool { a.minY < b.maxY - 0.01 && b.minY < a.maxY - 0.01 }
    func beyond(_ a: CGRect, _ b: CGRect) -> Bool { left ? a.maxX <= b.minX + 0.01 : a.minX >= b.maxX - 0.01 }
    func room(_ left: Bool) -> CGFloat? { others.filter { level($0.box, f) }.map { left ? f.minX - $0.box.maxX : $0.box.minX - f.maxX }.filter { $0 > 0.01 }.min() }
    // Frames in one row usually stand the same way apart. Something far off is not part of the row. Without neighbors it is the gap ⌘D leaves.
    let near = [room(left), room(!left)].compactMap { $0 }.first { $0 <= max(f.width, 200) }, gap: CGFloat = near ?? (f.width < 200 ? 20 : 100)
    let new = f.offsetBy(dx: left ? -(f.width + gap) : f.width + gap, dy: 0); var out = BesidePlan(gap: gap, frame: new, moved: [])
    // What stands in the way moves on by as much as is missing, and takes along what stands behind it, so a row keeps its distances.
    let side = others.filter { beyond($0.box, f) }, lack = side.filter { level($0.box, new) }.map { left ? $0.box.maxX - (new.minX - gap) : new.maxX + gap - $0.box.minX }.max() ?? 0
    guard lack > 0.01 else { return out }; var done = Set<ObjectIdentifier>(), front = side.filter { level($0.box, new) }; for o in front { done.insert(ObjectIdentifier(o.node)) }
    while let r = front.popLast() { out.moved.append((r.node, left ? -lack : lack)); for o in side where !done.contains(ObjectIdentifier(o.node)) && level(o.box, r.box) && beyond(o.box, r.box) { done.insert(ObjectIdentifier(o.node)); front.append(o) } }
    return out }

  /// Puts a copy of a frame beside it, or an empty one of the same size. One step for everything that moves.
  public func addBeside(_ n: Node, left: Bool, empty: Bool) throws -> (Step, Node) {
    guard let q = beside(n, left: left), let p = n.parent else { throw Refusal(message: "Nothing can be added beside this frame") }; var made: Node!; let f = box(n)
    let step = try recorded {
      let homes = sections(p), was = homes.map(inside)
      if empty { made = try create("FRAME", name: numbered("Frame", near: p), in: p, frame: q.frame) } else { made = try duplicate([n], by: CGPoint(x: q.frame.minX - f.minX, y: 0)).1[0] }
      if !q.moved.isEmpty { _ = try change(q.moved.map { m in let b = m.node.p.transform ?? .identity; return (m.node, [.move(CGPoint(x: b.tx + m.by, y: b.ty))]) }) }
      for (s, w) in zip(homes, was) { try grow(s, from: w) } }
    return (step, made) }

  private func box(_ n: Node) -> CGRect { CGRect(origin: .zero, size: n.p.size ?? .zero).applying(n.p.transform ?? .identity) }
  /// The sections around, from the inside out.
  private func sections(_ p: Node) -> [Node] { var l: [Node] = [], n: Node? = p; while let k = n, k.p.type == "SECTION" { l.append(k); n = k.parent }; return l }
  private func inside(_ s: Node) -> CGRect { s.children.filter { $0.p.size != nil && $0.p.visible != false }.map(box).reduce(CGRect.null) { $0.union($1) } }
  /// A section keeps the room it had around its contents. It never gets smaller.
  private func grow(_ s: Node, from was: CGRect) throws {
    let now = inside(s); guard !now.isNull, !was.isNull, let z = s.p.size, let t = s.p.transform else { return }
    let front = max(was.minX - now.minX, 0), back = max(now.maxX - was.maxX, 0), top = max(was.minY - now.minY, 0), foot = max(now.maxY - was.maxY, 0); guard front + back + top + foot > 0.01 else { return }
    _ = try change([(s, [.resize(CGSize(width: z.width + front + back, height: z.height + top + foot))])])
    if front + top > 0 { let o = CGPoint(x: -front, y: -top).applying(t); _ = try change([(s, [.move(o)])] + s.children.map { k in let b = k.p.transform ?? .identity; return (k, [.move(CGPoint(x: b.tx + front, y: b.ty + top))]) }) } }
  /// Copies of layers, and the sections around them grow with the copies. "If your frame is in a section, the section will resize to accommodate the new frame."
  public func duplicateGrowing(_ nodes: [Node], by d: CGPoint) throws -> [Node] {
    let homes = unique(tops(nodes).compactMap(\.parent).flatMap(sections)), was = homes.map(inside), l = try duplicate(nodes, by: d).1
    for (s, w) in zip(homes, was) { try grow(s, from: w) }; return l }
}
