import AppKit
import FigCodec

/// The file's variables: sets at the left, then every variable with its value in each mode. Everything is changed where it stands.
final class VariableList: NSView {
  unowned let board: ModeBoard; private(set) weak var engine: Engine?
  private let find = Field(icon: "magnifyingglass", numeric: false, help: "Find a variable by name or value"), left = QuickScroll(), foot = NSView(), start0 = NSStackView()
  let table = VariableTable(), scroll = PanelScroll(), head = VariableHead()
  private(set) var groups: [Modes.Group] = [], at = 0, query = ""; /// Names of what links lead to, and the colours they end at, read together with the list.
  private(set) var names: [GUID: String] = [:], ends: [GUID: [NSColor?]] = [:]
  /// What stands at the left: the collections, then the groups inside the one that is open.
  private enum Line { case head(String), line, set(Int), group(String, Int, Int) }
  private var lines: [Line] = []; private(set) var folder = "", only: Modes.Kind?, isWide = false, noSide = false; weak var order: SetOrder?
  /// How much everything is used, once it has been counted.
  var tally: UseTally?, counting = false, countAgain = false
  var then: (() -> Void)?
  private var loading = false, stale = false, read = false, wanted: GUID?, inline: VariableEntry?, trial: (id: GUID, mode: Int, color: NSColor)?, shownFoot = ""
  /// How long the last list took to put on screen, for tests.
  private(set) var took = (read: 0.0, shown: 0.0)
  private static let side: CGFloat = 240, top: CGFloat = 40, bottom: CGFloat = 40
  private let name0 = label("Variables", 11, UI.ink, .semibold), sets0 = label("Collections", 11, UI.ink, .semibold), blank0 = NSStackView(); private var hide: Button!, more: Button!, sift: Button!, grow: Button!, quit: Button!, surface: Surface!, bars = VariableLines()
  override var isFlipped: Bool { true }
  init(_ b: ModeBoard, _ e: Engine, frame f: NSRect) {
    board = b; engine = e; super.init(frame: f); wantsLayer = true
    surface = Surface(frame: bounds); surface.autoresizingMask = [.width, .height]; addSubview(surface); bars.frame = bounds; bars.autoresizingMask = [.width, .height]; addSubview(bars)
    quit = Button("", icon: "xmark", .ghost, help: "Close (Esc)") { [weak b] in b?.closeList() }
    grow = Button("", icon: "arrow.up.left.and.arrow.down.right", .ghost, help: "Expand") { [weak self] in guard let self else { return }; finish(); Self.isSmall.toggle(); settle() }
    hide = Button("", icon: "sidebar.squares.leading", .ghost, help: "Hide the list of collections") { [weak self] in guard let self else { return }; finish(); noSide.toggle(); hide.toolTip = noSide ? "Show the list of collections" : "Hide the list of collections"; lay(); table.resize(); slid() }
    find.placeholder = "Search"; find.typed = { [weak self] in self?.query = $0; self?.show() }
    sift = Button("", icon: "line.3.horizontal.decrease", .ghost, help: "Filter by type") { [weak self] in guard let self else { return }; let l: [(String, String, Modes.Kind?)] = [("All", "square.3.layers.3d", nil)] + Self.kinds.map { ($0.name + "s", $0.icon, $0.kind) } + Self.everyKind.filter { k in k.kind.isMotion && (self.only == k.kind || self.groups.contains { $0.items.contains { $0.kind == k.kind } }) }.map { ($0.name, $0.icon, $0.kind) }
      MenuList.show(l.map { x in MenuEntry(x.0, icon: x.1, checked: self.only == x.2) { [weak self] in guard let self else { return }; only = x.2; sift.chosen = only != nil; show() } }, from: sift.bounds, in: sift) }
    more = Button("", icon: "plus", .ghost, help: "Create collection") { [weak self] in self?.newSet() }
    scroll.documentView = table; scroll.hasVerticalScroller = true; scroll.verticalScroller = SlimScroller(); scroll.hasHorizontalScroller = true; scroll.scrollerStyle = .overlay; scroll.drawsBackground = false; scroll.automaticallyAdjustsContentInsets = false
    for v in [name0, hide, find, sift, grow, quit, sets0, more, left, head, scroll, foot] as [NSView] { addSubview(v) }; lay()
    let l = left.list; l.name = "Collections and groups"; l.empty = ""; l.rowHeight = 32; l.plain = true
    l.make = { [weak self] i in guard let self, lines.indices.contains(i) else { return QuickRow() }
      switch lines[i] { case .head(let t): return QuickRow(title: t); case .line: return QuickRow()
      case .set(let k): guard groups.indices.contains(k) else { return QuickRow() }; let on = k == at && query.isEmpty; var q = QuickRow(title: groups[k].name, detail: "\(groups[k].items.count)", checked: on); q.strong = on; return q
      case .group(let p, let n, let d): let on = p == folder && query.isEmpty; var q = QuickRow(title: p.isEmpty ? "All" : p.split(separator: "/").last.map(String.init) ?? p, detail: "\(n)", checked: on); q.strong = on; q.blue = true; q.inset = CGFloat(d) * 16; return q } }
    l.act = { [weak self] i in guard let self, lines.indices.contains(i) else { return }; switch lines[i] { case .set(let k): open(k); case .group(let p, _, _): choose(p); default: break } }
    l.help = { [weak self] i in guard let self else { return nil }; if let k = group(at: i) { return told(groups[k]) }; return nil }
    l.tool = { [weak self] i in self?.group(at: i) == nil ? nil : "ellipsis" }; l.toolRun = { [weak self] i in guard let self, let k = group(at: i) else { return }; MenuList.show(setMenu(k) + [.separator] + fileMenu(), from: left.list.rect(i), in: left.list) }
    l.press = { [weak self] e, i in guard let self else { return }; let x = left.list.convert(e.locationInWindow, from: nil).x; guard let k = group(at: i) else { if let p = path(at: i), set?.library == false { if e.clickCount == 2 { renameGroup(p, i) } else { choose(p); dragGroup(e, p) } } else { left.list.act(i) }; return }; if x > left.list.bounds.width - 36 { left.list.toolRun(i); return }; if e.clickCount == 2 { renameSet(k) } else { open(k); dragSet(e, k) } }
    let some: (Int) -> [MenuEntry]? = { [weak self] i in guard let self else { return nil }; if let k = group(at: i) { return setMenu(k) }; guard let p = path(at: i), let g = set, !g.library else { return nil }; return groupMenu(p, g, g.items.filter { $0.name.hasPrefix(p + "/") }.count) { [weak self] in self?.renameGroup(p, i) } }
    l.menuFor = { some($0) ?? [] }; l.menuAt = { [weak self] e, i in guard let self else { return }; ContextMenu.show(i.flatMap(some) ?? [MenuEntry("Create collection", icon: "plus") { [weak self] in self?.newSet() }, .separator] + self.fileMenu(), at: e, in: self.left.list) }
    if fixed { more.isEnabled = false; more.alphaValue = 0; l.tool = { _ in nil }; l.menuFor = { _ in [] }; l.menuAt = { _, _ in } }
    table.press = { [weak self] e, r, c in self?.pressed(e, r, c) }; table.menuAt = { [weak self] e, r, c in guard let self else { return }; let l = self.menu(r, c); if !l.isEmpty { ContextMenu.show(l, at: e, in: self.table) } }
    head.menuFor = { [weak self] i in self?.modeMenu(i) ?? [] }; head.rename = { [weak self] in self?.renameMode($0) }; head.add = { [weak self] in self?.newMode() }; head.drag = { [weak self] in self?.dragMode($0, $1) }; head.widened = { [weak self] in guard let self else { return }; self.finish(); self.table.resize(); self.slid() }; table.open = { [weak self] i, k in self?.edit(i, k, swatch: true) }; table.menuFor = { [weak self] i, k in self?.menu(i, k) ?? [] }; table.uses = { [weak self] in self?.told(variable: $0) }; table.canDetach = { [weak self] in self?.canDetach($0, $1) == true }; table.detach = { [weak self] in self?.detach(row: $0, $1) }
    scroll.contentView.postsBoundsChangedNotifications = true; NotificationCenter.default.addObserver(self, selector: #selector(slid), name: NSView.boundsDidChangeNotification, object: scroll.contentView)
    start0.orientation = .vertical; start0.spacing = 12; start0.isHidden = true; start0.translatesAutoresizingMaskIntoConstraints = false; addSubview(start0); NSLayoutConstraint.activate([start0.centerXAnchor.constraint(equalTo: scroll.centerXAnchor), start0.centerYAnchor.constraint(equalTo: scroll.centerYAnchor)])
    setAccessibilityElement(true); setAccessibilityRole(.group); setAccessibilityLabel("Variables"); hint("Reading…") }
  required init?(coder: NSCoder) { nil }
  /// Where everything stands. Without collections there is only the head and what to do first.
  private func lay() {
    let w = bounds.width, h = bounds.height, none = read && groups.isEmpty, side = noSide || none ? 0 : Self.side, x0 = side == 0 ? 1 : side + 1; func up(_ v: NSView, _ x: CGFloat, _ y: CGFloat, _ wide: CGFloat, _ tall: CGFloat) { v.frame = NSRect(x: x, y: y, width: wide, height: tall) }
    up(name0, 16, 12, 120, 16); up(hide, side == 0 ? 80 : side - 32, 8, 24, 24); up(quit, w - 32, 8, 24, 24); up(grow, w - 60, 8, 24, 24); let far = w - 68 - 25, wide = min(180, far - x0 - (side == 0 ? 112 : 8)); up(find, far - wide, 8, wide, 24); up(sift, far + 1, 8, 24, 24)
    up(sets0, 16, Self.top + 12, 150, 16); up(more, side - 32, Self.top + 8, 24, 24); up(left, 1, Self.top + 40, max(side - 1, 0), max(h - Self.top - 41, 0)); left.autoresizingMask = [.height]
    up(head, x0, Self.top, w - x0 - 1, 40); up(scroll, x0, Self.top + 40, w - x0 - 1, h - Self.top - 40 - Self.bottom); up(foot, x0, h - Self.bottom, w - x0 - 1, Self.bottom - 1)
    for v in [hide, find, sift, grow, head, scroll, foot] as [NSView] { v.isHidden = none }; for v in [sets0, more, left] as [NSView] { v.isHidden = side == 0 }; bars.side = side; bars.foot = none ? 0 : Self.bottom; bars.needsDisplay = true; left.needsLayout = true }
  override func setFrameSize(_ s: NSSize) { super.setFrameSize(s); if quit != nil { lay(); table.resize(); slid() } }
  /// Somebody made it a smaller window. It takes all of the window at first, and stays as it was left.
  static var isSmall: Bool { get { Share.store.bool(forKey: "variablesSmall") } set { Share.store.set(newValue, forKey: "variablesSmall") } }
  /// Where that smaller window was: from the left, from the top, how wide, how high.
  private static var card: [Double]? { get { Share.store.array(forKey: "variablesCard") as? [Double] } set { Share.store.set(newValue, forKey: "variablesCard") } }
  private static let least = NSSize(width: 520, height: 320)
  /// All of the window beside the bar at the far left. https://help.figma.com/hc/en-us/articles/15145852043927
  static func room(_ e: Editor, in o: NSView) -> NSRect { let c = e.canvas.convert(e.canvas.bounds, to: o), r = e.rail, x = r.window == nil || r.isHiddenOrHasHiddenAncestor ? 0 : r.convert(r.bounds, to: o).maxX; return NSRect(x: x, y: c.minY, width: max(o.bounds.width - x, 0), height: c.height) }
  /// Not larger than the window, and its head always within reach.
  private static func fit(_ f: NSRect, _ o: NSView) -> NSRect {
    let w = min(f.width, o.bounds.width), h = min(f.height, o.bounds.height), x = min(max(f.minX, 80 - w), o.bounds.width - 80), up = o.isFlipped ? f.minY : o.bounds.height - f.maxY, y = min(max(up, 0), o.bounds.height - top)
    return NSRect(x: x.rounded(), y: (o.isFlipped ? y : o.bounds.height - y - h).rounded(), width: w.rounded(), height: h.rounded()) }
  /// Takes the size it should have now.
  func settle() {
    guard let o = superview else { return }; isWide = !Self.isSmall; surface.flat = isWide
    let s = NSShadow(); s.shadowBlurRadius = 24; s.shadowOffset = NSSize(width: 0, height: -6); s.shadowColor = NSColor.black.withAlphaComponent(0.28); shadow = isWide ? nil : s
    if isWide { autoresizingMask = [.width, .height]; frame = Self.room(board.editor, in: o) }
    else { autoresizingMask = [.minXMargin, .maxXMargin, .minYMargin, .maxYMargin]; let b = board.editor.canvas.convert(board.editor.canvas.bounds, to: o)
      if let q = Self.card, q.count == 4 { frame = Self.fit(NSRect(x: q[0], y: o.isFlipped ? q[1] : o.bounds.height - q[1] - q[3], width: max(q[2], Self.least.width), height: max(q[3], Self.least.height)), o) }
      else { let z = NSSize(width: min(840, b.width - 24), height: min(600, b.height - 24)); frame = Self.fit(NSRect(x: b.midX - z.width / 2, y: b.midY - z.height / 2, width: z.width, height: z.height), o) } }
    grow.icon = isWide ? "arrow.down.right.and.arrow.up.left" : "arrow.up.left.and.arrow.down.right"; grow.toolTip = isWide ? "Minimize" : "Expand"; grow.setAccessibilityLabel(grow.toolTip); window?.invalidateCursorRects(for: self) }
  /// Only what is in one group, or everything.
  func choose(_ p: String) { finish(); folder = p; table.chosen = nil; if !query.isEmpty { query = ""; find.value = "" }; show(); left.list.needsDisplay = true }
  deinit { NotificationCenter.default.removeObserver(self) }
  /// The card takes every press on it, so nothing behind it moves. Its head moves it, its sides and corners make it larger or smaller.
  override func mouseDown(with e: NSEvent) {
    window?.makeFirstResponder(table); guard !isWide, let o = superview, let w = window else { return }; let p = convert(e.locationInWindow, from: nil), s = sides(p); guard !s.isEmpty || p.y < Self.top else { return }
    finish(); let from = o.convert(e.locationInWindow, from: nil), was = frame; defer { NSCursor.arrow.set(); Self.card = [frame.minX, o.isFlipped ? frame.minY : o.bounds.height - frame.maxY, frame.width, frame.height].map { Double($0) } }
    while let n = w.nextEvent(matching: [.leftMouseDragged, .leftMouseUp]) { if n.type == .leftMouseUp { return }; let q = o.convert(n.locationInWindow, from: nil); frame = Self.fit(moved(was, s, q.x - from.x, q.y - from.y), o) } }
  /// The frame after a drag of these sides, or of all of it.
  func moved(_ f: NSRect, _ s: [Edge], _ dx: CGFloat, _ dy: CGFloat) -> NSRect {
    guard !s.isEmpty, let o = superview else { return f.offsetBy(dx: dx, dy: dy) }; var a = f.minX, b = f.maxX, c = f.minY, d = f.maxY; let up = o.isFlipped ? Edge.top : .bottom, down = o.isFlipped ? Edge.bottom : .top
    if s.contains(.left) { a = min(a + dx, b - Self.least.width) }; if s.contains(.right) { b = max(b + dx, a + Self.least.width) }; if s.contains(up) { c = min(c + dy, d - Self.least.height) }; if s.contains(down) { d = max(d + dy, c + Self.least.height) }
    return NSRect(x: a, y: c, width: b - a, height: d - c) }
  enum Edge { case left, right, top, bottom }
  /// The sides under a point, two of them at a corner.
  func sides(_ p: NSPoint) -> [Edge] { let g: CGFloat = 5; var o: [Edge] = []; if isWide || !bounds.contains(p) { return o }; if p.x < g { o.append(.left) } else if p.x > bounds.width - g { o.append(.right) }; if p.y < g { o.append(.top) } else if p.y > bounds.height - g { o.append(.bottom) }; return o }
  /// Its sides belong to the card, whatever lies there.
  override func hitTest(_ p: NSPoint) -> NSView? { let v = super.hitTest(p); return v != nil && !sides(convert(p, from: superview)).isEmpty ? self : v }
  override func resetCursorRects() {
    guard !isWide else { return }; let w = bounds.width, h = bounds.height, g: CGFloat = 5; func at(_ x: CGFloat, _ y: CGFloat, _ a: CGFloat, _ b: CGFloat, _ c: NSCursor) { addCursorRect(NSRect(x: x, y: y, width: a, height: b), cursor: c) }
    for (x, y, k) in [(0, 0, 1), (w - g, 0, 3), (0, h - g, 7), (w - g, h - g, 9)] as [(CGFloat, CGFloat, Int)] { at(x, y, g, g, Arranger.cursor(k)) }
    at(0, g, g, h - 2 * g, .resizeLeftRight); at(w - g, g, g, h - 2 * g, .resizeLeftRight); at(g, 0, w - 2 * g, g, .resizeUpDown); at(g, h - g, w - 2 * g, g, .resizeUpDown) }
  override func rightMouseDown(with e: NSEvent) {}
  override func scrollWheel(with e: NSEvent) {}
  @objc private func slid() { head.offset = scroll.contentView.bounds.minX }

  /// Fields hand the keyboard to the table while the list is open, so that Delete never means a layer.
  func start() { registerForDraggedTypes([.fileURL]); Field.returnFocus = table; window?.makeFirstResponder(find); load() }
  func reload() { if loading { stale = true } else { load() } }
  /// Read away from the main thread, a few at a time.
  private func load() {
    guard let e = engine else { return }; loading = true; let fixed = self.fixed
    let t = Thread { let from = CACurrentMediaTime()
      let (l, names, ends) = e.shared { pause -> ([Modes.Group], [GUID: String], [GUID: [NSColor?]]) in
        let m = e.scene.modes, l = m.groups(items: true, empty: true) { _ = pause() }; var names: [GUID: String] = [:], ends: [GUID: [NSColor?]] = [:], n = 0
        for g in l { for v in g.items where v.values.contains(where: { $0?.leads.isEmpty == false }) {
          n += 1; if n % 32 == 0 { _ = pause() }; for case let x? in v.values { for to in x.leads where names[to] == nil { names[to] = m.name(to) } }
          if v.kind == .color { ends[v.id] = g.modes.map { if case .color(let c)? = m.shown(v.id, set: g.id, mode: $0.id) { NSColor(srgbRed: c[0], green: c[1], blue: c[2], alpha: c[3]) } else { nil } } } } }
        return (fixed ? l.map(\.locked) : l, names, ends) }
      let took = (CACurrentMediaTime() - from) * 1000
      DispatchQueue.main.async { [weak self] in guard let self else { return }; let from = CACurrentMediaTime(); self.loading = false; self.names = names; self.ends = ends; let was = self.wanted ?? (self.groups.indices.contains(self.at) ? self.groups[self.at].id : nil), first = !self.read; self.read = true; self.wanted = nil; self.groups = l; self.at = l.firstIndex { $0.id == was } ?? l.firstIndex { !$0.library && $0.modes.count > 1 } ?? l.firstIndex { !$0.library } ?? l.firstIndex { $0.modes.count > 1 } ?? 0
        self.listSets(); self.show(keep: !first); self.took = (took, (CACurrentMediaTime() - from) * 1000); if self.stale { self.stale = false; self.load() } else { if let f = self.then { self.then = nil; f() }; self.count() } } }
    t.stackSize = 4 << 20; t.qualityOfService = .userInitiated; t.start() }

  // MARK: What is shown
  /// The file's own sets first, then those of libraries, then the groups of the one that is open.
  private func listSets() {
    let own = groups.indices.filter { !groups[$0].library }, lib = groups.indices.filter { groups[$0].library }; lines = own.map { .set($0) }; if !lib.isEmpty { if !own.isEmpty { lines.append(.head("From libraries")) }; lines += lib.map { .set($0) } }
    if let g = set { lines += [.line, .head("Groups"), .group("", g.items.count, 0)]; var many: [String: Int] = [:], order: [String] = []
      for v in g.items { let l = v.name.split(separator: "/").dropLast(); for n in stride(from: 1, through: l.count, by: 1) { let p = l.prefix(n).joined(separator: "/"); if many[p] == nil { order.append(p) }; many[p, default: 0] += 1 } }
      func put(_ up: String, _ d: Int) { for p in order where p.split(separator: "/").dropLast().joined(separator: "/") == up { lines.append(.group(p, many[p]!, d)); put(p, d + 1) } }; put("", 0); if !folder.isEmpty, many[folder] == nil { folder = "" } }
    left.list.set(lines.map { x in switch x { case .head: return .header; case .line: return .divider; default: return .item } }, heights: { [weak self] i in guard let self, lines.indices.contains(i) else { return 32 }; switch lines[i] { case .head: return 40; case .line: return 17; default: return 32 } }); lay(); order?.show() }
  func group(at i: Int) -> Int? { guard lines.indices.contains(i), case .set(let k) = lines[i], groups.indices.contains(k) else { return nil }; return k }
  /// The group in one row at the left. "All" is none.
  func path(at i: Int) -> String? { guard lines.indices.contains(i), case .group(let p, _, _) = lines[i], !p.isEmpty else { return nil }; return p }
  /// Every row of the groups at the left: "All", then the groups.
  var paths: [(row: Int, path: String)] { lines.enumerated().compactMap { i, x in if case .group(let p, _, _) = x { return (i, p) }; return nil } }
  /// Opens another group once the list is there, such as the one that was just made or renamed.
  func goTo(group p: String) { folder = p }
  func rect(set k: Int) -> NSRect { lines.firstIndex { if case .set(let j) = $0 { return j == k }; return false }.map(left.list.rect) ?? .zero }
  var setList: QuickList { left.list }
  var set: Modes.Group? { groups.indices.contains(at) ? groups[at] : nil }
  func open(_ i: Int) { guard groups.indices.contains(i) else { return }; finish(); let new = i != at; at = i; if new { folder = "" }; table.chosen = nil; if !query.isEmpty { query = ""; find.value = "" }; if new { listSets() }; show(); left.list.needsDisplay = true }
  /// Rows of one set, or with something typed the matches in all of them.
  private func show(keep: Bool = false) {
    let w = FileSearch.split(query); var rows: [VariableTable.Row] = []
    for (k, g) in groups.enumerated() where w.isEmpty ? k == at : true {
      var section = "\u{0}", some = false
      for v in w.isEmpty ? Self.together(g.items) : g.items { let cut = v.name.lastIndex(of: "/"), path = cut.map { String(v.name[..<$0]) } ?? ""; if let only, v.kind != only { continue }; if w.isEmpty, !folder.isEmpty, path != folder, !path.hasPrefix(folder + "/") { continue }
        if !w.isEmpty { guard w.allSatisfy({ x in v.name.localizedCaseInsensitiveContains(x) || v.values.contains { $0.map { text($0).localizedCaseInsensitiveContains(x) } ?? false } }) else { continue } }
        if !w.isEmpty, !some { some = true; rows.append(.init(title: g.home, head: true, set: k)) }
        if w.isEmpty, path != section { section = path; if !path.isEmpty { rows.append(.init(title: path.replacingOccurrences(of: "/", with: " / "), head: true, set: k, path: path)) } }
        rows.append(.init(title: w.isEmpty ? cut.map { String(v.name[v.name.index(after: $0)...]) } ?? v.name : v.name.replacingOccurrences(of: "/", with: " / "), head: false, set: k, path: path, item: v)) } }
    let columns = w.isEmpty ? set?.modes.count ?? 1 : max(1, groups.map { $0.modes.count }.max() ?? 1), blank = read && w.isEmpty && (set?.items.isEmpty ?? true)
    head.titles = w.isEmpty ? set.map { g in g.modes.count == 1 && g.modes[0].name == "Mode 1" ? ["Value"] : g.modes.indices.map { board.title(g, $0) } } ?? [] : ["Values"]; head.columns = columns; head.open = w.isEmpty && set.map { !$0.library } ?? false; table.empty = blank || !read ? "" : query.isEmpty ? "No variables of this type" : "No results"
    table.want = VariableTable.wanted(rows, words: !w.isEmpty); head.want = table.want
    table.cell = { [weak self] r, k in self?.cell(r, k) ?? .init(text: "") }; table.set(rows, columns: columns, words: w); if !keep { scroll.contentView.scroll(to: .zero); scroll.reflectScrolledClipView(scroll.contentView) }
    start0.isHidden = !blank; if blank { begin() }; footer() }
  /// What a set without variables, or a design without sets, offers.
  /// Without collections there is no field and no table to hold the keyboard, and Escape still has to close the window.
  override var acceptsFirstResponder: Bool { read && groups.isEmpty }
  private func begin() {
    if groups.isEmpty, let w = window, (w.firstResponder as? NSView)?.isDescendant(of: self) != true { w.makeFirstResponder(self) }
    start0.arrangedSubviews.forEach { $0.removeFromSuperview() }; if fixed { start0.addArrangedSubview(label(groups.isEmpty ? "This file has no variables" : "This collection is empty", 11, UI.dim)); return }; let lib = set?.library ?? false
    let art = NSImageView(); art.image = UI.symbol("tern.variable", 44, UI.faint); art.imageScaling = .scaleProportionallyUpOrDown; art.setAccessibilityElement(false); art.widthAnchor.constraint(equalToConstant: 72).isActive = true; art.heightAnchor.constraint(equalToConstant: 72).isActive = true
    let d = label(lib ? "This collection comes from a library and is empty." : "Create reusable numbers, text, and colors that can be used across your design and prototypes.", 11, UI.ink); d.maximumNumberOfLines = 3; d.lineBreakMode = .byWordWrapping; d.alignment = .center; d.preferredMaxLayoutWidth = 230
    for v in [art, d] as [NSView] { start0.addArrangedSubview(v) }; if !lib { start0.addArrangedSubview(adder("Create variable")) }; if read, groups.isEmpty { start0.addArrangedSubview(Button("Open JSON…", .ghost, help: "Open design tokens as collections") { [weak self] in self?.bring(nil) }) } }
  /// Everything with the same group under one heading, groups in the order the file has them.
  private static func together(_ l: [Modes.Item]) -> [Modes.Item] {
    var at: [Substring: Int] = [:], out: [[Modes.Item]] = []
    for v in l { let k = v.name.lastIndex(of: "/").map { v.name[..<$0] } ?? ""; if let i = at[k] { out[i].append(v) } else { at[k] = out.count; out.append([v]) } }; return out.flatMap { $0 } }
  static func number(_ d: Double) -> String { let r = d.rounded(); return r == d && abs(d) < 1e15 ? String(Int(d)) : String(format: "%.6g", d) }
  func text(_ v: Modes.Value) -> String {
    switch v { case .color(let c): return ColorField.hex(NSColor(srgbRed: c[0], green: c[1], blue: c[2], alpha: 1)) + (c[3] < 0.995 ? " \(Field.text(Double(c[3]) * 100))%" : ""); case .number(let d): return Self.number(d); case .text(let s): return s; case .bool(let b): return b ? "True" : "False"
      case .link(let g): return names[g].map { $0.split(separator: "/").suffix(2).joined(separator: "/") } ?? "Missing variable"; case .motion(let m): return m.text; case .formula: return Modes.say(v) { names[$0].map(Modes.brief) ?? "Missing variable" } } }
  private func cell(_ r: VariableTable.Row, _ k: Int) -> VariableTable.Cell {
    guard let i = r.item, i.values.indices.contains(k) else { return .init(text: "") }; if let t = trial, t.id == i.id, t.mode == k { return .init(text: text(Self.value(t.color)), color: t.color) }
    guard let v = i.values[k] else { return .init(text: "–") }; var c: NSColor?, link = false; if !v.leads.isEmpty { link = true; c = ends[i.id]?[k] } else if case .color(let x) = v { c = NSColor(srgbRed: x[0], green: x[1], blue: x[2], alpha: x[3]) }
    var on: Bool?; if case .bool(let b) = v { on = b }; return .init(text: text(v), color: c, link: link, on: on) }
  private static func value(_ c: NSColor) -> Modes.Value { let q = c.usingColorSpace(.sRGB) ?? c; return .color([q.redComponent, q.greenComponent, q.blueComponent, q.alphaComponent]) }

  // MARK: The line at the bottom
  private func adder(_ t: String, _ style: Button.Style = .secondary) -> Button { var b: Button!; b = Button(t, icon: "plus", style, help: "Make a variable in this collection") { [weak self] in guard let self else { return }; MenuList.show(self.kinds(self.chosen?.path), from: b.bounds, in: b) }; return b }
  static let kinds: [(name: String, base: String, icon: String, kind: Modes.Kind)] = [("Color", "Color", "paintpalette", .color), ("Number", "Number", "number", .number), ("String", "String", "textformat", .text), ("Boolean", "Boolean", "switch.2", .bool)]
  /// Also those that are shown here and not made.
  static let everyKind = kinds + [("Timing", "Timing", "tern.timing", .timing), ("Easing", "Easing", "tern.easing", .easing)]
  func kinds(_ path: String?) -> [MenuEntry] { Self.kinds.map { k in MenuEntry(k.name, icon: k.icon) { [weak self] in self?.newVariable(k.kind, (path.map { $0.isEmpty ? "" : $0 + "/" } ?? "") + k.base) } } }
  private func hint(_ s: String) { foot.subviews.forEach { $0.removeFromSuperview() }; let l = label(s, 11, UI.dim); l.frame = NSRect(x: 16, y: 12, width: foot.bounds.width - 28, height: 16); foot.addSubview(l); shownFoot = "" }
  var chosen: VariableTable.Row? { table.chosen.flatMap { c in table.rows.first { $0.item?.id == c.item } } }
  /// The button that makes variables, and what is known about the chosen one.
  func footer() {
    guard read else { return }; if fixed { if shownFoot != "fixed" { hint("Press a name or a value to copy it"); shownFoot = "fixed" }; return }; let r = chosen, lib = r.map { groups[$0.set].library } ?? set?.library ?? false, now = "\(r?.item?.id ?? 0) \(r?.item?.note ?? "") \(lib) \(groups.isEmpty) \(r?.item?.name ?? "")"; guard now != shownFoot else { return }; hint(""); shownFoot = now; foot.subviews.forEach { $0.removeFromSuperview() }
    let v: NSView = lib ? label("From a library. Values changed here stay in this file.", 11, UI.dim) : adder("Create variable", .ghost), z = v.fittingSize; v.frame = lib ? NSRect(x: 16, y: 12, width: foot.bounds.width - 32, height: 16) : NSRect(x: 4, y: 7, width: z.width, height: 24); foot.addSubview(v) }

  // MARK: Changing things
  /// Opened from Inspect: everything can be read and copied, nothing changed.
  private(set) lazy var fixed = board.editor.handover.inspecting
  func act(_ f: (Modes) throws -> Step) { if fixed { return }; board.editor.act(sizes: false) { e in (try f(e.scene.modes), nil) } }
  /// The same for something new: `next` runs once it is in the list.
  func make(_ f: (Modes) throws -> (Step, GUID), _ next: @escaping (GUID) -> Void) { var id: GUID?; act { m in let r = try f(m); id = r.1; return r.0 }; if let id { then = { next(id) } } }
  func put(_ v: Modes.Value, _ id: GUID, _ mode: GUID) { act { try $0.assign(v, to: id, mode: mode) } }
  func newSet() { finish(); let n = groups.isEmpty ? "Variables" : "Collection \(groups.count + 1)"; make({ try $0.addSet(n) }) { [weak self] id in guard let self, let i = groups.firstIndex(where: { $0.id == id }) else { return }; self.open(i); renameSet(i) } }
  /// A new variable, named at once. In a design without any set it gets one.
  func newVariable(_ k: Modes.Kind, _ base: String) {
    finish(); if !query.isEmpty { query = ""; find.value = "" }; let home = set, after = chosen?.item?.id; guard home?.library != true, !fixed else { return }
    board.editor.act(sizes: false) { e in let m = e.scene.modes; var id: GUID = 0, to: GUID = home?.id ?? 0
      let s = try e.scene.recorded { if home == nil { to = try m.addSet("Variables").1 }; id = try m.add([.init(m.freeName(base, in: to), k)], to: to, after: after).1[0] }
      wanted = to; then = { [weak self] in guard let self else { return }; self.table.chosen = (id, -1); self.reveal(id); self.renameItem(id) }; return (s, nil) } }
  func newMode() { finish(); guard let g = set, !g.library else { return }; var n = g.modes.count + 1; let taken = Swift.Set(g.modes.map(\.name)); if g.modes.count == 1, !taken.contains("Dark"), g.modes[0].name.lowercased() == "light" { make({ try $0.addMode("Dark", to: g.id) }) { [weak self] _ in self?.renameMode(1) }; return }
    while taken.contains("Mode \(n)") { n += 1 }; make({ try $0.addMode("Mode \(n)", to: g.id) }) { [weak self] id in guard let self, let k = self.set?.modes.firstIndex(where: { $0.id == id }) else { return }; self.renameMode(k) } }
  func reveal(_ id: GUID) { if let i = table.rows.firstIndex(where: { $0.item?.id == id }) { table.scrollToVisible(NSRect(x: 0, y: CGFloat(i) * VariableTable.tall, width: 10, height: VariableTable.tall)) } }

  /// Types over one place in the table, the head or the list of sets. It goes away when it is left.
  /// `next`: where Tab goes from here, 1 on and -1 back.
  func type(_ s: String, _ help: String, at r: NSRect, in v: NSView, always: Bool = false, next: ((Int) -> Void)? = nil, _ done: @escaping (String) -> Void) {
    inline?.end(); if fixed { return }; let f = VariableEntry(s, help); f.frame = r; f.done = { [weak self, weak f] t in guard let self else { return }; let by = f?.by ?? 0; if self.inline === f { self.inline = nil }; f?.removeFromSuperview(); if let t, always || t != s { done(t) }; if self.window?.firstResponder is NSText == false { self.window?.makeFirstResponder(self.table) }
      if by != 0, let next { if self.loading { self.then = { next(by) } } else { next(by) } } }
    v.addSubview(f); inline = f; f.begin() }
  func finish() { inline?.end() }
  func renameSet(_ i: Int) { left.layoutSubtreeIfNeeded(); let r = rect(set: i); guard groups.indices.contains(i), !groups[i].library, !r.isEmpty else { return }; let g = groups[i]; type(g.name, "Name of the collection", at: r.insetBy(dx: 8, dy: 4), in: left.list) { [weak self] t in self?.act { try $0.rename(set: g.id, to: t) } } }
  /// The next place Tab comes to: the modes at the top, then name after name with its values. False where there is none.
  @discardableResult func tab(_ from: (item: GUID, mode: Int), _ d: Int) -> Bool {
    let l = table.rows.filter { !$0.head }; guard let i = l.firstIndex(where: { $0.item?.id == from.item }) else { return false }; let own = !groups[l[i].set].library, least = own ? -1 : 0, n = groups[l[i].set].modes.count
    var r = i, k = from.mode + d; if k >= n { r += 1; k = least } else if k < least { r -= 1; k = l.indices.contains(r) ? groups[l[r].set].modes.count - 1 : 0 }
    guard l.indices.contains(r), let v = l[r].item, let at = table.rows.firstIndex(where: { $0.item?.id == v.id }) else { if d < 0, own, head.open, let m = set?.modes.count { renameMode(m - 1); return true }; return false }
    table.chosen = (v.id, k); footer(); reveal(v.id); if k < 0 { renameItem(v.id); return true }
    // What can be typed opens. A switch and what follows another variable are only marked, for Return.
    switch v.values.indices.contains(k) ? v.values[k] ?? Modes.start(v.kind) : Modes.start(v.kind) { case .color, .number, .text: edit(at, k); default: window?.makeFirstResponder(table); Spoken.say("\(v.name), \(cell(table.rows[at], k).text)", table) }
    return true }
  func renameMode(_ k: Int) { guard let g = set, !g.library, query.isEmpty, g.modes.indices.contains(k) else { return }; let r = head.rect(k); type(g.modes[k].name, "Name of the mode", at: NSRect(x: r.minX + 8, y: 8, width: min(r.width - 16, 200), height: 24), in: head, next: { [weak self] d in guard let self else { return }
      if g.modes.indices.contains(k + d) { renameMode(k + d) } else if d > 0, let f = table.rows.first(where: { !$0.head })?.item { table.chosen = (f.id, -1); footer(); reveal(f.id); renameItem(f.id) } }) { [weak self] t in self?.act { try $0.rename(mode: g.modes[k].id, of: g.id, to: t) } } }
  func renameItem(_ id: GUID) { if fixed { return };
    guard let i = table.rows.firstIndex(where: { $0.item?.id == id }), let v = table.rows[i].item, !groups[table.rows[i].set].library else { return }
    type(v.name, "Name. A / puts it in a group", at: NSRect(x: 38, y: CGFloat(i) * VariableTable.tall + 8, width: table.first - 46, height: 24), in: table, next: { [weak self] in self?.tab((id, -1), $0) }) { [weak self] t in self?.act { try $0.rename([id: t]) } } }
  func renameGroup(_ r: VariableTable.Row, _ i: Int) {
    let l = inside(r); type(r.path, "Name of the group", at: NSRect(x: 8, y: CGFloat(i) * VariableTable.tall + 8, width: table.first - 16, height: 24), in: table) { [weak self] t in let t = t.split(separator: "/").joined(separator: "/")
      self?.act { try $0.rename(Dictionary(uniqueKeysWithValues: l.map { ($0.id, (t.isEmpty ? "" : t + "/") + $0.name.dropFirst(r.path.count + 1)) })) } } }
  /// Everything in a group, and in the groups inside it.
  func inside(_ r: VariableTable.Row) -> [Modes.Item] { groups[r.set].items.filter { $0.name.hasPrefix(r.path + "/") } }

  // MARK: Pressing
  private func pressed(_ e: NSEvent, _ i: Int, _ column: Int) {
    let r = table.rows[i]; finish(); window?.makeFirstResponder(table); if r.head { table.chosen = nil; footer(); if e.clickCount == 2, !r.path.isEmpty, !groups[r.set].library { renameGroup(r, i) }; return }
    guard let v = r.item else { return }; if e.modifierFlags.contains(.command) || e.modifierFlags.contains(.shift) { table.pick(v.id, range: e.modifierFlags.contains(.shift)); footer(); return }
    let l = table.several, many = column < 0 && e.clickCount == 1 && l.count > 1 && l.contains(v.id) && table.convert(e.locationInWindow, from: nil).x <= table.first - 32
    if fixed { table.chosen = (v.id, column); footer(); let x = table.convert(e.locationInWindow, from: nil).x; if column < 0, x > table.first - 32 { details(v, from: NSRect(x: table.first - 32, y: CGFloat(i) * VariableTable.tall, width: 24, height: VariableTable.tall), in: table) } else { copyCell(i, column) }; return }
    if many { if !dragItem(e, i) { table.chosen = (v.id, column); footer() }; return }
    table.chosen = (v.id, column); footer(); if column < 0 { let x = table.convert(e.locationInWindow, from: nil).x; if x > table.first - 32 { details(v, from: NSRect(x: table.first - 32, y: CGFloat(i) * VariableTable.tall, width: 24, height: VariableTable.tall), in: table) } else if e.clickCount == 2 { renameItem(v.id) } else { dragItem(e, i) } } else { edit(i, column, swatch: table.convert(e.locationInWindow, from: nil).x < table.column(column).minX + 36) } }
  /// What a press on a name or a value does where nothing can be changed.
  func copyCell(_ i: Int, _ k: Int) { guard table.rows.indices.contains(i), let v = table.rows[i].item else { return }; let s = k < 0 ? v.name : v.values.indices.contains(k) ? v.values[k].map(text) ?? "" : ""; guard !s.isEmpty else { return }; Share.copy(s); if let r = board.editor.root { Toast.show("Copied “\(s.prefix(60))”", .done, in: r) } }
  /// Opens what a value needs: the colour picker, a place to type, or nothing for a switch, which just flips.
  func edit(_ i: Int, _ k: Int, swatch: Bool = false) {
    guard table.rows.indices.contains(i), let v = table.rows[i].item, case let g = groups[table.rows[i].set], g.modes.indices.contains(k) else { return }; if fixed { copyCell(i, k); return }; let mode = g.modes[k].id, box = table.column(k).offsetBy(dx: 0, dy: CGFloat(i) * VariableTable.tall)
    func words(_ s: String, _ f: @escaping (String) -> Modes.Value?) { type(s, "Value", at: box.insetBy(dx: 8, dy: 8), in: table, next: { [weak self] in self?.tab((v.id, k), $0) }) { [weak self] t in if let x = f(t) { self?.put(x, v.id, mode) } else { NSSound.beep() } } }
    switch v.values[k] ?? Modes.start(v.kind) {
    case .color(let c): if swatch { pickColour(v.id, k, mode, c, box) } else { words(text(.color(c))) { Self.colour($0, c[3]).map { .color($0) } } }
    case .number(let d): words(Self.number(d)) { Field.evaluate($0).map { .number($0) } }
    case .text(let s): words(s) { .text($0) }
    case .bool(let b): put(.bool(!b), v.id, mode)
    case .motion: if let r = board.editor.root { Toast.show("\(v.kind == .easing ? "Easing" : "Timing") variables can’t be changed here yet", .info, in: r) }
    case .link, .formula: MenuList.show(following(v, g, k), from: box, in: table) } }
  /// "#22AA66", "2a6", "22AA6680" or "#22AA66 50%". Without an opacity it keeps the one it had.
  static func colour(_ s: String, _ a: CGFloat) -> [CGFloat]? {
    if s.contains("("), let f = ColourCode.parse(s, in: Desk.profile) { return f.rgb + [f.alpha ?? a] }
    let l = s.split(separator: " "); guard let h = l.first, l.count < 3, let c = (ColorField.deep(String(h)) ?? ColorField.parse(String(h)))?.usingColorSpace(.sRGB) else { return nil }
    var b = h.replacingOccurrences(of: "#", with: "").count == 8 ? c.alphaComponent : a; if l.count == 2 { guard let p = Double(l[1].replacingOccurrences(of: "%", with: "")) else { return nil }; b = min(max(CGFloat(p) / 100, 0), 1) }; return [c.redComponent, c.greenComponent, c.blueComponent, b] }
  private func pickColour(_ id: GUID, _ k: Int, _ mode: GUID, _ c: [CGFloat], _ box: NSRect) {
    let p = ColorPicker(NSColor(srgbRed: c[0], green: c[1], blue: c[2], alpha: c[3])); p.preview = { [weak self] x in self?.trial = (id, k, x); self?.table.needsDisplay = true }
    p.commit = { [weak self] x, _ in self?.put(Self.value(x), id, mode); self?.then = { [weak self] in self?.trial = nil; self?.table.needsDisplay = true } }
    Popup.show(TitledPanel("Color", p), from: NSRect(x: box.minX + 8, y: box.minY + 6, width: 16, height: 16), in: table, side: .left, focus: p.area) { [weak self] in self?.trial = nil; self?.table.needsDisplay = true } }

  // MARK: Menus
  func following(_ v: Modes.Item, _ g: Modes.Group, _ k: Int) -> [MenuEntry] {
    let mode = g.modes[k].id, now = v.values[k]; var out: [MenuEntry] = []
    func goes(_ to: GUID) { out.append(MenuEntry("Go to “\(FieldVariable.short(names[to] ?? "Missing variable"))”", icon: "arrow.right", enabled: names[to] != nil) { [weak self] in self?.go(to) }) }
    func own() { out.append(MenuEntry("Detach alias", icon: "tern.detach") { [weak self] in self?.detach(v, g, k) }) }
    if v.kind.isMotion { for to in now?.leads ?? [] { goes(to) }; out.append(MenuEntry("Copy value", icon: "doc.on.doc", enabled: now != nil) { [weak self] in guard let self, let i = table.rows.firstIndex(where: { $0.item?.id == v.id }) else { return }; copyCell(i, k) }); return out }
    switch now {
    case .link(let to)?: goes(to); out.append(MenuEntry("Create alias", icon: "link") { [weak self] in self?.follow(v, k, v.kind) { .link($0) } })
      if v.kind == .color { out.append(MenuEntry("Set an Opacity…", icon: "circle.lefthalf.filled") { [weak self] in self?.fade(v, k, .link(to), nil) }) }; own()
    case .formula(let f)?: for to in f.args.flatMap(\.leads) { goes(to) }
      if let t = f.tint { out.append(MenuEntry("Another color…", icon: "link") { [weak self] in self?.follow(v, k, .color) { .formula(.tint(.link($0), t.percent)) } }); out.append(MenuEntry("Change Opacity…", icon: "circle.lefthalf.filled") { [weak self] in self?.fade(v, k, t.color, t.percent) })
        out.append(MenuEntry("Opacity From a Number…", icon: "number") { [weak self] in self?.follow(v, k, .number, for: "COLOR_OPACITY") { .formula(.tint(t.color, .link($0))) } }); if case .link = t.color { out.append(MenuEntry("Full Opacity", icon: "circle.fill") { [weak self] in self?.put(t.color, v.id, mode) }) } }; own()
    default: out.append(MenuEntry("Create alias", icon: "link") { [weak self] in self?.follow(v, k, v.kind) { .link($0) } })
      if v.kind == .color { out.append(MenuEntry("Create alias with an opacity…", icon: "circle.lefthalf.filled") { [weak self] in self?.follow(v, k, .color) { .formula(.tint(.link($0), .number(50))) } }) } }
    return out }
  /// The value it shows now, for itself and no longer from another variable.
  func detach(_ v: Modes.Item, _ g: Modes.Group, _ k: Int) { let mode = g.modes[k].id; guard let x = engine.flatMap({ e in e.sync { e.scene.modes.shown(v.id, set: g.id, mode: mode) } }) else { return }; put(x, v.id, mode) }
  /// The same from the picture at the end of a value.
  func detach(row i: Int, _ k: Int) { guard table.rows.indices.contains(i), let v = table.rows[i].item, canDetach(i, k) else { return }; finish(); detach(v, groups[table.rows[i].set], k) }
  func canDetach(_ i: Int, _ k: Int) -> Bool { guard !fixed, table.rows.indices.contains(i), let v = table.rows[i].item, !v.kind.isMotion, !groups[table.rows[i].set].library, v.values.indices.contains(k), let x = v.values[k] else { return false }; return !x.leads.isEmpty }
  /// Asks how much of a colour shows. All of it is the colour itself.
  private func fade(_ v: Modes.Item, _ k: Int, _ c: Modes.Value, _ now: Modes.Value?) {
    guard let i = table.rows.firstIndex(where: { $0.item?.id == v.id }), let g = groups.first(where: { $0.items.contains { $0.id == v.id } }), g.modes.indices.contains(k) else { return }; var was = "50"; if case .number(let d)? = now { was = Self.number(d) }
    type(was + "%", "Opacity in percent", at: table.column(k).offsetBy(dx: 0, dy: CGFloat(i) * VariableTable.tall).insetBy(dx: 8, dy: 8), in: table, always: now == nil) { [weak self] t in
      guard let d = Field.evaluate(t.replacingOccurrences(of: "%", with: "")), d >= 0, d <= 100 else { NSSound.beep(); return }; self?.put(d == 100 ? c : .formula(.tint(c, .number(d))), v.id, g.modes[k].id) } }
  /// The others of a kind to choose from, without those that would lead in a circle. `f` makes the new value.
  /// With a `use` only those that are offered for it, and the one that is followed now.
  private func follow(_ v: Modes.Item, _ k: Int, _ kind: Modes.Kind, for use: String? = nil, _ f: @escaping (GUID) -> Modes.Value) {
    let now: GUID? = use == nil ? nil : { if case .formula(let x)? = v.values.indices.contains(k) ? v.values[k] : nil, case .link(let to)? = x.tint?.percent { to } else { nil } }(), all = groups.flatMap(\.items).filter { $0.kind == kind }.map(\.id)
    let fits: Swift.Set<GUID>? = use.flatMap { use in engine.map { e in e.sync { Swift.Set(all.filter { $0 == now || e.scene.modes.offered($0, for: use) }) } } }
    guard let i = table.rows.firstIndex(where: { $0.item?.id == v.id }), let mode = groups.first(where: { $0.items.contains { $0.id == v.id } })?.modes[k].id else { return }; let links = Dictionary(groups.flatMap(\.items).map { ($0.id, $0.values.flatMap { $0?.leads ?? [] }) }, uniquingKeysWith: { a, _ in a }); var known: [GUID: Bool] = [v.id: true]
    func back(_ g: GUID, _ deep: Int) -> Bool { if let k = known[g] { return k }; guard deep < 64 else { return true }; known[g] = false; let r = links[g]?.contains { back($0, deep + 1) } ?? false; known[g] = r; return r }
    var l: [MenuEntry] = []; for g in groups.filter({ !$0.library }) + groups.filter(\.library) { let ok = g.items.filter { $0.kind == kind && !back($0.id, 0) && fits?.contains($0.id) != false }; guard !ok.isEmpty else { continue }; l.append(.header(g.name + (g.library ? ", from a library" : ""))); let at = g.items.contains { $0.id == v.id } ? k : 0; for x in ok { var e = MenuEntry(x.name, checked: x.id == now) { [weak self] in self?.put(f(x.id), v.id, mode) }; if x.values.indices.contains(at), let y = x.values[at] { if case .color(let c) = y { e.swatch = NSColor(srgbRed: c[0], green: c[1], blue: c[2], alpha: c[3]).seen(in: Desk.profile) } else if !y.leads.isEmpty { if let c = ends[x.id], c.indices.contains(at) { e.swatch = c[at]?.seen(in: Desk.profile) }; if kind != .color { e.shortcut = text(y) } } else { e.shortcut = String(text(y).prefix(24)) } }; l.append(e) } }
    guard !l.isEmpty else { board.editor.say(Refusal(fits != nil && !all.isEmpty ? "No number variable has the scope for the opacity of a color" : "There is no other variable of this kind to follow")); return }
    MenuList.show(l, from: table.column(k).offsetBy(dx: 0, dy: CGFloat(i) * VariableTable.tall), in: table, search: l.count > 8) }
  /// Shows one variable and lets its name be typed. While the list is still being read, as soon as it is there.
  func point(at id: GUID) { if read, !loading { go(id); renameItem(id) } else { then = { [weak self] in self?.go(id); self?.renameItem(id) } } }
  func go(_ id: GUID) { guard let i = groups.firstIndex(where: { $0.items.contains { $0.id == id } }) else { return }; open(i); table.chosen = (id, -1); footer(); reveal(id) }
  func menu(_ i: Int?, _ column: Int) -> [MenuEntry] {
    if fixed, i == nil { return [] }
    guard let i, table.rows.indices.contains(i) else { return set?.library == false || groups.isEmpty ? [.header("Create variable")] + kinds("") + [.separator, MenuEntry("Paste", icon: "doc.on.clipboard", shortcut: "⌘V", enabled: VariableClip.ready != nil) { [weak self] in self?.pasteVariables() }] : [] }; let r = table.rows[i], g = groups[r.set]
    if fixed { guard let v = r.item else { return [] }; table.chosen = (v.id, column); footer(); return [MenuEntry("Copy name", icon: "doc.on.doc") { [weak self] in self?.copyCell(i, -1) }] + (column >= 0 ? [MenuEntry("Copy value", icon: "doc.on.doc") { [weak self] in self?.copyCell(i, column) }] : []) + [MenuEntry("Variable details", icon: "slider.horizontal.3") { [weak self] in if let self { details(v, from: NSRect(x: 8, y: CGFloat(i) * VariableTable.tall, width: table.first - 16, height: VariableTable.tall), in: table) } }] }
    if r.head { guard !g.library, !r.path.isEmpty, query.isEmpty else { return [] }; let n = inside(r).count
      return groupMenu(r.path, g, n) { [weak self] in self?.renameGroup(r, i) } }
    guard let v = r.item else { return [] }; let l = table.several; if l.count > 1, l.contains(v.id) { return severalMenu(l) }; table.chosen = (v.id, column); footer(); let own = column >= 0 && g.modes.indices.contains(column) ? following(v, g, column) : []
    let others = [MenuEntry("Show Layers That Use It", icon: "viewfinder", enabled: tally.map { $0[v.id].onPages > 0 } ?? true) { [weak self] in self?.showUses([v.id], v.name) }, MenuEntry("Edit variable", icon: "slider.horizontal.3") { [weak self] in guard let self else { return }; self.details(v, from: NSRect(x: 8, y: CGFloat(i) * VariableTable.tall, width: self.table.first - 16, height: VariableTable.tall), in: self.table) }]
    let copy = MenuEntry("Copy", icon: "doc.on.doc", shortcut: "⌘C") { [weak self] in self?.copyVariables() }
    if g.library { return own + (own.isEmpty ? [] : [.separator]) + others + [.separator, copy] }
    return own + (own.isEmpty ? [] : [.separator]) + others + [.separator, copy, MenuEntry("Paste", icon: "doc.on.clipboard", shortcut: "⌘V", enabled: VariableClip.ready != nil) { [weak self] in self?.pasteVariables() }, .separator, MenuEntry("Rename", icon: "pencil", shortcut: "⏎") { [weak self] in self?.renameItem(v.id) }, MenuEntry("Duplicate", icon: "plus.square.on.square", shortcut: "⇧⏎") { [weak self] in self?.copy(v.id) },
      MenuEntry("New group with selection", icon: "folder.badge.plus") { [weak self] in self?.groupUp([v.id]) },
      MenuEntry("Move Up", icon: "arrow.up", shortcut: "⌥↑", enabled: neighbour(v.id, -1) != nil) { [weak self] in self?.shift(v.id, -1) }, MenuEntry("Move Down", icon: "arrow.down", shortcut: "⌥↓", enabled: neighbour(v.id, 1) != nil) { [weak self] in self?.shift(v.id, 1) }, .separator, MenuEntry("Delete variable", icon: "trash", shortcut: "⌫", destructive: true) { [weak self] in self?.remove(v.id) }] }
  func setMenu(_ i: Int) -> [MenuEntry] {
    guard groups.indices.contains(i) else { return [] }; let g = groups[i], new = MenuEntry("Create collection", icon: "plus") { [weak self] in self?.newSet() }
    let uses = [MenuEntry("Show Layers That Use It", icon: "viewfinder", enabled: tally.map { $0.ofSet(g.id).onPages > 0 } ?? true) { [weak self] in self?.showUses(Swift.Set(g.items.map(\.id)), g.name) }, MenuEntry(g.library ? "Use This File's Variables Instead…" : "Use another collection instead…", icon: "arrow.triangle.swap", enabled: groups.count > 1 && !g.items.isEmpty) { [weak self] in self?.swap(i) }, MenuEntry("Compare with another collection…", icon: "rectangle.split.2x1", enabled: groups.count > 1 && !g.items.isEmpty) { [weak self] in self?.compare(g.id) }, exportAllMenu(g)]
    guard !g.library else { return uses + [.separator, new] }; let own = groups.indices.filter { !groups[$0].library }
    return uses + [.separator, new, MenuEntry("Rename collection", icon: "pencil") { [weak self] in self?.renameSet(i) }, MenuEntry("Duplicate collection", icon: "plus.square.on.square") { [weak self] in self?.copySet(g.id) }, MenuEntry("Reorder collections", icon: "arrow.up.arrow.down", enabled: own.count > 1) { [weak self] in self?.reorder() }, .separator,
      MenuEntry("Delete collection", icon: "trash", destructive: true) { [weak self] in self?.act { try $0.delete(set: g.id) }; self?.said("Deleted “\(g.name)”") }] }
  func modeMenu(_ k: Int) -> [MenuEntry] {
    guard let g = set, query.isEmpty, g.modes.indices.contains(k) else { return [] }; if g.library { return [exportMenu(g, k)] }; let m = g.modes[k]; func move(_ t: String, _ i: String, _ to: Int) -> MenuEntry { MenuEntry(t, icon: i, enabled: g.modes.indices.contains(to) && to != k) { [weak self] in self?.act { try $0.move(mode: m.id, of: g.id, to: to) } } }
    return [MenuEntry("Rename", icon: "pencil") { [weak self] in self?.renameMode(k) }, MenuEntry("Duplicate mode", icon: "plus.square.on.square") { [weak self] in let l = Swift.Set(g.modes.map(\.name)); var n = 2; while l.contains("\(m.name) \(n)") { n += 1 }; self?.act { try $0.addMode("\(m.name) \(n)", to: g.id, from: m.id).0 } }, move("Set as default", "star", 0), move("Move column left", "arrow.left", k - 1), move("Move column right", "arrow.right", k + 1), .separator, importMenu(g, k), exportMenu(g, k), .separator, MenuEntry("Delete", icon: "trash", enabled: g.modes.count > 1, destructive: true) { [weak self] in self?.act { try $0.delete(mode: m.id, of: g.id) } }] }
  func said(_ s: String) { if let v = board.editor.root { Toast.show(s + ". ⌘Z brings \(s.contains("“") ? "it" : "them") back", .info, in: v) } }
  /// The variable above or below in the same group.
  private func neighbour(_ id: GUID, _ d: Int) -> Int? { guard let i = table.rows.firstIndex(where: { $0.item?.id == id }), table.rows.indices.contains(i + d), !table.rows[i + d].head, query.isEmpty, !groups[table.rows[i].set].library else { return nil }; return i + d }
  private func shift(_ id: GUID, _ d: Int) {
    guard let j = neighbour(id, d), let g = set else { return }; let l = g.items.map(\.id); let to = d > 0 ? table.rows[j].item!.id : l.firstIndex(of: table.rows[j].item!.id).flatMap { k in l[..<k].last { $0 != id } }; act { try $0.move([id], after: to) } }
  func copy(_ id: GUID) { make({ try $0.duplicate(id) }) { [weak self] n in self?.table.chosen = (n, -1); self?.reveal(n); self?.renameItem(n) } }
  private func remove(_ id: GUID) { let i = table.rows.firstIndex { $0.item?.id == id } ?? 0; act { try $0.delete([id]) }; then = { [weak self] in guard let self else { return }; let l = self.table.rows; if let n = (l.indices.contains(i) && !l[i].head ? l[i] : l[..<min(i, l.count)].last { !$0.head })?.item { self.table.chosen = (n.id, -1) } else { self.table.chosen = nil }; self.footer() } }

  // MARK: Keys
  /// Keys while the list has the keyboard. False: it is a menu's.
  func takes(_ e: NSEvent) -> Bool {
    let f = e.modifierFlags.intersection([.command, .option, .control, .shift]), typing = window?.firstResponder is NSText, onTable = window?.firstResponder === table
    if typing { return false }; if e.keyCode == 53 { board.closeList(); return true }; if f == .command, e.charactersIgnoringModifiers == "f" { window?.makeFirstResponder(find); return true }
    if e.charactersIgnoringModifiers?.lowercased() == "m", f == .shift { board.closeList(); return true }
    // While the list has the keyboard, no key means the layers behind it.
    if f == .command, let k = e.charactersIgnoringModifiers?.lowercased(), "acxv".contains(k), k.count == 1 { if k == "a" { table.pickAll(); footer() } else if k == "c" { copyVariables() } else if k == "v" { pasteVariables() } else { NSSound.beep() }; return true }
    if f == .command, e.charactersIgnoringModifiers == "d" { duplicateChosen(); return true }
    if f.contains(.command) || f.contains(.control), board.editor.isForLayers(e) { NSSound.beep(); return true }
    guard onTable else { return false }; if f.contains(.command) || f.contains(.control) { return false }; let c = table.chosen, free = chosen.map { !groups[$0.set].library } ?? false
    switch e.keyCode {
    case 125, 126: let d = e.keyCode == 125 ? 1 : -1; if f == .option, let c, table.more.isEmpty { shift(c.item, d) } else if f == .shift, let id = table.grow(d) { reveal(id); footer() } else if f != .shift { step(d) }
    case 123, 124: if let c, let r = chosen { table.chosen = (c.item, min(max(c.mode + (e.keyCode == 124 ? 1 : -1), -1), groups[r.set].modes.count - 1)) }
    case 36, 76: if f == .shift { duplicateChosen(); return true }; if let c, let i = table.rows.firstIndex(where: { $0.item?.id == c.item }) { if c.mode < 0 { renameItem(c.item) } else { edit(i, c.mode, swatch: true) } }
    case 51, 117: if let c, free { if table.more.isEmpty { remove(c.item) } else { removeChosen() } }
    case 48: guard let c, table.more.isEmpty else { return false }; return tab(c, f == .shift ? -1 : 1)
    default: break }
    return true }
  private func step(_ d: Int) {
    let l = table.rows; var i = table.chosen.flatMap { c in l.firstIndex { $0.item?.id == c.item } } ?? (d > 0 ? -1 : l.count); repeat { i += d } while l.indices.contains(i) && l[i].head; guard l.indices.contains(i), let v = l[i].item else { return }
    table.chosen = (v.id, table.chosen?.mode ?? -1); footer(); reveal(v.id); Spoken.say(v.name, table) }

  // MARK: For tests
  var state: String { "\(groups.count) collections, \(groups.reduce(0) { $0 + $1.items.count }) variables, showing \(table.rows.count) rows, \(head.columns) columns, picked \(table.chosen != nil)" }
  func pickFirst(_ mode: Int) -> GUID? { guard let r = table.rows.first(where: { !$0.head && cell($0, mode).color != nil && !cell($0, mode).link })?.item else { return nil }; table.chosen = (r.id, mode); footer(); return r.id }
  func search(_ s: String) { query = s; find.value = s; show() }
  func set(at i: Int) { open(i) }
  func typeIn(_ s: String) -> Bool { guard let i = inline else { return false }; i.stringValue = s; i.end(); return true }
}

/// The text field that stands in the table while something is typed there.
final class VariableEntry: NSTextField, NSTextFieldDelegate {
  /// 1 or -1 when Tab or Shift Tab ended it.
  private(set) var by = 0
  var done: (String?) -> Void = { _ in }; private var over = false, back = false, begun = false
  /// Takes the keyboard with everything selected. Only from then on does leaving it mean anything.
  func begin() { window?.makeFirstResponder(self); if currentEditor() == nil { selectText(nil) }; begun = true }
  init(_ s: String, _ help: String) { super.init(frame: .zero); stringValue = s; font = UI.font(); textColor = UI.ink; isBordered = false; focusRingType = .none; drawsBackground = false; cell?.isScrollable = true; cell?.wraps = false; delegate = self; setAccessibilityLabel(help); wantsLayer = true }
  required init?(coder: NSCoder) { nil }
  override class var cellClass: AnyClass? { get { Inset.self } set {} }
  /// Text in the middle, with some room at both ends.
  final class Inset: NSTextFieldCell {
    private func inner(_ r: NSRect) -> NSRect { let h: CGFloat = 16; return NSRect(x: r.minX + 6, y: (r.midY - h / 2).rounded(), width: max(0, r.width - 12), height: h) }
    override func drawInterior(withFrame r: NSRect, in v: NSView) { super.drawInterior(withFrame: inner(r), in: v) }
    override func edit(withFrame r: NSRect, in v: NSView, editor: NSText, delegate: Any?, event: NSEvent?) { super.edit(withFrame: inner(r), in: v, editor: editor, delegate: delegate, event: event) }
    override func select(withFrame r: NSRect, in v: NSView, editor: NSText, delegate: Any?, start: Int, length: Int) { super.select(withFrame: inner(r), in: v, editor: editor, delegate: delegate, start: start, length: length) } }
  override func draw(_ r: NSRect) { let p = NSBezierPath(roundedRect: bounds.insetBy(dx: 0.75, dy: 0.75), xRadius: 5, yRadius: 5); UI.popover.setFill(); p.fill(); UI.accent.setStroke(); p.lineWidth = 1.5; p.stroke(); super.draw(r) }
  func end() { guard !over else { return }; over = true; let t = currentEditor()?.string ?? stringValue; if currentEditor() != nil { window?.makeFirstResponder(nil) }; done(back ? nil : t) }
  func controlTextDidEndEditing(_ n: Notification) { guard begun, !over else { return }; over = true; let t = back ? nil : stringValue; DispatchQueue.main.async { [self] in done(t) } }
  func control(_ c: NSControl, textView t: NSTextView, doCommandBy s: Selector) -> Bool { if s == #selector(cancelOperation(_:)) { back = true; window?.makeFirstResponder(nil); return true }; if s == #selector(insertTab(_:)) { by = 1 } else if s == #selector(insertBacktab(_:)) { by = -1 } else if s != #selector(insertNewline(_:)) { return false }; window?.makeFirstResponder(nil); return true }
}

final class VariableHead: NSView {
  var titles: [String] = [] { didSet { needsDisplay = true } }
  var columns = 1 { didSet { needsLayout = true; needsDisplay = true } }
  var offset: CGFloat = 0 { didSet { if offset != oldValue { needsLayout = true; needsDisplay = true; subviews.compactMap { $0 as? VariableEntry }.forEach { $0.end() } } } }
  /// Modes can be added and changed here.
  var open = false { didSet { plus.isHidden = !open } }
  var drag: (NSEvent, Int) -> Void = { _, _ in }, menuFor: (Int) -> [MenuEntry] = { _ in [] }, rename: (Int) -> Void = { _ in }, add: () -> Void = {}
  private lazy var plus = Button("", icon: "plus", .ghost, help: "New variable mode") { [weak self] in self?.add() }
  private var hot: Int? { didSet { if hot != oldValue { needsDisplay = true } } }
  override var isFlipped: Bool { true }
  override func layout() { super.layout(); if plus.superview == nil { addSubview(plus) }; plus.frame = NSRect(x: bounds.width - 32, y: 8, width: 24, height: 24); if grip.superview == nil { addSubview(grip) }; grip.frame = NSRect(x: VariableTable.first(bounds.width, columns, want) - offset - 5, y: 0, width: 8, height: bounds.height) }
  /// Room the names would like, see `VariableTable.first`. The line behind them can be dragged.
  var want: CGFloat = 0 { didSet { needsLayout = true; needsDisplay = true } }; var widened: () -> Void = {}; private var start: CGFloat = 0
  private lazy var grip: Grip = { let g = Grip(across: true, "Width of the names", moved: { [weak self] d in guard let self else { return }; self.wide(self.start + d) }, reset: { [weak self] in self?.wide(nil) }); g.began = { [weak self] in guard let self else { return }; self.start = VariableTable.first(self.bounds.width, self.columns, self.want) }; g.toolTip = "Drag to make names wider. Double-click to fit"; return g }()
  private func wide(_ w: CGFloat?) { VariableTable.dragged = w; needsLayout = true; needsDisplay = true; widened() }
  func rect(_ k: Int) -> NSRect { var r = VariableTable.column(k, bounds.width, columns, want).offsetBy(dx: -offset, dy: 0); r.size.height = bounds.height; return r }
  private func at(_ e: NSEvent) -> Int? { guard open else { return nil }; let p = convert(e.locationInWindow, from: nil); return titles.indices.first { rect($0).contains(p) } }
  override func updateTrackingAreas() { trackingAreas.forEach(removeTrackingArea); addTrackingArea(NSTrackingArea(rect: bounds, options: [.mouseMoved, .mouseEnteredAndExited, .activeAlways, .inVisibleRect], owner: self)); super.updateTrackingAreas() }
  override func mouseMoved(with e: NSEvent) { hot = at(e) }
  override func mouseExited(with e: NSEvent) { hot = nil }
  override func acceptsFirstMouse(for e: NSEvent?) -> Bool { true }
  override func mouseDown(with e: NSEvent) { guard let k = at(e) else { return }; let r = rect(k); if e.clickCount == 2 { rename(k) } else if convert(e.locationInWindow, from: nil).x > r.minX + mark(k) - 4 { MenuList.show(menuFor(k), from: r, in: self) } else { drag(e, k) } }
  override func rightMouseDown(with e: NSEvent) { if let k = at(e) { ContextMenu.show(menuFor(k), at: e, in: self) } }
  private func title(_ s: String) -> NSAttributedString { let cut = NSMutableParagraphStyle(); cut.lineBreakMode = .byTruncatingTail; return NSAttributedString(string: s, attributes: [.font: UI.font(11, .semibold), .foregroundColor: UI.ink, .paragraphStyle: cut]) }
  /// Where the small arrow behind a name stands.
  private func mark(_ k: Int) -> CGFloat { min(16 + ceil(title(titles[k]).size().width) + 4, rect(k).width - 18) }
  override func draw(_ r: NSRect) {
    let a = VariableTable.first(bounds.width, columns, want), end = bounds.width - (open ? VariableTable.spare : 0); title("Name").draw(in: NSRect(x: 16 - offset, y: 12, width: a - 24, height: 16))
    for (k, t) in titles.enumerated() { let q = rect(k); guard q.minX < end else { break }; if hot == k { UI.raised.setFill(); NSRect(x: q.minX + 1, y: 0, width: min(q.width - 1, end - q.minX - 1), height: bounds.height - 1).fill(); UI.symbol("chevron.down", 8, UI.dim)?.paint(in: NSRect(x: q.minX + mark(k), y: 0, width: 12, height: bounds.height)) }
      title(t).draw(in: NSRect(x: q.minX + 16, y: 12, width: max(0, min(q.width, end - q.minX) - 36), height: 16)); UI.line.setFill(); if q.minX > 0 { NSRect(x: q.minX, y: 0, width: 1, height: bounds.height).fill() } }
    UI.line.setFill(); if open { NSRect(x: min(rect(max(titles.count, 1) - 1).maxX, end), y: 0, width: 1, height: bounds.height).fill() }; NSRect(x: 0, y: bounds.height - 1, width: bounds.width, height: 1).fill() }
  override func isAccessibilityElement() -> Bool { false }
  override func accessibilityChildren() -> [Any]? { kept(titles.indices.map { k in Part(self, .button, "Mode \(titles[k])", { [weak self] in self?.rect(k) ?? .zero }) { [weak self] in guard let self else { return }; MenuList.show(self.menuFor(k), from: self.rect(k), in: self) } }) as [Any] + (open ? [plus] : []) }
}

/// Draws only the rows in view, and asks what stands in a cell only then.
final class VariableTable: NSView {
  struct Cell { var text = "", color: NSColor?, link = false, on: Bool? }
  struct Row { var title = "", head = false, set = 0, path = "", item: Modes.Item? }
  private(set) var rows: [Row] = []; private var columns = 1, words: [String] = []
  private var hot: (row: Int, column: Int)? { didSet { if hot?.row != oldValue?.row || hot?.column != oldValue?.column { needsDisplay = true } } }
  var empty = "", cell: (Row, Int) -> Cell = { _, _ in Cell() }, uses: (GUID) -> (text: String, quiet: Bool)? = { _ in nil }, press: (NSEvent, Int, Int) -> Void = { _, _, _ in }, canDetach: (Int, Int) -> Bool = { _, _ in false }, detach: (Int, Int) -> Void = { _, _ in }, menuAt: (NSEvent, Int?, Int) -> Void = { _, _, _ in }
  /// Column -1 is the name.
  var chosen: (item: GUID, mode: Int)? { didSet { more = []; end = nil; needsDisplay = true } }
  /// Rows chosen along with it, and where a row of them ends that grows with Shift.
  private(set) var more = Set<GUID>() { didSet { if more != oldValue { needsDisplay = true } } }; private var end: GUID?
  /// Everything that is chosen, from top to bottom.
  var several: [GUID] { rows.compactMap(\.item?.id).filter { $0 == chosen?.item || more.contains($0) } }
  /// Adds a row or takes it away again. `range`: everything from the one that was chosen first up to here.
  func pick(_ id: GUID, range: Bool) {
    guard let c = chosen, let a = rows.firstIndex(where: { $0.item?.id == c.item }), let b = rows.firstIndex(where: { $0.item?.id == id }) else { chosen = (id, -1); return }
    if range { chosen = (c.item, -1); more = Set(rows[min(a, b)...max(a, b)].compactMap(\.item?.id)).subtracting([c.item]); end = id }
    else if id == c.item { let l = more; if let n = several.last(where: { $0 != id }) { chosen = (n, -1); more = l.subtracting([n]) } else { chosen = nil } }
    else if more.contains(id) { more.remove(id) } else { let l = more.union([c.item]); chosen = (id, -1); more = l } }
  func pickAll() { let l = rows.compactMap(\.item?.id); guard let f = l.first else { return }; let c = chosen.map(\.item).flatMap { l.contains($0) ? $0 : nil } ?? f; chosen = (c, -1); more = Set(l).subtracting([c]) }
  /// One row more or less with Shift and an arrow.
  func grow(_ d: Int) -> GUID? { guard let from = end ?? chosen?.item, var i = rows.firstIndex(where: { $0.item?.id == from }) else { return nil }; repeat { i += d } while rows.indices.contains(i) && rows[i].head; guard rows.indices.contains(i), let id = rows[i].item?.id else { return nil }; pick(id, range: true); return id }
  static let tall: CGFloat = 40, least: CGFloat = 140, spare: CGFloat = 40
  override var isFlipped: Bool { true }
  override var acceptsFirstResponder: Bool { true }
  override func becomeFirstResponder() -> Bool { needsDisplay = true; return true }
  override func resignFirstResponder() -> Bool { needsDisplay = true; return true }
  /// How wide the names are: as wide as somebody made them, or as wide as they need while the values keep their room.
  static func first(_ w: CGFloat, _ n: Int, _ want: CGFloat) -> CGFloat {
    if let d = dragged { return min(max(d, 120), max(w * 0.7, 190)) }; let free = w - spare - CGFloat(max(n, 1)) * least; return max(n > 2 ? 190 : max(190, w * 0.36), min(want, free, w * 0.6)).rounded() }
  static var dragged: CGFloat? = Share.store.object(forKey: "variableNames") as? CGFloat { didSet { if let d = dragged { Share.store.set(d, forKey: "variableNames") } else { Share.store.removeObject(forKey: "variableNames") } } }
  /// The room the longest names need. Only the ones with most letters are measured.
  static func wanted(_ l: [Row], words: Bool) -> CGFloat { let f: [NSAttributedString.Key: Any] = [.font: UI.font(11, words ? .medium : .regular)]; return 90 + ceil(l.lazy.filter { !$0.head }.map(\.title).sorted { $0.count > $1.count }.prefix(8).map { NSAttributedString(string: $0, attributes: f).size().width }.max() ?? 0) }
  var want: CGFloat = 0
  /// `w` is how much is in view. With many modes the table is wider than that.
  static func column(_ k: Int, _ w: CGFloat, _ n: Int, _ want: CGFloat) -> NSRect { let a = first(w, n, want), s = max(least, (w - a - spare) / CGFloat(max(n, 1))); return NSRect(x: a + CGFloat(k) * s, y: 0, width: s, height: tall) }
  private var room: CGFloat { enclosingScrollView?.contentView.bounds.width ?? bounds.width }
  var first: CGFloat { Self.first(room, columns, want) }
  func column(_ k: Int) -> NSRect { Self.column(k, room, columns, want) }
  func set(_ r: [Row], columns: Int, words: [String]) { rows = r; self.columns = columns; self.words = words; hot = nil; resize() }
  func resize() { let c = enclosingScrollView?.contentView.bounds.size ?? .zero; setFrameSize(NSSize(width: max(c.width, column(columns - 1).maxX + Self.spare), height: max(CGFloat(rows.count) * Self.tall + 6, c.height))); needsDisplay = true }
  private func spot(_ e: NSEvent) -> (row: Int, column: Int)? { let p = convert(e.locationInWindow, from: nil), i = Int(p.y / Self.tall); guard p.y >= 0, rows.indices.contains(i) else { return nil }; if rows[i].head || p.x < first { return (i, -1) }; let n = rows[i].item?.values.count ?? 0; return (0..<n).first { column($0).minX <= p.x && p.x < column($0).maxX }.map { (i, $0) } }
  override func updateTrackingAreas() { trackingAreas.forEach(removeTrackingArea); addTrackingArea(NSTrackingArea(rect: bounds, options: [.mouseMoved, .mouseEnteredAndExited, .activeAlways, .inVisibleRect], owner: self)); super.updateTrackingAreas() }
  override func mouseMoved(with e: NSEvent) { hot = spot(e); onCut = hot.map { onCutter(e, $0) } == true; if onCut { Tooltip.schedule("Detach alias", for: cutter(hot!.row, hot!.column), in: self); return }; let r = hot.flatMap { rows[$0.row].item }; let help = r.map { [cramped(hot!.row) ? $0.name : "", $0.note, uses($0.id).map { $0.quiet ? "Nothing uses it" : $0.text.isEmpty ? "" : "Used by \($0.text) \($0.text == "1" ? "layer" : "layers")" } ?? ""].filter { !$0.isEmpty }.joined(separator: "\n") } ?? ""; if hot?.column == -1, !help.isEmpty { Tooltip.schedule(help, for: NSRect(x: 0, y: CGFloat(hot!.row) * Self.tall, width: first, height: Self.tall), in: self) } else { Tooltip.hide() } }
  /// A name that doesn't fit is told in full.
  private var onCut = false { didSet { if onCut != oldValue { needsDisplay = true } } }
  private func cramped(_ i: Int) -> Bool { 56 + NSAttributedString(string: rows[i].title, attributes: [.font: UI.font(11)]).size().width > first }
  override func mouseExited(with e: NSEvent) { hot = nil; onCut = false; Tooltip.hide() }
  override func acceptsFirstMouse(for e: NSEvent?) -> Bool { true }
  /// The picture at the end of a value that comes from another variable. https://help.figma.com/hc/en-us/articles/15145852043927
  func cutter(_ i: Int, _ k: Int) -> NSRect { let q = column(k); return NSRect(x: q.maxX - 32, y: CGFloat(i) * Self.tall + 8, width: 24, height: 24) }
  private func onCutter(_ e: NSEvent, _ s: (row: Int, column: Int)) -> Bool { s.column >= 0 && cutter(s.row, s.column).contains(convert(e.locationInWindow, from: nil)) && canDetach(s.row, s.column) }
  override func mouseDown(with e: NSEvent) { if let s = spot(e), onCutter(e, s) { Tooltip.hide(); detach(s.row, s.column) } else if let s = spot(e) { press(e, s.row, s.column) } else { chosen = nil; window?.makeFirstResponder(self) } }
  override func rightMouseDown(with e: NSEvent) { let s = spot(e); menuAt(e, s?.row, s?.column ?? -1) }
  static func icon(_ k: Modes.Kind) -> String { VariableList.everyKind.first { $0.kind == k }?.icon ?? "number" }
  override func draw(_ dirty: NSRect) {
    let cut = NSMutableParagraphStyle(); cut.lineBreakMode = .byTruncatingTail; let lit = window?.firstResponder === self, wide = first
    func write(_ s: String, _ q: NSRect, _ c: NSColor, _ w: NSFont.Weight = .regular, _ size: CGFloat = 11, mark: Bool = false) { guard q.width > 8 else { return }; let t = NSMutableAttributedString(string: s.prefix(200).split(whereSeparator: \.isNewline).joined(separator: " "), attributes: [.font: UI.font(size, w), .foregroundColor: c, .paragraphStyle: cut])
      if mark { let n = t.string as NSString; for w in words { let f = n.range(of: w, options: .caseInsensitive); if f.location != NSNotFound { t.addAttributes([.foregroundColor: UI.accent, .font: UI.font(size, .semibold)], range: f) } } }; t.draw(in: NSRect(x: q.minX, y: q.midY - 8, width: q.width, height: 16)) }
    guard !rows.isEmpty else { write(empty, NSRect(x: 16, y: 6, width: bounds.width - 28, height: 28), UI.dim); return }
    for i in max(0, Int(dirty.minY / Self.tall))..<max(0, min(rows.count, Int(dirty.maxY / Self.tall) + 1)) where rows.indices.contains(i) {
      let r = rows[i], y = CGFloat(i) * Self.tall; UI.line.setFill(); NSRect(x: 0, y: y + Self.tall - 1, width: bounds.width, height: 1).fill()
      guard let v = r.item else { write(r.title, NSRect(x: 16, y: y + 4, width: bounds.width - 32, height: Self.tall - 4), UI.ink, .semibold); continue }
      let over = hot?.row == i, mine = chosen?.item == v.id || more.contains(v.id); if over || mine { (mine ? UI.tint : UI.field).setFill(); NSRect(x: 0, y: y, width: bounds.width, height: Self.tall - 1).fill() }
      func box(_ q: NSRect, _ k: Int) { guard mine, more.isEmpty, chosen?.mode == k, lit else { return }; let p = NSBezierPath(rect: NSRect(x: q.minX + 1.5, y: q.minY + 0.5, width: q.width - 2, height: q.height - 2)); UI.brand.setStroke(); p.lineWidth = 1; p.stroke() }
      UI.symbol(Self.icon(v.kind), 12, UI.ink)?.paint(in: NSRect(x: 13, y: y, width: 24, height: Self.tall)); write(r.title, NSRect(x: 44, y: y, width: wide - 52 - (over ? 24 : 0), height: Self.tall), UI.ink, mark: true)
      if over { UI.symbol("slider.horizontal.3", 12, hot?.column == -1 ? UI.ink : UI.dim)?.paint(in: NSRect(x: wide - 32, y: y, width: 24, height: Self.tall)) }; box(NSRect(x: -1, y: y, width: wide + 1, height: Self.tall), -1)
      for k in v.values.indices { let q = column(k).offsetBy(dx: 0, dy: y); guard q.intersects(dirty) else { continue }; let c = cell(r, k); UI.line.setFill(); NSRect(x: q.minX, y: y, width: 1, height: Self.tall).fill(); box(q, k); var x = q.minX + 16
        if let s = c.color?.seen { let b = NSRect(x: x, y: q.midY - 8, width: 16, height: 16), p = NSBezierPath(roundedRect: b, xRadius: 3, yRadius: 3), e = NSBezierPath(roundedRect: b.insetBy(dx: 0.5, dy: 0.5), xRadius: 2.5, yRadius: 2.5); Checker.draw(under: s, p, b); s.setFill(); p.fill(); UI.popoverEdge.setStroke(); e.stroke(); x += 24 }
        if let on = c.on { let b = NSRect(x: x, y: q.midY - 8, width: 28, height: 16); (on ? UI.brand : UI.track).setFill(); NSBezierPath(roundedRect: b, xRadius: 8, yRadius: 8).fill(); UI.knob.setFill(); NSBezierPath(ovalIn: NSRect(x: on ? b.maxX - 14 : b.minX + 2, y: b.minY + 2, width: 12, height: 12)).fill(); x += 36 }
        let cuts = over && hot?.column == k && canDetach(i, k); if cuts { let u = cutter(i, k); (onCut ? UI.raisedHover : UI.field).setFill(); NSBezierPath(roundedRect: u, xRadius: UI.radius, yRadius: UI.radius).fill(); UI.symbol("tern.detach", 12, UI.ink)?.paint(in: u) }
        if c.link { let w = min(ceil(NSAttributedString(string: c.text, attributes: [.font: UI.font(11)]).size().width) + 12, q.maxX - x - (cuts ? 38 : 8)), b = NSRect(x: x + 0.5, y: q.midY - 9.5, width: max(w, 20), height: 19), p = NSBezierPath(roundedRect: b, xRadius: UI.radius, yRadius: UI.radius); UI.popover.setFill(); p.fill(); UI.line.setStroke(); p.stroke(); write(c.text, b.insetBy(dx: 5.5, dy: 0), UI.ink, mark: true) }
        else { write(c.text, NSRect(x: x, y: y, width: q.maxX - x - 6, height: Self.tall), UI.ink, mark: true) } }
      let end = column(max(v.values.count, 1) - 1).maxX; if end < bounds.width - 1 { UI.line.setFill(); NSRect(x: end, y: y, width: 1, height: Self.tall).fill() } } }
  override func isAccessibilityElement() -> Bool { true }
  override func accessibilityRole() -> NSAccessibility.Role? { .list }
  override func accessibilityLabel() -> String? { "Variables" }
  /// Opens a value, and the menu of a row, without a mouse.
  var open: (Int, Int) -> Void = { _, _ in }, menuFor: (Int, Int) -> [MenuEntry] = { _, _ in [] }
  /// The rows in view: the name, then the value of each mode.
  override func accessibilityChildren() -> [Any]? {
    let a = max(0, Int(visibleRect.minY / Self.tall)), b = min(rows.count, Int(visibleRect.maxY / Self.tall) + 1); guard a < b else { return [] }; var out: [Part] = []
    for i in a..<b { let r = rows[i], y = CGFloat(i) * Self.tall; func menu(_ k: Int, _ q: @escaping () -> NSRect) -> () -> Void { { [weak self] in guard let self, self.rows.indices.contains(i) else { return }; let l = self.menuFor(i, k); if !l.isEmpty { MenuList.show(l, from: q(), in: self) } } }
      let name = { [weak self] in NSRect(x: 0, y: y, width: self?.first ?? 0, height: Self.tall) }; guard let v = r.item else { out.append(Part(self, .staticText, r.title, name, menu: menu(-1, name)) {}); continue }
      out.append(Part(self, .button, r.title, value: v.values.indices.map { cell(r, $0).text }.joined(separator: ", "), name, menu: menu(-1, name)) { [weak self] in guard let self, self.rows.indices.contains(i) else { return }; self.chosen = (v.id, -1); self.window?.makeFirstResponder(self) })
      for k in v.values.indices { let q = { [weak self] in self?.column(k).offsetBy(dx: 0, dy: y) ?? .zero }; out.append(Part(self, .button, "\(r.title), value \(k + 1)", value: cell(r, k).text, q, menu: menu(k, q)) { [weak self] in guard let self, self.rows.indices.contains(i) else { return }; self.chosen = (v.id, k); self.open(i, k) }) } }
    return kept(out) }
}

/// The lines between the parts of the window.
final class VariableLines: NSView {
  var side: CGFloat = 0, foot: CGFloat = 0; override var isFlipped: Bool { true }
  override func hitTest(_ p: NSPoint) -> NSView? { nil }
  override func draw(_ r: NSRect) { UI.line.setFill(); NSRect(x: 1, y: 39, width: bounds.width - 2, height: 1).fill(); if side > 0 { NSRect(x: side, y: 1, width: 1, height: bounds.height - 2).fill() }; if foot > 0 { NSRect(x: side == 0 ? 1 : side, y: bounds.height - foot, width: bounds.width - side - 1, height: 1).fill() } }
}
