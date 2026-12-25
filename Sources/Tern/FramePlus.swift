import AppKit
import FigCodec

/// With the frame tool, a plus at the left and right of the frame under the pointer. It puts a copy there, or with Option an empty frame of the same size.
/// https://help.figma.com/hc/en-us/articles/360041539473
final class FramePlus {
  private unowned let editor: Editor; private var canvas: Canvas { editor.canvas }
  /// The frame that has the signs now.
  private(set) var frame: Node?; private(set) lazy var signs = [true, false].map { left in PlusSign(left) { [weak self] in self?.add(left: left, empty: $0) } }
  init(_ e: Editor) { editor = e }
  private var usable: Bool { canvas.shape == "FRAME" && canvas.drawing == nil && !canvas.space && !canvas.inspecting && !canvas.texting }

  /// The pointer is here, in the coordinates of the canvas.
  func look(_ at: NSPoint?) {
    guard usable, let at, let g = editor.engine, let page = canvas.page else { return show(nil) }
    // On the way to a sign the frame keeps it, also across the gap.
    if let f = frame, signs.contains(where: { !$0.isHidden && $0.frame.insetBy(dx: -6, dy: -6).contains(at) }) || reach(f).contains(at) { return }
    let p = CGPoint(x: canvas.origin.x + at.x / canvas.zoom, y: canvas.origin.y + at.y / canvas.zoom)
    guard let n = g.glance({ kids -> Node? in
      func top(_ l: [Node]) -> Node? { for k in l.reversed() where k.p.visible != false && k.p.size != nil && k.pageFrame.contains(p) { if k.p.type == "SECTION" { return top(kids(k)) }; return k }; return nil }
      return top(kids(page)) }) else { return }
    show(n.flatMap { g.scene.canAddBeside($0) ? $0 : nil }) }
  /// The strip between a frame and its signs.
  private func reach(_ n: Node) -> CGRect { let r = canvas.screen(n.pageFrame), y = signs[0].frame.midY; return CGRect(x: r.minX - 44, y: y - 16, width: r.width + 88, height: 32) }
  private func show(_ n: Node?) { guard n !== frame else { return }; frame = n; place() }
  /// Puts the signs where the frame is on screen now. In the middle of the gap to the next frame, if there is one.
  func place() {
    guard let n = frame, usable, let g = editor.engine, n.parent != nil else { frame = nil; for s in signs where s.superview != nil { s.isHidden = true }; return }
    let r = canvas.screen(n.pageFrame); guard r.height >= 28, r.width >= 12 else { for s in signs { s.isHidden = true }; return }
    for s in signs { let known: CGFloat? = g.glance { _ in g.scene.beside(n, left: s.left)?.gap ?? 100 }, gap = (known ?? 100) * canvas.zoom, d = min(max(gap / 2, 18), 28), side = PlusSign.side
      if s.superview !== canvas { canvas.addSubview(s) }; s.isHidden = false
      s.frame = NSRect(x: ((s.left ? r.minX - d : r.maxX + d) - side / 2).rounded(), y: (min(max(r.midY, max(r.minY, 0) + side), min(r.maxY, canvas.bounds.maxY) - side) - side / 2).rounded(), width: side, height: side); s.swap() } }
  private func add(left: Bool, empty: Bool) {
    guard let n = frame else { return }; show(nil); editor.endTrial()
    // The tool stays, so the next one is a click away.
    editor.act { g in let r = try g.scene.addBeside(n, left: left, empty: empty); return (r.0, [r.1]) }; canvas.aimAgain() }
}

/// A round plus.
final class PlusSign: Control {
  static let side: CGFloat = 24; let left: Bool; private let run: (Bool) -> Void
  init(_ left: Bool, _ f: @escaping (Bool) -> Void) { self.left = left; run = f; super.init(frame: NSRect(x: 0, y: 0, width: Self.side, height: Self.side)); isHidden = true; setAccessibilityElement(true); setAccessibilityRole(.button); swap() }
  required init?(coder: NSCoder) { nil }
  private var empty: Bool { NSEvent.modifierFlags.contains(.option) }
  /// The words follow the Option key.
  func swap() { let t = empty ? "Add empty frame" : "Duplicate frame (⌥ for an empty one)"; if toolTip != t { toolTip = t }; setAccessibilityLabel((empty ? "Add empty frame " : "Duplicate frame ") + (left ? "to the left" : "to the right")) }
  override var intrinsicContentSize: NSSize { NSSize(width: Self.side, height: Self.side) }
  override func resetCursorRects() { addCursorRect(bounds, cursor: .arrow) }
  override func draw(_ r: NSRect) {
    let o = NSBezierPath(ovalIn: bounds.insetBy(dx: 2, dy: 2)); (pressed ? UI.brandDown : hovering ? UI.brandHover : UI.brand).setFill(); o.fill()
    let c = NSPoint(x: bounds.midX, y: bounds.midY), p = NSBezierPath(); p.lineWidth = 1.5; p.lineCapStyle = .round; p.move(to: NSPoint(x: c.x - 4, y: c.y)); p.line(to: NSPoint(x: c.x + 4, y: c.y)); p.move(to: NSPoint(x: c.x, y: c.y - 4)); p.line(to: NSPoint(x: c.x, y: c.y + 4)); NSColor.white.setStroke(); p.stroke() }
  override func mouseDown(with e: NSEvent) { Tooltip.hide(); if press(in: bounds, { pressed = $0 }) { run(NSApp.currentEvent?.modifierFlags.contains(.option) ?? e.modifierFlags.contains(.option)) } }
  override func accessibilityPerformPress() -> Bool { run(empty); return true }
}

extension Driver {
  /// plusat x y : the pointer there with the frame tool. plus left | right [empty] : presses that sign.
  func plusLine(_ w: [String]) -> Bool {
    let f = editor.framePlus
    switch w[0] {
    case "plusat": mouse(.mouseMoved, at(w[1], w[2]), []); log += "   signs: \(f.frame?.p.name ?? "none") \(f.signs.filter { !$0.isHidden }.map { "\(Int($0.frame.midX)),\(Int($0.frame.midY))" })\n"
    case "plus": guard f.frame != nil else { log += "NOT FOUND sign\n"; break }; f.signs[w[1] == "left" ? 0 : 1].tap(w.count > 2)
      log += "   \((editor.canvas.page?.children ?? []).map { "\($0.p.name ?? "") \(Int($0.p.transform?.tx ?? 0))" }), chosen \(editor.picked.map { $0.p.name ?? "" })\n"
    default: return false }
    return true }
}
extension PlusSign { func tap(_ empty: Bool) { run(empty) } }
