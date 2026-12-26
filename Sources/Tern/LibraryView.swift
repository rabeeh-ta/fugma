import AppKit
import FigCodec

/// Small pictures of components, made only for rows in view and dropped when they scroll away.
final class Thumbs {
  private let engine: Engine, lock = NSLock(), cache = NSCache<NSNumber, CGImage>(), side: CGFloat; private var wanted = Set<Int>(), asked = Set<Int>(), made = 0
  var arrived: () -> Void = {}
  init(_ e: Engine, side: CGFloat = 88) { engine = e; self.side = side; cache.countLimit = 160 }
  private func isWanted(_ i: Int) -> Bool { lock.lock(); defer { lock.unlock() }; return wanted.contains(i) }
  func want(_ list: [Int]) {
    lock.lock(); wanted = Set(list); lock.unlock()
    for i in list where cache.object(forKey: i as NSNumber) == nil && asked.insert(i).inserted {
      // Building and drawing wait behind the canvas, and give way to the main thread between layers.
      engine.run(urgent: false) { [weak self, engine] in
        guard let self, self.isWanted(i), let n = try? engine.scene.layer(engine.scene.starting(with: i)), let s = n.p.size, s.width > 0, s.height > 0 else { return self?.done(i, nil) ?? () }
        let r = CGRect(origin: .zero, size: s).applying(n.p.transform ?? .identity)
        engine.tile(n, r, scale: min(side / max(r.width, r.height), 2), live: { [weak self] in self?.isWanted(i) ?? false }) { [weak self] out in
          switch out { case .draft: break; case .final(let im): self?.done(i, im); case .cancelled: self?.done(i, nil) }
          _ = n }
      }
    }
  }
  private func done(_ i: Int, _ im: CGImage?) {
    if let im { cache.setObject(im, forKey: i as NSNumber); made += 1; if made % 80 == 0 { engine.run(urgent: false) { [engine] in engine.scene.trim() } } }   // forget the records read for them
    DispatchQueue.main.async { self.asked.remove(i); if im != nil { self.arrived() } }
  }
  /// Work queued on the engine was dropped, so it may be asked for again.
  func forget() { asked = [] }
  func larger() -> Thumbs { Thumbs(engine, side: 176) }
  func picture(_ i: Int) -> CGImage? { cache.object(forKey: i as NSNumber) }
}

/// Everything the library panel shows for one file. Kept with the file's tab.
final class LibraryData { var components: [Library.Component] = [], library = Library(), thumbs: Thumbs?, large: Thumbs?, named = false, ready = false, revision = -1, uses: ComponentUses?, unused = Set<Int>(), counts: [Int: Int] = [:], notes: [Int: String] = [:], recent: [Int] = [], open = Set<String>(), begun = false }

/// Components, and the file's colours, text styles and variables. Click a component to read about it and try it, a value to copy it.
final class LibraryView: NSView {
  enum Mode { case components, styles }
  var mode = Mode.components { didSet { if mode != oldValue { find.value = ""; query = "" }; find.placeholder = mode == .components ? "Search components" : "Search styles and variables"; title.stringValue = mode == .components ? "Assets" : "Styles"; show(); box.top() } }
  var data: LibraryData? { didSet { data?.thumbs?.arrived = { [weak self] in self?.box.list.needsDisplay = true }; show() } }
  var pages: [String] = [], go: (Int) -> Void = { _ in }
  /// Dropped somewhere in the window, and put in the middle of the view.
  var drop: ((Int, NSPoint) -> Void)?, insert: (Int) -> Void = { _ in }
  /// The window with all about a component, beside its row.
  var open: (Library.Component, NSView, NSRect) -> Void = { _, _, _ in }
  /// Pictures side by side instead of a list.
  private var asGrid: Bool { get { Share.store.bool(forKey: "libraryPictures") } set { Share.store.set(newValue, forKey: "libraryPictures") } }
  private var look: Button!
  private var thumbs: Thumbs? { guard asGrid, mode == .components, let d = data else { return data?.thumbs }; if d.large == nil { d.large = d.thumbs?.larger(); d.large?.arrived = { [weak self] in self?.box.list.needsDisplay = true } }; return d.large }
  private func turn(grid: Bool) { guard grid != asGrid else { return }; asGrid = grid; if !grid { data?.large = nil }; show(); box.top() }
  /// Sections, frames and the parts of a name as folders, or all of a page in one row.
  private var folders: Bool { get { !Share.store.bool(forKey: "libraryFlat") } set { Share.store.set(!newValue, forKey: "libraryFlat") } }
  /// https://help.figma.com/hc/en-us/articles/360039150173
  private func settings() -> [MenuEntry] {
    [MenuEntry("Show as grid", icon: "square.grid.2x2", checked: asGrid) { [weak self] in self?.turn(grid: true) }, MenuEntry("Show as list", icon: "list.bullet", checked: !asGrid) { [weak self] in self?.turn(grid: false) }, .separator,
      MenuEntry("Show sub-folders", icon: "folder", checked: folders) { [weak self] in guard let self else { return }; folders.toggle(); show(); box.top() }] }
  private let find = Field(icon: "magnifyingglass", numeric: false, help: "Find in this list"), box = QuickScroll()
  private enum Line { case head(String, String), folder(path: String, name: String, count: Int, deep: Int, open: Bool), part(Library.Component, String, Int), value(Library.Style, String) }
  private var lines: [Line] = [], query = ""; var editor: (() -> Editor?)?, unusedOnly = false; private var styleEnd = 0, gridEnd = 0
  private var opened: Set<String> { get { data?.open ?? [] } set { data?.open = newValue } }
  private func count(_ c: Library.Component) -> String { data?.uses == nil ? "" : data!.counts[c.node].map { $0 == 1 ? "1 instance" : "\($0.formatted()) instances" } ?? "No instances" }
  private func unused(_ c: Library.Component) -> Bool { data?.unused.contains(c.node) == true }
  /// Keeps the last few components that were put on a page.
  func used(_ i: Int) { guard let d = data else { return }; d.recent.removeAll { $0 == i }; d.recent.insert(i, at: 0); d.recent = Array(d.recent.prefix(6)); show() }
  private var short: NSLayoutConstraint!; private let title = label("Assets", 13, UI.ink, .semibold)
  override var isFlipped: Bool { true }
  init() {
    super.init(frame: .zero); look = Button("", icon: "slider.horizontal.3", .ghost, help: "Assets settings") { [weak self] in guard let self else { return }; MenuList.show(settings(), from: look.bounds, in: look) }
    find.typed = { [weak self] in self?.query = $0; self?.show(); self?.box.top() }
    for v in [title, find, look, box] as [NSView] { v.translatesAutoresizingMaskIntoConstraints = false; addSubview(v) }
    short = find.trailingAnchor.constraint(equalTo: trailingAnchor, constant: -44)
    NSLayoutConstraint.activate([title.leadingAnchor.constraint(equalTo: leadingAnchor, constant: 16), title.centerYAnchor.constraint(equalTo: topAnchor, constant: 23), find.topAnchor.constraint(equalTo: topAnchor, constant: 44), find.leadingAnchor.constraint(equalTo: leadingAnchor, constant: 16), short, look.centerYAnchor.constraint(equalTo: find.centerYAnchor), look.trailingAnchor.constraint(equalTo: trailingAnchor, constant: -10), look.widthAnchor.constraint(equalToConstant: UI.height),
      box.topAnchor.constraint(equalTo: find.bottomAnchor, constant: 8), box.leadingAnchor.constraint(equalTo: leadingAnchor), box.trailingAnchor.constraint(equalTo: trailingAnchor), box.bottomAnchor.constraint(equalTo: bottomAnchor)])
    let l = box.list; l.name = "Assets"; l.make = { [weak self] in self?.row($0) ?? QuickRow() }; l.act = { [weak self] in self?.act($0) }
    l.help = { [weak self] i in guard let self, self.lines.indices.contains(i) else { return nil }; switch self.lines[i] { case .part(let c, _, _): return "\(c.name). Click for details. Drag it onto the page for an instance. Hold ⌥ to swap the instance under it, ⌥⌘ for one inside a frame"; case .folder(_, _, _, _, let open): return open ? "Close this folder" : "Open this folder"; case .value(let s, _): return i >= self.styleEnd && i < self.gridEnd ? "Use these guides on the selected frame" : "Copy \(self.words(s.value))"; case .head: return nil } }
    l.press = { [weak self, weak l] e, i in guard let self, let l, self.lines.indices.contains(i) else { return }; if case .part(let c, _, _) = self.lines[i] { self.press(e, c, i, l) { self.act(i) } } else { self.act(i) } }
    l.menuAt = { [weak self, weak l] e, i in guard let self, let l, let i, self.lines.indices.contains(i) else { return }
      if case .value(let s, _) = self.lines[i], i >= self.styleEnd, i < self.gridEnd { self.editor?()?.styleMenu(s, .grid, e, l) {}; return }
      if case .value(let s, _) = self.lines[i] { let k: StyleKind; switch s.value { case .text: k = .text; case .effect: k = .effect; case .color, .gradient, .image: k = .fill; default: return }; if i < self.styleEnd { self.editor?()?.styleMenu(s, k, e, l) {} }; return }
      guard case .part(let c, _, _) = self.lines[i] else { return }; let e2 = self.editor?(), copy = e2?.picked.contains { $0.p.type == "INSTANCE" } == true
      ContextMenu.show(Editor.lookEntries(e2, [MenuEntry("Insert instance") { [weak self] in self?.insert(c.node) }, MenuEntry("Swap instance", enabled: copy) { [weak self] in self?.used(c.node); e2?.swapPicked(c.node) }, MenuEntry("Go to main component") { [weak self] in self?.go(c.node) }, .separator, MenuEntry("Replace every use…") { e2?.replaceUses(of: c.node) }, .separator, MenuEntry("Show Unused Only", checked: self.unusedOnly) { [weak self] in self?.unusedOnly.toggle(); self?.show() }]), at: e, in: l) }
    l.showing = { [weak self] r in guard let self, let t = self.thumbs else { return }; t.want(r.compactMap { i in if self.lines.indices.contains(i), case .part(let c, _, _) = self.lines[i] { return c.picture }; return nil }) }
  }
  required init?(coder: NSCoder) { nil }
  func words(_ v: Library.Value) -> String {
    func hex(_ c: [CGFloat]) -> String { "#" + ColorField.hex(NSColor(srgbRed: c[0], green: c[1], blue: c[2], alpha: 1)) }
    switch v {
    case .color(let c, let a): return hex(c) + (a < 0.995 ? " \(Field.text(Double(a) * 100))%" : "")
    case .gradient(let s): return s.map(hex).joined(separator: " → ")
    case .text(let f, let st, let size, let line): return "\(f) \(st) \(Field.text(Double(size)))" + (line.isEmpty ? "" : "/\(line)")
    case .effect(let s): return s.isEmpty ? "None" : s
    case .number(let n): return Field.text(n)
    case .string(let s): return s
    case .bool(let b): return b ? "True" : "False"
    case .image: return "Image" }
  }
  private func row(_ i: Int) -> QuickRow {
    guard lines.indices.contains(i) else { return QuickRow() }; let w = FileSearch.split(query)
    switch lines[i] {
    case .head(let a, let b): return QuickRow(title: a, detail: b)
    case .folder(_, let n, let k, let deep, let open): return QuickRow(title: n, detail: "\(k)", icon: open ? "chevron.down" : "chevron.right", inset: CGFloat(deep) * 12)
    // In a folder it is plain where a component lives.
    case .part(let c, let n, let deep): return QuickRow(title: n, detail: [c.variants > 0 ? "\(c.variants) variants" : deep > 0 && folders ? "" : c.place, count(c)].filter { !$0.isEmpty }.joined(separator: " · "), inset: asGrid ? 0 : CGFloat(max(deep - 1, 0)) * 12, words: w, picture: thumbs?.picture(c.picture), card: true)
    case .value(let s, let name):
      var q = QuickRow(title: name, detail: words(s.value), words: w)
      switch s.value { case .color(let c, let a): q.swatch = NSColor(srgbRed: c[0], green: c[1], blue: c[2], alpha: a).seen(in: Desk.profile); case .gradient(let g): q.swatch = g.first.map { NSColor(srgbRed: $0[0], green: $0[1], blue: $0[2], alpha: 1).seen(in: Desk.profile) }
        case .text: q.icon = "character"; case .effect: q.icon = "square.on.square"; case .number: q.icon = "number"; case .string: q.icon = "text.quote"; case .bool: q.icon = "switch.2"; case .image: q.icon = "photo" }
      return q }
  }
  private func act(_ i: Int) {
    guard lines.indices.contains(i) else { return }
    switch lines[i] { case .part(let c, _, _): open(c, box.list, box.list.rect(i)); case .folder(let p, _, _, _, let on): if on { opened.remove(p) } else { opened.insert(p) }; show(); case .value(let s, _) where i >= styleEnd && i < gridEnd && editor?()?.canTakeGrid == true: editor?()?.follow(grid: s.id)
    case .value(let s, _): Share.board.clearContents(); Share.board.setString(words(s.value), forType: .string); box.list.flash(i); case .head: break }
  }
  func show() {
    look.isHidden = mode != .components; short.constant = look.isHidden ? -16 : -44; let grid = asGrid && mode == .components
    lines = []; let w = FileSearch.split(query); func ok(_ s: String) -> Bool { w.allSatisfy { s.localizedCaseInsensitiveContains($0) } }
    guard let d = data, mode == .components ? d.named : d.ready else { box.list.empty = "Reading the file…"; box.list.set([]); return }
    var tall: [CGFloat] = []
    if mode == .components {
      let list = d.components.filter { c in (ok(c.name) || !w.isEmpty && ok(c.name + " " + (d.notes[c.node] ?? ""))) && (!unusedOnly || unused(c)) }
      if unusedOnly { lines.append(.head("Not used in this file", "\(list.count)")) }
      if w.isEmpty, !unusedOnly { let l = d.recent.compactMap { i in d.components.first { $0.node == i } }; if !l.isEmpty { lines.append(.head("Used last", "\(l.count)")); lines += l.map { .part($0, $0.name, 0) } } }
      func title(_ p: Int) -> String { pages.indices.contains(p) ? pages[p] : "" }
      // Pages in the order of their names, whatever their order in the file, and each one closed until somebody opens it. A single page is open.
      let home = Dictionary(grouping: list, by: \.page), order = home.keys.sorted { let c = title($0).localizedStandardCompare(title($1)); return c == .orderedSame ? $0 < $1 : c == .orderedAscending }
      if !d.begun, !d.components.isEmpty { d.begun = true; let l = Set(d.components.map(\.page)); if l.count == 1 { d.open.insert("\(l.first!)") } }
      for p in order { let l = home[p]!
        if !w.isEmpty || unusedOnly { lines.append(.head(title(p), "\(l.count)")); lines += l.map { .part($0, $0.name, 0) }; continue }
        let on = d.open.contains("\(p)"); lines.append(.folder(path: "\(p)", name: title(p), count: l.count, deep: 0, open: on)); guard on else { continue }
        lines += PartShelf.lines(l, page: p, open: d.open, folders: folders).map { x in switch x { case .folder(let p, let n, let k, let d, let o): return .folder(path: p, name: n, count: k, deep: d + 1, open: o); case .part(let c, let n, let d): return .part(c, n, d + 1) } } }
      box.list.empty = unusedOnly && d.uses == nil ? "Counting…" : unusedOnly ? "Every component is used." : d.components.isEmpty ? "This file has no components." : "No component with that name."
    } else {
      func section(_ t: String, _ l: [Library.Style]) {
        let m = l.filter { ok($0.name) || ok(words($0.value)) }; guard !m.isEmpty else { return }; lines.append(.head(t, "\(m.count)"))
        lines += m.map { .value($0, $0.name.split(separator: "/").suffix(2).map { $0.trimmingCharacters(in: .whitespaces) }.joined(separator: " / ")) } }
      section("Colors", d.library.colors); section("Text styles", d.library.texts); section("Effects", d.library.effects); styleEnd = lines.count; section("Layout guides", d.library.grids); gridEnd = lines.count
      for v in d.library.variables { section(v.modes > 1 ? "\(v.name) · \(v.mode)" : v.name, v.items) }
      box.list.empty = d.library.colors.isEmpty && d.library.texts.isEmpty && d.library.variables.isEmpty ? "This file has no styles or variables." : "Nothing with that name."
    }
    tall = lines.map { l in switch l { case .head, .folder: return 28; case .part: return 52; case .value(let s, _): switch s.value { case .text, .effect, .gradient: return 40; default: return 28 } } }
    // Long values go under the name; short ones sit at the right.
    box.list.below = { [weak self] i in guard let self, self.lines.indices.contains(i) else { return false }; if case .value(let s, _) = self.lines[i] { switch s.value { case .text, .effect, .gradient: return true; default: return false } }; if case .folder = self.lines[i] { return false }; return true }
    let tiles = lines.map { l in if grid, case .part = l { return true }; return false }
    box.list.set(lines.map { if case .head = $0 { return .header }; return .item }, heights: { tall[$0] }, tiles: grid ? { tiles[$0] } : nil)
  }
}
