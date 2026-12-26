import AppKit
import FigCodec

/// The rows of the Export window: a tick, a small picture, the name, and the scale, format and size of the file.
final class ExportRows: NSView {
  struct Row { let node: Node, spec: ExportSpec, name: String, file: String, size: CGSize, key: String; var look: CGImage?, on = true }
  static let high: CGFloat = 48
  var rows: [Row] = [] { didSet { fit(); needsDisplay = true } }
  var changed: () -> Void = {}, show: (Int) -> Void = { _ in }, go: () -> Void = {}
  private(set) var hot: Int?; private var onLook = false
  override var isFlipped: Bool { true }
  override var acceptsFirstResponder: Bool { !rows.isEmpty }
  override func acceptsFirstMouse(for e: NSEvent?) -> Bool { true }
  func fit() { guard let c = enclosingScrollView?.contentView else { return }; let z = NSSize(width: c.bounds.width, height: max(CGFloat(rows.count) * Self.high + 16, c.bounds.height)); if z != frame.size { setFrameSize(z) } }
  func rect(_ i: Int) -> NSRect { NSRect(x: 0, y: 8 + CGFloat(i) * Self.high, width: bounds.width, height: Self.high) }
  func look(_ i: Int) -> NSRect { let r = rect(i); return NSRect(x: 44, y: r.midY - 16, width: 32, height: 32) }
  private func at(_ p: NSPoint) -> Int? { let i = Int(((p.y - 8) / Self.high).rounded(.down)); return bounds.contains(p) && rows.indices.contains(i) ? i : nil }
  /// "1x · PNG · 375 × 812"
  static func told(_ r: Row) -> String { "\(r.spec.format.vector ? "1x" : r.spec.size.word)  ·  \(r.spec.format.rawValue)  ·  \(Field.text(Double((r.size.width * 100).rounded() / 100))) × \(Field.text(Double((r.size.height * 100).rounded() / 100)))" }
  override func draw(_ dirty: NSRect) {
    func write(_ s: String, _ f: NSFont, _ c: NSColor, _ r: NSRect) { let st = NSMutableParagraphStyle(); st.lineBreakMode = .byTruncatingMiddle; NSAttributedString(string: s, attributes: [.font: f, .foregroundColor: c, .paragraphStyle: st]).draw(in: r) }
    for i in rows.indices { let q = rect(i); guard q.intersects(dirty) else { continue }; let r = rows[i], body = q.insetBy(dx: 8, dy: 1)
      if i == hot { UI.raised.setFill(); NSBezierPath(roundedRect: body, xRadius: UI.radius, yRadius: UI.radius).fill(); if window?.firstResponder === self { UI.brand.setStroke(); NSBezierPath(roundedRect: body.insetBy(dx: 0.5, dy: 0.5), xRadius: UI.radius, yRadius: UI.radius).stroke() } }
      let b = NSRect(x: 16, y: q.midY - 8, width: 16, height: 16), t = NSBezierPath(roundedRect: b, xRadius: 4, yRadius: 4)
      if r.on { UI.brand.setFill(); t.fill(); UI.symbol("checkmark", 10, UI.onAccent)?.paint(in: b) } else { UI.field.setFill(); t.fill(); UI.line.setStroke(); NSBezierPath(roundedRect: b.insetBy(dx: 0.5, dy: 0.5), xRadius: 4, yRadius: 4).stroke() }
      let l = look(i), card = NSBezierPath(roundedRect: l, xRadius: 4, yRadius: 4); UI.field.setFill(); card.fill()
      if let im = r.look, let c = NSGraphicsContext.current?.cgContext { let k = min((l.width - 4) / CGFloat(im.width), (l.height - 4) / CGFloat(im.height)), w = CGFloat(im.width) * k, h = CGFloat(im.height) * k, to = CGRect(x: l.midX - w / 2, y: l.midY - h / 2, width: w, height: h)
        c.saveGState(); c.translateBy(x: 0, y: to.midY * 2); c.scaleBy(x: 1, y: -1); c.interpolationQuality = .high; c.draw(im, in: to); c.restoreGState() }
      if i == hot, onLook { UI.brand.setStroke(); NSBezierPath(roundedRect: l.insetBy(dx: 0.5, dy: 0.5), xRadius: 4, yRadius: 4).stroke() }
      let x = l.maxX + 12, w = q.width - x - 16; write(r.name, UI.font(11, .medium), r.on ? UI.ink : UI.dim, NSRect(x: x, y: q.midY - 16, width: w, height: 15)); write(Self.told(r), UI.font(11), UI.dim, NSRect(x: x, y: q.midY + 1, width: w, height: 15)) } }
  override func updateTrackingAreas() { trackingAreas.forEach(removeTrackingArea); addTrackingArea(NSTrackingArea(rect: bounds, options: [.mouseMoved, .mouseEnteredAndExited, .activeAlways, .inVisibleRect], owner: self)); super.updateTrackingAreas() }
  private func aim(_ i: Int?, _ l: Bool) { guard i != hot || l != onLook else { return }; hot = i; onLook = l; needsDisplay = true; Tooltip.hide(); if let i { Tooltip.schedule(rows[i].file, for: rect(i), in: self) } }
  override func mouseMoved(with e: NSEvent) { let p = convert(e.locationInWindow, from: nil), i = at(p); aim(i, i.map { look($0).contains(p) } ?? false) }
  override func mouseExited(with e: NSEvent) { aim(nil, false) }
  func flip(_ i: Int) { guard rows.indices.contains(i) else { return }; rows[i].on.toggle(); changed(); Spoken.say(rows[i].on ? "Selected" : "Not selected", self) }
  override func mouseDown(with e: NSEvent) { let p = convert(e.locationInWindow, from: nil); guard let i = at(p) else { return }; Tooltip.hide(); if look(i).contains(p) { show(i) } else { flip(i) } }
  private func step(_ d: Int) { let i = min(max((hot ?? (d > 0 ? -1 : rows.count)) + d, 0), rows.count - 1); guard rows.indices.contains(i) else { return }; aim(i, false); scrollToVisible(rect(i)); Spoken.say(said(i), self) }
  override func keyDown(with e: NSEvent) { switch e.keyCode { case 125: step(1); case 126: step(-1); case 49: if let i = hot { flip(i) }; case 36, 76: go(); default: super.keyDown(with: e) } }
  override func becomeFirstResponder() -> Bool { needsDisplay = true; return super.becomeFirstResponder() }
  override func resignFirstResponder() -> Bool { needsDisplay = true; return super.resignFirstResponder() }

  private func said(_ i: Int) -> String { "\(rows[i].name), \(Self.told(rows[i]).replacingOccurrences(of: "  ·  ", with: ", "))" }
  override func isAccessibilityElement() -> Bool { true }
  override func accessibilityRole() -> NSAccessibility.Role? { .list }
  override func accessibilityLabel() -> String? { "Files to export" }
  override func accessibilityChildren() -> [Any]? {
    var out: [Part] = []
    for i in rows.indices where rect(i).intersects(visibleRect) {
      out.append(Part(self, .checkBox, said(i), value: rows[i].on ? "Selected" : "Not selected", { [weak self] in self?.rect(i) ?? .zero }) { [weak self] in self?.flip(i) })
      out.append(Part(self, .button, "Show \(rows[i].name) on the canvas", { [weak self] in self?.look(i) ?? .zero }) { [weak self] in self?.show(i) }) }
    return kept(out) }
  override func accessibilityHitTest(_ p: NSPoint) -> Any? { part(at: p) }
}

/// "Export": everything on this page that has export settings, to look through and to leave out: https://help.figma.com/hc/en-us/articles/360040028114
final class ExportWindow: NSView {
  static let wide: CGFloat = 400, tall: CGFloat = 440
  private unowned let editor: Editor; private weak var engine: Engine?; let list = ExportRows(); private let scroll = PanelScroll(), title = label("Export", 12, UI.ink, .semibold), total = label("", 11), none = label("", 11)
  private(set) var all: Toggle!, go: Button!, shut: Button!; private var watch: Timer?, seen = -1, page = -1, turn = 0, keys: Any?
  override var isFlipped: Bool { true }
  override var acceptsFirstResponder: Bool { true }

  init(_ e: Editor) {
    editor = e; engine = e.engine; page = e.pageIndex; super.init(frame: NSRect(x: 0, y: 0, width: Self.wide, height: Self.tall)); setAccessibilityElement(true); setAccessibilityRole(.group); setAccessibilityLabel("Export")
    shadow = NSShadow(); wantsLayer = true; layer?.shadowOpacity = 0.18; layer?.shadowRadius = 14; layer?.shadowOffset = CGSize(width: 0, height: -4)
    shut = Button("", icon: "xmark", .ghost, size: .compact, help: "Close (Esc)") { [weak self] in self?.close() }; go = Button("Export", .primary, help: "Save what is ticked as files") { [weak self] in self?.run() }
    all = Toggle("", isOn: true, help: "Select all"); all.changed = { [weak self] on in guard let self else { return }; for i in list.rows.indices { list.rows[i].on = on }; tell() }
    scroll.documentView = list; scroll.drawsBackground = false; scroll.hasVerticalScroller = true; scroll.verticalScroller = SlimScroller(); scroll.scrollerStyle = .overlay; none.alignment = .center; none.maximumNumberOfLines = 3; none.lineBreakMode = .byWordWrapping
    for v in [title, total, none, scroll, shut, all, go] as [NSView] { v.translatesAutoresizingMaskIntoConstraints = true; addSubview(v) }
    title.frame = NSRect(x: 14, y: 12, width: 200, height: 16); shut.frame = NSRect(x: Self.wide - 33, y: 9, width: 22, height: 22); scroll.frame = NSRect(x: 1, y: 41, width: Self.wide - 2, height: Self.tall - 41 - 49); none.frame = NSRect(x: 48, y: Self.tall / 2 - 32, width: Self.wide - 96, height: 48)
    all.frame = NSRect(x: 16, y: Self.tall - 37, width: 16, height: UI.height); total.frame = NSRect(x: 44, y: Self.tall - 32, width: 200, height: 15); let w = go.intrinsicContentSize.width; go.frame = NSRect(x: Self.wide - 16 - w, y: Self.tall - 37, width: w, height: UI.height)
    list.changed = { [weak self] in self?.tell() }; list.go = { [weak self] in self?.run() }; list.show = { [weak self] i in guard let self, let n = self.list.rows.indices.contains(i) ? self.list.rows[i].node : nil else { return }; self.editor.pick([n]); self.editor.zoomToSelection() }
    let t = Timer(timeInterval: 0.25, repeats: true) { [weak self] _ in self?.follow() }; RunLoop.main.add(t, forMode: .common); watch = t }
  required init?(coder: NSCoder) { nil }
  deinit { watch?.invalidate(); if let k = keys { NSEvent.removeMonitor(k) } }
  override func draw(_ r: NSRect) {
    let p = NSBezierPath(roundedRect: bounds.insetBy(dx: 0.5, dy: 0.5), xRadius: 13, yRadius: 13); UI.popover.setFill(); p.fill(); UI.popoverEdge.setStroke(); p.stroke(); UI.line.setFill(); for y in [40, bounds.height - 49] { NSRect(x: 1, y: y, width: bounds.width - 2, height: 1).fill() } }
  // Nothing under the window may be pressed through it. Its head moves it.
  override func mouseDown(with e: NSEvent) {
    window?.makeFirstResponder(self); guard let s = superview, convert(e.locationInWindow, from: nil).y < 40 else { return }; let a = s.convert(e.locationInWindow, from: nil), o = frame.origin
    while let n = window?.nextEvent(matching: [.leftMouseDragged, .leftMouseUp]), n.type != .leftMouseUp { let q = s.convert(n.locationInWindow, from: nil); setFrameOrigin(NSPoint(x: min(max(o.x + q.x - a.x, 0), s.bounds.width - frame.width), y: min(max(o.y + q.y - a.y, 0), s.bounds.height - frame.height))) } }
  override func mouseUp(with e: NSEvent) {}; override func mouseMoved(with e: NSEvent) {}; override func scrollWheel(with e: NSEvent) {}; override func rightMouseDown(with e: NSEvent) {}
  override func resetCursorRects() { addCursorRect(bounds, cursor: .arrow) }
  override func cancelOperation(_ s: Any?) { close() }
  override func keyDown(with e: NSEvent) { if !key(e) { super.keyDown(with: e) } }
  private func key(_ e: NSEvent) -> Bool {
    if e.keyCode == 53 { close(); return true }; guard window?.firstResponder === self else { return false }
    if [125, 126].contains(e.keyCode), !list.rows.isEmpty { window?.makeFirstResponder(list); list.keyDown(with: e); return true }; if [36, 76].contains(e.keyCode) { run(); return true }; return false }

  func begin() {
    look(); window?.makeFirstResponder(self)
    keys = NSEvent.addLocalMonitorForEvents(matching: .keyDown) { [weak self] e in
      guard let self, e.window === self.window, Popup.current == nil, let v = self.window?.firstResponder as? NSView, v.isDescendant(of: self) else { return e }
      return self.key(e) ? nil : e } }
  /// Finds the layers with settings. What was left out stays left out.
  private func look() {
    guard let page = editor.canvas.page, editor.complete else { close(); return }; seen = editor.revision; let off = Set(list.rows.filter { !$0.on }.map(\.key)), had = Dictionary(list.rows.map { ($0.key, $0.look) }) { a, _ in a }; if list.rows.isEmpty { none.stringValue = "Looking…" }; turn += 1; let t = turn
    editor.helpers.beside("exports", { (g: Engine, pause: @escaping () -> Bool) -> [ExportRows.Row]? in let p = Painter(g.scene, g.archive); guard let found = g.scene.exportable(on: page, pause) else { return nil }
      return found.flatMap { (n: Node, l: [ExportSpec]) -> [ExportRows.Row] in let several = Dictionary(grouping: l.map(\.format)) { $0 }.mapValues { $0.count }, name = n.p.name ?? "Layer"
        return l.enumerated().map { (i: Int, s: ExportSpec) -> ExportRows.Row in let to = ExportSpec.path(name, ShareOut.tail(s, several[s.format]! > 1)), key = "\(Session.path(n)) \(i) \(s)"; return .init(node: n, spec: s, name: name, file: (to.folders + [to.file + "." + s.format.ending]).joined(separator: "/"), size: p.measure(n, s), key: key, look: had[key] ?? nil, on: !off.contains(key)) } } }) { [weak self] l in
      guard let self, self.turn == t else { return }; self.list.rows = l; self.tell(); self.paint() } }
  /// The small pictures, one after the other, beside the window.
  private func paint() {
    guard let g = engine else { return }; let t = turn, todo = list.rows.prefix(400).map { ($0.key, $0.node, $0.spec) }
    DispatchQueue.global(qos: .utility).async { [weak self] in let p = Painter(g.scene, g.archive)
      for (k, n, s) in todo { guard let self, self.turn == t else { return }; guard let im = g.shared({ pause in p.preview(n, s, in: CGSize(width: 64, height: 64)) { _ = pause(); return true } }) else { continue }
        DispatchQueue.main.async { guard self.turn == t, let i = self.list.rows.firstIndex(where: { $0.key == k }) else { return }; self.list.rows[i].look = im } } } }
  private func tell() {
    let n = list.rows.filter(\.on).count, m = list.rows.count; none.stringValue = m == 0 ? "No layer on this page has export settings. Select one and press the plus beside Export" : ""; scroll.isHidden = m == 0; all.isHidden = m == 0
    total.stringValue = m == 0 ? "" : "\(n.formatted()) of \(m.formatted()) selected"; all.isOn = n == 0 ? false : n == m ? true : nil; go.isEnabled = n > 0 && !editor.shareOut.busy }
  /// Another file, another page or a playing prototype closes the window. A change to the design has it look again.
  private func follow() {
    guard window != nil else { return }; if editor.engine !== engine || engine == nil || editor.pageIndex != page || editor.browser.player != nil || editor.browser.showing != nil { close(); return }
    if seen != editor.revision, Popup.current == nil, NSEvent.pressedMouseButtons == 0 { look() } }
  /// What is ticked, the settings of one layer together.
  var chosen: [(node: Node, specs: [ExportSpec])] { var l: [(node: Node, specs: [ExportSpec])] = []; for r in list.rows where r.on { if let i = l.firstIndex(where: { $0.node === r.node }) { l[i].specs.append(r.spec) } else { l.append((r.node, [r.spec])) } }; return l }
  var told: String { list.rows.isEmpty ? none.stringValue : total.stringValue }
  func run() {
    let l = chosen; guard !l.isEmpty else { NSSound.beep(); return }; let e = editor; RunLoop.main.perform { [weak self] in if e.shareOut.start(l) { self?.close() } } }
  func close() { Tooltip.hide(); let had = (window?.firstResponder as? NSView)?.isDescendant(of: self) == true, w = window; removeFromSuperview(); editor.exportWindow = nil; if had { w?.makeFirstResponder(editor.canvas) } }
}

extension Editor {
  /// ⇧⌘E and File › Export…
  func showExports() {
    if let v = exportWindow { v.close(); return }; guard let root, ready, complete, canvas.page != nil else { NSSound.beep(); return }
    let c = canvas.convert(canvas.bounds, to: root), v = ExportWindow(self); exportWindow = v; v.frame.origin = NSPoint(x: max((c.midX - v.frame.width / 2).rounded(), 0), y: max((c.midY - v.frame.height / 2).rounded(), 0)); v.autoresizingMask = [.minXMargin, .maxXMargin, .minYMargin, .maxYMargin]; root.addSubview(v); v.begin() }
}
