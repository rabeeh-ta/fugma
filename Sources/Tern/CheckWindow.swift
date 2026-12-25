import AppKit
import FigCodec

/// The rows of one tab of "Check designs": what is there at the left, what could stand there at the right.
final class CheckList: NSView {
  enum Line { case head(String, [String]), row(DesignCheck.Row) }
  static let high: CGFloat = 40, head: CGFloat = 32, half: CGFloat = 208
  var lines: [Line] = [] { didSet { var y: CGFloat = 0; tops = lines.map { l in defer { if case .head = l { y += Self.head } else { y += Self.high } }; return y } + [y]; hot = nil; fit(); needsDisplay = true } }
  var empty = "" { didSet { needsDisplay = true } }
  var done = false { didSet { needsDisplay = true } }
  var chosen = Set<String>() { didSet { needsDisplay = true } }
  var counts = true { didSet { needsDisplay = true } }
  var idea: (DesignCheck.Row) -> DesignCheck.Idea? = { $0.ideas.first }
  /// A row was pressed, with the keys that were held; a heading was pressed; the value at the right was pressed.
  var press: (Int, NSEvent.ModifierFlags) -> Void = { _, _ in }, group: ([String], NSEvent.ModifierFlags) -> Void = { _, _ in }, open: (Int) -> Void = { _ in }, go: () -> Void = {}
  /// The pointer or the arrow keys are on another row, or on its value.
  var point: (DesignCheck.Row?, Bool) -> Void = { _, _ in }
  private var tops: [CGFloat] = [0]; private(set) var hot: Int?, onValue = false
  override var isFlipped: Bool { true }
  override var acceptsFirstResponder: Bool { NSApp.currentEvent?.type != .leftMouseDown && !lines.isEmpty }
  override func acceptsFirstMouse(for e: NSEvent?) -> Bool { true }
  func fit() { guard let c = enclosingScrollView?.contentView else { return }; let z = NSSize(width: c.bounds.width, height: max(tops.last! + 8, c.bounds.height)); if z != frame.size { setFrameSize(z) } }
  func rect(_ i: Int) -> NSRect { NSRect(x: 0, y: tops[i], width: bounds.width, height: tops[i + 1] - tops[i]) }
  /// The field at the right of a row.
  func value(_ i: Int) -> NSRect { let r = rect(i); return NSRect(x: r.width - 16 - Self.half, y: r.minY + 8, width: Self.half, height: 24) }
  func row(_ i: Int?) -> DesignCheck.Row? { if let i, lines.indices.contains(i), case .row(let r) = lines[i] { return r }; return nil }
  private func at(_ p: NSPoint) -> Int? { guard bounds.contains(p), let i = tops.lastIndex(where: { $0 <= p.y }), i < lines.count else { return nil }; return i }
  private func aim(_ i: Int?, _ v: Bool) {
    let v = v && row(i)?.ideas.isEmpty == false; guard i != hot || v != onValue else { return }; hot = i; onValue = v; needsDisplay = true; Tooltip.hide(); point(row(i), v)
    if let i, let r = row(i) { let t = v ? idea(r).map { "\($0.name)\n\($0.text)" } : r.layers.count == 1 ? r.layers[0].p.name : nil; if let t { Tooltip.schedule(t, for: v ? value(i) : rect(i), in: self) } } }
  /// Leaves the row, as when the list changes under the pointer.
  func leave() { aim(nil, false) }

  override func draw(_ dirty: NSRect) {
    if lines.isEmpty {
      let w = bounds.width; if done { symbol("checkmark.circle", 22, UI.dim)?.paint(in: NSRect(x: 0, y: bounds.midY - 44, width: w, height: 28)) }
      write(empty, UI.font(11), UI.dim, in: NSRect(x: 40, y: bounds.midY - 12, width: w - 80, height: 32), .center); return }
    for i in lines.indices where rect(i).intersects(dirty) {
      let q = rect(i)
      switch lines[i] {
      case .head(let t, let keys):
        if i > 0 { UI.line.setFill(); NSRect(x: 0, y: q.minY, width: q.width, height: 1).fill() }
        write(t, UI.font(11, .semibold), i == hot ? UI.ink : UI.dim, in: NSRect(x: 16, y: q.minY + 2, width: q.width - 80, height: q.height - 2)); if counts { write(keys.count.formatted(), UI.font(11), UI.dim, in: NSRect(x: q.width - 76, y: q.minY + 2, width: 60, height: q.height - 2), .right) }
      case .row(let r):
        let on = chosen.contains(r.key), body = NSRect(x: 8, y: q.minY + 2, width: q.width - 16, height: q.height - 4)
        if on || i == hot { (on ? UI.tint : UI.raised).setFill(); NSBezierPath(roundedRect: body, xRadius: UI.radius, yRadius: UI.radius).fill() }
        if i == hot, window?.firstResponder === self { UI.brand.setStroke(); NSBezierPath(roundedRect: body.insetBy(dx: 0.5, dy: 0.5), xRadius: UI.radius, yRadius: UI.radius).stroke() }
        let v = value(i); var right = v.minX - 12; if r.ideas.isEmpty { right = q.width - 20 }
        if counts { let s = r.layers.count == 1 ? "1 layer" : "\(r.layers.count.formatted()) layers", w = width(s, UI.font(11)) + 2; write(s, UI.font(11), UI.dim, in: NSRect(x: right - w, y: q.minY, width: w, height: q.height), .right); right -= w + 8 }
        let x = mark(r.color, r.tab, NSRect(x: 16, y: q.midY - 8, width: 16, height: 16)); let told = r.contrast.map { "\(r.now)  \(Field.text($0.now)) : 1" } ?? r.now; write(told, UI.font(11), UI.ink, in: NSRect(x: x, y: q.minY, width: max(0, right - x), height: q.height))
        guard let d = idea(r) else { continue }
        let b = NSBezierPath(roundedRect: v.insetBy(dx: 0.5, dy: 0.5), xRadius: UI.radius, yRadius: UI.radius); (i == hot && onValue ? UI.fieldDown : UI.panel).setFill(); b.fill(); (i == hot && onValue ? UI.lineHover : UI.line).setStroke(); b.stroke()
        symbol("chevron.down", 7, UI.dim)?.paint(in: NSRect(x: v.maxX - 22, y: v.minY, width: 20, height: v.height)); var end = v.maxX - 24
        if let t = d.isMatch ? "Match" : d.ratio.map({ "\(Field.text($0)) : 1" }) { let w = width(t, UI.font(11, .medium)) + 2; write(t, UI.font(11, .medium), d.isMatch ? UI.accent : UI.dim, in: NSRect(x: end - w, y: v.minY, width: w, height: v.height), .right); end -= w + 8 }
        let y = mark(d.color, r.tab, NSRect(x: v.minX + 6, y: v.midY - 7, width: 14, height: 14)); write(d.name, UI.font(11), UI.ink, in: NSRect(x: y, y: v.minY, width: max(0, end - y), height: v.height)) } } }
  private func symbol(_ n: String, _ z: CGFloat, _ c: NSColor) -> NSImage? { UI.symbol(n, z, c) }
  private func width(_ s: String, _ f: NSFont) -> CGFloat { ceil((s as NSString).size(withAttributes: [.font: f]).width) }
  private func write(_ s: String, _ f: NSFont, _ c: NSColor, in r: NSRect, _ align: NSTextAlignment = .left) {
    guard r.width > 4 else { return }; let st = NSMutableParagraphStyle(); st.lineBreakMode = .byTruncatingTail; st.alignment = align
    let t = NSAttributedString(string: s, attributes: [.font: f, .foregroundColor: c, .paragraphStyle: st]), h = ceil(t.size().height); t.draw(in: NSRect(x: r.minX, y: ((r.midY - h / 2) * 2).rounded() / 2, width: r.width, height: h)) }
  /// A tile of the color, or a sign for the kind of thing. The place where the words begin.
  private func mark(_ c: [CGFloat]?, _ t: DesignCheck.Tab, _ q: NSRect) -> CGFloat {
    if let c, c.count >= 3 { let a = c.count > 3 ? c[3] : 1, p = NSBezierPath(roundedRect: q.insetBy(dx: 0.5, dy: 0.5), xRadius: 4, yRadius: 4); if a < 1 { UI.c(255, 255, 255).setFill(); p.fill() }; NSColor(srgbRed: c[0], green: c[1], blue: c[2], alpha: a).seen.setFill(); p.fill(); UI.lineHover.setStroke(); p.stroke() }
    else { symbol(t == .typography ? "textformat" : t == .components ? "tern.layer.instance" : "number", 11, t == .components ? UI.part : UI.dim)?.paint(in: q) }
    return q.maxX + 8 }

  override func updateTrackingAreas() { trackingAreas.forEach(removeTrackingArea); addTrackingArea(NSTrackingArea(rect: bounds, options: [.mouseMoved, .mouseEnteredAndExited, .activeAlways, .inVisibleRect], owner: self)); super.updateTrackingAreas() }
  private func place(_ e: NSEvent) -> (Int?, Bool) { let p = convert(e.locationInWindow, from: nil), i = at(p); return (i, i.map { row($0) != nil && value($0).contains(p) } ?? false) }
  override func mouseMoved(with e: NSEvent) { guard Popup.current == nil else { return }; let (i, v) = place(e); aim(i, v) }
  override func mouseExited(with e: NSEvent) { if Popup.current == nil { aim(nil, false) } }
  override func mouseDown(with e: NSEvent) {
    let (i, v) = place(e), f = e.modifierFlags.intersection([.command, .shift]); guard let i else { return }; aim(i, v); Tooltip.hide()
    if case .head(_, let k) = lines[i] { group(k, f) } else if v, row(i)?.ideas.isEmpty == false, f.isEmpty { open(i) } else { press(i, f) } }
  private func step(_ d: Int, _ f: NSEvent.ModifierFlags) {
    var i = hot ?? (d > 0 ? -1 : lines.count); repeat { i += d } while lines.indices.contains(i) && row(i) == nil; guard lines.indices.contains(i) else { return }
    aim(i, false); scrollToVisible(rect(i).insetBy(dx: 0, dy: -Self.head)); if f.contains(.shift) { press(i, .shift) }; if let r = row(i) { Spoken.say(said(r), self) } }
  override func keyDown(with e: NSEvent) {
    switch e.keyCode {
    case 125: step(1, e.modifierFlags); case 126: step(-1, e.modifierFlags)
    case 49: if let i = hot { press(i, e.modifierFlags.contains(.shift) ? .shift : .command) }
    case 124: if let i = hot, row(i)?.ideas.isEmpty == false { onValue = true; open(i) }
    case 36, 76: go()
    default: super.keyDown(with: e) } }
  override func becomeFirstResponder() -> Bool { needsDisplay = true; if hot == nil { step(1, []) }; return super.becomeFirstResponder() }
  override func resignFirstResponder() -> Bool { needsDisplay = true; return super.resignFirstResponder() }

  private func said(_ r: DesignCheck.Row) -> String { "\(r.section), \(r.now), \(r.layers.count == 1 ? "1 layer" : "\(r.layers.count) layers")" + (idea(r).map { ", suggestion \($0.name)\($0.isMatch ? ", match" : "")" } ?? "") }
  override func isAccessibilityElement() -> Bool { true }
  override func accessibilityRole() -> NSAccessibility.Role? { .list }
  override func accessibilityLabel() -> String? { lines.isEmpty ? empty : "Suggestions" }
  override func accessibilityChildren() -> [Any]? {
    var out: [Part] = []
    for i in lines.indices where rect(i).intersects(visibleRect) {
      let at = { [weak self] in self.map { $0.lines.indices.contains(i) ? $0.rect(i) : .zero } ?? .zero }
      switch lines[i] {
      case .head(let t, let k): out.append(Part(self, .button, "\(t), \(k.count)", at) { [weak self] in self?.group(k, []) })
      case .row(let r): out.append(Part(self, .button, said(r), value: chosen.contains(r.key) ? "Selected" : nil, at) { [weak self] in self?.press(i, []) })
        if let d = idea(r) { out.append(Part(self, .popUpButton, "Suggestion for \(r.now)", value: d.name, { [weak self] in self.map { $0.lines.indices.contains(i) ? $0.value(i) : .zero } ?? .zero }) { [weak self] in self?.open(i) }) } } }
    return kept(out) }
  override func accessibilityHitTest(_ p: NSPoint) -> Any? { part(at: p) }
}

/// "Check designs": values written by hand that the file has a variable or a text style for, and components that lost their source.
/// It looks at the layers that were chosen when it opened, or when Reload was pressed.
final class CheckWindow: NSView {
  static let wide: CGFloat = 512, tall: CGFloat = 480
  private unowned let editor: Editor; private weak var engine: Engine?; private let scroll = PanelScroll(); let list = CheckList()
  private let title = label("Check designs", 12, UI.ink, .semibold), total = label("", 11), note = label("", 11); let contrast = Toggle("Check color contrast", help: "Whether text can be read on what is behind it")
  private(set) var tabs: Segmented!, again: Button!, tune: Button!, shut: Button!, go: Button!
  private(set) var found: DesignCheck?, tab = DesignCheck.Tab.colors; private var roots: [[Int]] = [], page = -1, picks: [String: String] = [:], pivot: String?
  private var keys: Any?, watch: Timer?, seen = -1, asked = -1, first = true, trying: String?, turn = 0
  override var isFlipped: Bool { true }
  override var acceptsFirstResponder: Bool { true }

  // What is set in its menu stays for all files.
  private static func flag(_ k: String) -> Bool { Share.store.bool(forKey: k) }
  static var counts: Bool { get { !flag("checkNoCounts") } set { Share.store.set(!newValue, forKey: "checkNoCounts") } }
  static var contrasts: Bool { get { flag("checkContrast") } set { Share.store.set(newValue, forKey: "checkContrast") } }
  static var strict: Bool { get { flag("checkStrict") } set { Share.store.set(newValue, forKey: "checkStrict") } }

  init(_ e: Editor) {
    editor = e; engine = e.engine; super.init(frame: NSRect(x: 0, y: 0, width: Self.wide, height: Self.tall)); setAccessibilityElement(true); setAccessibilityRole(.group); setAccessibilityLabel("Check designs")
    shadow = NSShadow(); wantsLayer = true; layer?.shadowOpacity = 0.18; layer?.shadowRadius = 14; layer?.shadowOffset = CGSize(width: 0, height: -4)
    shut = Button("", icon: "xmark", .ghost, size: .compact, help: "Close (Esc)") { [weak self] in self?.close() }; tune = Button("", icon: "slider.horizontal.3", .ghost, size: .compact, help: "Settings") { [weak self] in guard let self else { return }; MenuList.show(self.settings(), from: self.tune.bounds, in: self.tune) }
    again = Button("", icon: "arrow.triangle.2.circlepath", .ghost, size: .compact, help: "Reload, with the layers that are selected now") { [weak self] in self?.reload() }; go = Button("Apply all", .primary, help: "Put in what is suggested, as one step") { [weak self] in self?.apply() }
    scroll.documentView = list; scroll.drawsBackground = false; scroll.hasVerticalScroller = true; scroll.verticalScroller = SlimScroller(); scroll.scrollerStyle = .overlay; note.lineBreakMode = .byTruncatingTail
    for v in [title, total, note, contrast, scroll, shut, tune, again, go] as [NSView] { v.translatesAutoresizingMaskIntoConstraints = true; addSubview(v) }
    contrast.isOn = Self.contrasts; contrast.changed = { [weak self] on in Self.contrasts = on; self?.look() }; list.counts = Self.counts; list.idea = { [weak self] in self?.idea($0) }
    list.press = { [weak self] in self?.choose($0, $1) }; list.group = { [weak self] in self?.choose(group: $0, $1) }; list.open = { [weak self] in self?.offer($0) }; list.point = { [weak self] in self?.point($0, $1) }; list.go = { [weak self] in self?.apply() }
    show(); let t = Timer(timeInterval: 0.25, repeats: true) { [weak self] _ in self?.follow() }; RunLoop.main.add(t, forMode: .common); watch = t }
  required init?(coder: NSCoder) { nil }
  deinit { watch?.invalidate(); if let k = keys { NSEvent.removeMonitor(k) } }
  private func arrange() {
    let w = Self.wide, h = Self.tall; let wide = ceil((title.stringValue as NSString).size(withAttributes: [.font: UI.font(12, .semibold)]).width) + 6; title.frame = NSRect(x: 14, y: 12, width: wide, height: 16); total.frame = NSRect(x: title.frame.maxX + 8, y: 12, width: 200, height: 15)
    for (i, b) in [shut!, tune!, again!].enumerated() { b.frame = NSRect(x: w - 33 - CGFloat(i) * 26, y: 9, width: 22, height: 22) }
    tabs.frame = NSRect(x: 12, y: 48, width: min(tabs.intrinsicContentSize.width, w - 24), height: UI.height); var y: CGFloat = 81
    contrast.isHidden = tab != .colors; if tab == .colors { contrast.frame = NSRect(x: 16, y: 88, width: contrast.intrinsicContentSize.width, height: UI.height); y = 120 }
    scroll.frame = NSRect(x: 1, y: y, width: w - 2, height: h - 49 - y); list.fit(); let a = go.intrinsicContentSize.width; go.frame = NSRect(x: w - 16 - a, y: h - 37, width: a, height: UI.height); note.frame = NSRect(x: 16, y: h - 33, width: go.frame.minX - 28, height: 15); needsDisplay = true }
  override func draw(_ r: NSRect) {
    let p = NSBezierPath(roundedRect: bounds.insetBy(dx: 0.5, dy: 0.5), xRadius: 13, yRadius: 13); UI.popover.setFill(); p.fill(); UI.popoverEdge.setStroke(); p.stroke()
    UI.line.setFill(); for y in [40, 80, bounds.height - 49] { NSRect(x: 1, y: y, width: bounds.width - 2, height: 1).fill() } }
  // Nothing under the window may be pressed through it. Its head moves it.
  override func mouseDown(with e: NSEvent) {
    window?.makeFirstResponder(self); guard let s = superview, convert(e.locationInWindow, from: nil).y < 40 else { return }; let a = s.convert(e.locationInWindow, from: nil), o = frame.origin
    while let n = window?.nextEvent(matching: [.leftMouseDragged, .leftMouseUp]), n.type != .leftMouseUp { let q = s.convert(n.locationInWindow, from: nil); setFrameOrigin(NSPoint(x: min(max(o.x + q.x - a.x, 0), s.bounds.width - frame.width), y: min(max(o.y + q.y - a.y, 0), s.bounds.height - frame.height))) } }
  override func mouseUp(with e: NSEvent) {}; override func mouseMoved(with e: NSEvent) {}; override func scrollWheel(with e: NSEvent) {}; override func rightMouseDown(with e: NSEvent) {}
  override func resetCursorRects() { addCursorRect(bounds, cursor: .arrow) }
  override func keyDown(with e: NSEvent) { if e.keyCode == 53 { close() } else { super.keyDown(with: e) } }
  override func cancelOperation(_ s: Any?) { close() }

  func settings() -> [MenuEntry] {
    func level(_ on: Bool) -> () -> Void { { [weak self] in Self.strict = on; if Self.contrasts { self?.look() } } }
    return [MenuEntry("Show row counts", checked: Self.counts) { [weak self] in Self.counts.toggle(); self?.list.counts = Self.counts }, .separator, .header("Contrast level"), MenuEntry("AA", checked: !Self.strict, run: level(false)), MenuEntry("AAA", checked: Self.strict, run: level(true))] }

  // MARK: Looking
  func begin() {
    reload(); window?.makeFirstResponder(self)
    keys = NSEvent.addLocalMonitorForEvents(matching: .keyDown) { [weak self] e in
      guard let self, e.window === self.window, Popup.current == nil, let v = self.window?.firstResponder as? NSView, v.isDescendant(of: self) else { return e }
      if e.keyCode == 53 { self.close(); return nil }; if v === self, [125, 126].contains(e.keyCode), !self.list.lines.isEmpty { self.window?.makeFirstResponder(self.list); return nil }; return e } }
  /// Takes the layers that are selected now. Without any it looks at the same ones again.
  func reload() {
    let l = editor.picked; if !l.isEmpty { roots = l.map { Session.path($0) }; page = editor.pageIndex }; first = true; picks = [:]; list.chosen = []; pivot = nil; look() }
  /// The layers to look at, as they are now. Some may be gone, or be others after an undo.
  private func layers() -> [Node] { guard page == editor.pageIndex, let p = editor.canvas.page, let g = editor.engine else { return [] }; return g.sync { roots.compactMap { w in Session.find(w, in: p).flatMap { $0.index == w.last ? $0 : nil } } } }
  func look() {
    guard let g = editor.engine else { return }; settle(); let l = layers(); turn += 1; let t = turn; asked = editor.revision
    guard !l.isEmpty else { seen = asked; found = nil; list.done = false; list.empty = page == editor.pageIndex ? "Select the layers to check, then press Reload" : "Check designs works on one page at a time. Select layers here, then press Reload"; show(); return }
    let count = g.sync { g.scene.checkable(l) }; guard count <= DesignCheck.most else { seen = asked; found = nil; list.done = false; list.empty = "This is more than \(DesignCheck.most.formatted()) layers. Select fewer, then press Reload"; show(); return }
    if found == nil { list.done = false; list.empty = "Checking…"; show() }
    let rule = ContrastRule(strict: Self.strict), on = Self.contrasts
    editor.helpers.beside("designs", { g, pause -> DesignCheck? in let p = Painter(g.scene, g.archive); return g.scene.check(designs: l, least: on ? { rule.least(rule.settled($0)) } : nil, backdrop: on ? { p.backdrop($0, pause)?.rgb } : nil, pause) }) { [weak self] c in guard let self, self.turn == t else { return }; self.took(c) } }
  private func took(_ c: DesignCheck) {
    seen = asked; found = c; let live = Set(c.rows.map(\.key)); picks = picks.filter { live.contains($0.key) }; list.chosen.formIntersection(live)
    if first { first = false; tab = DesignCheck.Tab.allCases.first { !c.rows($0).isEmpty } ?? .colors }; show() }
  /// Another file or a playing prototype closes the window. A change to the design has it look again.
  private func follow() {
    guard window != nil else { return }; if editor.engine !== engine || engine == nil || editor.browser.player != nil || editor.browser.showing != nil { close(); return }
    if seen != editor.revision, asked != editor.revision, Popup.current == nil, NSEvent.pressedMouseButtons == 0 { look() } else if found != nil, page != editor.pageIndex { look() } }
  private var rows: [DesignCheck.Row] { found?.rows(tab) ?? [] }
  func idea(_ r: DesignCheck.Row) -> DesignCheck.Idea? { picks[r.key].flatMap { k in r.ideas.first { $0.key == k } } ?? r.ideas.first }
  private func show() {
    let c = found, had = window?.firstResponder === tabs && tabs != nil; tabs?.removeFromSuperview()
    tabs = Segmented(DesignCheck.Tab.allCases.map { t in let n = c?.rows(t).count ?? 0; return .init(n > 0 ? "\(t.title) \(n.formatted())" : t.title, help: "\(t.title), \(n) \(n == 1 ? "suggestion" : "suggestions")") }, index: tab.rawValue, help: "What to look at"); tabs.tabs = true; tabs.translatesAutoresizingMaskIntoConstraints = true
    tabs.pick = { [weak self] i in self?.turn(to: DesignCheck.Tab(rawValue: i) ?? .colors) }; addSubview(tabs); if had { window?.makeFirstResponder(tabs) }
    let n = c?.rows.count ?? 0; total.stringValue = c == nil ? "" : n == 0 ? "No suggestions" : n == 1 ? "1 suggestion" : "\(n.formatted()) suggestions"
    if let c { list.done = true; list.empty = c.rows.isEmpty ? "Everything here uses what the file has" : ["Colors are done", "Dimensions are done", "Typography is done", "Components are done"][tab.rawValue] }
    var out: [CheckList.Line] = [], last = ""; for r in rows { if r.section != last { last = r.section; out.append(.head(r.section, rows.filter { $0.section == last }.map(\.key))) }; out.append(.row(r)) }
    list.lines = out; tell(); arrange() }
  func turn(to t: DesignCheck.Tab) { settle(); tab = t; list.chosen = []; pivot = nil; show(); list.scroll(.zero) }
  private func tell() {
    let on = rows.filter { list.chosen.contains($0.key) }, can = (on.isEmpty ? rows : on).filter { idea($0) != nil }; go.title = on.isEmpty ? "Apply all" : "Apply"; go.isEnabled = !can.isEmpty; go.isHidden = tab == .components
    note.stringValue = tab == .components ? (rows.isEmpty ? "" : "Replace these with copies of a component by hand") : on.isEmpty ? "" : on.count == 1 ? "1 selected" : "\(on.count.formatted()) selected"; let a = go.intrinsicContentSize.width; go.frame = NSRect(x: Self.wide - 16 - a, y: Self.tall - 37, width: a, height: UI.height); go.needsDisplay = true }

  // MARK: Rows
  private func choose(_ i: Int, _ f: NSEvent.ModifierFlags) {
    guard let r = list.row(i) else { return }; let l = rows.map(\.key)
    if f.contains(.shift), let p = pivot, let a = l.firstIndex(of: p), let b = l.firstIndex(of: r.key) { list.chosen = Set(l[min(a, b)...max(a, b)]).union(f.contains(.command) ? list.chosen : []) }
    else if f.contains(.command) { list.chosen.formSymmetricDifference([r.key]); pivot = r.key } else { list.chosen = list.chosen == [r.key] ? [] : [r.key]; pivot = r.key }
    if f.isEmpty { let b = r.layers.reduce(CGRect.null) { $0.union($1.pageFrame) }; if !b.isNull { editor.canvas.bring(b) } }; tell() }
  private func choose(group k: [String], _ f: NSEvent.ModifierFlags) {
    let all = Set(k); if f.contains(.command) || f.contains(.shift) { if all.isSubset(of: list.chosen) { list.chosen.subtract(all) } else { list.chosen.formUnion(all) } } else { list.chosen = list.chosen == all ? [] : all }; pivot = k.first; tell() }
  /// Lights up the layers of a row, and shows what its value would do while the pointer is on that.
  private func point(_ r: DesignCheck.Row?, _ value: Bool) {
    let l = r?.layers ?? []; editor.canvas.glow(l); editor.layers.glow(l); if let r, value, let d = idea(r) { attempt(r, d) } else { settle() } }
  /// Only the layers in view, and not too many of them: the rest can't be seen now.
  private func attempt(_ r: DesignCheck.Row, _ d: DesignCheck.Idea) {
    let k = "\(r.key) \(d.key)"; guard trying != k, seen == editor.revision else { return }; trying = k; let v = editor.canvas.visiblePage, s = Array(r.seats.filter { $0.node.pageFrame.intersects(v) }.prefix(200)); guard !s.isEmpty else { editor.hands.stop(); return }
    editor.hands.attempt(s.map(\.node)) { g in try g.scene.mend([(r.only(s), d)]).step } }
  private func settle() { if trying != nil { trying = nil; editor.hands.stop() } }
  /// The other values for a row.
  private func offer(_ i: Int) {
    guard let r = list.row(i), !r.ideas.isEmpty else { return }; let now = idea(r)?.key
    let l = r.ideas.map { d -> MenuEntry in
      var m = MenuEntry(d.name, shortcut: "", checked: d.key == now) { [weak self] in guard let self else { return }; self.settle(); self.picks[r.key] = d.key; self.list.needsDisplay = true; self.tell() }
      if let c = d.color, c.count >= 3 { m.swatch = NSColor(srgbRed: c[0], green: c[1], blue: c[2], alpha: c.count > 3 ? c[3] : 1).seen(in: editor.profile) }; m.help = "\(d.name)\n\(d.text)"; m.tries = { [weak self] in self?.attempt(r, d) }; return m }
    let m = MenuList.show(l, from: list.value(i), in: list, search: l.count > 12) { [weak self] in self?.settle() }; m?.rows.untry = { [weak self] in self?.settle() } }
  /// Puts in what is suggested for the chosen rows, or for all of this tab. One step to undo.
  func apply() {
    guard go.isEnabled, !go.isHidden, seen == editor.revision, !layers().isEmpty else { NSSound.beep(); return }; settle(); let on = rows.filter { list.chosen.contains($0.key) }, l = (on.isEmpty ? rows : on).compactMap { r in idea(r).map { (row: r, idea: $0) } }
    var no: [Refusal] = []; let e = editor, was = e.revision; e.act { g in let r = try g.scene.mend(l); no = r.refused; return (r.step, nil) }
    if e.revision == was { return }; list.chosen = []; pivot = nil; if no.isEmpty { let n = Set(l.flatMap { $0.row.layers.map(ObjectIdentifier.init) }).count; if let v = e.root { Toast.show("Applied to \(n.formatted()) \(n == 1 ? "layer" : "layers")", .done, in: v) } } else { e.helpers.stayed(no) }; look() }
  func close() {
    turn += 1; settle(); list.leave(); editor.canvas.glow([]); editor.layers.glow([]); watch?.invalidate(); watch = nil; if let k = keys { NSEvent.removeMonitor(k) }; keys = nil; let had = (window?.firstResponder as? NSView)?.isDescendant(of: self) == true, w = window
    if editor.checkWindow === self { editor.checkWindow = nil }; removeFromSuperview(); if had { w?.makeFirstResponder(editor.canvas) } }
}

extension Editor {
  /// Looks for values in the chosen layers that the file has a variable or a style for.
  @objc func checkDesigns() {
    guard ready, engine != nil, browser.player == nil, browser.showing == nil, let root else { NSSound.beep(); return }; guard !picked.isEmpty else { say(Refusal("Select the layers to check first")); return }
    Popup.current?.close(); Tooltip.hide(); if let w = checkWindow { w.reload(); window.makeFirstResponder(w); return }
    let c = canvas.convert(canvas.bounds, to: root), v = CheckWindow(self); checkWindow = v
    v.frame.origin = NSPoint(x: max((c.maxX - v.frame.width - 16).rounded(), 0), y: max((c.minY + 16).rounded(), 0)); v.autoresizingMask = [.minXMargin, .maxYMargin]; root.addSubview(v); v.begin() }
}
