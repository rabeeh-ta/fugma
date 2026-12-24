import AppKit
import FigCodec

/// Finds text, a colour or a font on the page or in the whole file, and puts something else there. Lies over the canvas, so the design stays in view.
final class ReplacePanel: NSView {
  static let wide: CGFloat = 340
  private unowned let editor: Editor
  let kind = Segmented([.init("Text"), .init("Colour"), .init("Font")], index: 0, help: "What to replace"), scope = Segmented([.init("This Page"), .init("Whole File")], index: 0, help: "Where to look")
  let find = Field("", numeric: false, help: "Find"), with = Field("", numeric: false, help: "Replace with"), exact = Toggle("Match case"), words = Toggle("Whole words only"), linked = Toggle("Include ones that follow a style")
  let from = ColorField(), to = ColorField(), old = Dropdown(help: "Font to replace"), new = Dropdown(help: "New font")
  let note = label("", 11), box = QuickScroll(); private(set) var one: Button!, all: Button!
  private var rows: [NSView] = [], captions: [NSTextField] = [], top: CGFloat = 0
  private(set) var places: [Place] = [], away = 0, busy = false, seen = -1, page = -1, first = -1
  private enum Line { case head(String, String), place(Int) }; private var lines: [Line] = []
  private var families: [(name: String, count: Int)] = [], names: [String] = []
  private weak var engine: Engine?, session: Session?, source: FileSearch?; private var watch: Timer?
  // Read by the searching thread.
  private let lock = NSLock(); private var ticket = 0
  /// For the checks: when the first and the last results were in, in milliseconds.
  private(set) var times = (first: 0.0, last: 0.0), started = Date()
  override var isFlipped: Bool { true }
  override var acceptsFirstResponder: Bool { true }

  init(_ e: Editor, height: CGFloat) {
    editor = e; super.init(frame: NSRect(x: 0, y: 0, width: Self.wide, height: height)); setAccessibilityElement(true); setAccessibilityRole(.group); setAccessibilityLabel("Find and Replace")
    shadow = NSShadow(); wantsLayer = true; layer?.shadowOpacity = 0.18; layer?.shadowRadius = 14; layer?.shadowOffset = CGSize(width: 0, height: -4)
    let t = label("Find and Replace", 12, UI.ink, .semibold); t.frame = NSRect(x: 12, y: 11, width: 200, height: 16); addSubview(t)
    let x = Button("", icon: "xmark", .ghost, size: .compact, help: "Close (Esc)") { [weak self] in self?.close() }; x.frame = NSRect(x: Self.wide - 32, y: 8, width: 22, height: 22); addSubview(x)
    kind.frame = NSRect(x: 12, y: 44, width: Self.wide - 24, height: 28); addSubview(kind); kind.pick = { [weak self] _ in self?.arrange(); self?.search() }
    for _ in 0..<2 { let l = label("", 11); captions.append(l); addSubview(l) }
    find.placeholder = "Text to find"; with.placeholder = "New text"; find.typed = { [weak self] _ in self?.search() }; with.typed = { [weak self] _ in self?.count() }; find.commit = { [weak self] _ in self?.search() }
    exact.changed = { [weak self] _ in self?.search() }; words.changed = exact.changed; linked.changed = exact.changed; scope.pick = { [weak self] _ in self?.search() }
    for c in [from, to] { c.alpha.isHidden = true; c.set(nil, enabled: true); c.pick = { [weak self] _ in self?.search() } }
    from.hex.typed = { [weak self] s in if let c = ColorField.parse(s), s.count == 6 { self?.from.swatch.color = c; self?.search() } }; to.hex.typed = { [weak self] s in if let c = ColorField.parse(s), s.count == 6 { self?.to.swatch.color = c; self?.count() } }
    old.pick = { [weak self] _ in self?.search() }; new.pick = { [weak self] _ in self?.count() }; names = Fonts.families; new.items = names; new.index = names.firstIndex(of: "Inter") ?? 0
    for v in [find, with, exact, words, linked, from, to, old, new, scope, note, box] as [NSView] { addSubview(v) }
    one = Button("Replace", .secondary, help: "Replace the chosen place, then go to the next") { [weak self] in self?.replaceOne() }; all = Button("Replace All", .primary, help: "Replace every place in the list, as one step") { [weak self] in self?.replaceAll() }; addSubview(one); addSubview(all)
    let l = box.list; l.sticky = true; l.rowHeight = 40; l.name = "Places"; l.below = { _ in true }; l.make = { [weak self] in self?.row($0) ?? QuickRow() }; l.act = { [weak self] in self?.go($0) }
    if let c = e.canvas.selected?.p.fills?.first(where: { $0.type == 0 && $0.visible })?.color { from.set(UI.c(c[0] * 255, c[1] * 255, c[2] * 255), enabled: true) }
    if e.canvas.selected?.p.type == "TEXT" { wanted = e.canvas.selected?.p.font?.first }
    arrange(); count()
    // The design can change under the list: by hand, by undo, by an agent, or by going to another page or tab.
    let w = Timer(timeInterval: 0.25, repeats: true) { [weak self] _ in self?.look() }; RunLoop.main.add(w, forMode: .common); watch = w }
  required init?(coder: NSCoder) { nil }
  deinit { watch?.invalidate() }
  private var wanted: String?
  override func draw(_ r: NSRect) {
    let p = NSBezierPath(roundedRect: bounds.insetBy(dx: 0.5, dy: 0.5), xRadius: 10, yRadius: 10); UI.popover.setFill(); p.fill(); UI.popoverEdge.setStroke(); p.stroke()
    UI.line.setFill(); NSRect(x: 1, y: 37, width: bounds.width - 2, height: 1).fill(); NSRect(x: 1, y: top, width: bounds.width - 2, height: 1).fill(); NSRect(x: 1, y: bounds.height - 49, width: bounds.width - 2, height: 1).fill() }
  // Nothing under the panel may be pressed through it.
  override func mouseDown(with e: NSEvent) { window?.makeFirstResponder(self) }; override func mouseUp(with e: NSEvent) {}; override func mouseMoved(with e: NSEvent) {}; override func scrollWheel(with e: NSEvent) {}; override func rightMouseDown(with e: NSEvent) {}
  override func resetCursorRects() { addCursorRect(bounds, cursor: .arrow) }
  override func keyDown(with e: NSEvent) { switch e.keyCode { case 53: close(); case 125: box.list.step(1); case 126: box.list.step(-1); case 36, 76: box.list.choose(); default: super.keyDown(with: e) } }
  override func cancelOperation(_ s: Any?) { close() }

  private func arrange() {
    let k = kind.index ?? 0, a = Self.wide - 24; var y: CGFloat = 82
    for (v, on) in [(find as NSView, k == 0), (with, k == 0), (exact, k == 0), (words, k == 0), (from, k == 1), (to, k == 1), (old, k == 2), (new, k == 2), (linked, k != 0)] { v.isHidden = !on }
    let pair: [NSView] = k == 0 ? [find, with] : k == 1 ? [from, to] : [old, new]
    for (i, v) in pair.enumerated() { captions[i].stringValue = i == 0 ? "Find" : "Replace"; captions[i].frame = NSRect(x: 12, y: y + 7, width: 56, height: 15); v.frame = NSRect(x: 72, y: y, width: a - 60, height: 28); y += 34 }
    y += 2; for v in k == 0 ? [exact, words] : [linked] { v.frame = NSRect(x: 12, y: y, width: a, height: 26); y += 28 }
    y += 6; scope.frame = NSRect(x: 12, y: y, width: a, height: 28); y += 36; note.frame = NSRect(x: 12, y: y, width: a, height: 15); y += 23; top = y
    box.frame = NSRect(x: 1, y: y + 1, width: Self.wide - 2, height: max(40, bounds.height - 50 - y - 1)); let f = bounds.height - 38; all.frame = NSRect(x: Self.wide - 12 - 96, y: f, width: 96, height: 28); one.frame = NSRect(x: Self.wide - 12 - 96 - 84, y: f, width: 78, height: 28)
    needsDisplay = true
  }

  // MARK: Looking
  /// What is asked for, or nil when something is still missing.
  func swap(_ needsBoth: Bool = false) -> Swap? {
    func rgb(_ c: NSColor?) -> [CGFloat]? { c?.usingColorSpace(.sRGB).map { [$0.redComponent, $0.greenComponent, $0.blueComponent] } }
    switch kind.index ?? 0 {
    case 0: return find.value.isEmpty ? nil : .text(find.value, with: with.value, matchCase: exact.isOn == true, wholeWord: words.isOn == true)
    case 1: guard let a = rgb(from.swatch.color) else { return nil }; let b = rgb(to.swatch.color); return needsBoth && b == nil ? nil : .color(a, with: b ?? a, linked: linked.isOn == true)
    default: guard families.indices.contains(old.index), names.indices.contains(new.index) else { return nil }; return .font(families[old.index].name, with: names[new.index], linked: linked.isOn == true) } }
  private var same: Bool { switch swap(true) { case .text(let a, let b, _, _): return a == b; case .color(let a, let b, _): return a == b; case .font(let a, let b, _): return a == b; case nil: return true } }
  private func isLive(_ t: Int) -> Bool { lock.lock(); defer { lock.unlock() }; return ticket == t }
  private func turn() -> Int { lock.lock(); defer { lock.unlock() }; ticket += 1; return ticket }
  private func look() {
    if editor.replacement != nil { return }
    guard window != nil else { return }; if browser.session !== session || editor.engine !== engine || editor.engine == nil { close(); return }
    if browser.showing != nil || browser.player != nil { close(); return }
    if !busy, seen != editor.revision || (scope.index == 0 && page != editor.pageIndex) { search(keep: true) } }
  private var browser: Browser { editor.browser }
  func begin() { engine = editor.engine; session = browser.session; focus(find); search()
    keys = NSEvent.addLocalMonitorForEvents(matching: .keyDown) { [weak self] e in
      guard let self, e.window === self.window, Popup.current == nil, let v = self.window?.firstResponder as? NSView, v.isDescendant(of: self) else { return e }
      if e.keyCode == 53 { if let w = self.editor.replacement { w.stop() } else { self.close() }; return nil }
      // Return in the text to find goes from place to place, like in a text editor.
      if [36, 76].contains(e.keyCode), v is NSText, v.isDescendant(of: self.find) { self.box.list.step(e.modifierFlags.contains(.shift) ? -1 : 1); if let h = self.box.list.hot { self.go(h) }; return nil }
      return e } }
  private var keys: Any?
  private func focus(_ f: Field) { if let t = f.subviews.compactMap({ $0 as? NSTextField }).first(where: \.isEditable) { window?.makeFirstResponder(t); t.currentEditor()?.selectAll(nil) } }
  /// Starts over with what is asked for now. `keep` leaves the list alone until the first results are in.
  func search(keep: Bool = false) {
    guard let g = editor.engine, let s = browser.session else { return }; let t = turn(); seen = editor.revision; page = editor.pageIndex; first = page; started = Date(); times = (0, 0)
    let only = scope.index == 0 ? page : nil, fonts = kind.index == 2, (f, prepare) = browser.fileSearch(s, g); source = f; busy = true
    if !keep { places = []; away = 0; list() }; if fonts, families.isEmpty { note.stringValue = "Reading the file…" }
    let ask = fonts ? nil : swap()
    s.queue.async { [weak self] in
      prepare(); guard let self, self.isLive(t) else { return }
      let finder = g.sync { SwapFinder(g.scene, f) }; var what = ask
      if fonts { let l = finder.families(only: only); guard let w = DispatchQueue.main.sync(execute: { () -> Swap?? in self.isLive(t) ? .some(self.took(l)) : nil }) else { return }; what = w }
      guard let what else { DispatchQueue.main.async { if self.isLive(t) { self.finish([], 0) } }; return }
      // Sorted here, the page in view first, so that the window only has to show them.
      var got: [Place] = [], sent = Date.distantPast, gap = 0.12; let first = self.first
      func sorted() -> [Place] { var by: [Int: [Place]] = [:]; for p in got { by[p.page, default: []].append(p) }; return by.keys.sorted { ($0 == first ? 0 : 1, $0) < ($1 == first ? 0 : 1, $1) }.flatMap { by[$0]! } }
      finder.find(what, only: only, in: g, live: { [weak self] in self?.isLive(t) ?? false }) { l in got += l
        // The first ones at once, then now and then.
        if Date().timeIntervalSince(sent) > gap { gap = min(gap * 1.5, 1.5); let now = sorted(); sent = Date(); DispatchQueue.main.async { if self.isLive(t) { if self.times.first == 0 { self.times.first = Date().timeIntervalSince(self.started) * 1000 }; self.places = now; self.list() } } } }
      let end = sorted(), lost = finder.away; DispatchQueue.main.async { if self.isLive(t) { self.finish(end, lost) } } }
  }
  private func took(_ l: [(name: String, count: Int)]) -> Swap? {
    let was = wanted ?? (families.indices.contains(old.index) ? families[old.index].name : nil); wanted = nil; families = l; old.items = l.map { "\($0.name)  (\($0.count.formatted()))" }; old.index = was.flatMap { n in l.firstIndex { $0.name == n } } ?? 0; return swap() }
  private func finish(_ l: [Place], _ lost: Int) { places = l; away = lost; busy = false; times.last = Date().timeIntervalSince(started) * 1000; if times.first == 0 { times.first = times.last }; list() }

  // MARK: The list
  private var open: [Place] { places.filter { $0.reason == nil && !$0.linked && !$0.quiet } }
  private func list() {
    let hot = box.list.hot.flatMap { lines.indices.contains($0) ? lines[$0] : nil }, chosen = hot.flatMap { l -> Int? in if case .place(let i) = l, places.indices.contains(i) { return places[i].id }; return nil }
    lines = []; var kinds: [QuickRow.Kind] = [], now = -1; let pages = editor.pages.items, order = places.indices.filter { !places[$0].quiet }; var many: [Int: Int] = [:]; for i in order { many[places[i].page, default: 0] += 1 }
    for i in order.prefix(20_000) { if places[i].page != now { now = places[i].page; lines.append(.head(pages.indices.contains(now) ? pages[now] : "", (many[now] ?? 0).formatted())); kinds.append(.header) }; lines.append(.place(i)); kinds.append(.item) }
    box.list.empty = busy ? "Looking…" : swap() == nil ? ["Type the text to find.", "Choose the colour to find.", "No text here."][kind.index ?? 0] : scope.index == 0 ? "Nothing on this page." : "Nothing found."
    box.list.set(kinds); let at = chosen.flatMap { c in lines.firstIndex { if case .place(let i) = $0 { return places[i].id == c }; return false } }
    if let at { box.list.hot = at } else if !kinds.isEmpty { box.list.hot = 1; box.top() }; count() }
  func count() {
    let l = places.filter { !$0.quiet }, no = l.filter { $0.reason != nil && !$0.linked }.count, tied = l.filter(\.linked).count, n = l.count - no - tied
    var s = busy && l.isEmpty ? "Looking…" : l.isEmpty ? "" : "\(n.formatted()) \(n == 1 ? "place" : "places")" + (busy ? " so far" : "")
    if no > 0 { s += ", \(no.formatted()) can't change" }; if tied > 0 { s += ", \(tied.formatted()) follow a style" }; if away > 0, !busy { s += (s.isEmpty ? "" : ", ") + "\(away.formatted()) in other files' components" }
    note.stringValue = s; note.toolTip = away > 0 ? "Components from another file, or deleted ones, can't be changed here" : nil; all.isEnabled = n > 0 && !busy && !same; one.isEnabled = n > 0 && !same }
  private func row(_ i: Int) -> QuickRow {
    guard lines.indices.contains(i) else { return QuickRow() }
    switch lines[i] {
    case .head(let a, let b): return QuickRow(title: a, detail: b)
    case .place(let k): guard places.indices.contains(k) else { return QuickRow() }; let p = places[k]; var t = p.text.split(whereSeparator: \.isNewline).joined(separator: " "); if t.isEmpty { t = p.name }
      let q = kind.index == 0 ? find.value : ""
      if !q.isEmpty, let r = t.range(of: q, options: exact.isOn == true ? .literal : [.literal, .caseInsensitive]), t.distance(from: t.startIndex, to: r.lowerBound) > 26 { t = "…" + t[t.index(r.lowerBound, offsetBy: -16)...] }
      let home = source?.screen(of: p.host) ?? "", why = p.linked ? "Follows a style" : p.reason, more = p.hits > 1 ? "\(p.hits) times" : ""
      return QuickRow(title: t, detail: [why ?? "", home, p.inCopy ? "In a component copy" : "", more].filter { !$0.isEmpty }.prefix(3).joined(separator: " · "), icon: why != nil ? "lock" : p.isText ? "character" : SearchPanel.icon(source?.type(p.host) ?? ""), dim: why != nil, words: q.isEmpty ? [] : [q]) } }
  private func place(_ i: Int?) -> Int? { guard let i, lines.indices.contains(i), case .place(let k) = lines[i], places.indices.contains(k) else { return nil }; return k }
  /// Shows a place in the design. The panel stays.
  func go(_ i: Int) { box.list.hot = i; guard let k = place(i) else { return }; browser.go(along: places[k].trail, page: places[k].page) }

  // MARK: Replacing
  func replaceOne() {
    var at = box.list.hot ?? 0; while at < lines.count, place(at).map({ !(places[$0].reason == nil && !places[$0].linked) }) ?? true { at += 1 }
    guard let k = place(at) else { NSSound.beep(); return }; let p = places[k]
    if run([p] + places.filter(\.quiet), "Replace") { places.remove(at: k); seen = editor.revision; list(); box.list.hot = lines.indices.contains(at) ? (place(at) != nil ? at : min(at + 1, lines.count - 1)) : nil; if let h = box.list.hot { box.list.show(h) } } }
  func replaceAll() { if !busy, !open.isEmpty { if !beside(places, "Replace All") { run(places, "Replace All") } } }
  /// Many places are changed while the design can still be looked at. False when it is quick enough to wait for, or can't be done that way.
  private func beside(_ l: [Place], _ name: String) -> Bool {
    guard !same, seen == editor.revision, let what = swap(true), let g = editor.engine, !g.scene.stylesPending, !Driver.hidden || Replacing.always else { return false }
    if case .color = what { return false }; let total = l.filter { $0.reason == nil && !$0.linked }.count; guard total > 400 else { return false }
    editor.endTrial(); _ = turn(); let start = Date()
    Replacing.start(editor, SwapWork(g, l, what), total) { [weak self, editor] end in
      if let self { self.took = Date().timeIntervalSince(start) * 1000 }
      switch end {
      case .done(let step, let r): self?.last = r
        if !step.isEmpty { editor.remember(step, name); editor.agents.edits.forget(); if let i = editor.canvas.page?.index, !g.sync({ g.scene.reach(step).pages.contains(i) }) { editor.pagesChanged() } else { editor.land(step) } }
        Self.report(r, l.count, editor)
      case .stopped: editor.reread(); Self.tell("Stopped. Nothing was changed.", editor)
      case .failed(let e): editor.reread(); Self.tell((e as? Refusal)?.message ?? "This couldn't be replaced. Nothing was changed.", editor) }
      if let self { self.seen = editor.revision; self.search() } }
    return true }
  private static func tell(_ s: String, _ e: Editor) { if let v = e.root { Toast.show(s, .info, in: v) } }
  private static func report(_ r: SwapResult, _ asked: Int, _ e: Editor) {
    guard let root = e.root else { return }; let done = "\(r.layers.formatted()) \(r.layers == 1 ? "layer" : "layers")"
    if r.refused.isEmpty || r.layers == 0 && asked == 1 { Toast.show(r.layers == 0 ? r.refused.first?.reason ?? "Nothing changed" : "Changed \(done)", r.layers == 0 ? .info : .done, in: root) }
    else { let by = Dictionary(grouping: r.refused, by: { $0.reason ?? "" }).sorted { $0.value.count > $1.value.count }; Toast.show("Changed \(done). \(r.refused.count.formatted()) stayed: " + (by.first.map { $0.key.prefix(1).lowercased() + $0.key.dropFirst() } ?? "") + (by.count > 1 ? ", and other reasons" : ""), .info, in: root) } }
  /// One change and one step to undo. Long ones show how far they are and can be stopped with Esc, which leaves everything as it was.
  @discardableResult private func run(_ l: [Place], _ name: String) -> Bool {
    guard !same, let what = swap(true), let g = editor.engine, let root = editor.root, seen == editor.revision else { search(); return false }
    editor.endTrial(); _ = turn(); let start = Date(), total = l.filter { $0.reason == nil && !$0.linked }.count, wait = Waiting(total); var next = start.addingTimeInterval(0.35)
    defer { wait.removeFromSuperview() }
    do {
      let (step, r) = try g.sync { try g.scene.swap(l, what) { n in guard Date() > next else { return true }; next = Date().addingTimeInterval(0.06); return wait.show(n, over: root) } }
      took = Date().timeIntervalSince(start) * 1000; last = r
      if !step.isEmpty { editor.remember(step, name); editor.agents.edits.forget(); editor.land(step) }; seen = editor.revision
      Self.report(r, l.count, editor)
      if name == "Replace All" { search() }; return r.layers > 0
    } catch is CancellationError { Toast.show("Stopped. Nothing was changed.", .info, in: root) } catch { Toast.show((error as? Refusal)?.message ?? "This couldn't be replaced. Nothing was changed.", .info, in: root) }
    search(); return false }
  private(set) var took = 0.0, last: SwapResult?

  func close() {
    _ = turn(); watch?.invalidate(); watch = nil; if let k = keys { NSEvent.removeMonitor(k) }; keys = nil; let had = (window?.firstResponder as? NSView)?.isDescendant(of: self) == true || window?.firstResponder is NSText, w = window
    if editor.replacing === self { editor.replacing = nil }; removeFromSuperview(); if had { w?.makeFirstResponder(editor.canvas) } }
}

/// Says how far a long change is. While it shows, only Esc is listened to.
final class Waiting: NSView {
  private let total: Int, text = label("", 12, UI.ink, .medium); private var part = 0.0
  override var isFlipped: Bool { true }
  init(_ n: Int) { total = max(n, 1); super.init(frame: NSRect(x: 0, y: 0, width: 300, height: 78)); text.frame = NSRect(x: 16, y: 14, width: 268, height: 16); addSubview(text); let s = label("Esc to stop", 11); s.frame = NSRect(x: 16, y: 50, width: 268, height: 15); addSubview(s) }
  required init?(coder: NSCoder) { nil }
  override func draw(_ r: NSRect) {
    let p = NSBezierPath(roundedRect: bounds.insetBy(dx: 0.5, dy: 0.5), xRadius: 10, yRadius: 10); UI.popover.setFill(); p.fill(); UI.popoverEdge.setStroke(); p.stroke()
    let q = NSRect(x: 16, y: 38, width: bounds.width - 32, height: 4); UI.raised.setFill(); NSBezierPath(roundedRect: q, xRadius: 2, yRadius: 2).fill(); UI.accent.setFill(); NSBezierPath(roundedRect: NSRect(x: q.minX, y: q.minY, width: max(4, q.width * part), height: 4), xRadius: 2, yRadius: 2).fill() }
  /// False once Esc was pressed. Runs its own small loop: nothing else may touch the design until the change is whole.
  func show(_ n: Int, over v: NSView) -> Bool {
    say(n, over: v); displayIfNeeded(); CATransaction.flush()
    while let e = NSApp.nextEvent(matching: .any, until: .distantPast, inMode: Self.mode, dequeue: true) { if e.type == .keyDown, e.keyCode == 53 { return false } }
    return true }
  func say(_ n: Int, over v: NSView) {
    if superview == nil { frame.origin = NSPoint(x: (v.bounds.width - frame.width) / 2, y: (v.bounds.height - frame.height) / 2); v.addSubview(self) }
    let k = min(n, total); text.stringValue = k == total ? "Arranging copies" : "Replacing \(k.formatted()) of \(total.formatted())"; part = Double(k) / Double(total); needsDisplay = true }
  private static let mode = RunLoop.Mode("tern.replacing")
}

extension Editor {
  private static var panel: UInt8 = 0
  var replacing: ReplacePanel? { get { objc_getAssociatedObject(self, &Self.panel) as? ReplacePanel } set { objc_setAssociatedObject(self, &Self.panel, newValue, .OBJC_ASSOCIATION_RETAIN) } }
  @objc func replaceAll() {
    guard ready, engine != nil, browser.showing == nil, browser.player == nil, let root else { NSSound.beep(); return }; Popup.current?.close(); endTrial(); replacing?.close()
    let c = canvas.convert(canvas.bounds, to: root), h = min(560, c.height - 24), v = ReplacePanel(self, height: h); replacing = v
    v.frame.origin = NSPoint(x: c.maxX - ReplacePanel.wide - 12, y: root.isFlipped ? c.minY + 12 : c.maxY - 12 - h); v.autoresizingMask = root.isFlipped ? [.minXMargin, .maxYMargin] : [.minXMargin, .minYMargin]
    root.addSubview(v); v.begin() }
}
extension Editor {
  /// Shows a part of the page, in what the open panel leaves free of the canvas.
  func fitBeside(_ r: CGRect) {
    let c = canvas, all = c.bounds.width, free = all - ReplacePanel.wide - 12; guard replacing != nil, free > 260, !r.isNull, r.width > 0, r.height > 0 else { return c.fit(r) }
    let z = min(max(min((free - 80) / r.width, (c.bounds.height - 80) / r.height), 0.003), 4)
    c.fit(CGRect(x: r.midX - free / 2 / z + 40 / z, y: r.midY - 0.5 / z, width: (all - 80) / z, height: 1 / z)) }
}
extension Browser {
  /// Shows a layer by its way down from the page, also one inside a component copy.
  func go(along way: [Int], page p: Int) {
    guard let s = session, let g = editor.engine, let top = way.first else { return }; s.goal = way; s.goalFits = true
    if p == editor.pageIndex { if editor.found != nil { editor.found = nil; editor.search.value = ""; editor.layers.reloadData(); editor.showCount() }; built(s, top); return }
    var view: LastView?; let c = editor.canvas.bounds
    if let r = try? g.sync({ try g.scene.frame(top) }), !r.isNull, r.width > 0, r.height > 0 { let z = min(max(min((c.width - 80) / r.width, (c.height - 80) / r.height), 0.003), 1); view = LastView(page: p, x: r.midX - c.width / 2 / z, y: r.midY - c.height / 2 / z, zoom: z) }
    editor.pages.index = p; editor.changePage(p, view) }
}
