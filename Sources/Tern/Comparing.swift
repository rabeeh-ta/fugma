import AppKit
import UniformTypeIdentifiers
import FigCodec

/// The open design beside another version of it: a list of what differs in place of the layer list, outlines on the canvas, and the other version
/// drawn over the design when asked for. Neither file is changed, and closing it leaves nothing behind.
final class Comparison: NSObject {
  /// One at a time, for the tab it was started in.
  private(set) static var current: Comparison?
  let editor: Editor, url: URL, panel = ComparePanel(), over: OldVersion
  private weak var session: Session?; private let engine: Engine
  private var other: Engine?, was: () -> Void = {}
  private(set) var versions: Versions?, list: [Differing] = [], picked: Differing?, ready = false
  /// Set while the other version covers the design.
  private(set) var showsOld = false
  /// A page the open design no longer has.
  private var lostPage: Int?
  private let queue = DispatchQueue(label: "tern.compare", qos: .userInitiated)
  // Read by the comparing thread.
  private let lock = NSLock(); private var ticket = 0
  /// Milliseconds until the other file was read, until the first differences were listed, and until all were. For tests.
  private(set) var times: [Double] = []; private var started = Date()

  @discardableResult static func start(_ e: Editor, _ u: URL) -> Comparison? {
    guard e.ready, let s = e.browser.session, let g = e.engine, let root = e.root, e.browser.showing == nil, e.browser.player == nil else { NSSound.beep(); return nil }
    current?.close(); e.endTrial(); e.browser.wide()
    let c = Comparison(e, u, s, g); current = c; c.attach(root); c.read(); return c
  }
  private init(_ e: Editor, _ u: URL, _ s: Session, _ g: Engine) { editor = e; url = u; session = s; engine = g; over = OldVersion(e.canvas); super.init() }

  private func attach(_ root: NSView) {
    let c = editor.canvas; panel.translatesAutoresizingMaskIntoConstraints = false; root.addSubview(panel)
    // It goes where the pages and layers are, and away with them when panels are hidden.
    NSLayoutConstraint.activate([panel.topAnchor.constraint(equalTo: c.topAnchor), panel.bottomAnchor.constraint(equalTo: c.bottomAnchor), panel.widthAnchor.constraint(equalTo: editor.leftSide.widthAnchor), panel.trailingAnchor.constraint(equalTo: c.leadingAnchor, constant: -1)])
    editor.leftSide.isHidden = true
    panel.name = url.deletingPathExtension().lastPathComponent; panel.path = url.path
    panel.close = { [weak self] in self?.close() }; panel.look = { [weak self] in self?.look(old: $0) }; panel.act = { [weak self] in self?.go($0) }
    panel.detail.again = { [weak self] in self?.editor.handover.retell(); self?.tell() }
    over.name = panel.name; was = c.onOverlay; c.onOverlay = { [weak self] in self?.was(); self?.follow() }; root.layoutSubtreeIfNeeded()
  }
  func close() {
    guard Comparison.current === self else { return }; Comparison.current = nil; next()
    editor.canvas.onOverlay = was; over.finish(); panel.removeFromSuperview(); editor.leftSide.isHidden = false; was()     // rulers and grids come back
    if editor.window.firstResponder === editor.window { editor.window.makeFirstResponder(editor.canvas) }
    let o = other; other = nil; versions = nil; list = []; o?.stop(); bench.stop()
    queue.async { withExtendedLifetime(o) {}; DispatchQueue.global(qos: .utility).asyncAfter(deadline: .now() + 0.5) { malloc_zone_pressure_relief(nil, 0) } }
  }
  /// Something was edited, or another tab came up.
  func edited() {
    guard editor.browser.session === session else { return close() }
    NSObject.cancelPreviousPerformRequests(withTarget: self, selector: #selector(again), object: nil); perform(#selector(again), with: nil, afterDelay: 0.5)
  }
  @objc private func again() { if Comparison.current === self, other != nil { compare() } }

  @discardableResult private func next() -> Int { lock.lock(); defer { lock.unlock() }; ticket += 1; return ticket }
  private func isLive(_ t: Int) -> Bool { lock.lock(); defer { lock.unlock() }; return ticket == t }

  private func read() {
    let u = url, t = next(); started = Date()
    queue.async { [weak self] in
      let r = Result { try Engine(u) }
      DispatchQueue.main.async {
        guard let self, self.isLive(t) else { if case .success(let e) = r { e.stop() }; return }
        self.note()
        switch r {
        case .failure(let e): let p = Problem.about(u, e); self.close(); if let v = self.editor.root { Toast.show(p.title, .problem, in: v) }
        case .success(let o): self.other = o; self.over.canvas.engine = o; self.compare() }
      } }
  }
  private func note() { times.append(Date().timeIntervalSince(started) * 1000) }
  private func compare() {
    guard let o = other else { return }; let t = next(), g = engine, first = editor.pageIndex, fresh = !ready
    queue.async { [weak self] in
      let v = g.sync { Versions(new: g.scene, old: o.scene) }; var all: [Differing] = []
      _ = v.find(first: first, live: { self?.isLive(t) ?? false }) { part, done in
        all += part; guard fresh || done else { return }; let now = all
        DispatchQueue.main.async { guard let self, self.isLive(t) else { return }; self.show(now, v, done) } }
    }
  }
  private func show(_ l: [Differing], _ v: Versions, _ done: Bool) {
    versions = v; list = l; ready = done; if times.count < 3 { note() }
    if let p = picked { picked = l.first { $0.new == p.new && $0.old == p.old } }
    panel.show(l, v, picked: picked, done: done); marked = nil; follow(); if done { tell() }
  }

  // MARK: On the canvas
  private var marked: Node?, markedOld: Int?
  /// The page the other version shows: the one that is open here, or one that is only there.
  private var oldPage: Int? { lostPage ?? versions?.oldPage(for: editor.pageIndex) }
  /// Called whenever the canvas moves, or shows something else.
  private func follow() {
    guard let v = versions, !over.busy else { return }; let c = editor.canvas
    if c.page !== marked {
      if marked != nil, c.page != nil { lostPage = nil }
      marked = c.page; over.clear(); mark(v) }
    if showsOld, c.page != nil, !loadOld() { look(old: false) }
    over.isHidden = editor.browser.showing != nil; over.follow()
  }
  private func mark(_ v: Versions) {
    let p = editor.pageIndex, q = oldPage, l = lostPage == nil ? list.filter { $0.page == p || $0.oldPage == q && q != nil } : list.filter { $0.oldPage == q }, page = marked, lost = lostPage
    queue.async { [weak self] in
      var new: [OldVersion.Mark] = [], old: [OldVersion.Mark] = []
      for d in l {
        if d.kind != .removed, d.page == p, lost == nil, let f = v.frame(d, old: false), f.shown { new.append(.init(rect: f.rect, kind: d.kind)) }
        if d.kind != .added, d.oldPage == q, let f = v.frame(d, old: true), f.shown { old.append(.init(rect: f.rect, kind: d.kind)); if d.kind == .removed { new.append(old.last!) } }
      }
      DispatchQueue.main.async { guard let self, self.versions === v, self.marked === page, self.lostPage == lost else { return }; self.over.new = new; self.over.old = old; self.outline() }
    }
  }
  private func outline() {
    guard let v = versions, let d = picked else { over.picked = nil; return }
    let here = d.page == editor.pageIndex && lostPage == nil
    if showsOld { over.picked = d.oldPage == oldPage && d.oldPage >= 0 ? v.frame(d, old: true).map { .init(rect: $0.rect, kind: d.kind) } : nil }
    else { over.picked = here && d.kind != .removed ? v.frame(d, old: false).map { .init(rect: $0.rect, kind: d.kind) } : nil }
  }
  /// False when this page is not in the other version.
  private func loadOld() -> Bool {
    guard let o = other, let p = oldPage else { return false }; if over.page == p { return true }
    over.page = p; over.canvas.reset(); over.canvas.page = nil; over.waiting = true; o.dropBackground()
    o.run(urgent: true) { [weak self] in
      o.scene.trim(); o.painter.trim(); let n = try? o.scene.page(p); _ = n?.children
      DispatchQueue.main.async { guard let self, self.over.page == p, self.other === o else { return }; self.over.canvas.page = n; self.over.follow(); self.over.reveal() } }
    return true
  }
  /// Shows the design as it was, in the same place, or as it is now.
  func look(old on: Bool) {
    guard versions != nil else { panel.version.index = 0; return }
    let c = editor.canvas
    if on, oldPage == nil { panel.version.index = 0; if showsOld { showsOld = false; over.shows = false }; if let r = editor.root { Toast.show("This page is not in the old version.", .info, in: r) }; return }
    let changed = showsOld != on; showsOld = on; panel.version.index = on ? 1 : 0
    if on { c.selected = nil; c.onSelect(nil); _ = loadOld() } else if lostPage != nil { lostPage = nil; marked = nil }
    over.shows = on; follow(); outline()
    // The layer picked may have been somewhere else.
    if changed, let d = picked, d.kind == .changed, let f = versions?.frame(d, old: on), on ? d.oldPage == oldPage : d.page == editor.pageIndex { if !on { select(d.new) }; if !c.visiblePage.intersects(f.rect) { fit(f.rect, whole: d.screen < 0) } }
  }

  // MARK: What differs
  private let bench = Bench(); private var turned = 0
  /// The values and the code of the picked layer in both versions, under the list. Each file is asked by itself, and away from the main thread.
  private func tell() {
    turned += 1; let mine = turned; guard let d = picked, let v = versions, let o = other else { panel.tells = false; return }
    let g = engine, b = bench, l = Handover.language, u = Handover.unit(l), name = v.type(d) == "CANVAS" ? "Whole page" : v.title(d), type = v.type(d)
    b.add { [weak self] in
      guard !b.isBehind else { return }; let n = d.new >= 0 ? g.told(d.new) : nil, w = d.old >= 0 ? o.told(d.old) : nil
      var s = PairDetail.Subject(name: name, type: type, kind: d.kind, inside: d.inside, values: SpecRow.pairs(w?.rows ?? [], n?.rows ?? []), old: w?.specs?.code(l, in: u), new: n?.specs?.code(l, in: u))
      if n == nil, w == nil { s.note = "There are no values to show." } else if d.kind == .changed, s.values.isEmpty, s.old == s.new { s.note = "\(d.what.words). Its properties and code are the same."; s.old = nil; s.new = nil }
      DispatchQueue.main.async { guard let self, self.turned == mine, Comparison.current === self else { return }; self.panel.detail.show(s); self.panel.tells = true } } }

  // MARK: Going to a difference
  func go(_ d: Differing) {
    guard let v = versions else { return }; picked = d; panel.picked = d; let c = editor.canvas; tell()
    guard d.page >= 0 || d.oldPage >= 0 else { over.picked = nil; return }     // a style or a variable: nothing on the canvas to show
    let old = d.kind == .removed || showsOld && d.kind == .changed
    let page = old ? editor.pages.items.indices.first { v.oldPage(for: $0) == d.oldPage } : d.page
    let f = v.frame(d, old: old)?.rect
    guard let page else {     // the whole page is gone
      let b = f; if lostPage != d.oldPage { lostPage = d.oldPage; marked = c.page; over.clear(); mark(v) }
      look(old: true); if let b { fit(b, whole: d.screen < 0) } else { over.whenThere = { [weak self] n in self?.editor.canvas.fit(Painter.bounds(n)) } }; return }
    let lost = lostPage != nil; lostPage = nil; if lost { marked = nil }
    if page != editor.pageIndex {
      if !old, d.new >= 0 { aim(d.new) }
      editor.pages.index = page; editor.changePage(page, f.map { place($0, whole: d.screen < 0, page) })
    } else if let f { fit(f, whole: d.screen < 0) } else { editor.fitPage() }
    if old { look(old: true) } else { if showsOld { look(old: false) } else { follow(); outline() }; if page == editor.pageIndex { select(d.new) } }
  }
  private func path(_ i: Int) -> [Int]? { engine.sync { engine.scene.climb(i)?.chain.dropLast().reversed() } }
  /// The layer is selected once the page is there.
  private func aim(_ i: Int) { if let p = path(i), !p.isEmpty { session?.goal = p; session?.goalFits = false } }
  private func select(_ i: Int) {
    guard let p = path(i), !p.isEmpty, let page = editor.canvas.page else { return }
    if editor.complete, let n = engine.peek({ Session.find(p, in: page, $0) }) { editor.browser.pickLayer(n) } else { aim(i) } }
  /// Brings a place into view, with some of what is around it. The view stays where it is if the place can be seen well already.
  private func fit(_ f: CGRect, whole: Bool) {
    let c = editor.canvas, v = c.visiblePage, s = c.screen(f)
    if v.contains(f), max(s.width, s.height) > (whole ? 300 : 60) { return }; c.fit(around(f, whole)) }
  private func around(_ f: CGRect, _ whole: Bool) -> CGRect { whole && f.width > 1 && f.height > 1 ? f : f.insetBy(dx: -max(f.width * 0.6, 160), dy: -max(f.height * 0.6, 120)) }
  private func place(_ f: CGRect, whole: Bool, _ page: Int) -> LastView {
    let b = editor.canvas.bounds, r = around(f, whole), z = min(max(min((b.width - 80) / r.width, (b.height - 80) / r.height), 0.003), 4)
    return LastView(page: page, x: r.midX - b.width / 2 / z, y: r.midY - b.height / 2 / z, zoom: z) }
}

/// File > Compare with…
final class CompareMenu: NSObject, NSMenuItemValidation {
  private unowned let editor: Editor; private static var all: [CompareMenu] = []
  private init(_ e: Editor) { editor = e }
  /// Goes under the items that open and export files.
  static func add(to bar: NSMenu, _ e: Editor) {
    guard let m = bar.items.first(where: { $0.submenu?.title == "File" })?.submenu else { return }; let t = CompareMenu(e); all.append(t)
    let i = NSMenuItem(title: "Compare with…", action: #selector(choose), keyEquivalent: ""); i.target = t; m.insertItem(i, at: m.items.firstIndex { $0.isSeparatorItem } ?? m.numberOfItems) }
  func validateMenuItem(_ i: NSMenuItem) -> Bool { i.title = Comparison.current?.editor !== editor ? "Compare with…" : "Close Comparison"; return editor.ready && editor.engine != nil && editor.browser.player == nil && editor.browser.showing == nil }
  @objc private func choose() {
    if let c = Comparison.current, c.editor === editor { c.close(); return }
    let p = NSOpenPanel(); p.allowedContentTypes = [figType]; p.prompt = "Compare"; p.message = "Choose an older version of “\(editor.browser.session?.title ?? "")”."
    if p.ask() == .OK, let u = p.url { Comparison.start(editor, u) }
  }
}

extension Differing.Kind {
  var tint: NSColor { switch self { case .added: return UI.accent; case .removed: return UI.danger; case .changed: return UI.pair(UI.c(36, 98, 180), UI.c(130, 180, 250)) } }
  var word: String { switch self { case .added: return "added"; case .removed: return "removed"; case .changed: return "changed" } }
}

/// The list of differences, where the pages and layers usually are.
final class ComparePanel: NSView {
  private enum Line { case head(String, Int), item(Int) }
  var close: () -> Void = {}, look: (Bool) -> Void = { _ in }, act: (Differing) -> Void = { _ in }
  var name = "" { didSet { since.stringValue = "Compared with “\(name)”"; box.list.empty = "Reading the other version…" } }
  var path = "" { didSet { since.toolTip = path } }
  var picked: Differing? { didSet { box.list.needsDisplay = true } }
  let version = Segmented([.init("New", help: "The open design"), .init("Old", help: "The other version, in the same place")], index: 0, help: "Which version to see")
  let filter = Segmented([.init("All"), .init("Added"), .init("Changed"), .init("Removed")], index: 0, help: "What to list"), box = QuickScroll(), totals = label("", 12, UI.ink, .medium)
  /// What differs in the picked layer, in the lower half.
  let detail = PairDetail(); private let edge = NSView(); var tells = false { didSet { if tells != oldValue { detail.isHidden = !tells; edge.isHidden = !tells; needsLayout = true } } }
  private let title = label("Changes", 13, UI.ink, .semibold), since = label("", 11), note = label("", 11); private var shut: Button!
  private var all: [Differing] = [], versions: Versions?, lines: [Line] = [], done = false
  override var isFlipped: Bool { true }
  init() {
    super.init(frame: .zero); fill(UI.panel); shut = Button("", icon: "xmark", .ghost, size: .compact, help: "Close the comparison") { [weak self] in self?.close() }
    note.maximumNumberOfLines = 0; note.lineBreakMode = .byWordWrapping; note.isHidden = true
    for v in [title, since, version, totals, note, filter, box, shut] as [NSView] { addSubview(v) }
    for v in [detail, edge] { v.isHidden = true; addSubview(v) }; edge.fill(UI.line)
    version.pick = { [weak self] in self?.look($0 == 1) }; filter.pick = { [weak self] _ in self?.fill(); self?.box.top() }
    let l = box.list; l.name = "Changes"; l.rowHeight = 42; l.below = { _ in true }
    l.make = { [weak self] in self?.row($0) ?? QuickRow() }; l.help = { [weak self] in self?.help($0) }
    l.act = { [weak self] i in guard let self, self.lines.indices.contains(i), case .item(let k) = self.lines[i] else { return }; self.act(self.all[k]) }
    setAccessibilityElement(false)
  }
  required init?(coder: NSCoder) { nil }
  override func layout() {
    super.layout(); let w = bounds.width - 24; var y: CGFloat = 14
    title.frame = NSRect(x: 12, y: y, width: w - 30, height: 17); shut.frame = NSRect(x: bounds.width - 34, y: y - 3, width: 22, height: 22); y += 21
    since.frame = NSRect(x: 12, y: y, width: w, height: 15); y += 25
    version.frame = NSRect(x: 12, y: y, width: w, height: 28); y += 40
    totals.frame = NSRect(x: 12, y: y, width: w, height: 16); y += 24
    if !note.isHidden { let h = ceil(note.sizeThatFits(NSSize(width: w, height: 200)).height); note.frame = NSRect(x: 12, y: y - 2, width: w, height: h); y += h + 8 }
    filter.frame = NSRect(x: 12, y: y, width: w, height: 28); y += 34
    let low = tells ? ((bounds.height - y) * 0.55).rounded() : 0; box.frame = NSRect(x: 0, y: y, width: bounds.width, height: max(0, bounds.height - y - low))
    edge.frame = NSRect(x: 0, y: bounds.height - low, width: bounds.width, height: 1); detail.frame = NSRect(x: 0, y: bounds.height - low + 1, width: bounds.width, height: max(low - 1, 0))
  }
  // Presses beside the controls do not reach what lies under the panel.
  override func mouseDown(with e: NSEvent) {}

  func show(_ l: [Differing], _ v: Versions, picked p: Differing?, done d: Bool) {
    all = l; versions = v; done = d; picked = p; let n = { (k: Differing.Kind) in l.reduce(0) { $0 + ($1.kind == k ? 1 : 0) } }
    let counts = [Differing.Kind.added, .changed, .removed].map { ($0, n($0)) }
    totals.stringValue = !d ? "Comparing the other pages…" : l.isEmpty ? "No differences" : counts.filter { $0.1 > 0 }.map { "\($0.1.formatted()) \($0.0.word)" }.joined(separator: ", ")
    totals.toolTip = d ? totals.stringValue : nil
    note.stringValue = "These two files have very little in common. They may not be versions of the same design."; note.isHidden = !d || v.related; needsLayout = true; fill()
  }
  private func fill() {
    guard let v = versions else { return }; let only: Differing.Kind? = [nil, .added, .changed, .removed][filter.index ?? 0]
    lines = []; var kinds: [QuickRow.Kind] = [], last: [Int]?, at = 0, count = 0
    func end() { if case .head(let t, _)? = lines.isEmpty ? nil : lines[at] { lines[at] = .head(t, count) } }
    for (k, d) in all.enumerated() where only == nil || d.kind == only {
      let p = d.page >= 0 ? [0, d.page] : d.oldPage >= 0 ? [1, d.oldPage] : [2]
      if p != last { end(); last = p; at = lines.count; count = 0; kinds.append(.header)
        lines.append(.head(p[0] == 0 ? v.pageTitle(p[1]) : p[0] == 1 ? v.pageTitle(p[1], old: true) : "Styles, variables, library parts", 0)) }
      lines.append(.item(k)); kinds.append(.item); count += 1
    }
    end(); box.list.empty = !done ? "Nothing on this page so far" : all.isEmpty ? "Both versions are the same." : "Nothing was \(only?.word ?? "changed")."
    box.list.set(kinds)
  }
  private func isPage(_ d: Differing) -> Bool { versions?.type(d) == "CANVAS" }
  private func words(_ d: Differing) -> String {
    guard let v = versions else { return "" }; let where_ = v.screen(d).map { " · " + $0 } ?? "", more = d.inside > 0 ? " with \(d.inside.formatted()) inside" : ""
    return (d.kind == .added ? "Added" + more : d.kind == .removed ? "Removed" + more : d.what.words) + where_ }
  private func row(_ i: Int) -> QuickRow {
    guard let v = versions, lines.indices.contains(i) else { return QuickRow() }
    switch lines[i] {
    case .head(let t, let n): return QuickRow(title: t, detail: n.formatted())
    case .item(let k): let d = all[k]; return QuickRow(title: isPage(d) ? "Whole page" : v.title(d), detail: words(d), icon: d.kind == .added ? "plus" : d.kind == .removed ? "minus" : "pencil", checked: d.new == picked?.new && d.old == picked?.old) }
  }
  private func help(_ i: Int) -> String? {
    guard let v = versions, lines.indices.contains(i), case .item(let k) = lines[i] else { return nil }; let d = all[k]
    let named = d.what.contains(.name) ? v.oldTitle(d).map { "\nWas “\($0.prefix(80))”" } ?? "" : ""
    return v.title(d).prefix(120) + "\n" + words(d) + named + (d.page < 0 && d.oldPage < 0 ? "\nNot on a page, so it can’t be shown" : "") }
  /// What is listed, for tests: numbers and kinds, no names.
  var report: String { "\(totals.stringValue) | lines \(lines.count) | " + lines.prefix(8).map { l in switch l { case .head(_, let n): return "[\(n)]"; case .item(let k): let d = all[k]; return "\(d.kind.word) \(max(d.new, d.old)) \(d.what.words)\(d.inside > 0 ? " +\(d.inside)" : "")" } }.joined(separator: "; ") }
  func item(_ n: Int) -> Differing? { lines.compactMap { l in if case .item(let k) = l { return all[k] }; return nil }.dropFirst(n).first }
}

/// Lies over the canvas: outlines around what differs and, when asked for, the other version in the same place.
final class OldVersion: NSView {
  struct Mark { let rect: CGRect, kind: Differing.Kind }
  let canvas = Canvas(frame: .zero); private unowned let main: Canvas; private let marks = MarkView(), pill = Pill()
  var new: [Mark] = [], old: [Mark] = []
  var picked: Mark? { didSet { draw() } }
  var name = "" { didSet { pill.text = "Old version" } }
  /// The page of the other version that is loaded.
  var page: Int?, waiting = false, whenThere: ((Node) -> Void)?
  private(set) var busy = false
  var shows = false { didSet { if shows { reveal() } else { canvas.isHidden = true; pill.isHidden = true; whenThere = nil }; draw() } }
  override var isFlipped: Bool { true }
  init(_ c: Canvas) {
    main = c; super.init(frame: c.bounds); autoresizingMask = [.width, .height]; canvas.budget = 40
    for v in [canvas, marks] as [NSView] { v.frame = bounds; v.autoresizingMask = [.width, .height]; addSubview(v) }
    canvas.isHidden = true; pill.isHidden = true; addSubview(pill); c.addSubview(self)
  }
  required init?(coder: NSCoder) { nil }
  func finish() { canvas.reset(); canvas.page = nil; canvas.engine = nil; removeFromSuperview() }
  func clear() { new = []; old = []; picked = nil }
  /// Same place and size as the design underneath.
  func follow() {
    guard !busy else { return }; busy = true; defer { busy = false }
    if shows, canvas.origin != main.origin || canvas.zoom != main.zoom || canvas.blank { canvas.origin = main.origin; canvas.zoom = main.zoom; canvas.refresh() }
    draw()
  }
  /// The other version takes over once there is something of it to see.
  func reveal(_ tries: Int = 0) {
    guard shows, !isHidden else { return }
    if let n = canvas.page { waiting = false; if let f = whenThere { whenThere = nil; f(n) }; follow() }
    if waiting || canvas.page != nil && canvas.coverage.any < 0.999 && tries < 40 { DispatchQueue.main.asyncAfter(deadline: .now() + 0.01) { [weak self] in self?.reveal(tries + (self?.waiting == true ? 0 : 1)) }; return }
    canvas.isHidden = false; pill.isHidden = false; let s = pill.fitted; pill.frame = NSRect(x: 12, y: 12, width: s.width, height: s.height)
  }
  private func draw() {
    let v = main.visiblePage.insetBy(dx: -4 / main.zoom, dy: -4 / main.zoom); func seen(_ m: Mark) -> Bool { v.intersects(m.rect.insetBy(dx: -0.01, dy: -0.01)) }
    marks.show((shows ? old : new).lazy.filter(seen).prefix(3000).map { ($0.kind, self.main.screen($0.rect)) }, picked.flatMap { seen($0) ? ($0.kind, main.screen($0.rect)) : nil }, gone: !shows)
  }
  var count: (new: Int, old: Int) { (new.count, old.count) }
  // While the old version is in view, presses must not reach the layers under it: dragging moves the view.
  override func hitTest(_ p: NSPoint) -> NSView? { shows && !isHidden && bounds.contains(convert(p, from: superview)) ? self : nil }
  override func mouseDown(with e: NSEvent) { window?.makeFirstResponder(main) }
  override func mouseDragged(with e: NSEvent) { main.origin.x -= e.deltaX / main.zoom / UI.scale; main.origin.y -= e.deltaY / main.zoom / UI.scale; main.arrange() }
  override func menu(for e: NSEvent) -> NSMenu? { nil }
  override func rightMouseDown(with e: NSEvent) {}

  /// The outlines, one shape for each kind.
  private final class MarkView: NSView {
    private let lines: [Differing.Kind: CAShapeLayer] = [.added: CAShapeLayer(), .changed: CAShapeLayer(), .removed: CAShapeLayer()], strong = CAShapeLayer()
    override var isFlipped: Bool { true }
    override func hitTest(_ p: NSPoint) -> NSView? { nil }
    init() {
      super.init(frame: .zero); wantsLayer = true
      for (k, l) in lines { l.fillColor = nil; l.lineWidth = 1; themed { _ in l.strokeColor = k.tint.withAlphaComponent(0.7).cgColor }; layer!.addSublayer(l) }
      strong.fillColor = nil; strong.lineWidth = 2; layer!.addSublayer(strong) }
    required init?(coder: NSCoder) { nil }
    /// `gone`: removed layers are only a memory here, so their outline is dashed.
    func show(_ l: [(Differing.Kind, CGRect)], _ one: (Differing.Kind, CGRect)?, gone: Bool) {
      CATransaction.begin(); CATransaction.setDisableActions(true); defer { CATransaction.commit() }
      var paths = lines.mapValues { _ in CGMutablePath() }; for (k, r) in l { paths[k]!.addRect(r.insetBy(dx: -1, dy: -1)) }
      for (k, p) in paths { lines[k]!.path = p }; paths = [:]; lines[.removed]!.lineDashPattern = gone ? [4, 3] : nil
      strong.path = one.map { CGPath(rect: $0.1.insetBy(dx: -2, dy: -2), transform: nil) }; if let k = one?.0 { strong.strokeColor = effectiveAppearance.resolve(k.tint).cgColor }
    }
  }
  /// Says that this is not the open design.
  private final class Pill: NSView {
    var text = "" { didSet { needsDisplay = true } }
    private var words: NSAttributedString { NSAttributedString(string: text, attributes: [.font: UI.font(11, .semibold), .foregroundColor: UI.onBubble]) }
    var fitted: NSSize { NSSize(width: ceil(words.size().width) + 20, height: 24) }
    override var isFlipped: Bool { true }
    override func draw(_ r: NSRect) { UI.bubble.setFill(); NSBezierPath(roundedRect: bounds, xRadius: 6, yRadius: 6).fill(); let s = words.size(); words.draw(at: NSPoint(x: 10, y: (bounds.height - s.height) / 2)) }
  }
}

/// Test commands for comparing:
///   compare file            compares the open design with another file and waits for the whole list
///   changes                 what is listed and outlined, without names
///   gochange n [kind]       goes to the nth change of the list, or of one kind
///   changesof 0…3           lists all, added, changed or removed
///   seeold on|off           the old version or the new one
///   comparemenu             the menu item, and chooses it when it is the one that closes
///   endcompare
extension Driver {
  func comparing(_ w: [String], _ line: String) -> Double? {
    let c = Comparison.current
    switch w[0] {
    case "compare":
      guard let c = Comparison.start(editor, URL(fileURLWithPath: String(line.dropFirst(8)))) else { log += "   can't compare\n"; return 0.1 }; held = true
      func check(_ n: Int) { if c.ready || Comparison.current !== c || n > 1500 { log += "   compared: other file read, first and all differences after \(c.times.map { String(format: "%.0f", $0) }.joined(separator: ", ")) ms, memory \(Self.memory) MB\n"; held = false } else { DispatchQueue.main.asyncAfter(deadline: .now() + 0.02) { check(n + 1) } } }
      check(0); return 0.02
    case "changes": log += c.map { "   \($0.panel.report) | outlines new \($0.over.count.new) old \($0.over.count.old) | \($0.showsOld ? "old" : "new") version, old one there \(!$0.over.canvas.isHidden) \($0.over.canvas.coverage), page \(editor.pageIndex)\n" } ?? "   not comparing\n"
    case "gochange": if let c, let d = w.count > 2 ? c.list.filter({ $0.kind.word == w[2] }).dropFirst(Int(w[1])!).first : c.panel.item(Int(w[1])!) { let t = Date(); c.go(d); log += String(format: "   went to %@ #%d in %.1f ms\n", d.kind.word, max(d.new, d.old), Date().timeIntervalSince(t) * 1000) } else { log += "   no such change\n" }
    case "changesof": c?.panel.filter.index = Int(w[1])!; c?.panel.filter.pick(Int(w[1])!)
    case "seeold": let t = Date(); c?.look(old: w[1] == "on"); log += String(format: "   switched in %.1f ms\n", Date().timeIntervalSince(t) * 1000)
    case "comparemenu": let m = NSApp.mainMenu?.items.first { $0.submenu?.title == "File" }?.submenu, k = m?.items.firstIndex { $0.target is CompareMenu }; m?.update(); log += k.map { "   \(m!.items[$0].title), \(m!.items[$0].isEnabled ? "on" : "off")\n" } ?? "   not in the menu\n"
      if c != nil, let k { m!.performActionForItem(at: k); log += "   comparing \(Comparison.current != nil)\n" }
    case "endcompare": c?.close(); log += "   canvas \(editor.canvas.subviews.filter { $0 is OldVersion }.count) left over, layer list hidden \(editor.leftSide?.isHidden ?? true)\n"
    default: return nil }
    return 0.4
  }
}
