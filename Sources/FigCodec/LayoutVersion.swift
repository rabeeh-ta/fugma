import Foundation
import CoreGraphics

/// Frames made since July 2026 are arranged closer to the way CSS does it. Older ones keep their rules until somebody updates them.
/// In the newer ones the padding always has its room, also over a largest size; only strokes inside the box take room, and only when the frame says so,
/// whatever the frame around it says; layers that fill share the room without counting their own padding and strokes, also strokes that take no room in them (so it is in files); and an automatic gap is never negative.
extension Node {
  public var newLayout: Bool { (p.flow?.version ?? 0) > 0 }
}
extension Solver {
  /// The width of the strokes inside its box: left, top, right, bottom.
  static func inner(_ n: Node) -> [CGFloat] {
    guard n.p.strokeSide == 1, (n.p.strokes ?? []).contains(where: \.visible) else { return [0, 0, 0, 0] }
    if n.p.sided == true, let s = n.p.sides { let v = s.map { $0.isNaN ? 0 : $0 }; return [v[3], v[0], v[1], v[2]] }
    let w = n.p.strokeWeight ?? 0; return [w, w, w, w] }
  /// No newer frame is smaller than its padding and the strokes that count.
  static func floor(_ n: Node, _ d: Int) -> CGFloat { guard n.newLayout, (1...3).contains(n.p.stack ?? 0) else { return 0 }; let p = pads(n); return p[d] + p[d + 2] }
}

extension Scene {
  /// Whether somebody can choose between the older and the newer rules here. A copy has those of its component.
  public func canSwitchLayout(_ n: Node) -> Bool { !n.insideInstance && n.p.type != "INSTANCE" && (1...3).contains(n.p.stack ?? 0) }

  /// Frames with the older rules among these layers and in them. The records are looked at first, so only what holds such a frame is built.
  public func oldLayouts(in l: [Node]) throws -> [Node] {
    let frames = Set([try typeID("FRAME"), try typeID("SYMBOL")]), copy = try typeID("INSTANCE"); var found = Set<Int>(), way = Set<Int>()
    func go(_ i: Int) throws -> Bool { let t = kindNumber(i); guard t != copy else { return false }; var any = false
      if frames.contains(t), try old(i) { found.insert(i); any = true }; for k in kids[heads[i].guid] ?? [] where try go(k) { any = true }; if any { way.insert(i) }; return any }
    let l = l.filter { !$0.insideInstance }; for n in l { _ = try go(n.index) }; var out: [Node] = []
    func gather(_ n: Node) { guard way.contains(n.index) else { return }; if found.contains(n.index) { out.append(n) }; n.children.forEach(gather) }; l.forEach(gather); return out }
  private func old(_ i: Int) throws -> Bool {
    guard let def = doc.schema.index["NodeChange"] else { throw FigError.badSchema("NodeChange") }; let plan = doc.schema.plan, mode = doc.schema.defs[def].id("stackMode") ?? -1, version = doc.schema.defs[def].id("stackLayoutVersion") ?? -1; var on = false, new = false
    try read(doc.bytes(i)) { r in while true { let id = try r.varuint(); if id == 0 { return }
      if id == mode { on = try r.varuint() != 0 } else if id == version { new = try r.varuint() > 0 } else { try r.skip(plan, plan.op(def, id)) } } }
    return on && !new }

  /// What an update did: how many frames have the newer rules now, and those that look different, with the size they had.
  public struct Updated { public var frames = 0, changed: [(node: Node, was: CGSize)] = [] }
  public func updateLayout(_ l: [Node]) throws -> (Step, Updated) {
    let all = try oldLayouts(in: l); guard !all.isEmpty else { throw Refusal(message: "Everything here already has the new layout version") }
    func look(_ n: Node) -> [CGFloat] { let z = n.p.size ?? .zero; return [z.width, z.height] + n.children.filter(\.flows).flatMap { k -> [CGFloat] in let t = k.p.transform ?? .identity, z = k.p.size ?? .zero; return [t.tx, t.ty, z.width, z.height] } }
    let was = all.map { ($0.p.size ?? .zero, look($0)) }, s = try change(all.map { ($0, [.flow(.newer(true))]) }); var out = Updated(frames: all.count)
    for (n, w) in zip(all, was) { let now = look(n); if now.count != w.1.count || zip(now, w.1).contains(where: { abs($0 - $1) > 0.01 }) { out.changed.append((n, w.0)) } }
    return (s, out) }
}
extension Scene {
  /// What a frame gets that starts to arrange its layers: the newer rules, with its strokes counted.
  func newest(_ n: Node) -> [String: Data?] { var ch: [String: Data?] = ["stackLayoutVersion": encoded(1)]; if n.p.flow?.borders == nil { ch["bordersTakeSpace"] = Data([1]) }; return ch }
}
