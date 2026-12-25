import AppKit
import FigCodec

/// Choosing layers and placing new ones with the keyboard alone.
/// https://help.figma.com/hc/en-us/articles/360040328653
///
/// ⌥Space shows a pink cursor. The arrow keys move it, Return takes what is under it, ⌘ with the arrow keys draws a box, Escape puts it away.
/// With a tool chosen, the arrow keys move the view and a cross in the middle shows where Return puts the new layer.
final class KeyCursor {
  private unowned let canvas: Canvas
  private let halo = CAShapeLayer(), mark = CAShapeLayer()
  private static let pink = NSColor(srgbRed: 0.95, green: 0.24, blue: 0.62, alpha: 1).cgColor
  /// Where the cursor is on the page, and the corner of its box that moves.
  private(set) var at: CGPoint?, far: CGPoint?; private weak var page: Node?
  /// The layer it just took. Tab goes into it, and from then on to its neighbors.
  private weak var taken: Node?
  private(set) var crossed = false
  init(_ c: Canvas) { canvas = c; for l in [halo, mark] { l.actions = ["path": NSNull(), "hidden": NSNull(), "position": NSNull()]; l.fillColor = nil; l.isHidden = true; l.lineJoin = .round; l.lineCap = .round; l.zPosition = 5; c.layer?.addSublayer(l) } }

  var isOn: Bool { at != nil && page === canvas.page }
  private var middle: CGPoint { CGPoint(x: canvas.origin.x + canvas.bounds.width / 2 / canvas.zoom, y: canvas.origin.y + canvas.bounds.height / 2 / canvas.zoom) }
  func start() {
    guard let p = canvas.page, canvas.only == nil else { NSSound.beep(); return }; if canvas.shape != nil { canvas.onShape(nil) }
    crossed = false; page = p; at = middle; far = nil; taken = nil; canvas.hover(nil); place(); Spoken.say("Keyboard selection", canvas) }
  func stop() { guard at != nil || crossed else { return }; if far != nil { canvas.arranger.endBox() }; at = nil; far = nil; taken = nil; crossed = false; place() }
  /// The pointer is back: it shows itself where a click would put the layer.
  func mouse() { if crossed { crossed = false; place() } }
  func showCross() { guard canvas.takesReturn else { return }; crossed = true; place() }

  /// True when the key was meant for it.
  func key(_ e: NSEvent) -> Bool {
    let f = e.modifierFlags.intersection([.command, .shift, .option, .control]), k = e.keyCode
    if k == 49, f == .option { if isOn { stop() } else { start() }; return true }
    if canvas.shape != nil {
      if at != nil { stop() }; guard canvas.takesReturn else { return false }
      if [36, 76].contains(k), f.isEmpty { crossed = false; canvas.clickPlace(middle); place(); return true }
      if (123...126).contains(k), f.subtracting(.shift).isEmpty { crossed = true }
      return false }     // the view moves
    guard isOn else { return false }
    switch k {
    case 53: stop(); return true
    case 123...126 where f.subtracting([.command, .shift]).isEmpty:
      let d: CGFloat = (f.contains(.shift) ? 50 : 10) / canvas.zoom, x: CGFloat = k == 123 ? -d : k == 124 ? d : 0, y: CGFloat = k == 126 ? -d : k == 125 ? d : 0
      if f.contains(.command) { let p = far ?? at!; far = CGPoint(x: p.x + x, y: p.y + y) } else { at = CGPoint(x: at!.x + x, y: at!.y + y); far = far.map { CGPoint(x: $0.x + x, y: $0.y + y) } }
      taken = nil; follow(); if let far { canvas.arranger.box(at!, far) }; place(); return true
    case 36, 76 where f.subtracting(.shift).isEmpty: take(add: f.contains(.shift)); return true
    case 48 where f.subtracting(.shift).isEmpty:
      guard let n = taken, canvas.selection.count == 1, canvas.selection[0] === n else { return false }; taken = nil
      guard let l = canvas.engine?.peek({ $0(n) }), let to = f.contains(.shift) ? l.first : l.last else { return false }; canvas.select([to]); canvas.onSelect(to); Spoken.say(to.p.name ?? "", canvas); return true
    default: return false }
  }
  private func take(add: Bool) {
    // A box has chosen its layers already.
    if far != nil { far = nil; canvas.arranger.endBox(); place(); return }
    canvas.arranger.take(at!, add: add); let l = canvas.selection; taken = l.count == 1 ? l[0] : nil; place(); Spoken.say(l.isEmpty ? "Nothing here" : l.count == 1 ? l[0].p.name ?? "" : "\(l.count) layers", canvas) }
  /// Moves the view until the whole box is in it, or at least the end that moves.
  private func follow() {
    let edge: CGFloat = 32, z = canvas.zoom, a = far ?? at!, b = at!, view = canvas.bounds.insetBy(dx: edge, dy: edge); guard view.width > 0, view.height > 0 else { return }
    func shift(_ lo: CGFloat, _ hi: CGFloat, _ tip: CGFloat, _ from: CGFloat, _ to: CGFloat) -> CGFloat { let (l, h) = hi - lo <= to - from ? (lo, hi) : (tip, tip); return l < from ? l - from : h > to ? h - to : 0 }
    let r = canvas.screen(CGRect(x: min(a.x, b.x), y: min(a.y, b.y), width: abs(a.x - b.x), height: abs(a.y - b.y))), tip = canvas.screen(CGRect(origin: a, size: .zero)).origin
    canvas.shiftView(shift(r.minX, r.maxX, tip.x, view.minX, view.maxX) / z, shift(r.minY, r.maxY, tip.y, view.minY, view.maxY) / z) }

  /// With everything else that is drawn over the design.
  func place() {
    CATransaction.begin(); CATransaction.setDisableActions(true); defer { CATransaction.commit() }
    if at != nil, page !== canvas.page { if far != nil { canvas.arranger.endBox() }; at = nil; far = nil }; if crossed, !canvas.takesReturn { crossed = false }
    guard let p = at ?? (crossed ? middle : nil) else { halo.isHidden = true; mark.isHidden = true; return }
    let q = canvas.screen(CGRect(origin: p, size: .zero)).origin, path = CGMutablePath()
    if at != nil {
      let tip: [(CGFloat, CGFloat)] = [(0, 0), (0, 16), (4.2, 12.3), (7, 18.6), (9.8, 17.4), (7, 11.3), (12.4, 11.3)]; path.addLines(between: tip.map { CGPoint(x: q.x + $0.0, y: q.y + $0.1) }); path.closeSubpath(); mark.fillColor = Self.pink; mark.strokeColor = NSColor.white.cgColor; mark.lineWidth = 1.2; halo.isHidden = true
      if let far { canvas.arranger.showBox(p, far) }
    } else {
      for (x, y) in [(1, 0), (0, 1)] as [(CGFloat, CGFloat)] { path.move(to: CGPoint(x: q.x - x * 10, y: q.y - y * 10)); path.addLine(to: CGPoint(x: q.x + x * 10, y: q.y + y * 10)) }
      mark.fillColor = nil; mark.strokeColor = NSColor.black.cgColor; mark.lineWidth = 1; halo.strokeColor = NSColor.white.cgColor; halo.lineWidth = 3; halo.path = path; halo.isHidden = false }
    mark.path = path; mark.isHidden = false }
}

extension Editor {
  /// F6 goes from one part of the window to the next: the design, the panel at the right, the tools, the panel at the left.
  func hop(_ d: Int) {
    guard ready, browser.showing == nil else { return }; let dock = self.dock, l = window.stops(), left = leftSide.superview ?? leftSide!
    let right = l.last { !$0.isDescendant(of: left) && !$0.isDescendant(of: dock) && $0 !== canvas }.flatMap { v -> NSView? in var k: NSView? = v; while let q = k, q.superview !== canvas.superview, q.superview != nil, !(q.superview is NSSplitView) { k = q.superview }; return k }
    let parts: [NSView] = [canvas, right, dock, left].compactMap { $0 }.filter { p in p === canvas || l.contains { $0.isDescendant(of: p) } }
    var at = window.firstResponder as? NSView; if let t = at as? NSTextView, t.isFieldEditor { at = t.delegate as? NSView }
    let now = parts.firstIndex { p in at.map { $0 === p || $0.isDescendant(of: p) } ?? false } ?? 0, to = parts[(now + d + parts.count) % parts.count]
    if to === dock, let b = dock.groups.first(where: \.main.chosen)?.main ?? dock.groups.first?.main { window.makeFirstResponder(b); return }
    if to === canvas { window.makeFirstResponder(canvas) } else if let v = l.first(where: { $0.isDescendant(of: to) }) { window.makeFirstResponder(v); v.scrollToVisible(v.bounds) } }
}

extension Driver {
  /// keycursor : the pink cursor, the cross, and what has the keyboard.
  func keyCursorLine() {
    let c = editor.canvas, k = c.byKey; func say(_ p: CGPoint?) -> String { p.map { "\(Field.text(Double($0.x))), \(Field.text(Double($0.y)))" } ?? "-" }; let r = editor.window.firstResponder
    log += "   cursor \(k.isOn ? say(k.at) : "off"), box to \(say(k.far)), cross \(k.crossed ? "shown" : "hidden"), tool \(c.shape ?? "move"), picked \(editor.picked.map { $0.p.name ?? "" }), keyboard \(r === c ? "canvas" : (r as? NSView).map { "\(type(of: $0)) \($0.accessibilityLabel() ?? "")" } ?? "-")\n" }
}
