import AppKit
import FigCodec

/// How far a place is from the chosen points, across and down, while Option is held over a shape that is being edited.
final class PointGauge: CALayer {
  private let lines = CAShapeLayer(), texts = (0..<4).map { _ in CATextLayer() }
  /// What the numbers say. For tests.
  private(set) var numbers: [Double] = []
  override init() {
    super.init(); lines.fillColor = nil; lines.strokeColor = Arranger.tint; lines.lineWidth = 1; addSublayer(lines)
    for t in texts { t.font = UI.font(11, .semibold); t.fontSize = 11; t.alignmentMode = .center; t.contentsScale = UI.sharp; t.cornerRadius = 4; t.backgroundColor = Arranger.tint; t.foregroundColor = NSColor.white.cgColor; t.isHidden = true; addSublayer(t) } }
  override init(layer: Any) { super.init(layer: layer) }
  required init?(coder: NSCoder) { nil }
  func clear() { guard lines.path != nil else { return }; lines.path = nil; numbers = []; texts.forEach { $0.isHidden = true } }

  /// Places are on the page. From outside the box one line goes across and one down, and they meet at the corner. From inside there is one to each side of it.
  func show(from a: CGRect, to b: CGPoint, on c: Canvas) {
    let p = CGMutablePath(); numbers = []; texts.forEach { $0.isHidden = true }; func spot(_ q: CGPoint) -> CGPoint { CGPoint(x: (q.x - c.origin.x) * c.zoom, y: (q.y - c.origin.y) * c.zoom) }
    func line(_ u: CGPoint, _ v: CGPoint) {
      let d = Double(abs(v.x - u.x) + abs(v.y - u.y)); guard d >= 0.005, numbers.count < texts.count else { return }; let s = spot(u), e = spot(v), w = Field.text(d), t = texts[numbers.count], wide = CGFloat(w.count) * 7 + 10; p.move(to: s); p.addLine(to: e); numbers.append(d)
      // A number that would hide its own line, and the point at its end, stands beside it instead, away from the other line.
      var m = CGPoint(x: (s.x + e.x) / 2, y: (s.y + e.y) / 2); if abs(e.x - s.x) > abs(e.y - s.y) { if abs(e.x - s.x) < wide + 14 { m.y += b.y > u.y ? -16 : 16 } } else if abs(e.y - s.y) < 30 { m.x += (b.x < a.minX ? -1 : 1) * (wide / 2 + 9) }
      t.string = w; t.isHidden = false; t.frame = CGRect(x: (m.x - wide / 2).rounded(), y: (m.y - 8).rounded(), width: wide, height: 16) }
    if b.x > a.minX, b.x < a.maxX, b.y > a.minY, b.y < a.maxY { line(CGPoint(x: a.minX, y: b.y), b); line(b, CGPoint(x: a.maxX, y: b.y)); line(CGPoint(x: b.x, y: a.minY), b); line(b, CGPoint(x: b.x, y: a.maxY)) }
    else { let near = CGPoint(x: min(max(b.x, a.minX), a.maxX), y: min(max(b.y, a.minY), a.maxY)), corner = CGPoint(x: b.x, y: near.y); line(near, corner); line(corner, b) }
    let e = spot(b); p.addEllipse(in: CGRect(x: e.x - 5, y: e.y - 5, width: 10, height: 10)); lines.path = p }
}
