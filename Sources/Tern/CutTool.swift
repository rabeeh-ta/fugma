import AppKit
import FigCodec
import simd

/// The Cut tool: a click breaks a line, and a drag across cuts through everything it crosses.
extension PointEditor {
  /// A pair of scissors, open towards the place that will be cut.
  static let scissors: NSCursor = {
    let mark = Icons.image("tern.point.cut", 18, .black), halo = Icons.image("tern.point.cut", 18, .white), z = mark?.size ?? NSSize(width: 18, height: 18)
    let im = NSImage(size: NSSize(width: z.width + 2, height: z.height + 2), flipped: true) { _ in
      for (dx, dy) in [(0, 1), (2, 1), (1, 0), (1, 2)] { halo?.draw(at: NSPoint(x: dx, y: dy), from: .zero, operation: .sourceOver, fraction: 1) }; mark?.draw(at: NSPoint(x: 1, y: 1), from: .zero, operation: .sourceOver, fraction: 1); return true }
    return NSCursor(image: im, hotSpot: NSPoint(x: im.size.width / 2, y: im.size.height / 2)) }()

  /// Where a click would break the line: at a point that joins two lines, or anywhere on one.
  func breakable(at p: CGPoint) -> Aim? { if let i = point(at: p) { return shape.net.ways(i).count > 1 ? .point(i) : nil }; return shape.net.nearest(own(p), within: 6 * unit).map { .piece($0.piece, $0.t) } }
  func breakLine(at p: CGPoint) {
    var n: Int?; switch breakable(at: p) {
    case .point(let i)?: change { n = $0.cut(i) }
    case .piece(let i, let t)?: change { let k = $0.split(i, t); n = $0.cut(k) }
    case nil: if point(at: p) != nil { editor.say(Refusal("The line already ends here")) } else if chosenCount > 0 { choose([]) }; return }
    if let n { only([n]); commit() } }
  /// The line of the cut, straight from where the press was.
  func slice(_ p: CGPoint, _ f: NSEvent.ModifierFlags) {
    let q = f.contains(.shift) ? Editor.straight(start, p) : p, l = CGMutablePath(); l.move(to: inView(start)); l.addLine(to: inView(q)); CATransaction.begin(); CATransaction.setDisableActions(true); band.path = l; CATransaction.commit() }
  /// Cuts along it. A part that comes loose gets a layer of its own; the points that show stay those of the layer that is open.
  func sliced(_ p: CGPoint, _ f: NSEvent.ModifierFlags) {
    let l = nodes; guard !l.isEmpty, let g = editor.engine else { return }; let a = start, b = f.contains(.shift) ? Editor.straight(start, p) : p; var made: [Node] = []
    chooseNone(); quietly { editor.act { _ in guard let r = try g.scene.cut(l, from: a, to: b) else { throw Refusal("Drag across a line to cut it") }; made = r.left; return (r.step, r.left) } }
    if !made.isEmpty { settled(on: made) } else { load(); tell() } }
}
