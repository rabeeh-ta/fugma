import AppKit

extension NSDraggingInfo {
  /// The designs among dragged files.
  var designs: [URL] { ((draggingPasteboard.readObjects(forClasses: [NSURL.self], options: [.urlReadingFileURLsOnly: true]) as? [URL]) ?? []).filter { $0.pathExtension.lowercased() == "fig" } }
  /// Those and pictures, which open as new designs.
  var openable: [URL] { ((draggingPasteboard.readObjects(forClasses: [NSURL.self], options: [.urlReadingFileURLsOnly: true]) as? [URL]) ?? []).filter { $0.pathExtension.lowercased() == "fig" || Drafts.isPicture($0) } }
}

/// Tabs for open files. Arrows switch, Delete closes, middle click closes, a drag puts them in another order. Tabs shrink first, then scroll.
final class TabStrip: Control {
  struct Tab { var title: String, edited = false; init(_ t: String, edited: Bool = false) { title = t; self.edited = edited } }
  private enum Spot: Equatable { case tab(Int), close(Int), add }
  var tabs: [Tab] = [] { didSet { reveal(); needsDisplay = true } }
  var index = 0 { didSet { reveal(); needsDisplay = true; setAccessibilityValue(tabs.indices.contains(index) ? tabs[index].title : "") } }
  var pick: (Int) -> Void = { _ in }, close: (Int) -> Void = { _ in }, move: (Int, Int) -> Void = { _, _ in }, menuAt: (NSEvent, Int) -> Void = { _, _ in }; var add: (() -> Void)? { didSet { needsDisplay = true } }
  /// Forces a look on one tab. Used by the gallery.
  var showsHover: Int? { didSet { spot = showsHover.map { .tab($0) } } }
  private var spot: Spot? { didSet { if spot != oldValue { needsDisplay = true } } }; private var shift: CGFloat = 0 { didSet { needsDisplay = true } }
  private let words = UI.font(11)
  init() { super.init(frame: .zero); setAccessibilityElement(true); setAccessibilityRole(.tabGroup); setAccessibilityLabel("Open files") }
  required init?(coder: NSCoder) { nil }
  override var intrinsicContentSize: NSSize { NSSize(width: NSView.noIntrinsicMetric, height: 38) }
  override var acceptsFirstResponder: Bool { takesFocus && !tabs.isEmpty }
  private var room: CGFloat { max(0, bounds.width - (add == nil ? 0 : 34)) }
  private var each: CGFloat { min(190, max(92, room / CGFloat(max(tabs.count, 1)))) }
  private var most: CGFloat { max(0, each * CGFloat(tabs.count) - room) }
  private func rect(_ i: Int) -> NSRect { NSRect(x: (CGFloat(i) * each - shift).rounded(), y: 0, width: each.rounded(), height: bounds.height) }
  private func cross(_ i: Int) -> NSRect { let q = rect(i); return NSRect(x: q.maxX - 26, y: (bounds.height - 18) / 2, width: 18, height: 18) }
  var plus: NSRect { NSRect(x: min(CGFloat(tabs.count) * each, room) + 6, y: (bounds.height - 24) / 2, width: 24, height: 24) }
  private func reveal() { guard tabs.indices.contains(index), room > 0 else { return }; shift = min(max(shift, CGFloat(index + 1) * each - room), CGFloat(index) * each); shift = min(max(shift, 0), most) }
  override func layout() { super.layout(); reveal() }
  override func draw(_ r: NSRect) {
    NSGraphicsContext.saveGraphicsState(); NSRect(x: 0, y: 0, width: room, height: bounds.height).clip()
    for (i, t) in tabs.enumerated() {
      let q = rect(i), on = i == index, over = spot == .tab(i) || spot == .close(i); guard q.intersects(r) else { continue }
      // The open one goes over into the panels below it. The others lie on the bar, with a line between them.
      if on { UI.panel.setFill(); q.fill(); UI.line.setFill(); NSRect(x: q.minX, y: 0, width: 1, height: q.height).fill(); NSRect(x: q.maxX - 1, y: 0, width: 1, height: q.height).fill() }
      else { if over { (pressed ? UI.raisedDown : UI.raisedHover).setFill(); NSRect(x: q.minX, y: 0, width: q.width, height: q.height - 1).fill() }; if i + 1 != index { UI.line.setFill(); NSRect(x: q.maxX - 1, y: 12, width: 1, height: q.height - 24).fill() } }
      if on, focused { UI.brand.setStroke(); NSBezierPath(roundedRect: q.insetBy(dx: 4.5, dy: 4.5), xRadius: UI.radius, yRadius: UI.radius).stroke() }
      write(t.title, words, on || over ? UI.ink : UI.dim, in: NSRect(x: q.minX + 12, y: 0, width: q.width - 42, height: bounds.height))
      let c = cross(i); guard on || over || t.edited else { continue }
      if spot == .close(i) || !t.edited { if spot == .close(i) { UI.raisedDown.setFill(); NSBezierPath(roundedRect: c, xRadius: 4, yRadius: 4).fill() }; symbol("xmark", 9, spot == .close(i) ? UI.ink : UI.dim)?.paint(in: c) }
      else if t.edited { UI.accent.setFill(); NSBezierPath(ovalIn: NSRect(x: c.midX - 3, y: c.midY - 3, width: 6, height: 6)).fill() }
    }
    NSGraphicsContext.restoreGraphicsState()
    if add != nil { if spot == .add { (pressed ? UI.lineHover : UI.raisedDown).setFill(); NSBezierPath(roundedRect: plus, xRadius: UI.radius, yRadius: UI.radius).fill() }; symbol("plus", 12, UI.ink)?.paint(in: plus) }
  }
  private func spot(_ e: NSEvent) -> Spot? {
    let p = convert(e.locationInWindow, from: nil); if add != nil, plus.contains(p) { return .add }; guard p.x < room else { return nil }
    for i in tabs.indices { if cross(i).insetBy(dx: -2, dy: -2).contains(p) { return .close(i) }; if rect(i).contains(p) { return .tab(i) } }; return nil }
  private func area(_ s: Spot) -> NSRect { switch s { case .tab(let i): return rect(i); case .close(let i): return cross(i); case .add: return plus } }
  private func act(_ s: Spot) { switch s { case .tab(let i): if i != index, tabs.indices.contains(i) { index = i; pick(i) }; case .close(let i): if tabs.indices.contains(i) { close(i) }; case .add: add?() } }
  override func mouseEntered(with e: NSEvent) { mouseMoved(with: e) }
  override func mouseMoved(with e: NSEvent) {
    guard isEnabled else { return }; let s = spot(e); guard s != spot else { return }; spot = s
    switch s { case .tab(let i)?: Tooltip.schedule(tabs[i].title + (tabs[i].edited ? ", not saved yet" : ""), for: rect(i), in: self); case .close(let i)?: Tooltip.schedule("Close (⌘W)", for: cross(i), in: self); case .add?: Tooltip.schedule("New design or open a file", for: plus, in: self); case nil: Tooltip.hide() } }
  override func mouseExited(with e: NSEvent) { spot = nil; Tooltip.hide() }
  override func mouseDown(with e: NSEvent) {
    guard isEnabled, let s = spot(e) else { return }; settle(); if case .tab(let i) = s { act(s); drag(e, i); return }   // switching happens on press, closing on release
    if press(in: area(s), { pressed = $0 }) { act(s) }; spot = nil }
  /// The tab goes along with the pointer, one place at a time.
  private func drag(_ e: NSEvent, _ from: Int) {
    guard tabs.count > 1, let w = window else { return }; var i = from, moving = false
    while let q = w.nextEvent(matching: [.leftMouseDragged, .leftMouseUp]) {
      if q.type == .leftMouseUp { return }
      if !moving { guard abs(q.locationInWindow.x - e.locationInWindow.x) > 6 else { continue }; moving = true; Tooltip.hide() }
      let to = min(max(Int((convert(q.locationInWindow, from: nil).x + shift) / each), 0), tabs.count - 1); if to != i { move(i, to); i = to; spot = nil } }
  }
  override func rightMouseDown(with e: NSEvent) { guard isEnabled else { return }; switch spot(e) { case .tab(let i)?, .close(let i)?: Tooltip.hide(); menuAt(e, i); default: super.rightMouseDown(with: e) } }
  override func otherMouseUp(with e: NSEvent) { guard isEnabled else { return }; switch spot(e) { case .tab(let i)?, .close(let i)?: act(.close(i)); default: break } }
  override func scrollWheel(with e: NSEvent) { guard most > 0 else { super.scrollWheel(with: e); return }; shift = min(max(shift - (abs(e.scrollingDeltaX) > abs(e.scrollingDeltaY) ? e.scrollingDeltaX : e.scrollingDeltaY), 0), most) }
  override func keyDown(with e: NSEvent) { switch e.keyCode { case 123: act(.tab(max(index - 1, 0))); case 124: act(.tab(min(index + 1, tabs.count - 1))); case 51, 117: act(.close(index)); default: super.keyDown(with: e) } }
  override func accessibilityChildren() -> [Any]? {
    let t = tabs.indices.map { i in Part(self, .radioButton, tabs[i].title + (tabs[i].edited ? ", edited" : ""), value: i == index ? 1 : 0, on: isEnabled, { [weak self] in self?.rect(i) ?? .zero }) { [weak self] in self?.act(.tab(i)) } }
    let c = tabs.indices.map { i in Part(self, .button, "Close " + tabs[i].title, on: isEnabled, { [weak self] in self?.cross(i) ?? .zero }) { [weak self] in self?.act(.close(i)) } }
    return kept(t + c + (add == nil ? [] : [Part(self, .button, "Open a file", on: isEnabled, { [weak self] in self?.plus ?? .zero }) { [weak self] in self?.act(.add) }])) }
}
