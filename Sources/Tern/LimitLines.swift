import AppKit
import FigCodec

/// Red lines on the canvas where a layer can't become smaller or larger: while typing or a padding is stopped by a limit, and over the W or H of a layer that has one.
final class LimitLines {
  struct Preview { let layers: [Node], axis: Int, least: Bool, most: Bool }
  private unowned let hands: Hands; private var canvas: Canvas { hands.editor.canvas }
  private let line = CAShapeLayer()
  /// The sides a layer would have, across (0) or down (1): its place on the page and its size.
  struct Side { let at: CGAffineTransform, size: CGSize, axis: Int }
  /// While the pointer rests on another way to get a size.
  var sizes: [Side] = [] { didSet { if !(sizes.isEmpty && oldValue.isEmpty) { update() } } }
  /// What the pointer rests on in the panel.
  var preview: Preview? { didSet { update() } }
  init(_ h: Hands) {
    hands = h; line.fillColor = nil; line.strokeColor = HandleView.ink.cgColor; line.lineWidth = 1.5; line.zPosition = 1; line.actions = ["path": NSNull(), "hidden": NSNull()]; canvas.layer?.addSublayer(line)
    let was = canvas.onOverlay; canvas.onOverlay = { [weak self] in was(); self?.update() } }
  /// For test scripts.
  private(set) var shown: [String] = []

  func update() {
    let p = CGMutablePath(); shown = []
    if !sizes.isEmpty { for s in sizes { mark(p, s.at, s.size, s.axis, [0, s.axis == 0 ? s.size.width : s.size.height]) } }
    else if let v = preview { for n in v.layers where n.takesLimits { let l = n.limits(v.axis); mark(p, n, v.axis, [0] + (v.least ? [l.least] : []).compactMap { $0 } + (v.most ? [l.most] : []).compactMap { $0 }) } }
    else { for n in changing() { for d in 0...1 where n.stopped(d) { mark(p, n, d, [0, d == 0 ? n.p.size!.width : n.p.size!.height]) } } }
    if p.isEmpty { if line.path != nil { line.path = nil } } else { CATransaction.begin(); CATransaction.setDisableActions(true); line.path = p; CATransaction.commit() } }
  /// The layer whose contents change at this moment, and everything around it.
  private func changing() -> [Node] {
    let e = hands.editor; guard let n = e.texting?.live?.isTrying == true ? e.texting?.node : hands.handles.padding else { return [] }
    var out: [Node] = [], q: Node? = n; while let k = q, k.p.type != "CANVAS" { out.append(k); q = k.parent }; return out }
  /// A line across the layer at each of the places, which also holds for turned layers.
  private func mark(_ p: CGMutablePath, _ n: Node, _ d: Int, _ at: [CGFloat]) {
    guard at.count > 1, let z = n.p.size else { return }; mark(p, n.toPage, z, d, at) }
  private func mark(_ p: CGMutablePath, _ t: CGAffineTransform, _ z: CGSize, _ d: Int, _ at: [CGFloat]) {
    let end = d == 0 ? z.height : z.width
    func point(_ a: CGFloat, _ b: CGFloat) -> CGPoint { canvas.screen(CGRect(origin: (d == 0 ? CGPoint(x: a, y: b) : CGPoint(x: b, y: a)).applying(t), size: .zero)).origin }
    for a in at { p.move(to: point(a, 0)); p.addLine(to: point(a, end)) }
    shown.append("\(d == 0 ? "width" : "height") \(at.map { Field.text(Double($0)) }.joined(separator: " "))") }
}

/// Lies over the letter of a size field. When the layer has a limit there, the letter gets a line on each side, and resting on it shows the limits on the canvas.
final class LimitMark: NSView {
  private weak var hands: Hands?; private let what: LimitLines.Preview, lined: Bool
  init(_ h: Hands, _ p: LimitLines.Preview, lined: Bool) { hands = h; what = p; self.lined = lined; super.init(frame: .zero); translatesAutoresizingMaskIntoConstraints = false }
  required init?(coder: NSCoder) { nil }
  override var isFlipped: Bool { true }
  /// Presses and drags go to the field below.
  override func hitTest(_ p: NSPoint) -> NSView? { nil }
  override func updateTrackingAreas() { trackingAreas.forEach(removeTrackingArea); addTrackingArea(NSTrackingArea(rect: bounds, options: [.mouseEnteredAndExited, .activeInActiveApp, .inVisibleRect], owner: self)); super.updateTrackingAreas() }
  override func mouseEntered(with e: NSEvent) { over(true) }
  override func mouseExited(with e: NSEvent) { over(false) }
  private var on = false
  func over(_ v: Bool) { guard v != on else { return }; on = v; hands?.limits.preview = v ? what : nil }
  override func viewDidMoveToWindow() { super.viewDidMoveToWindow(); if window == nil { over(false) } }
  override func draw(_ r: NSRect) {
    guard lined else { return }; UI.dim.setFill(); let c = bounds.midY, w = ceil(NSAttributedString(string: what.axis == 0 ? "W" : "H", attributes: [.font: UI.font(11)]).size().width)
    if what.axis == 0 { for x in [6, 11 + w] { NSRect(x: x, y: c - 4, width: 1, height: 8).fill() } } else { for y in [c - 8, c + 7] { NSRect(x: 9, y: y, width: w, height: 1).fill() } } }
  /// Puts one over a field, in place of the one before.
  static func put(on f: Field, _ hands: Hands, _ p: LimitLines.Preview?, wide: CGFloat = 24, lined: Bool = true) {
    let was = f.subviews.compactMap { $0 as? LimitMark }, kept = was.first?.on == true
    // The panel is filled again after every change; the lines stay while the pointer does.
    was.forEach { $0.on = false; $0.removeFromSuperview() }
    guard let p else { if kept { hands.limits.preview = nil }; return }
    let m = LimitMark(hands, p, lined: lined); f.addSubview(m); NSLayoutConstraint.activate([m.leadingAnchor.constraint(equalTo: f.leadingAnchor), m.topAnchor.constraint(equalTo: f.topAnchor), m.bottomAnchor.constraint(equalTo: f.bottomAnchor), m.widthAnchor.constraint(equalToConstant: wide)])
    if kept { m.over(true) } }
}

extension Editor {
  /// The letters W and H of what is selected, with their limits.
  func markLimits(_ l: [Node]) {
    for (d, k) in ["Width", "Height"].enumerated() { guard let f = fields[k] else { continue }
      let some = l.count <= 200 ? l.filter { $0.takesLimits && ($0.limits(d).least != nil || $0.limits(d).most != nil) } : []
      LimitMark.put(on: f, hands, some.isEmpty ? nil : LimitLines.Preview(layers: some, axis: d, least: true, most: true)); f.tapped = some.isEmpty ? nil : { [weak self] in self?.revealLimits(l, d) } } }
}
