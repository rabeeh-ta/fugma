import AppKit
import FigCodec

/// The line above one of several actions: a grip at the left edge that moves it, an arrow that folds it, its name and, once folded, where it leads.
final class ActionHead: Control {
  let name: String, detail: String, at: Int; private(set) var open: Bool
  var fold: (Bool) -> Void = { _ in }
  /// Before which action of the list it was dropped, and whether that was done from the keyboard.
  var move: (Int, Bool) -> Void = { _, _ in }
  private let minus: Button; private static let grip: CGFloat = 16
  private var held: (y: CGFloat, moved: Bool)?, gap: Int?, line: NSView?, keys: Any?
  private var near = false { didSet { if near != oldValue { needsDisplay = true } } }
  init(_ n: String, _ d: String, at k: Int, open o: Bool, remove: @escaping () -> Void) {
    name = n; detail = d; at = k; open = o; minus = Button("", icon: "minus", .ghost, help: "Remove action", run: remove); super.init(frame: .zero); addSubview(minus)
    setAccessibilityElement(true); setAccessibilityRole(.disclosureTriangle); setAccessibilityLabel(d.isEmpty ? n : "\(n), \(d)"); setAccessibilityExpanded(o); setAccessibilityChildren([minus])
    setAccessibilityCustomActions([NSAccessibilityCustomAction(name: "Move up") { [weak self] in self?.step(-1) ?? false }, NSAccessibilityCustomAction(name: "Move down") { [weak self] in self?.step(1) ?? false }]) }
  required init?(coder: NSCoder) { nil }
  override var acceptsFirstResponder: Bool { takesFocus }
  override func setFrameSize(_ s: NSSize) { super.setFrameSize(s); minus.frame = NSRect(x: s.width - 15 - 24, y: 0, width: 24, height: UI.height) }
  override func draw(_ r: NSRect) {
    let lifted = held?.moved == true; if lifted || pressed || focused { let q = NSBezierPath(roundedRect: NSRect(x: 11, y: 0.5, width: minus.frame.minX - 15, height: bounds.height - 1), xRadius: UI.radius, yRadius: UI.radius); if lifted || pressed { (lifted ? UI.tint : UI.fieldHover).setFill(); q.fill() }; if focused { UI.brand.setStroke(); q.stroke() } }
    if hovering || lifted { (near || lifted ? UI.ink : UI.dim).setFill(); for x in 0..<2 { for y in -1...1 { NSBezierPath(ovalIn: NSRect(x: 3 + CGFloat(x) * 4, y: bounds.midY + CGFloat(y) * 4 - 1, width: 2, height: 2)).fill() } } }
    symbol(open ? "chevron.down" : "chevron.right", 8, UI.dim)?.paint(in: NSRect(x: 11, y: 0, width: 16, height: bounds.height))
    let f = UI.font(11, .semibold), most = minus.frame.minX - 4, w = min(width(name, f) + 1, most - 29); write(name, f, UI.ink, in: NSRect(x: 29, y: 0, width: w, height: bounds.height))
    if !open, !detail.isEmpty, most - 29 - w > 24 { write(detail, UI.font(11), UI.dim, in: NSRect(x: 29 + w + 8, y: 0, width: most - 29 - w - 8, height: bounds.height)) } }

  // MARK: Folding
  private func flip(_ v: Bool) { guard v != open else { return }; open = v; setAccessibilityExpanded(v); needsDisplay = true; fold(v) }
  override func accessibilityPerformPress() -> Bool { flip(!open); return true }
  override func keyDown(with e: NSEvent) {
    let far = e.modifierFlags.contains(.option); switch e.keyCode { case 36, 49, 76: flip(!open); case 123: flip(false); case 124: flip(true)
    case 126 where far: if !step(-1) { NSSound.beep() }; case 125 where far: if !step(1) { NSSound.beep() }; default: super.keyDown(with: e) } }

  // MARK: Moving
  private var all: [ActionHead] { (superview as? NSStackView)?.arrangedSubviews.compactMap { $0 as? ActionHead } ?? [self] }
  private func step(_ d: Int) -> Bool { guard (0..<all.count).contains(at + d) else { return false }; move(d < 0 ? at - 1 : at + 2, true); return true }
  /// The edges between the actions, from the top one down to the end of the last, in the window: where the lines between them are.
  private var edges: [CGFloat] { let l = all.map { $0.convert($0.bounds, to: nil).maxY + 12 }, end = superview.map { s in (s.subviews.filter { $0 !== line }.map { $0.convert($0.bounds, to: nil).minY }.min() ?? 0) - 6 } ?? 0; return l + [end] }
  override func mouseEntered(with e: NSEvent) { super.mouseEntered(with: e); mouseMoved(with: e) }
  override func mouseMoved(with e: NSEvent) { near = hovering && convert(e.locationInWindow, from: nil).x < Self.grip; if held == nil { (near ? NSCursor.openHand : NSCursor.arrow).set() } }
  override func mouseExited(with e: NSEvent) { super.mouseExited(with: e); near = false; if held == nil { NSCursor.arrow.set() } }
  override func mouseDown(with e: NSEvent) {
    guard isEnabled else { return }; settle(); guard window != nil else { return }; let p = convert(e.locationInWindow, from: nil); guard p.x < Self.grip else { pressed = true; return }
    held = (e.locationInWindow.y, false); NSCursor.closedHand.set(); keys = NSEvent.addLocalMonitorForEvents(matching: .keyDown) { [weak self] e in guard let self, self.held != nil, e.keyCode == 53 else { return e }; self.drop(); return nil } }
  override func mouseDragged(with e: NSEvent) {
    guard let h = held else { pressed = pressed && bounds.contains(convert(e.locationInWindow, from: nil)); return }
    guard h.moved || abs(e.locationInWindow.y - h.y) > 3 else { return }; held?.moved = true; needsDisplay = true; if NSApp.currentEvent?.type == .leftMouseDragged { autoscroll(with: e) }
    let l = edges, y = e.locationInWindow.y; gap = l.indices.min { abs(l[$0] - y) < abs(l[$1] - y) }; show() }
  override func mouseUp(with e: NSEvent) {
    guard held != nil else { let hit = pressed; pressed = false; if hit { flip(!open) }; return }
    let g = gap; drop(); if let g, g != at, g != at + 1 { move(g, false) } }
  /// Lets go without moving anything.
  func drop() { held = nil; gap = nil; line?.removeFromSuperview(); line = nil; if let k = keys { NSEvent.removeMonitor(k) }; keys = nil; NSCursor.arrow.set(); needsDisplay = true }
  private func show() {
    guard let g = gap, let s = superview else { return }; if line == nil { let v = NSView(); v.fill(UI.brand); line = v; s.addSubview(v) }
    let l = edges, y = s.convert(NSPoint(x: 0, y: l[g]), from: nil).y; line?.frame = NSRect(x: 15, y: y - 1, width: s.bounds.width - 30, height: 2) }
  override func viewDidMoveToWindow() { super.viewDidMoveToWindow(); if window == nil, held != nil { drop() } }
}

extension LinkMode {
  /// What an action is called, as in the list it is chosen from.
  static func title(_ s: LinkItem.Step) -> String { switch s { case .nowhere: return "Navigate to"; case .other(let n): return n; case .does(let a): return kinds[number(a.kind)].0 } }
  /// Folded actions are known by what they say, so they stay folded wherever they are moved. The same one twice counts up.
  func mark(_ i: LinkItem, _ k: Int) -> Data { i.id + i.raw[k] + Data([UInt8(truncatingIfNeeded: i.raw[..<k].filter { $0 == i.raw[k] }.count)]) }
  func head(_ l: [Live], _ k: Int, _ g: Engine) -> ActionHead {
    let m = mark(l[0].item, k), names = Set(l.map { Self.title($0.item.steps[k]) }), goals = Set(l.map { goal($0.item.steps[k], $0.item, g) })
    let h = ActionHead(names.count == 1 ? names.first! : "Mixed", goals.count == 1 ? goals.first! : names.count == 1 ? "Mixed" : "", at: k, open: !folded.contains(m)) { [weak self] in guard let self else { return }; change(picks) { _, _ in [.removeStep(k)] } }
    h.fold = { [weak self] v in guard let self else { return }; if v { folded.remove(m) } else { folded.insert(m) }; show() }
    h.move = { [weak self] to, typed in guard let self else { return }; change(picks) { _, _ in [.moveStep(k, to: to)] }; let now = to > k ? to - 1 : to
      // The keyboard stays with the action it moved.
      if typed { DispatchQueue.main.async { if let w = SideWindow.current, let v = w.page.heads.first(where: { $0.at == now }) { w.makeFirstResponder(v) } } } }
    return h }
}
extension SidePage { var heads: [ActionHead] { func all(_ v: NSView) -> [ActionHead] { v.subviews.flatMap { ($0 as? ActionHead).map { [$0] } ?? all($0) } }; return all(self) } }
