import AppKit
import FigCodec

/// Looks after fonts that the file asks for and this Mac doesn't have. A sign at the bottom of the bar at the left says so, and opens the window where others are chosen.
/// https://help.figma.com/hc/en-us/articles/360039956994
final class FontWatch {
  private unowned let editor: Editor; private let lock = NSLock(); private var ticket = 0, wait: Timer?
  init(_ e: Editor) { editor = e }
  private func turn() -> Int { lock.lock(); defer { lock.unlock() }; ticket += 1; return ticket }
  private func isLive(_ t: Int) -> Bool { lock.lock(); defer { lock.unlock() }; return ticket == t }
  /// Looks once the file has been quiet for a while. A file that was looked at and hasn't changed since isn't read again.
  func look(after s: TimeInterval = 1.5, again: Bool = false) {
    if again { editor.browser.session?.fontsAt = -1 }; editor.rail.update(); wait?.invalidate()
    let t = Timer(timeInterval: s, repeats: false) { [weak self] _ in self?.now() }; RunLoop.main.add(t, forMode: .common); wait = t }
  /// After a change: worth a look when something was missing, which may be mended now, or when layers came in.
  func changed() { guard let s = editor.browser.session, let g = editor.engine, s.fontsAt >= 0, s.lacks || g.scene.recordCount != s.fontsOf else { return }; look(after: 2) }
  private func now() {
    wait = nil; guard let s = editor.browser.session, let g = editor.engine, s.complete, s.engine == nil || s.engine === g, s.fontsAt != editor.revision else { return }
    guard editor.canvas.idle, NSEvent.pressedMouseButtons == 0, editor.browser.player == nil else { look(after: 1); return }
    let t = turn(), at = editor.revision, n = g.scene.recordCount, (f, prepare) = editor.browser.fileSearch(s, g)
    s.queue.async { [weak self] in
      prepare(); guard let self, self.isLive(t) else { return }; let l = g.sync { SwapFinder(g.scene, f) }, on = l.lacks(in: g) { self.isLive(t) }
      DispatchQueue.main.async { guard self.isLive(t), self.editor.engine === g else { return }; s.fontsAt = at; s.fontsOf = n; s.lacks = on; if self.editor.browser.session === s { self.editor.rail.update(); if self.editor.revision != at { self.changed() } } } } }
}

/// The window with every missing font, how many layers use it, and what to use instead.
final class MissingFonts: NSView {
  static let wide: CGFloat = 520, row: CGFloat = 48, most = 7
  private unowned let editor: Editor; private weak var engine: Engine?; private let scroll = PanelScroll(), list = Rows(), note = label("", 11), wait = label("Looking for missing fonts…", 11); private(set) var go: Button!, stop: Button!
  private(set) var gaps: [FontGap] = [], rows: [Row] = []; private var keys: Any?, watch: Timer?, seen = -1, live = 0, busy = false
  private final class Rows: NSView { override var isFlipped: Bool { true } }
  override var isFlipped: Bool { true }
  override var acceptsFirstResponder: Bool { true }

  /// One font: its name and where it is used, and the font and style to take instead.
  final class Row: NSView {
    let gap: FontGap, family = Dropdown(help: "Font to use instead"), style = Dropdown(help: "Style to use instead"); private(set) var count: Button!
    override var isFlipped: Bool { true }
    init(_ g: FontGap, _ e: Editor, _ show: @escaping () -> Void, _ changed: @escaping () -> Void) {
      gap = g; super.init(frame: NSRect(x: 0, y: 0, width: MissingFonts.wide - 2, height: MissingFonts.row)); setAccessibilityElement(true); setAccessibilityRole(.group); setAccessibilityLabel(g.face.name)
      let t = label(g.face.name, 11, UI.ink, .medium); t.lineBreakMode = .byTruncatingTail; t.toolTip = g.face.name; t.frame = NSRect(x: 16, y: 7, width: 212, height: 15); addSubview(t)
      count = Button("\(g.count.formatted()) \(g.count == 1 ? "layer" : "layers")", .ghost, size: .compact, help: "Select these layers", run: show); count.translatesAutoresizingMaskIntoConstraints = true; count.frame = NSRect(x: 10, y: 23, width: min(count.intrinsicContentSize.width, 212), height: 20); addSubview(count)
      family.items = Fonts.families; let to = Self.first(g.face); family.index = family.items.firstIndex(of: to) ?? 0; family.frame = NSRect(x: 244, y: 12, width: 144, height: 24); style.frame = NSRect(x: 396, y: 12, width: MissingFonts.wide - 2 - 396 - 16, height: 24); addSubview(family); addSubview(style)
      family.custom = { [weak self] in guard let self else { return [] }; return FontList.entries(self.family.items, now: self.chosen?.family, file: FontList.inFile(e)) { [weak self] n in guard let self else { return }; self.family.index = self.family.items.firstIndex(of: n) ?? self.family.index; self.styles(); changed() } }
      family.sieve = { FontList.sieve(FontList.inFile(e)) }; family.pick = { [weak self] _ in self?.styles(); changed() }; style.pick = { _ in changed() }; styles() }
    required init?(coder: NSCoder) { nil }
    /// Another style of the same font when only the style is missing.
    private static func first(_ f: FontFace) -> String { if !Fonts.styles(f.family).isEmpty { return f.family }; return ["Inter", "Helvetica Neue"].first { !Fonts.styles($0).isEmpty } ?? Fonts.families.first ?? f.family }
    private func styles() { guard family.items.indices.contains(family.index) else { return }; let f = family.items[family.index]; style.items = Fonts.styles(f).map(\.name); style.index = Fonts.nearest(f, to: gap.face.style, of: gap.face.family).flatMap { style.items.firstIndex(of: $0) } ?? 0 }
    var chosen: FontFace? { family.items.indices.contains(family.index) && style.items.indices.contains(style.index) ? FontFace(family.items[family.index], style.items[style.index]) : nil }
    func choose(_ f: String, _ s: String) { if let i = family.items.firstIndex(of: f) { family.index = i; styles() }; if let i = style.items.firstIndex(of: s) { style.index = i } }
  }

  init(_ e: Editor) {
    editor = e; engine = e.engine; super.init(frame: NSRect(x: 0, y: 0, width: Self.wide, height: 200)); setAccessibilityElement(true); setAccessibilityRole(.group); setAccessibilityLabel("Missing fonts")
    shadow = NSShadow(); wantsLayer = true; layer?.shadowOpacity = 0.18; layer?.shadowRadius = 14; layer?.shadowOffset = CGSize(width: 0, height: -4)
    func put(_ v: NSView, _ r: NSRect) { v.frame = r; addSubview(v) }; let w = Self.wide
    put(label("Missing fonts", 12, UI.ink, .semibold), NSRect(x: 16, y: 12, width: w - 64, height: 16))
    put(Button("", icon: "xmark", .ghost, size: .compact, help: "Close (Esc)") { [weak self] in self?.close() }, NSRect(x: w - 33, y: 9, width: 22, height: 22))
    put(label("Missing", 11, UI.dim), NSRect(x: 16, y: 53, width: 200, height: 15)); put(label("Replacement", 11, UI.dim), NSRect(x: 252, y: 53, width: 200, height: 15))
    scroll.documentView = list; scroll.drawsBackground = false; scroll.hasVerticalScroller = true; scroll.verticalScroller = SlimScroller(); scroll.scrollerStyle = .overlay; addSubview(scroll); wait.frame = NSRect(x: 16, y: 92, width: 300, height: 15); addSubview(wait)
    note.maximumNumberOfLines = 2; addSubview(note); stop = Button("Cancel", .secondary, help: "Leave the fonts as they are (Esc)") { [weak self] in self?.close() }; go = Button("Replace fonts", .primary, help: "Use these fonts in the whole file, as one step") { [weak self] in self?.replace() }
    for b in [stop!, go!] { b.translatesAutoresizingMaskIntoConstraints = true; addSubview(b) }; go.isEnabled = false; place(1)
    let t = Timer(timeInterval: 0.25, repeats: true) { [weak self] _ in self?.follow() }; RunLoop.main.add(t, forMode: .common); watch = t }
  required init?(coder: NSCoder) { nil }
  deinit { watch?.invalidate(); if let k = keys { NSEvent.removeMonitor(k) } }
  private func place(_ n: Int) {
    let h = CGFloat(min(max(n, 1), Self.most)) * Self.row, y = 74 + h; scroll.frame = NSRect(x: 1, y: 74, width: Self.wide - 2, height: h); list.frame.size = NSSize(width: Self.wide - 2, height: max(CGFloat(n) * Self.row, h))
    let a = go.intrinsicContentSize.width, b = stop.intrinsicContentSize.width; go.frame = NSRect(x: Self.wide - 16 - a, y: y + 13, width: a, height: UI.height); stop.frame = NSRect(x: go.frame.minX - 8 - b, y: y + 13, width: b, height: UI.height); note.frame = NSRect(x: 16, y: y + 10, width: stop.frame.minX - 28, height: 30)
    let tall = y + 50; if tall != frame.height { let d = ((tall - frame.height) / 2).rounded(); frame = NSRect(x: frame.minX, y: superview == nil ? 0 : max(frame.minY - d, 0), width: Self.wide, height: tall) }; needsDisplay = true }
  override func draw(_ r: NSRect) {
    let p = NSBezierPath(roundedRect: bounds.insetBy(dx: 0.5, dy: 0.5), xRadius: 13, yRadius: 13); UI.popover.setFill(); p.fill(); UI.popoverEdge.setStroke(); p.stroke()
    UI.line.setFill(); NSRect(x: 1, y: 40, width: bounds.width - 2, height: 1).fill(); NSRect(x: 1, y: bounds.height - 50, width: bounds.width - 2, height: 1).fill() }
  // Nothing under the window may be pressed through it. Its head moves it.
  override func mouseDown(with e: NSEvent) {
    window?.makeFirstResponder(self); guard let s = superview, convert(e.locationInWindow, from: nil).y < 40 else { return }; let a = s.convert(e.locationInWindow, from: nil), o = frame.origin
    while let n = window?.nextEvent(matching: [.leftMouseDragged, .leftMouseUp]), n.type != .leftMouseUp { let q = s.convert(n.locationInWindow, from: nil); setFrameOrigin(NSPoint(x: min(max(o.x + q.x - a.x, 0), s.bounds.width - frame.width), y: min(max(o.y + q.y - a.y, 0), s.bounds.height - frame.height))) } }
  override func mouseUp(with e: NSEvent) {}; override func mouseMoved(with e: NSEvent) {}; override func scrollWheel(with e: NSEvent) {}; override func rightMouseDown(with e: NSEvent) {}
  override func resetCursorRects() { addCursorRect(bounds, cursor: .arrow) }
  override func keyDown(with e: NSEvent) { if e.keyCode == 53 { close() } else { super.keyDown(with: e) } }
  override func cancelOperation(_ s: Any?) { close() }

  /// Another file or a playing prototype closes the window. A change to the design has it look again.
  private func follow() {
    guard window != nil else { return }; if editor.engine !== engine || engine == nil || editor.browser.player != nil || editor.browser.showing != nil { close(); return }
    if !busy, seen != editor.revision, Popup.current == nil, NSEvent.pressedMouseButtons == 0 { look() } }
  func begin() {
    look(); window?.makeFirstResponder(self)
    keys = NSEvent.addLocalMonitorForEvents(matching: .keyDown) { [weak self] e in
      guard let self, e.window === self.window, Popup.current == nil, let v = self.window?.firstResponder as? NSView, v.isDescendant(of: self) else { return e }
      if e.keyCode == 53 { self.close(); return nil }; if [36, 76].contains(e.keyCode), !(v is Control) { self.replace(); return nil }; return e } }
  func look() {
    guard let g = editor.engine, let s = editor.browser.session, !busy else { return }; busy = true; live += 1; let t = live, at = editor.revision, (f, prepare) = editor.browser.fileSearch(s, g)
    s.queue.async { [weak self] in
      prepare(); let l = g.sync { SwapFinder(g.scene, f) }, all = l.gaps(in: g) { self != nil }
      DispatchQueue.main.async { guard let self, self.live == t else { return }; self.busy = false; self.seen = at; self.show(all) } } }
  private func show(_ l: [FontGap]) {
    // What was chosen stays, for fonts that are still missing.
    let was = Dictionary(rows.compactMap { r in r.chosen.map { (r.gap.face, $0) } }) { a, _ in a }; gaps = l; rows.forEach { $0.removeFromSuperview() }
    rows = l.enumerated().map { i, g in let r = Row(g, editor, { [weak self] in self?.select(g) }, { [weak self] in self?.count() }); r.frame.origin = NSPoint(x: 0, y: CGFloat(i) * Self.row); if let c = was[g.face] { r.choose(c.family, c.style) }; list.addSubview(r); return r }
    wait.isHidden = !l.isEmpty; wait.stringValue = "Every font in this file is on this Mac."; place(l.count); count() }
  private func count() { go.isEnabled = !rows.isEmpty && rows.allSatisfy { $0.chosen != nil } }
  /// The layers with a font: those on this page, or else the first one on another page.
  func select(_ g: FontGap) {
    guard let page = editor.canvas.page, editor.complete else { NSSound.beep(); return }; let here = editor.engine?.scene.pages.firstIndex(of: page.index), ways = here.flatMap { g.ways[$0] } ?? []
    guard !ways.isEmpty else { if let p = g.ways.keys.min(), let w = g.ways[p]?.first { editor.browser.go(along: w, page: p) }; return }
    editor.helpers.beside("fonts", { _, pause in Self.find(ways, page, pause) }) { [weak self] l in guard let self, !l.isEmpty else { return }; self.editor.helpers.pick(l); if l.count == 1 { self.editor.canvas.bring(l[0].pageFrame) } } }
  private static func find(_ ways: [[Int]], _ page: Node, _ pause: () -> Bool) -> [Node]? {
    var out: [Node] = [], known: [Int: Node] = [:]
    for (i, w) in ways.prefix(20_000).enumerated() { if i % 32 == 0, !pause() { return nil }; guard let top = w.first else { continue }; if known.isEmpty { for k in page.children { known[k.index] = k } }
      var n = known[top]; for k in w.dropFirst() { n = n?.children.first { $0.index == k } }; if let n { out.append(n) } }
    return out }
  func replace() {
    if editor.looksOnly() { return }
    guard go.isEnabled, !busy, let g = editor.engine, let s = editor.browser.session, let root = editor.root, seen == editor.revision else { NSSound.beep(); return }
    let map = Dictionary(rows.compactMap { r in r.chosen.map { (r.gap.face, $0) } }) { a, _ in a }, (f, prepare) = editor.browser.fileSearch(s, g), e = editor; editor.endTrial(); prepare()
    let wait = Waiting(gaps.reduce(0) { $0 + $1.count }); var next = Date().addingTimeInterval(0.35); defer { wait.removeFromSuperview() }
    do {
      let (step, r) = try g.sync { try g.scene.replaceFonts(map, f) { n in guard Date() > next else { return true }; next = Date().addingTimeInterval(0.06); return wait.show(n, over: root) } }
      if !step.isEmpty { e.remember(step, "Replace Fonts"); e.agents.edits.forget(); e.land(step) }; close(); e.fonts.look(after: 0.2, again: true)
      let done = "\(r.layers.formatted()) \(r.layers == 1 ? "layer" : "layers")"
      if r.refused.isEmpty { Toast.show(r.layers == 0 ? "Nothing changed" : "Fonts replaced in \(done)", r.layers == 0 ? .info : .done, in: root) }
      else { let why = Dictionary(grouping: r.refused) { $0.reason ?? "" }.max { $0.value.count < $1.value.count }?.key ?? ""; Toast.show("Fonts replaced in \(done). \(r.refused.count.formatted()) stayed: \(why.prefix(1).lowercased() + why.dropFirst())", .info, in: root) }
    } catch is CancellationError { Toast.show("Stopped. Nothing was changed.", .info, in: root) } catch { Toast.show((error as? Refusal)?.message ?? "The fonts couldn't be replaced. Nothing was changed.", .problem, in: root) } }
  func close() {
    live += 1; watch?.invalidate(); watch = nil; if let k = keys { NSEvent.removeMonitor(k) }; keys = nil; let had = (window?.firstResponder as? NSView)?.isDescendant(of: self) == true || window?.firstResponder === self, w = window
    if editor.fontWindow === self { editor.fontWindow = nil }; removeFromSuperview(); if had { w?.makeFirstResponder(editor.canvas) } }
}

extension Editor {
  @objc func missingFonts() {
    guard ready, engine != nil, browser.player == nil, browser.showing == nil, let root else { NSSound.beep(); return }; Popup.current?.close(); Tooltip.hide(); fontWindow?.close(); FontList.look(self)
    let c = canvas.convert(canvas.bounds, to: root), v = MissingFonts(self); fontWindow = v
    v.frame.origin = NSPoint(x: max((c.midX - v.frame.width / 2).rounded(), 0), y: max((c.midY - v.frame.height / 2).rounded(), 0)); v.autoresizingMask = [.minXMargin, .maxXMargin, .minYMargin, .maxYMargin]; root.addSubview(v); v.begin() }
}
