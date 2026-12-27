import AppKit
import FigCodec

/// Shows where dragged layers will land in the list: a line between rows, or a frame around the row that takes them.
private final class DropMark: NSView {
  var into = false { didSet { needsDisplay = true } }
  override var isFlipped: Bool { true }
  override func hitTest(_ p: NSPoint) -> NSView? { nil }
  override func draw(_ r: NSRect) {
    if into { let p = NSBezierPath(roundedRect: bounds.insetBy(dx: 1, dy: 1), xRadius: 5, yRadius: 5); UI.tint.setFill(); p.fill(); UI.accent.setStroke(); p.lineWidth = 1.5; p.stroke(); return }
    UI.accent.setStroke(); UI.accent.setFill(); let o = NSBezierPath(ovalIn: NSRect(x: 1, y: bounds.midY - 2.5, width: 5, height: 5)); o.lineWidth = 1.5; o.stroke()
    NSRect(x: 6.5, y: bounds.midY - 0.75, width: bounds.width - 10, height: 1.5).fill()
  }
}

/// Clicks and drags in the layer list. The list does this itself so that it looks and behaves the same in both themes and never needs the window in front.
final class LayerDrag {
  unowned let editor: Editor; private let mark = DropMark()
  private var anchor: Node?, spot: (parent: Node, at: Int)?, refusal: Refusal?
  private(set) var last = ""                   // for the test driver
  init(_ e: Editor) { editor = e; mark.isHidden = true }
  private var list: LayerList { editor.layers }
  private func node(_ r: Int) -> Node? { list.item(atRow: r) as? Node }

  func down(_ e: NSEvent, _ r: Int) {
    guard let n = node(r) else { return }; if sweep(e, r) { return }
    list.window?.makeFirstResponder(list)
    let shift = e.modifierFlags.contains(.shift), cmd = e.modifierFlags.contains(.command), was = list.selectedRowIndexes; var later: IndexSet?
    if e.clickCount == 2 { list.selectRowIndexes([r], byExtendingSelection: false); if !edit(n, r, at: list.convert(e.locationInWindow, from: nil)) { editor.canvas.fit(n.pageFrame) }; return }
    if shift, let a = anchor.map({ list.row(forItem: $0) }), a >= 0 { list.selectRowIndexes(IndexSet(integersIn: min(a, r)...max(a, r)), byExtendingSelection: false) }
    else if shift || cmd { var s = was; if s.contains(r) { for m in editor.multi.mates(n) { let k = list.row(forItem: m); if k >= 0 { s.remove(k) } } } else { s.insert(r) }; anchor = n; list.selectRowIndexes(s, byExtendingSelection: false) }
    else { anchor = n; if was.contains(r) { later = [r] } else { list.selectRowIndexes([r], byExtendingSelection: false) } }
    // Follow the pointer until release.
    let from = e.locationInWindow; var dragging = false, where_ = from, hover: (row: Int, since: Date)?
    defer { NSEvent.stopPeriodicEvents(); mark.removeFromSuperview(); mark.isHidden = true }
    while let q = list.window?.nextEvent(matching: [.leftMouseDragged, .leftMouseUp, .periodic, .keyDown]) {
      if q.type == .keyDown { if q.keyCode == 53, dragging { last = "cancelled"; return }; continue }
      if q.type == .leftMouseDragged { where_ = q.locationInWindow }
      if q.type == .leftMouseUp {
        if dragging { drop() } else if let later { list.selectRowIndexes(later, byExtendingSelection: false) }
        return }
      if !dragging {
        guard hypot(where_.x - from.x, where_.y - from.y) > 4, editor.found == nil, !editor.onlyLooks else { continue }
        dragging = true; NSEvent.startPeriodicEvents(afterDelay: 0.2, withPeriod: 0.05); list.addSubview(mark) }
      if q.type == .periodic { scroll(list.convert(where_, from: nil)) }
      let p = list.convert(where_, from: nil); aim(p)
      // Resting on a closed layer opens it.
      let h = list.row(at: p); if hover?.row != h { hover = (h, Date()) } else if let t = hover, Date().timeIntervalSince(t.since) > 0.7, h >= 0, let k = node(h), list.isExpandable(k), !list.isItemExpanded(k) { list.expandItem(k); hover = (h, Date()) }
    }
  }
  private var naming: Field?, named: NSObjectProtocol?
  /// Types a new name in the row itself, after a double-click on the name. On the picture before it, or where the name can't change, false.
  private func edit(_ n: Node, _ r: Int, at p: NSPoint) -> Bool {
    endNaming(); guard editor.canRename(n), let c = list.view(atColumn: 0, row: r, makeIfNecessary: true) as? NSTableCellView, let t = c.textField else { return false }
    let from = c.convert(t.frame, to: list).minX; guard p.x >= from - 2 else { return false }
    let f = Field(numeric: false, help: "Layer name"), row = list.rect(ofRow: r); f.value = n.p.name ?? ""; f.translatesAutoresizingMaskIntoConstraints = true
    f.frame = NSRect(x: from - 6, y: row.midY - 13, width: max(list.sightEnd - from, 120), height: 26); f.autoresizingMask = [.width]; list.addSubview(f); naming = f
    f.commit = { [weak self] in self?.editor.rename(n, $0) }
    guard let input = f.subviews.first(where: { ($0 as? NSTextField)?.isEditable == true }) as? NSTextField else { return true }
    list.window?.makeFirstResponder(input); input.currentEditor()?.selectAll(nil)
    // Afterwards, whatever ended it: Return, Escape or a click elsewhere.
    named = NotificationCenter.default.addObserver(forName: NSControl.textDidEndEditingNotification, object: input, queue: nil) { [weak self, weak f] _ in let k = NSApp.currentEvent, way = k?.type == .keyDown && k?.keyCode == 48 ? k!.modifierFlags.contains(.shift) ? -1 : 1 : 0
      DispatchQueue.main.async { guard let self, self.naming === f else { return }; self.endNaming(); if way != 0 { self.name(n, way) } } }
    return true
  }
  /// Types a new name for a layer that may not be in view yet. False while the list is away.
  func rename(_ n: Node) -> Bool {
    guard list.window != nil, !list.isHiddenOrHasHiddenAncestor, let v = list.enclosingScrollView, v.visibleRect.width > 60, v.visibleRect.height > 20 else { return false }; editor.reveal(n); let r = list.row(forItem: n); guard r >= 0 else { return false }
    list.layoutSubtreeIfNeeded(); return edit(n, r, at: NSPoint(x: list.bounds.width, y: list.rect(ofRow: r).midY)) }
  /// The next row that can have another name, after Tab.
  private func name(_ n: Node, _ way: Int) {
    var r = list.row(forItem: n) + way; while let k = node(r), !editor.canRename(k) { r += way }; guard let k = node(r) else { return }
    list.selectRowIndexes([r], byExtendingSelection: false); list.scrollRowToVisible(r); _ = edit(k, r, at: NSPoint(x: list.bounds.width, y: list.rect(ofRow: r).midY)) }
  /// A press on an eye or a lock, drawn over the rows below or above, does the same to all of them.
  private func sweep(_ e: NSEvent, _ r: Int) -> Bool {
    let p = list.convert(e.locationInWindow, from: nil), x = list.sightEnd - p.x; guard x < 53, x >= 9, let n = node(r), let row = list.rowView(atRow: r, makeIfNecessary: false) as? LayerRow else { return false }; let locks = x >= 31
    guard !editor.onlyLooks, locks ? row.lockable : row.toggle != nil else { return false }; let on = locks ? n.p.pinned != true : n.p.visible == false; var l: [Node] = []
    func add(_ i: Int) { guard let k = node(i), !l.contains(where: { $0 === k }), !locks || k.isLoose else { return }; l.append(k); if let w = list.rowView(atRow: i, makeIfNecessary: false) as? LayerRow { if locks { w.locked = on } else { w.forced = !on } } }
    add(r); while let q = list.window?.nextEvent(matching: [.leftMouseDragged, .leftMouseUp]) { let i = list.row(at: NSPoint(x: 10, y: list.convert(q.locationInWindow, from: nil).y)); if i >= 0 { add(i) }; if q.type == .leftMouseUp { break } }
    editor.sweep(l, locks: locks, to: on); return true }
  func menu(_ e: NSEvent) { editor.texting?.finish();
    let r = list.row(at: list.convert(e.locationInWindow, from: nil)); guard r >= 0, let n = node(r) else { return }
    if !list.selectedRowIndexes.contains(r) { list.selectRowIndexes([r], byExtendingSelection: false) }; if let m = editor.canvas.menuFor(n) { ContextMenu.show(m.entries(), at: e, in: list) } }
  private func endNaming() { naming?.removeFromSuperview(); naming = nil; if let n = named { NotificationCenter.default.removeObserver(n) }; named = nil }
  private func scroll(_ p: NSPoint) {
    let v = list.visibleRect, edge: CGFloat = 24, d: CGFloat = p.y < v.minY + edge ? -10 : p.y > v.maxY - edge ? 10 : 0; guard d != 0, let c = list.enclosingScrollView?.contentView else { return }
    let y = min(max(c.bounds.minY + d, 0), max(list.frame.height - c.bounds.height, 0)); if y != c.bounds.minY { c.scroll(to: NSPoint(x: c.bounds.minX, y: y)); list.enclosingScrollView?.reflectScrolledClipView(c) }
  }
  /// Works out the parent and place under the pointer. Further left means further out.
  private func aim(_ p: NSPoint) {
    guard let page = editor.canvas.page, let g = editor.engine, list.numberOfRows > 0 else { return }
    spot = nil; refusal = nil
    var r = list.row(at: NSPoint(x: 10, y: p.y)); if r < 0 { r = p.y < 0 ? 0 : list.numberOfRows - 1 }
    let box = list.rect(ofRow: r), part = (p.y - box.minY) / max(box.height, 1); guard let n = node(r) else { return }
    let moving = editor.picked, bad = { (k: Node) in moving.contains { $0 === k || k.isInside($0) } }
    if part > 0.28, part < 0.72, g.scene.holds(n) { spot = (n, editor.kids(n).count); mark.into = true; mark.frame = NSRect(x: list.sightStart + 4, y: box.minY, width: list.sightEnd - list.sightStart - 8, height: box.height) }
    else {
      var above = part < 0.5 ? r - 1 : r, y = part < 0.5 ? box.minY : box.maxY; if above < 0 { above = -1; y = box.minY + 1 }
      let next = node(above + 1); var parent = page, at = editor.kids(page).count, level = 0
      if above >= 0, let a = node(above) {
        if list.isItemExpanded(a), let k = next, k.parent === a { parent = a; at = editor.kids(a).count; level = list.level(forRow: above) + 1 }
        else {
          // After `a`, or after any parent it is the last layer of.
          var c = a; level = list.level(forRow: above); let least = next.map { _ in list.level(forRow: above + 1) } ?? 0, want = Int(((p.x - 16) / list.indentationPerLevel).rounded(.down))
          while level > max(least, want), let up = c.parent, up !== page { c = up; level -= 1 }
          parent = c.parent ?? page; at = editor.kids(parent).firstIndex { $0 === c } ?? 0 } }
      spot = (parent, at); mark.into = false; let x = 12 + CGFloat(level) * list.indentationPerLevel; let from = min(max(x, list.sightStart + 4), list.sightEnd - 32); mark.frame = NSRect(x: from, y: y - 4, width: list.sightEnd - from - 4, height: 8)     // in the part that is in view
    }
    if let s = spot {
      if bad(s.parent) { refusal = Refusal("A layer can't go inside itself") } else { refusal = g.sync { g.scene.obstacle(into: s.parent) ?? g.scene.unwelcome(moving, in: s.parent) ?? moving.lazy.filter { $0.parent !== s.parent }.compactMap { g.scene.hindrance($0) }.first } } }
    mark.isHidden = refusal != nil; (refusal != nil ? NSCursor.operationNotAllowed : NSCursor.arrow).set()
  }
  private func drop() {
    NSCursor.arrow.set(); guard let s = spot else { return }
    last = "into '\(s.parent.p.name ?? "")' at \(s.at) of \(editor.kids(s.parent).count)"
    if let r = refusal { last += " refused: " + r.message; editor.say(r); return }
    editor.place(editor.picked, in: s.parent, at: s.at)
  }
}
