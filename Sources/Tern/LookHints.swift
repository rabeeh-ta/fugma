import AppKit
import FigCodec

/// In Dev Mode, with nothing selected: the layer under the pointer shows its size, its padding and the space between what is in it.
/// https://help.figma.com/hc/en-us/articles/15023152204951
final class LookHints {
  private unowned let canvas: Canvas; private let bands = CAShapeLayer(), gaps = CAShapeLayer(), size = CATextLayer(); private var labels: [CATextLayer] = []; private weak var node: Node?
  /// What is shown, for the test driver.
  private(set) var report = "nothing"
  init(_ c: Canvas) { canvas = c; let still: [String: CAAction] = ["path": NSNull(), "hidden": NSNull(), "position": NSNull(), "bounds": NSNull(), "string": NSNull(), "contents": NSNull()]
    for l in [bands, gaps] { l.actions = still; l.strokeColor = nil; l.zPosition = 4; c.layer?.addSublayer(l) }; size.actions = still; size.zPosition = 5; size.isHidden = true; c.layer?.addSublayer(size) }
  /// `n` nil puts it away.
  func show(_ n: Node?) { if n == nil, node == nil { return }; node = n; place() }
  /// The view moved.
  func follow() { if node != nil { place() } }

  /// Bands on the page with their numbers: the padding of a frame, and what lies between two of its layers. Only what is built already is looked at.
  static func layout(_ n: Node) -> (pads: [(box: CGRect, value: CGFloat)], gaps: [(box: CGRect, value: CGFloat)]) {
    guard let axis = n.p.stack, axis > 0 else { return ([], []) }; let t = n.toPage; guard abs(t.b) < 1e-6, abs(t.c) < 1e-6, t.a > 0, t.d > 0 else { return ([], []) }
    let f = n.pageFrame, left = n.pads[0] * t.a, top = n.pads[1] * t.d, right = n.pads[2] * t.a, foot = n.pads[3] * t.d
    let inner = CGRect(x: f.minX + left, y: f.minY + top, width: max(f.width - left - right, 0), height: max(f.height - top - foot, 0))
    let sides: [(box: CGRect, value: CGFloat)] = [(CGRect(x: f.minX, y: f.minY, width: f.width, height: top), n.pads[1]), (CGRect(x: f.maxX - right, y: inner.minY, width: right, height: inner.height), n.pads[2]),
      (CGRect(x: f.minX, y: f.maxY - foot, width: f.width, height: foot), n.pads[3]), (CGRect(x: f.minX, y: inner.minY, width: left, height: inner.height), n.pads[0])]
    let pads = sides.filter { $0.value > 0 }
    guard axis < 3, n.p.flow?.wrap != true, let all = n.ready, all.count <= 200 else { return (pads, []) }; let across = axis == 1
    let l = all.filter { $0.p.visible != false && $0.p.absolute != true && $0.p.size != nil }.map(\.pageFrame).sorted { across ? $0.minX < $1.minX : $0.minY < $1.minY }
    let gaps = zip(l, l.dropFirst()).compactMap { a, b -> (box: CGRect, value: CGFloat)? in let d = across ? b.minX - a.maxX : b.minY - a.maxY; guard d > 0.5 else { return nil }
      return (across ? CGRect(x: a.maxX, y: inner.minY, width: d, height: inner.height) : CGRect(x: inner.minX, y: a.maxY, width: inner.width, height: d), d / (across ? t.a : t.d)) }
    return (pads, gaps) }

  private func place() {
    CATransaction.begin(); CATransaction.setDisableActions(true); defer { CATransaction.commit() }
    guard let n = node, n.parent != nil || n === canvas.page, n.p.type != "CANVAS" else { bands.path = nil; gaps.path = nil; size.isHidden = true; labels.forEach { $0.isHidden = true }; report = "nothing"; return }
    let l = Self.layout(n), f = canvas.screen(n.pageFrame), z = n.p.size ?? .zero, a = CGMutablePath(), b = CGMutablePath(); var k = 0
    func tell(_ s: String, _ r: CGRect, _ c: CGColor) {
      if labels.count <= k { let t = CATextLayer(); t.actions = size.actions; t.zPosition = 5; canvas.layer?.addSublayer(t); labels.append(t) }; let t = labels[k]; k += 1; let w = CGFloat(s.count) * 7 + 8
      style(t, s, c); t.frame = CGRect(x: (r.midX - w / 2).rounded(), y: (r.midY - 8).rounded(), width: w, height: 16); t.isHidden = false }
    let blue = canvas.effectiveAppearance.resolve(UI.accent)
    for (i, set) in [l.pads, l.gaps].enumerated() { for x in set where k < 60 { let r = canvas.screen(x.box); (i == 0 ? a : b).addRect(r); if max(r.width, r.height) > 24, r.intersects(canvas.bounds) { tell(Handover.brief(x.value), r, i == 0 ? blue.cgColor : Arranger.tint) } } }
    for t in labels.dropFirst(k) { t.isHidden = true }
    bands.path = a; bands.fillColor = blue.withAlphaComponent(0.18).cgColor; gaps.path = b; gaps.fillColor = NSColor(cgColor: Arranger.tint)?.withAlphaComponent(0.18).cgColor
    let s = "\(Field.text(Double(z.width))) × \(Field.text(Double(z.height)))", w = CGFloat(s.count) * 6.6 + 12, low = canvas.bounds.maxY - 24, v = f.intersection(canvas.bounds), mid = v.isNull ? f.midX : v.midX
    style(size, s, blue.cgColor); size.isHidden = !f.intersects(canvas.bounds); size.frame = CGRect(x: min(max(mid - w / 2, 4), max(4, canvas.bounds.maxX - w - 4)).rounded(), y: (f.minY < low ? min(f.maxY + 7, low) : f.maxY + 7).rounded(), width: w, height: 17)
    report = "\(n.p.name ?? ""): \(s), padding \(l.pads.map { Handover.brief($0.value) }), gaps \(l.gaps.map { Handover.brief($0.value) })" }
  private func style(_ t: CATextLayer, _ s: String, _ c: CGColor) { t.string = s; t.font = UI.font(11, .semibold); t.fontSize = 11; t.alignmentMode = .center; t.contentsScale = UI.sharp; t.cornerRadius = 4; t.backgroundColor = c; t.foregroundColor = NSColor.white.cgColor }
}
