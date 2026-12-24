import AppKit

/// An agent's cursor, name and dashed outlines, drawn over the canvas.
final class AgentMark: CALayer {
  private let outline = CAShapeLayer(), pointer = CALayer()
  private var boxes: [CGRect] = [], view = CGRect.null, shown = false, fade: Timer?
  static let quiet: [String: CAAction] = Dictionary(uniqueKeysWithValues: ["position", "bounds", "path", "hidden", "opacity", "sublayers", "contents", "transform"].map { ($0, NSNull()) })

  init(_ name: String, _ color: NSColor) {
    super.init(); actions = Self.quiet; zPosition = 50; isHidden = true
    outline.actions = Self.quiet; outline.fillColor = nil; outline.strokeColor = color.cgColor; outline.lineWidth = 1.5; outline.lineDashPattern = [5, 3]
    let arrow = CAShapeLayer(), p = CGMutablePath(); p.addLines(between: [CGPoint(x: 0, y: 0), CGPoint(x: 5, y: 15.5), CGPoint(x: 8.2, y: 8.6), CGPoint(x: 15, y: 5.6)]); p.closeSubpath()
    arrow.path = p; arrow.fillColor = color.cgColor; arrow.strokeColor = NSColor.white.cgColor; arrow.lineWidth = 1.2; arrow.lineJoin = .round
    let f = NSFont.systemFont(ofSize: 11, weight: .semibold), w = ceil((name as NSString).size(withAttributes: [.font: f]).width), tag = CALayer(), t = CATextLayer()
    tag.backgroundColor = color.cgColor; tag.cornerRadius = 5; tag.frame = CGRect(x: 11, y: 14, width: w + 14, height: 20)
    t.string = name; t.font = f; t.fontSize = 11; t.foregroundColor = NSColor.white.cgColor; t.contentsScale = 2; t.frame = CGRect(x: 7, y: 3, width: w + 2, height: 15); tag.addSublayer(t)
    pointer.actions = Self.quiet; pointer.anchorPoint = .zero; pointer.addSublayer(tag); pointer.addSublayer(arrow)
    addSublayer(outline); addSublayer(pointer)
  }
  override init(layer: Any) { super.init(layer: layer) }
  required init?(coder: NSCoder) { nil }
  var at: CGPoint { (pointer.presentation() ?? pointer).position }     // where it is right now, part way through a glide

  func point(_ b: [CGRect]) {
    boxes = Array(b.suffix(60)); view = .null; outline.isHidden = false; pointer.opacity = 1
    fade?.invalidate(); fade = Timer.scheduledTimer(withTimeInterval: 6, repeats: false) { [weak self] _ in self?.outline.isHidden = true; self?.pointer.opacity = 0.55 }
  }
  func place(origin o: CGPoint, zoom z: CGFloat, visible: Bool, glide: Bool) {
    let now = CGRect(x: o.x, y: o.y, width: z, height: z); guard now != view || visible != shown else { return }
    CATransaction.begin(); CATransaction.setDisableActions(true); defer { CATransaction.commit() }
    let old = at, was = shown; view = now; shown = visible; isHidden = !visible
    guard visible, let b = boxes.last else { return }
    func screen(_ r: CGRect) -> CGRect { CGRect(x: (r.minX - o.x) * z, y: (r.minY - o.y) * z, width: r.width * z, height: r.height * z) }
    let p = CGMutablePath(); for r in boxes { p.addRect(screen(r).insetBy(dx: -3, dy: -3)) }     // just outside, so the person's own selection stays visible
    outline.path = p
    let s = screen(b), to = CGPoint(x: s.minX + min(s.width * 0.5, 120), y: s.minY + min(s.height * 0.5, 80))
    pointer.removeAnimation(forKey: "glide"); pointer.position = to
    if glide, was, !UI.calm {
      let a = CABasicAnimation(keyPath: "position"); a.fromValue = NSValue(point: old); a.toValue = NSValue(point: to); a.duration = 0.4; a.timingFunction = CAMediaTimingFunction(name: .easeInEaseOut); pointer.add(a, forKey: "glide") }
  }
}

/// Who else is in the file. Names when there is room, initials when there isn't. Click for the menu.
final class AgentChips: Control {
  weak var agents: Agents?
  private struct Chip { let name: String, color: NSColor, busy: Bool, width: CGFloat }
  private var chips: [Chip] = [], more = 0, short = false, resized: NSObjectProtocol?
  private static let font = NSFont.systemFont(ofSize: 12, weight: .medium)
  init() { super.init(frame: .zero); isHidden = true; setAccessibilityElement(true); setAccessibilityRole(.popUpButton) }
  required init?(coder: NSCoder) { nil }
  override func viewDidMoveToWindow() {
    super.viewDidMoveToWindow(); resized.map(NotificationCenter.default.removeObserver)
    resized = window.map { NotificationCenter.default.addObserver(forName: NSWindow.didResizeNotification, object: $0, queue: .main) { [weak self] _ in self?.update() } }
  }
  func update() {
    guard let list = agents?.here else { return }
    isHidden = list.isEmpty
    let names = list.prefix(3).map { a in Chip(name: a.name, color: a.color, busy: a.busy, width: ceil((a.name as NSString).size(withAttributes: [.font: Self.font]).width) + 34) }
    // In the panel on the right, beside Play and the main button.
    let room = (agents?.editor.rightWide?.constant ?? 260) - 96 - (agents?.editor.keepButton?.intrinsicContentSize.width ?? 110); short = names.reduce(0) { $0 + $1.width + 4 } > room
    let fits = short ? max(1, Int((room - 24) / 32)) : 3; more = max(0, list.count - min(3, fits))
    chips = short ? names.prefix(fits).map { Chip(name: $0.name, color: $0.color, busy: $0.busy, width: 28) } : names
    let help = list.map { "\($0.name): \($0.doing)" }.joined(separator: "\n"); if toolTip != help { toolTip = help }
    setAccessibilityLabel("Agents in this file: " + list.map(\.name).joined(separator: ", ")); invalidateIntrinsicContentSize(); needsDisplay = true
  }
  override var intrinsicContentSize: NSSize { NSSize(width: chips.reduce(0) { $0 + $1.width + 4 } + (more > 0 ? 28 : 0), height: UI.height) }
  override func draw(_ r: NSRect) {
    var x: CGFloat = 0; let dark = effectiveAppearance.bestMatch(from: [.aqua, .darkAqua]) == .darkAqua
    func write(_ s: String, _ c: NSColor, _ at: CGFloat, center: Bool = false) { let t = NSAttributedString(string: s, attributes: [.font: center ? NSFont.systemFont(ofSize: 11, weight: .semibold) : Self.font, .foregroundColor: c]), z = t.size(); t.draw(at: NSPoint(x: center ? at - z.width / 2 : at, y: (bounds.height - z.height) / 2)) }
    for c in chips {
      let b = NSRect(x: x, y: 2, width: c.width, height: bounds.height - 4)
      if short { let q = NSRect(x: x + 3, y: 3, width: 22, height: 22), p = NSBezierPath(ovalIn: q); c.color.setFill(); p.fill(); write(String(c.name.prefix(2)), .white, q.midX, center: true)
        if c.busy { c.color.setStroke(); let o = NSBezierPath(ovalIn: q.insetBy(dx: -2, dy: -2)); o.lineWidth = 1.5; o.stroke() } }
      else {
        c.color.withAlphaComponent((pressed ? 0.3 : hovering ? 0.24 : 0.16) + (dark ? 0.2 : 0)).setFill(); NSBezierPath(roundedRect: b, xRadius: b.height / 2, yRadius: b.height / 2).fill()
        let d = NSRect(x: x + 9, y: bounds.midY - 4, width: 8, height: 8); c.color.setFill(); NSBezierPath(ovalIn: d).fill()
        if c.busy { c.color.withAlphaComponent(0.5).setStroke(); let o = NSBezierPath(ovalIn: d.insetBy(dx: -2.5, dy: -2.5)); o.lineWidth = 1.5; o.stroke() }
        write(c.name, UI.ink, x + 23) }
      x += c.width + 4 }
    if focused { let l = NSBezierPath(roundedRect: bounds.insetBy(dx: 0.75, dy: 0.75), xRadius: bounds.height / 2, yRadius: bounds.height / 2); UI.accent.setStroke(); l.lineWidth = 1.5; l.stroke() }
    if more > 0 { write("+\(more)", UI.dim, x + 12, center: true) }
  }
  private func open() { guard let a = agents else { return }; pressed = true; MenuList.show(a.entries(), from: bounds, in: self) { [weak self] in self?.pressed = false; self?.hovering = false } }
  override var acceptsFirstResponder: Bool { takesFocus }
  override func keyDown(with e: NSEvent) { if [36, 49, 76, 125].contains(e.keyCode) { open() } else { super.keyDown(with: e) } }
  override func mouseDown(with e: NSEvent) { open() }
  override func accessibilityPerformPress() -> Bool { open(); return true }
}
