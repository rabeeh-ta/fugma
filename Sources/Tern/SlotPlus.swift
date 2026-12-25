import AppKit
import FigCodec

/// The plus on the slot under the pointer. It opens the list of components, and the one that is picked goes into the slot.
/// https://help.figma.com/hc/en-us/articles/39745565646871
final class SlotPlus {
  private unowned let editor: Editor; private var canvas: Canvas { editor.canvas }
  /// The slot that has the sign now.
  private(set) var slot: Node?; private(set) lazy var sign = SlotSign { [weak self] in self?.offer() }; private weak var list: MenuList?
  init(_ e: Editor) { editor = e
    let seen = canvas.onAim, was = canvas.onOverlay; canvas.onAim = { [weak self] in seen($0); self?.look($0) }; canvas.onOverlay = { [weak self] in was(); self?.place() } }
  private var usable: Bool { canvas.shape == nil && !canvas.hand && !canvas.space && !canvas.inspecting && !canvas.texting && !canvas.pointing && !canvas.arranger.isDragging && !canvas.arranger.scaling && canvas.only == nil }

  /// The pointer is here, in the coordinates of the canvas.
  func look(_ at: NSPoint?) {
    guard list == nil else { return }; guard usable, let at, let g = editor.engine, let n = canvas.hovered ?? slot else { return show(nil) }
    if slot != nil, !sign.isHidden, sign.frame.insetBy(dx: -4, dy: -4).contains(at) { return }
    let p = CGPoint(x: canvas.origin.x + at.x / canvas.zoom, y: canvas.origin.y + at.y / canvas.zoom); guard let s = g.glance({ kids in g.scene.slot(at: p, around: n, kids) }) else { return }; show(s) }
  private func show(_ n: Node?) { guard n !== slot else { return }; slot = n; place() }
  /// In the middle of an empty slot. In one that has layers, on the edge where the next one goes.
  func place() {
    guard let n = slot, usable || list != nil, let g = editor.engine, n.parent != nil, let z = n.p.size else { if slot != nil, list == nil { slot = nil }; if sign.superview != nil { sign.isHidden = true }; return }
    let empty = g.glance { $0(n).allSatisfy { $0.p.visible == false } } ?? n.children.isEmpty, spot = empty ? CGPoint(x: z.width / 2, y: z.height / 2) : n.p.stack == 1 ? CGPoint(x: z.width, y: z.height / 2) : CGPoint(x: z.width / 2, y: z.height)
    let r = canvas.screen(CGRect(origin: .zero, size: z).applying(n.toPage)), c = canvas.screen(CGRect(origin: spot.applying(n.toPage), size: .zero)).origin, side = SlotSign.side
    guard r.width >= 16, r.height >= 8, canvas.bounds.insetBy(dx: 4, dy: 4).contains(c) else { sign.isHidden = true; return }
    if sign.superview !== canvas { canvas.addSubview(sign) }; sign.isHidden = false; sign.frame = NSRect(x: (c.x - side / 2).rounded(), y: (c.y - side / 2).rounded(), width: side, height: side) }
  func offer() {
    guard let n = slot, list == nil else { return }
    editor.offerInstances(for: n, from: sign.bounds, in: sign) { [weak self] m in self?.list = m; self?.sign.lies = m != nil; if m == nil { self?.canvas.aimAgain(); self?.place() } } }
}

/// A round pink plus.
final class SlotSign: Control {
  static let side: CGFloat = 24; private let run: () -> Void
  /// Its list is open.
  var lies = false { didSet { needsDisplay = true } }
  init(_ f: @escaping () -> Void) { run = f; super.init(frame: NSRect(x: 0, y: 0, width: Self.side, height: Self.side)); isHidden = true; toolTip = "Add instances"; setAccessibilityElement(true); setAccessibilityRole(.button); setAccessibilityLabel("Add instances") }
  required init?(coder: NSCoder) { nil }
  override var intrinsicContentSize: NSSize { NSSize(width: Self.side, height: Self.side) }
  override func resetCursorRects() { addCursorRect(bounds, cursor: .arrow) }
  override func draw(_ r: NSRect) {
    let o = NSBezierPath(ovalIn: bounds.insetBy(dx: 2, dy: 2)); SlotMarks.tint.setFill(); o.fill(); if pressed || lies { NSColor.black.withAlphaComponent(0.2).setFill(); o.fill() } else if hovering { NSColor.white.withAlphaComponent(0.16).setFill(); o.fill() }
    let c = NSPoint(x: bounds.midX, y: bounds.midY), p = NSBezierPath(); p.lineWidth = 1.5; p.lineCapStyle = .round; p.move(to: NSPoint(x: c.x - 4, y: c.y)); p.line(to: NSPoint(x: c.x + 4, y: c.y)); p.move(to: NSPoint(x: c.x, y: c.y - 4)); p.line(to: NSPoint(x: c.x, y: c.y + 4)); NSColor.white.setStroke(); p.stroke() }
  override func mouseDown(with e: NSEvent) { Tooltip.hide(); if press(in: bounds, { pressed = $0 }) { run() } }
  override func accessibilityPerformPress() -> Bool { run(); return true }
}

extension Driver {
  /// slotat x y : the pointer there, and which slot has the plus. slotplus : presses it.
  func slotLine(_ w: [String]) -> Double? {
    let s = editor.slotPlus
    switch w[0] {
    case "slotat": mouse(.mouseMoved, at(w[1], w[2]), []); log += "   plus on: \(s?.slot?.p.name ?? "none") \(s?.sign.isHidden == false ? "at \(Int(s!.sign.frame.midX)),\(Int(s!.sign.frame.midY))" : "")\n"; return 0.2
    case "slotplus": guard s?.slot != nil else { log += "NOT FOUND plus\n"; return 0.1 }; s?.offer(); return 0.6
    default: return nil } }
}
