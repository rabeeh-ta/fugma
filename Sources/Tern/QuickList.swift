import AppKit

/// One line of a QuickList. Made only when it is about to be drawn, so a list can be very long.
struct QuickRow {
  enum Kind: UInt8 { case item, header, divider }
  var title = "", detail = "", icon: String?, swatch: NSColor?, checked = false, dim = false
  /// Words to mark in the title.
  var words: [String] = []
  /// Shown at the left on a light card. `card` keeps the space while the picture is on its way.
  var picture: CGImage?, card = false
}

/// A light list: draws only the rows in view, one highlighted row, mouse and keyboard.
final class QuickList: NSView {
  /// Kind and height of every row. Setting it clears the highlight.
  private(set) var kinds: [QuickRow.Kind] = []; private var tops: [CGFloat] = [0]
  var make: (Int) -> QuickRow = { _ in QuickRow() }, act: (Int) -> Void = { _ in }, help: (Int) -> String? = { _ in nil }
  /// Rows on their way into view, for pictures that are made when needed.
  var showing: (Range<Int>) -> Void = { _ in }
  var hot: Int? { didSet { if hot != oldValue { repaint(oldValue); repaint(hot) } } }
  /// What a screen reader calls the list.
  var name = "Results"
  var empty = "Nothing here", rowHeight: CGFloat = 28
  /// Rows that show their detail under the title instead of at the right.
  var below: (Int) -> Bool = { _ in false }
  /// Keeps the highlight when the pointer leaves. For lists driven from a search box.
  var sticky = false
  /// Takes over a press on a row, dividers included, and right clicks.
  var press: ((NSEvent, Int) -> Void)?, menuAt: ((NSEvent, Int?) -> Void)?, menuFor: ((Int) -> [MenuEntry])?
  /// A small button at the end of the highlighted row: its picture, and what it does.
  var tool: ((Int) -> String?)?, toolRun: (Int) -> Void = { _ in }
  private var copied: Int?, copiedAt = Date.distantPast
  override var isFlipped: Bool { true }
  override var acceptsFirstResponder: Bool { NSApp.currentEvent?.type != .leftMouseDown && !kinds.isEmpty }
  override func acceptsFirstMouse(for e: NSEvent?) -> Bool { true }
  override func becomeFirstResponder() -> Bool { if hot == nil { if let i = kinds.indices.first(where: { kinds[$0] == .item && kinds.count < 2000 && make($0).checked }) { hot = i; show(i) } else { step(1) } }; needsDisplay = true; return super.becomeFirstResponder() }
  override func resignFirstResponder() -> Bool { if !sticky { hot = nil }; needsDisplay = true; return super.resignFirstResponder() }
  func set(_ k: [QuickRow.Kind], heights: ((Int) -> CGFloat)? = nil) {
    kinds = k; hot = nil; var y: CGFloat = 0; tops = [0]; tops.reserveCapacity(k.count + 1)
    for (i, x) in k.enumerated() { y += heights?(i) ?? (x == .header ? 28 : x == .divider ? 11 : rowHeight); tops.append(y) }
    fit(); needsDisplay = true
  }
  var total: CGFloat { kinds.isEmpty ? 40 : tops.last! }
  /// Matches the scroll view's width and at least its height.
  func fit() { guard let c = enclosingScrollView?.contentView else { return }; let s = NSSize(width: c.bounds.width, height: max(total + 6, c.bounds.height)); if s != frame.size { setFrameSize(s) } }
  func rect(_ i: Int) -> NSRect { NSRect(x: 0, y: tops[i], width: bounds.width, height: tops[i + 1] - tops[i]) }
  private func repaint(_ i: Int?) { if let i, kinds.indices.contains(i) { setNeedsDisplay(rect(i)) } }
  func redraw(_ i: Int) { repaint(i) }
  func row(at y: CGFloat) -> Int? { guard !kinds.isEmpty, y >= 0, y < tops.last! else { return nil }; var lo = 0, hi = kinds.count - 1; while lo < hi { let m = (lo + hi + 1) / 2; if tops[m] <= y { lo = m } else { hi = m - 1 } }; return lo }
  func rows(in r: NSRect) -> Range<Int> { guard let a = row(at: max(0, r.minY)) else { return 0..<0 }; return a..<((row(at: r.maxY) ?? kinds.count - 1) + 1) }
  /// Says "Copied" on a row for a moment.
  func flash(_ i: Int) { copied = i; copiedAt = Date(); repaint(i); DispatchQueue.main.asyncAfter(deadline: .now() + 0.9) { [weak self] in guard let self, self.copied == i, Date().timeIntervalSince(self.copiedAt) > 0.8 else { return }; self.copied = nil; self.repaint(i) } }

  override func draw(_ dirty: NSRect) {
    let cut = NSMutableParagraphStyle(); cut.lineBreakMode = .byTruncatingTail
    if kinds.isEmpty { NSAttributedString(string: empty, attributes: [.font: NSFont.systemFont(ofSize: 12), .foregroundColor: UI.dim, .paragraphStyle: cut]).draw(in: NSRect(x: 14, y: 12, width: bounds.width - 28, height: 16)); return }
    let range = rows(in: dirty); showing(rows(in: visibleRect.insetBy(dx: 0, dy: -200)))
    for i in range {
      let q = rect(i), r = make(i)
      if kinds[i] == .divider { UI.line.setFill(); NSRect(x: 12, y: q.midY.rounded(.down), width: q.width - 24, height: 1).fill(); continue }
      if kinds[i] == .header {
        let d = NSAttributedString(string: r.detail, attributes: [.font: UI.font(11), .foregroundColor: UI.dim]), w = ceil(d.size().width)
        NSAttributedString(string: r.title, attributes: [.font: NSFont.systemFont(ofSize: 11, weight: .semibold), .foregroundColor: UI.dim, .paragraphStyle: cut]).draw(in: NSRect(x: 14, y: q.maxY - 20, width: q.width - 40 - w, height: 15))
        d.draw(at: NSPoint(x: q.width - 14 - w, y: q.maxY - 20)); continue }
      let body = q.insetBy(dx: 6, dy: 0.5)
      if i == hot { let b = NSBezierPath(roundedRect: body, xRadius: 6, yRadius: 6); UI.tint.setFill(); b.fill(); if window?.firstResponder === self { UI.accent.setStroke(); let l = NSBezierPath(roundedRect: body.insetBy(dx: 0.75, dy: 0.75), xRadius: 5.5, yRadius: 5.5); l.lineWidth = 1.5; l.stroke() } } else if r.checked { UI.raised.setFill(); NSBezierPath(roundedRect: body, xRadius: 6, yRadius: 6).fill() }
      var x: CGFloat = 14, right = q.width - 14
      if r.card {
        let s = q.height - 10, c = NSRect(x: 12, y: q.minY + 5, width: s, height: s), p = NSBezierPath(roundedRect: c, xRadius: 6, yRadius: 6)
        UI.c(230, 230, 230).setFill(); p.fill()
        if let im = r.picture, let g = NSGraphicsContext.current?.cgContext { let m = c.insetBy(dx: 3, dy: 3), k = min(m.width / CGFloat(im.width), m.height / CGFloat(im.height), 0.5), z = CGSize(width: CGFloat(im.width) * k, height: CGFloat(im.height) * k)
          g.saveGState(); g.interpolationQuality = .high; g.translateBy(x: m.midX - z.width / 2, y: m.midY + z.height / 2); g.scaleBy(x: 1, y: -1); g.draw(im, in: CGRect(origin: .zero, size: z)); g.restoreGState() }
        UI.popoverEdge.setStroke(); p.lineWidth = 1; p.stroke(); x = c.maxX + 10
      } else if let s = r.swatch {
        let p = NSBezierPath(roundedRect: NSRect(x: 12.5, y: q.midY - 8, width: 16, height: 16), xRadius: 4, yRadius: 4)
        if s.alphaComponent < 1 { UI.c(255, 255, 255).setFill(); p.fill() }; s.setFill(); p.fill(); UI.lineHover.setStroke(); p.lineWidth = 1; p.stroke(); x = 37
      } else if let n = r.icon { UI.symbol(n, 11, r.checked ? UI.accent : UI.dim)?.paint(in: NSRect(x: 12, y: q.minY, width: 16, height: q.height)); x = 34 }
      let ink = r.dim ? UI.dim : UI.ink, mine = i == hot ? tool?(i) : nil, said = copied == i ? "Copied" : mine != nil && !below(i) ? "" : r.detail
      if let mine { UI.symbol(mine, 11, UI.dim)?.paint(in: NSRect(x: q.maxX - 34, y: q.minY, width: 22, height: q.height)); right -= 24 }
      let t = NSMutableAttributedString(string: r.title.prefix(300).split(whereSeparator: \.isNewline).joined(separator: " "), attributes: [.font: NSFont.systemFont(ofSize: 12, weight: r.checked ? .medium : .regular), .foregroundColor: ink, .paragraphStyle: cut])
      if !r.words.isEmpty { let s = t.string as NSString; for w in r.words { let f = s.range(of: w, options: [.caseInsensitive]); if f.location != NSNotFound { t.addAttributes([.foregroundColor: UI.accent, .font: NSFont.systemFont(ofSize: 12, weight: .semibold)], range: f) } } }
      let d = NSAttributedString(string: said, attributes: [.font: UI.font(11), .foregroundColor: copied == i ? UI.accent : UI.dim, .paragraphStyle: cut])
      if !said.isEmpty, below(i) { t.draw(in: NSRect(x: x, y: q.midY - 16, width: right - x, height: 16)); d.draw(in: NSRect(x: x, y: q.midY + 1, width: right - x, height: 15)); continue }
      if !said.isEmpty { let w = min(ceil(d.size().width) + 1, (right - x) * 0.5); d.draw(in: NSRect(x: right - w, y: q.midY - 7, width: w, height: 15)); right -= w + 10 }
      t.draw(in: NSRect(x: x, y: q.midY - 8, width: max(0, right - x), height: 16))
    }
  }
  override func updateTrackingAreas() { trackingAreas.forEach(removeTrackingArea); addTrackingArea(NSTrackingArea(rect: bounds, options: [.mouseMoved, .mouseEnteredAndExited, .activeAlways, .inVisibleRect], owner: self)); super.updateTrackingAreas() }
  private func usable(_ i: Int?) -> Int? { i.flatMap { kinds[$0] == .item ? $0 : nil } }
  override func mouseMoved(with e: NSEvent) { let i = usable(row(at: convert(e.locationInWindow, from: nil).y)); if i != hot { if let i { hot = i; Tooltip.schedule(help(i), for: rect(i), in: self) } else { Tooltip.hide(); if !sticky { hot = nil } } } }
  override func mouseExited(with e: NSEvent) { Tooltip.hide(); if !sticky, window?.firstResponder !== self { hot = nil } }
  override func rightMouseDown(with e: NSEvent) { if let menuAt { Tooltip.hide(); menuAt(e, row(at: convert(e.locationInWindow, from: nil).y)) } else { super.rightMouseDown(with: e) } }
  override func mouseDown(with e: NSEvent) { if let press, let i = row(at: convert(e.locationInWindow, from: nil).y) { hot = usable(i); press(e, i); return }; hot = usable(row(at: convert(e.locationInWindow, from: nil).y)) ?? hot }
  override func mouseUp(with e: NSEvent) { if press != nil { return }; let p = convert(e.locationInWindow, from: nil); if bounds.contains(p), let i = usable(row(at: p.y)) { if p.x > bounds.width - 36, tool?(i) != nil { toolRun(i) } else { act(i) } } }
  func show(_ i: Int) { scrollToVisible(rect(i).insetBy(dx: 0, dy: -30)) }
  func step(_ d: Int) {
    guard kinds.contains(.item) else { return }; var i = hot ?? (d > 0 ? -1 : kinds.count)
    repeat { i = (i + d + kinds.count) % kinds.count } while kinds[i] != .item
    hot = i; show(i); let r = make(i); Spoken.say(r.title + (r.detail.isEmpty ? "" : ", " + r.detail), self)
  }
  func choose() { if let i = hot { act(i) } }
  override func keyDown(with e: NSEvent) {
    switch e.keyCode { case 125: step(1); case 126: step(-1); case 36, 49, 76: choose(); default: super.keyDown(with: e) } }
  override func isAccessibilityElement() -> Bool { true }
  override func accessibilityRole() -> NSAccessibility.Role? { .list }
  override func isAccessibilityEnabled() -> Bool { true }
  override func accessibilityLabel() -> String? { name }
  override func accessibilityChildren() -> [Any]? {
    kept(rows(in: visibleRect).filter { kinds[$0] == .item }.map { i in let r = make(i), at = { [weak self] in self.map { $0.kinds.indices.contains(i) ? $0.rect(i) : .zero } ?? .zero }
      return Part(self, .button, r.title + (r.detail.isEmpty ? "" : ", " + r.detail), value: r.checked ? "Selected" : nil, at, menu: menuFor == nil ? nil : { [weak self] in guard let self, let l = self.menuFor?(i), !l.isEmpty else { return }; MenuList.show(l, from: at(), in: self) }) { [weak self] in self?.act(i) } }) }
  override func accessibilityHitTest(_ p: NSPoint) -> Any? { part(at: p) }
}

/// Scroll view set up for a QuickList.
final class QuickScroll: NSView {
  let list = QuickList(); private let scroll = PanelScroll()
  override var isFlipped: Bool { true }
  init() {
    super.init(frame: .zero); scroll.documentView = list; scroll.drawsBackground = false; scroll.hasVerticalScroller = true; scroll.verticalScroller = SlimScroller(); scroll.scrollerStyle = .overlay; scroll.automaticallyAdjustsContentInsets = false
    addSubview(scroll) }
  required init?(coder: NSCoder) { nil }
  override func layout() { super.layout(); if scroll.frame != bounds { scroll.frame = bounds }; list.fit() }
  func top() { list.scroll(.zero) }
}
