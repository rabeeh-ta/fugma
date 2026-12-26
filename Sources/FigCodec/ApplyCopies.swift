import Foundation
import CoreGraphics

extension Scene {
  /// Makes layers of what repeated groups show: "To convert your transform into layers, select Apply transforms to selection", https://help.figma.com/hc/en-us/articles/31440427042839.
  /// Each becomes a plain group with a layer for every copy, in the order in which they lie over each other. The layers that were there stay as the first copy.
  public func applyCopies(_ nodes: [Node]) throws -> (Step, [Node]) {
    let l = tops(nodes).filter { $0.p.type == "TRANSFORM" }; guard !l.isEmpty else { throw Refusal(message: "Select a group with a repeat first") }
    for g in l { if g.insideInstance { throw Refusal.instance }; if let o = obstacle(g) { throw o } }
    let s = try recorded { for g in l {
      let kids = g.children, page = g.toPage, places = Copies.all(g.p.copies ?? [], g.p.size ?? .zero); guard !kids.isEmpty else { continue }
      guard places.count * kids.count <= 2000 else { throw Refusal(message: "That would make \((places.count * kids.count).formatted()) layers. Repeat fewer times first") }
      // Worked out on the page before anything changes, as a group moves its origin along with what is in it.
      let to = places.map { t in kids.map { k in (k.p.transform ?? .identity).concatenating(t).concatenating(page) } }, own = places.firstIndex(of: .identity) ?? 0
      _ = try step { s in note(g, s); let t = try typeID("FRAME"); setHeadType(g.index, t); try patch(g.index, ["type": encoded(t), "transformModifiers": nil, "resizeToFit": Data([1]), "frameMaskDisabled": Data([0]), "strokeWeight": encoded(1 as CGFloat), "strokeAlign": encoded(1), "strokeJoin": encoded(0)]); g.p = try load(g.index); g.dirty() }
      var rows: [[Node]] = []; for i in places.indices { rows.append(i == own ? kids : try kids.map { k in guard let c = try duplicate([k], by: .zero).1.first else { throw Refusal(message: "This layer can't be copied") }; return c }) }
      _ = try step { s in let all = rows.flatMap { $0 }, back = g.toPage.inverted(); note(g, s); try put(all, in: g, at: 0, s); for (k, t) in Swift.zip(all, to.flatMap { $0 }) { try setTransform(k, t.concatenating(back), s) }; try refit([g], s) } } }
    return (s, l) }
}
