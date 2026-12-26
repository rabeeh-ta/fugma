import AppKit
import FigCodec

/// The blue circle on the edge of a layer that new connections are dragged from. It becomes a plus under the pointer.
/// Every selected layer has one, and the layer that is pointed at. It stands on the side that is nearest to the pointer, else on the right.
/// https://help.figma.com/hc/en-us/articles/360040315773, 16194160540567, 360039818874 and 16118297069463
extension LinkArrows {
  struct Knob { let node: Node, side: Side, at: CGPoint }
  enum Side: CaseIterable { case right, bottom, left, top
    var out: CGPoint { switch self { case .right: return CGPoint(x: 1, y: 0); case .bottom: return CGPoint(x: 0, y: 1); case .left: return CGPoint(x: -1, y: 0); case .top: return CGPoint(x: 0, y: -1) } }
    func middle(_ f: CGRect) -> CGPoint { switch self { case .right: return CGPoint(x: f.maxX, y: f.midY); case .bottom: return CGPoint(x: f.midX, y: f.maxY); case .left: return CGPoint(x: f.minX, y: f.midY); case .top: return CGPoint(x: f.midX, y: f.minY) } } }

  /// Where the circle of a layer is: in the middle of the part of that side that is in view. Beside the edge of a small layer, so that it can still be clicked.
  private func knob(_ n: Node) -> Knob? {
    let f = canvas.screen(n.pageFrame), v = f.insetBy(dx: -1, dy: -1).intersection(bounds); guard !v.isNull else { return nil }; var side = Side.right
    if let p = pointer, f.insetBy(dx: -20, dy: -20).contains(p) {
      // The one under the pointer doesn't jump to another side.
      if let k = knobs.first(where: { $0.node === n }), hypot(k.at.x - p.x, k.at.y - p.y) < 14 { side = k.side } else { let far = [abs(p.x - f.maxX), abs(p.y - f.maxY), abs(p.x - f.minX), abs(p.y - f.minY)]; side = Side.allCases[far.indices.min { far[$0] < far[$1] }!] } }
    let m = side.middle(v), o: CGFloat = min(f.width, f.height) < 32 ? 8 : 0, room = bounds.insetBy(dx: 14, dy: 14), a = CGPoint(x: m.x + side.out.x * o, y: m.y + side.out.y * o)
    return Knob(node: n, side: side, at: CGPoint(x: min(max(a.x, room.minX), room.maxX), y: min(max(a.y, room.minY), room.maxY))) }
  private func findKnobs() -> [Knob] {
    guard mode?.on == true, usable() else { return [] }; var l = canvas.selection.filter { $0.p.type != "SECTION" }; if l.count > 200 { l = [] }
    if let p = pointed, p.p.type != "SECTION", !canvas.selection.contains(where: { $0 === p }) { l.append(p) }; return l.compactMap(knob) }

  /// Follows the pointer. The layer stays the one that is pointed at while the pointer is on its circle, half of which is outside.
  func point(_ p: CGPoint?) {
    pointer = p; let kept = p.flatMap { p in pointed.flatMap { n in knobs.first { $0.node === n && hypot($0.at.x - p.x, $0.at.y - p.y) < 14 } } }
    let was = pointed; if kept == nil { pointed = p == nil ? nil : canvas.hovered }; if was !== pointed { seekKin(pointed) }; showKnobs() }
  func showKnobs() {
    let old = knobs.map(\.at); knobs = drag == nil ? findKnobs() : []; let hot = pointer.flatMap(knob(at:)), dots = CGMutablePath(), sign = CGMutablePath()
    for k in knobs { let on = hot.map { $0.node === k.node } ?? false, r: CGFloat = on ? 8 : 5; dots.addEllipse(in: CGRect(x: k.at.x - r, y: k.at.y - r, width: r * 2, height: r * 2))
      if on { for d in [CGPoint(x: 3.5, y: 0), CGPoint(x: 0, y: 3.5)] { sign.move(to: CGPoint(x: k.at.x - d.x, y: k.at.y - d.y)); sign.addLine(to: CGPoint(x: k.at.x + d.x, y: k.at.y + d.y)) } } }
    CATransaction.begin(); CATransaction.setDisableActions(true); disc.isHidden = knobs.isEmpty; plus.isHidden = hot == nil; disc.path = dots; plus.path = sign; CATransaction.commit()
    if old != knobs.map(\.at) { window?.invalidateCursorRects(for: self) } }
  func knob(at p: CGPoint) -> Knob? { knobs.min { hypot($0.at.x - p.x, $0.at.y - p.y) < hypot($1.at.x - p.x, $1.at.y - p.y) }.flatMap { hypot($0.at.x - p.x, $0.at.y - p.y) < 10 ? $0 : nil } }
  /// Where the circle of what is selected is.
  var handle: CGPoint? { knobs.first { k in canvas.selection.contains { $0 === k.node } }?.at }
  /// A press on the circle of one of several selected layers takes a line from each of them.
  func pulled(_ k: Knob) -> [Node] { let l = canvas.selection.filter { $0.p.type != "SECTION" }; return l.contains { $0 === k.node } ? l : [k.node] }
}
