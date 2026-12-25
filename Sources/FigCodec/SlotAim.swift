import Foundation
import CoreGraphics

/// "Hover over the slot and click Add instances": https://help.figma.com/hc/en-us/articles/39745565646871
extension Scene {
  /// The slot of an instance at a point of the page that layers can go into. `kids` gives the layers in one; `n` is what the pointer is on.
  public func slot(at p: CGPoint, around n: Node, most: Int = 2000, _ kids: (Node) -> [Node]) -> Node? {
    guard canHaveSlots else { return nil }; var top: Node?, k: Node? = n; while let q = k { if q.isLocked { return nil }; if q.p.type == "INSTANCE" { top = q }; k = q.parent }; guard let top else { return nil }; var left = most
    func go(_ n: Node, _ q: CGPoint) -> Node? {
      for c in kids(n).reversed() where c.p.visible != false && !c.isLocked {
        left -= 1; guard left > 0, let z = c.p.size, let t = c.p.transform else { continue }; let at = q.applying(t.inverted()), inside = CGRect(origin: .zero, size: z).contains(at)
        if c.isSlot, c.insideInstance { if inside { return c }; continue }
        if !inside, c.clips { continue }; if let s = go(c, at) { return s } }
      return nil }
    guard let s = go(top, p.applying(top.toPage.inverted())), obstacle(into: s) == nil else { return nil }; return s }
}
