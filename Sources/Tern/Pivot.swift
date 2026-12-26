import AppKit
import FigCodec

/// The point a selection is turned about: its middle, until someone moves it. ⌥R shows it as a target that can be dragged.
/// https://help.figma.com/hc/en-us/articles/360039956914
final class Pivot {
  private unowned let canvas: Canvas
  private let ring = CAShapeLayer(), halo = CAShapeLayer()
  /// The layers it is shown for.
  private var ids: [Int] = []
  /// For several layers together, as a share of the box around them. Gone with the selection.
  private var many: (ids: [Int], at: CGPoint)?
  private var before: CGPoint?
  init(_ c: Canvas) {
    canvas = c; for l in [halo, ring] { l.actions = ["path": NSNull(), "hidden": NSNull()]; l.fillColor = nil; l.isHidden = true; l.lineCap = .round; c.layer?.addSublayer(l) }
    halo.strokeColor = NSColor.white.cgColor; halo.lineWidth = 4; ring.strokeColor = Look.mark.cgColor; ring.lineWidth = 1.5 }

  private var chosen: [Int] { canvas.selection.map(\.index) }
  var isShown: Bool { !ids.isEmpty && ids == chosen }
  /// Shows or hides the target. False when what is selected can't be turned.
  func flip() -> Bool { if isShown { hide(); return true }; guard canvas.arranger.canTurn() else { return false }; ids = chosen; place(); return true }
  func hide() { ids = []; place() }

  /// Its share of a layer's width and height.
  func share(_ n: Node) -> CGPoint { canvas.engine?.pivots[n.index] ?? n.p.turnsAbout ?? CGPoint(x: 0.5, y: 0.5) }
  /// Writes a moved point into the file.
  var onMoved: (Node, CGPoint) -> Void = { _, _ in }
  /// Where it is on the page now.
  var spot: CGPoint? {
    let l = canvas.selection; if l.count == 1, let n = l.first, let z = n.p.size { let s = share(n); return CGPoint(x: z.width * s.x, y: z.height * s.y).applying(n.toPage) }
    guard l.count > 1, let f = canvas.selectionFrame else { return nil }; let s = many.flatMap { $0.ids == chosen ? $0.at : nil } ?? CGPoint(x: 0.5, y: 0.5); return CGPoint(x: f.minX + f.width * s.x, y: f.minY + f.height * s.y) }
  private func set(_ p: CGPoint) {
    let l = canvas.selection; if l.count == 1, let n = l.first, let z = n.p.size, z.width > 0, z.height > 0 {
      let q = p.applying(n.toPage.inverted()), s = CGPoint(x: q.x / z.width, y: q.y / z.height); canvas.engine?.pivots[n.index] = s }
    else if l.count > 1, let f = canvas.selectionFrame, f.width > 0, f.height > 0 { many = (chosen, CGPoint(x: (p.x - f.minX) / f.width, y: (p.y - f.minY) / f.height)) } }
  /// The box around several layers changes while they turn. The point doesn't.
  func keep(_ p: CGPoint) { if canvas.selection.count > 1, many?.ids == chosen { set(p) }; place() }

  func contains(_ p: CGPoint) -> Bool { guard isShown, let s = spot else { return false }; return hypot(p.x - s.x, p.y - s.y) * canvas.zoom <= 10 }
  func take() { before = spot; held = canvas.selection.first.flatMap { canvas.engine?.pivots[$0.index] } }
  private var held: CGPoint?
  func putBack() { if canvas.selection.count == 1, let n = canvas.selection.first { canvas.engine?.pivots[n.index] = held } else if let b = before { set(b) }; before = nil; place() }
  /// Let go of: a layer keeps it in the file. Where it can't, it lasts until the file is closed.
  func drop() {
    before = nil; guard canvas.selection.count == 1, let n = canvas.selection.first, let g = canvas.engine, let s = g.pivots[n.index] else { return }
    guard g.sync({ g.scene.canKeepTurningPoint(n) }) else { return }; g.pivots[n.index] = nil; onMoved(n, s); place() }
  /// Corners, sides and the middle attract it. ⌃ lets it go anywhere.
  func drag(_ p: CGPoint, free: Bool) {
    var q = p; if !free { var best = 6 / canvas.zoom
      for s in stops() { let d = hypot(s.x - p.x, s.y - p.y); if d <= best { best = d; q = s } } }
    set(q); place() }
  private func stops() -> [CGPoint] {
    let l = canvas.selection, parts: [CGFloat] = [0, 0.5, 1]; var out: [CGPoint] = []; let one = l.count == 1 ? l.first : nil, box = one.map { CGRect(origin: .zero, size: $0.p.size ?? .zero) } ?? canvas.selectionFrame ?? .zero, t = one?.toPage ?? .identity
    for y in parts { for x in parts { out.append(CGPoint(x: box.minX + box.width * x, y: box.minY + box.height * y).applying(t)) } }; return out }

  /// With everything else that is drawn over the selection.
  func place() {
    CATransaction.begin(); CATransaction.setDisableActions(true); defer { CATransaction.commit() }
    if !ids.isEmpty, ids != chosen { ids = [] }; if let m = many, m.ids != chosen { many = nil }
    let turning = canvas.arranger.turnedBy != 0, moved = canvas.selection.count == 1 ? canvas.selection.first.flatMap { canvas.engine?.pivots[$0.index] ?? $0.p.turnsAbout }.map { $0 != CGPoint(x: 0.5, y: 0.5) } == true : many != nil
    guard isShown || turning && moved, let s = spot else { ring.isHidden = true; halo.isHidden = true; return }
    let q = canvas.screen(CGRect(origin: s, size: .zero)).origin, path = CGMutablePath(); path.addEllipse(in: CGRect(x: q.x - 5, y: q.y - 5, width: 10, height: 10))
    for (x, y) in [(1, 0), (-1, 0), (0, 1), (0, -1)] as [(CGFloat, CGFloat)] { path.move(to: CGPoint(x: q.x + x * 5, y: q.y + y * 5)); path.addLine(to: CGPoint(x: q.x + x * 9, y: q.y + y * 9)) }
    for l in [halo, ring] { l.path = path; l.isHidden = false } }
}

extension Driver {
  /// pivot : where the turning point is and whether it shows.
  func pivotLine(_ w: [String]) -> Bool {
    guard w[0] == "pivot" else { return false }; let p = editor.canvas.arranger.pivot, s = p.spot; log += "   turning point \(p.isShown ? "shown" : "hidden") at \(s.map { "\(Field.text(Double($0.x))), \(Field.text(Double($0.y)))" } ?? "nowhere")\n"; return true }
}
