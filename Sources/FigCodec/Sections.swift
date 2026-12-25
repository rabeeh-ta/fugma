import Foundation
import CoreGraphics

/// Sections: named areas on a page that hold frames.
extension Scene {
  /// "Section 3", or the next number nobody uses on this page.
  private func freeSection(_ p: Node) -> String { var top = p; while let q = top.parent { top = q }; let used = Set((top.children + top.children.flatMap { $0.p.type == "SECTION" ? $0.children : [] }).filter { $0.p.type == "SECTION" }.map { $0.p.name ?? "" }); var n = 1; while used.contains("Section \(n)") { n += 1 }; return "Section \(n)" }
  /// The page or section around a layer. Sections go nowhere else.
  public func ground(_ n: Node) -> Node { var k = n; while !["CANVAS", "SECTION"].contains(k.p.type ?? ""), let q = k.parent { k = q }; return k }
  /// Draws a section. Layers that lie wholly inside it belong to it from then on. `f` is measured in `parent`.
  public func createSection(in parent: Node, frame f: CGRect) throws -> (Step, Node) {
    guard ["CANVAS", "SECTION"].contains(parent.p.type ?? "") else { throw Refusal(message: "A section goes on the page, not inside a frame") }
    let mine = parent.children.filter { k in guard k.p.visible != false, let z = k.p.size else { return false }; return f.contains(CGRect(origin: .zero, size: z).applying(k.p.transform ?? .identity)) }
    return try section(mine, in: parent, f) }
  /// Puts layers in a new section, with some room around them.
  public func wrapInSection(_ nodes: [Node]) throws -> (Step, Node) {
    let l = tops(nodes); guard let front = l.last, let p = front.parent else { throw Refusal(message: "Select the frames to put in a section") }
    for n in l { if n.insideInstance { throw Refusal.instance }; guard n.p.type != "CANVAS", n.parent === p, ["CANVAS", "SECTION"].contains(p.p.type ?? "") else { throw Refusal(message: "A section goes around whole frames on the page") } }
    let r = l.reduce(CGRect.null) { $0.union(CGRect(origin: .zero, size: $1.p.size ?? .zero).applying($1.p.transform ?? .identity)) }
    guard r.width.isFinite, r.height.isFinite, r.minX.isFinite, r.minY.isFinite else { throw Refusal(message: "These layers have no size") }
    return try section(l, in: p, r.insetBy(dx: -80, dy: -80)) }
  /// The look sections have in files made elsewhere.
  func sectionLook() throws -> [String: Data] {
    func paint(_ v: CGFloat, _ o: CGFloat) throws -> Data { encoded(1) + (try rewrite("Paint", Data([0]), ["type": Data([0]), "color": encoded(v, v, v, 1), "opacity": encoded(o), "visible": Data([1]), "blendMode": Data([1])])) }
    var ch: [String: Data] = ["fillPaints": try paint(0.9411764740943909, 1), "strokePaints": try paint(0, 0.10000000149011612), "cornerRadius": encoded(2.0 as CGFloat)]
    for k in ["TopLeft", "TopRight", "BottomLeft", "BottomRight"] { ch["rectangle\(k)CornerRadius"] = encoded(2.0 as CGFloat) }; return ch }
  private func section(_ l: [Node], in p: Node, _ f: CGRect) throws -> (Step, Node) {
    var made: Node!
    let s = try recorded {
      made = try create("SECTION", name: freeSection(p), in: p, frame: f)
      var ch: [String: Data?] = try sectionLook().mapValues { .some($0) }; ch["frameMaskDisabled"] = Data([1]); ch["stackPrimarySizing"] = encoded(0)
      try patch(made.index, ch); made.p = try load(made.index); made.dirty()
      if !l.isEmpty { _ = try move(l, into: made, at: 0) } }
    return (s, made) }

}
extension Scene {
  /// Gives a section another box, measured on the page. What is in it stays where it is on the page.
  public func reshape(section n: Node, to f: CGRect) throws -> Step {
    let q = f.applying((n.parent?.toPage ?? .identity).inverted()), t = n.p.transform ?? .identity, dx = q.minX - t.tx, dy = q.minY - t.ty
    return try recorded { _ = try change([(n, [.move(q.origin), .resize(q.size)])]); let l = n.children; if (abs(dx) > 0.001 || abs(dy) > 0.001), !l.isEmpty { _ = try change(l.map { k in let t = k.p.transform ?? .identity; return (k, [.move(CGPoint(x: t.tx - dx, y: t.ty - dy))]) }) } } }
}
