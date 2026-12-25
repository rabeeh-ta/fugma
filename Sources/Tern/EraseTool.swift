import AppKit
import FigCodec
import simd

/// The brush of the Eraser tool, kept in the settings, and what a drag with it passed so far.
final class RubberWork {
  static var brush: Eraser { get { Share.store.data(forKey: "eraser").flatMap { try? JSONDecoder().decode(Eraser.self, from: $0) } ?? Eraser() } set { if let d = try? JSONEncoder().encode(newValue) { Share.store.set(d, forKey: "eraser") } } }
  /// The brush under the pointer, dark with a light line around it so it shows on everything.
  let ring = CAShapeLayer(), rim = CAShapeLayer(); var way: [CGPoint] = [], from = CGPoint.zero
  /// What is left after the last drag, as long as it is not in the file yet.
  var due: [(OpenShape, Once<(shape: Shape, made: Settled)>)]?
  /// For tests: how long the main thread took to put the last drag into the file.
  static var landing = 0.0
  init() { for l in [rim, ring] { l.fillColor = nil; l.actions = ["path": NSNull(), "hidden": NSNull(), "position": NSNull()] }; rim.strokeColor = NSColor.white.withAlphaComponent(0.9).cgColor; rim.lineWidth = 3; ring.strokeColor = NSColor(white: 0.12, alpha: 1).cgColor; ring.lineWidth = 1 }
}

/// The Eraser tool: a drag takes what it passes out of all open shapes. Lines end there, and regions are closed again along its edge: https://help.figma.com/hc/en-us/articles/360039957634
extension PointEditor {
  /// Shows the brush where the pointer is.
  func aimErase(_ p: CGPoint?) {
    CATransaction.begin(); CATransaction.setDisableActions(true); defer { CATransaction.commit() }; var l: CGPath?
    if let p { let b = RubberWork.brush, c = inView(p), w = max(b.weight * canvas.zoom, 3), r = CGRect(x: c.x - w / 2, y: c.y - w / 2, width: w, height: w); l = b.square ? CGPath(rect: r, transform: nil) : CGPath(ellipseIn: r, transform: nil) }
    rubber.ring.path = l; rubber.rim.path = l }
  func beginErase(_ p: CGPoint, _ f: NSEvent.ModifierFlags) { grab = .erase; chooseNone(); rubber.way = [p]; rubber.from = p; rub() }
  func goErase(_ p: CGPoint, _ f: NSEvent.ModifierFlags) {
    if f.contains(.shift) { rubber.way = [rubber.from, Editor.straight(rubber.from, p)]; aimErase(rubber.way[1]) } else { if rubber.way.last != p { rubber.way.append(p) }; aimErase(p) }; rub() }
  /// What is left of a shape, always worked out from how it was before the press. nil when it can't be erased.
  private func rubbed(_ q: OpenShape, _ swath: Once<CGPath>, _ slack: CGFloat) -> (() -> Shape)? {
    let t = q.toPage, k = abs(t.a * t.d - t.b * t.c), closing = q.node?.p.allFills.contains(where: \.visible) == true, base = q.base; guard q.node != nil, k > 1e-12 else { return nil }
    return { var u = t.inverted(); return swath.value.copy(using: &u).flatMap { base.erased($0, closing: closing, slack: slack / sqrt(k)) } ?? base } }
  private var swath: Once<CGPath> { let b = RubberWork.brush, way = rubber.way; return Once { b.swath(way, slack: b.slack) } }
  /// Shows it, worked out beside the main thread.
  private func rub() { let e = swath, slack = RubberWork.brush.slack; preview { self.rubbed($0, e, slack) } }
  /// The last of it is worked out beside the main thread too, and then goes to the file as one step.
  func endErase() {
    let e = swath, slack = RubberWork.brush.slack, l = parts.compactMap { q in rubbed(q, e, slack).map { f in (q, Once { () -> (shape: Shape, made: Settled) in let s = f(); return (s, Settled(s)) }) } }; rubber.way = []; rubber.due = l
    side.async { for (_, w) in l { _ = w.value }; DispatchQueue.main.async { [weak self] in if let self, let d = rubber.due, d.count == l.count, d.first?.1 === l.first?.1 { finishErase() } } } }
  func finishErase() {
    guard let l = rubber.due, let g = editor.engine else { return }; rubber.due = nil; let t0 = CACurrentMediaTime(); defer { RubberWork.landing = (CACurrentMediaTime() - t0) * 1000 }
    for (q, w) in l { q.shape = w.value.shape; q.ready = w.value }; still.path = nil; guard parts.contains(where: \.changed) else { unpaint(); show(); tell(); return }
    for q in parts where q.changed && !q.shape.net.pieces.isEmpty { do { try g.sync { try g.scene.settle(&q.shape) } } catch { cancel(); return } }; commit() }

  /// The rows for the brush, in the panel while the tool is in hand.
  func eraserRows() -> NSView {
    let b = RubberWork.brush, w = Field("", icon: "lineweight", range: 1...2000, help: "Weight"); w.value = Field.text(Double(b.weight)); let set = { [weak self] (v: Double) in RubberWork.brush.weight = CGFloat(v); self?.retarget() }; w.commit = { if let v = Double($0) { set(v) } }; w.scrubbing = set; w.scrubbed = set
    let s = Segmented([.init(icon: "circle", help: "Round"), .init(icon: "square", help: "Square")], index: b.square ? 1 : 0, help: "Shape of the eraser"); s.pick = { [weak self] i in RubberWork.brush.square = i == 1; self?.retarget() }
    return Captioned("Eraser", row: Group.pair(w, s)) }
}
/// Something that is worked out by the first that needs it.
final class Once<T>: @unchecked Sendable { private let make: () -> T, lock = NSLock(); private var made: T?; init(_ f: @escaping () -> T) { make = f }; var value: T { lock.lock(); defer { lock.unlock() }; if let made { return made }; let v = make(); made = v; return v } }
