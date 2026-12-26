import AppKit
import FigCodec

/// Tab goes through everything that can be used, in the order it is seen: open files, the top bar, the left panel, the design, the right panel.
final class MainWindow: NSWindow {
  // With two halves, a press or the keyboard in the other one makes that the half that is worked in.
  private var going = false
  private func half(_ v: NSView?) -> Editor? { guard let h = delegate as? Editor, h.browser.split != nil, let v else { return nil }; return h.holder(of: v) }
  override func sendEvent(_ e: NSEvent) {
    if [.leftMouseDown, .rightMouseDown, .otherMouseDown].contains(e.type), let c = contentView, let h = half(c.hitTest(c.superview?.convert(e.locationInWindow, from: nil) ?? e.locationInWindow)) { Desk.enter(h) }
    super.sendEvent(e) }
  override func makeFirstResponder(_ r: NSResponder?) -> Bool {
    let ok = super.makeFirstResponder(r); guard ok, !going, let v = firstResponder as? NSView, let h = half(v), h !== Desk.front, Desk.front?.window === self else { return ok }
    going = true; defer { going = false }; Desk.came(h); if firstResponder !== v, v.window === self { return super.makeFirstResponder(v) }; return ok }
  /// The keyboard can be left with nobody, as when undo takes the layer away whose field was typed in. The next key goes to the canvas again.
  override func keyDown(with e: NSEvent) {
    guard firstResponder === self, let h = (Desk.front.flatMap { $0.window === self ? $0 : nil }) ?? delegate as? Editor, h.ready, h.browser.showing == nil, h.browser.player == nil else { super.keyDown(with: e); return }
    let v = Field.returnFocus.flatMap { $0.window === self && !$0.isHiddenOrHasHiddenAncestor ? $0 : nil } ?? h.front; if makeFirstResponder(v), firstResponder !== self { v.keyDown(with: e) } else { super.keyDown(with: e) } }
  override func selectNextKeyView(_ s: Any?) { walk(1) }
  override func selectPreviousKeyView(_ s: Any?) { walk(-1) }
  override func selectKeyView(following v: NSView) { walk(1, from: v) }
  override func selectKeyView(preceding v: NSView) { walk(-1, from: v) }
}

extension NSWindow {
  private func usable(_ v: NSView) -> Bool {
    if v.isHidden || v is NSScroller || v is NSClipView || v is NSScrollView { return false }
    if let f = v as? NSTextField { return f.isEditable && f.isEnabled }
    if v is Field { return false }
    if let c = v as? Control { return c.isEnabled && c.acceptsFirstResponder }
    return v is NSTableView || v is QuickList || v is Canvas || v is FileCard ? v.acceptsFirstResponder : false }
  /// Worked out when asked for, because the panel is made anew for every layer.
  func stops() -> [NSView] {
    var out: [NSView] = []
    func go(_ v: NSView) {
      guard !v.isHidden else { return }; if usable(v) { out.append(v); if !(v is Canvas) { return } }
      // The focus view lies over the canvas and the panel beside it.
      let over = v.subviews.last { $0 is FocusView }
      if v is Canvas || (v as? Player)?.inline == true { return }; for k in (v as? NSStackView)?.arrangedSubviews ?? v.subviews where over == nil || k === over || !over!.frame.contains(k.frame) { go(k) } }
    if let c = contentView { go(c) }; return out }
  /// Tab out of a text field. What was typed may make the panel anew, so the same field is looked up again by its name and the step counted from there.
  func leave(_ f: NSTextField, _ d: Int) {
    func alike(_ l: [NSView]) -> [Int] { let n = f.accessibilityLabel(); return l.indices.filter { (l[$0] as? NSTextField)?.accessibilityLabel() == n } }
    let was = stops(), at = was.firstIndex { $0 === f } ?? 0, nth = alike(was).firstIndex(of: at) ?? 0, view = f.enclosingScrollView, spot = view?.contentView.bounds.origin
    makeFirstResponder(nil); for n in ["panel", "inspect", "code", "export"] { Later.now(n, of: pane) }
    // The new controls have no place yet. Without one, going to a field would scroll the panel somewhere else.
    contentView?.layoutSubtreeIfNeeded(); if let view, let spot, view.window === self { view.contentView.scroll(to: spot); view.reflectScrolledClipView(view.contentView) }
    let l = stops(); guard !l.isEmpty else { return }; let same = alike(l)
    walk(d, from: l[same.isEmpty ? min(at, l.count - 1) : same[min(nth, same.count - 1)]]) }
  func walk(_ d: Int, from v: NSView? = nil) {
    for n in ["panel", "inspect", "code", "export"] { Later.now(n, of: pane) }; var at = v ?? firstResponder as? NSView; if let t = at as? NSTextView, t.isFieldEditor { at = t.delegate as? NSView }
    let l = stops(); guard !l.isEmpty else { return }
    let i = l.firstIndex { s in at.map { $0 === s || $0.isDescendant(of: s) } ?? false }
    let to = i.map { l[($0 + d + l.count) % l.count] } ?? (d > 0 ? l[0] : l[l.count - 1])
    makeFirstResponder(to); to.scrollToVisible(to.bounds.insetBy(dx: 0, dy: -12)) }
}

extension NSView {
  /// A line around something large that has the keyboard, only when Tab brought it there.
  func outline(_ on: Bool) {
    let e = NSApp.currentEvent, show = on && e?.type == .keyDown && e?.keyCode == 48; guard show || (layer?.borderWidth ?? 0) > 0 else { return }
    wantsLayer = true; effectiveAppearance.performAsCurrentDrawingAppearance { layer?.borderColor = UI.accent.cgColor }; layer?.borderWidth = show ? 2 : 0 }
}

extension Editor {
  /// Keys that the control with the keyboard uses itself. Every other key is a shortcut for the design.
  func keeps(_ k: UInt16, _ r: NSResponder) -> Bool {
    switch r {
    case is LayerList: return [48, 123, 124, 125, 126].contains(k)
    case is SpacingMap: return [36, 48, 49, 76, 123, 124, 125, 126].contains(k)
    case is QuickList: return [36, 48, 49, 76, 125, 126].contains(k)
    case is StyleBoard: return [36, 48, 49, 51, 53, 76, 117, 123, 124, 125, 126].contains(k)
    case is Segmented: return [48, 123, 124].contains(k)
    case is TabStrip: return [48, 51, 117, 123, 124].contains(k)
    case is Dropdown, is ZoomButton, is FileName, is SplitButton, is Swatch, is AgentChips: return [36, 48, 49, 76, 125, 126].contains(k)
    case is DevLinkRow: return [36, 48, 49, 51, 76, 117, 125].contains(k)     // Delete takes the link away, not the layer
    case let b as Button where b.superview is DockGroup: return [36, 48, 49, 76, 123, 124, 125, 126].contains(k)
    case is Control: return [36, 48, 49, 76].contains(k)
    default: return false }
  }
}

/// Tells a screen reader about a highlight that moves without the keyboard focus moving.
enum Spoken {
  static func say(_ s: String, _ v: NSView) { guard NSWorkspace.shared.isVoiceOverEnabled, let w = v.window else { return }
    NSAccessibility.post(element: w, notification: .announcementRequested, userInfo: [.announcement: s, .priority: NSAccessibilityPriorityLevel.high.rawValue]) }
}

// For the test driver
extension Driver {
  /// What a screen reader gets for one element.
  private static func words(_ e: Any) -> (role: String, label: String, value: String, frame: NSRect, on: Bool)? {
    guard let a = e as? NSAccessibilityProtocol else { return nil }
    let v = a.accessibilityValue(), l = [a.accessibilityLabel(), a.accessibilityTitle()].compactMap { $0 }.first { !$0.isEmpty } ?? ""
    return ((a.accessibilityRole()?.rawValue ?? "none").replacingOccurrences(of: "AX", with: ""), l, v.map { "\($0)" } ?? "", a.accessibilityFrame(), a.isAccessibilityEnabled()) }
  /// Everything in the front window, as a screen reader walks it. Lists what has no name or no place.
  func hear(_ full: Bool) -> String {
    let w: NSWindow = Popup.current ?? editor.window, needs: Set<String> = ["Button", "RadioButton", "CheckBox", "TextField", "TextArea", "PopUpButton", "Slider", "ColorWell", "MenuButton", "MenuItem", "Image", "List", "Outline", "TabGroup", "RadioGroup", "Menu", "Group"]
    var out = "", n = 0, bad: [String] = [], seen = Set<ObjectIdentifier>()
    func go(_ e: Any, _ d: Int) {
      guard d < 40, !"\(type(of: e))".hasPrefix("_NSTheme"), !"\(type(of: e))".contains("Scroller"), let o = e as? NSObject, seen.insert(ObjectIdentifier(o)).inserted, let x = Self.words(e) else { return }
      let shown = (e as? NSAccessibilityProtocol)?.isAccessibilityElement() ?? true
      if shown { n += 1; let line = "\(x.role) “\(x.label)”\(x.value.isEmpty ? "" : " = \(x.value.prefix(40))")\(x.on ? "" : " (off)") \(Int(x.frame.width))x\(Int(x.frame.height))"
        if full { out += "     " + String(repeating: " ", count: d) + line + "\n" }
        if needs.contains(x.role), x.label.isEmpty, x.role != "Group" || full { bad.append("no name: \(line) \(type(of: o))") } else if x.role == "Unknown" || x.role == "none" { bad.append("no role: \(line) \(type(of: o))") } else if x.frame.width < 1 || x.frame.height < 1 { bad.append("no size: \(line) \(type(of: o))") } }
      for k in (e as? NSAccessibilityProtocol)?.accessibilityChildren() ?? [] { go(k, d + 1) } }
    go(w, 0); return out + "   heard \(n) things, \(bad.count) with a problem\n" + bad.map { "     \($0)\n" }.joined() }
  /// Who has the keyboard, and whether that can be seen.
  func holder() -> String {
    let w: NSWindow = Popup.current ?? editor.window; var v = w.firstResponder as? NSView; let typing = (v as? NSTextView)?.isFieldEditor == true; if typing { v = (v as? NSTextView)?.delegate as? NSView }
    guard let v else { return "   keyboard: \(w.firstResponder.map { "\(type(of: $0))" } ?? "none")\n" }
    let x = Self.words(v), f = v.convert(v.bounds, to: nil), lit = (typing && ((v.superview as? Field)?.focused ?? true)) || (v as? Control)?.focused == true || (v.layer?.borderWidth ?? 0) > 0 || (v.enclosingScrollView?.layer?.borderWidth ?? 0) > 0 || (v as? QuickList)?.hot != nil || v is MenuRows
    return "   keyboard: \(type(of: v)) \(x?.role ?? "") “\(x?.label ?? "")”\(x.map { $0.value.isEmpty ? "" : " = \($0.value.prefix(30))" } ?? "") at \(Int(f.minX)),\(Int(w.contentView!.bounds.height - f.maxY)) \(lit ? "ring" : "NO RING")\(v.visibleRect.isEmpty ? " OUT OF SIGHT" : "")\n" }
}
