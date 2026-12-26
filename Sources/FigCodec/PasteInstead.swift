import CoreGraphics

/// "Paste to replace" and what the new layers take over from the ones that go: https://help.figma.com/hc/en-us/articles/4409078832791
extension Scene {
  /// Puts something else in the place of each layer, in the same frame, as high in the list and with the same corner. `paste` makes the new layers in front of the old one, moved by so much on the page.
  /// "The pasted object will adopt the constraints of the object it replaced." One that a frame with auto layout left alone is left alone again.
  public func replace(_ nodes: [Node], box: CGRect, _ paste: (_ into: Node, _ above: Node, _ by: CGPoint) throws -> [Node]) throws -> (Step, [Node]) {
    let l = tops(nodes); guard !l.isEmpty else { throw Refusal(message: "Select a layer first") }; var made: [Node] = []
    for n in l { if let o = hindrance(n) { throw o }; guard let p = n.parent else { throw Refusal.instance }; if let o = obstacle(into: p) { throw o } }
    let s = try recorded { for n in l { let p = n.parent!, f = n.pageFrame, hold = n.holdable ? (n.held.first?.hold(0), n.held.first?.hold(1)) : (nil, nil), free = n.p.absolute == true && p.arranges
      let new = try paste(p, n, CGPoint(x: f.minX - box.minX, y: f.minY - box.minY)); made += new
      if free { let still = new.filter { $0.p.absolute != true }; if !still.isEmpty { let at = still.map { ($0, CGPoint(x: f.minX, y: f.minY)) }; _ = try change(still.map { ($0, [.flow(.absolute(true))]) }); _ = try change(at.map { k, o in let q = k.pageFrame; return (k, [shifted(k, CGPoint(x: o.x - q.minX, y: o.y - q.minY))]) }) } }
      if hold.0 != nil || hold.1 != nil { let to = new.filter(\.holdable); if !to.isEmpty { _ = try change(to.map { ($0, [.flow(.hold(across: hold.0, down: hold.1))]) }) } }
      _ = try delete([n]) } }
    return (s, made) }
}
