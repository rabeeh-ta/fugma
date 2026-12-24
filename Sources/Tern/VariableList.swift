import AppKit
import FigCodec

/// The file's variables: sets at the left, then every variable with its value in each mode. Everything is changed where it stands.
final class VariableList: NSView {
  unowned let board: ModeBoard; private(set) weak var engine: Engine?
  private let find = Field(icon: "magnifyingglass", numeric: false, help: "Find a variable by name or value"), left = QuickScroll(), foot = NSView(), start0 = NSStackView()
  let table = VariableTable(), scroll = PanelScroll(), head = VariableHead()
  private(set) var groups: [Modes.Group] = [], at = 0, query = ""; /// Names of what links lead to, and the colours they end at, read together with the list.
  private(set) var names: [GUID: String] = [:], ends: [GUID: [NSColor?]] = [:]
  /// Sets at the left under their two headings: nil is a heading. Then how much everything is used, once it has been counted.
  private var lines: [Int?] = []; var tally: UseTally?, counting = false, countAgain = false
  private var loading = false, stale = false, read = false, wanted: GUID?, then: (() -> Void)?, inline: VariableEntry?, trial: (id: GUID, mode: Int, color: NSColor)?, shownFoot = ""
  /// How long the last list took to put on screen, for tests.
  private(set) var took = (read: 0.0, shown: 0.0)
  private static let side: CGFloat = 212, top: CGFloat = 38, bottom: CGFloat = 48
  override var isFlipped: Bool { true }
  init(_ b: ModeBoard, _ e: Engine, frame f: NSRect) {
    board = b; engine = e; super.init(frame: f); wantsLayer = true; let s = NSShadow(); s.shadowBlurRadius = 24; s.shadowOffset = NSSize(width: 0, height: -6); s.shadowColor = NSColor.black.withAlphaComponent(0.28); shadow = s
    let surface = Surface(frame: bounds); surface.autoresizingMask = [.width, .height]; addSubview(surface); let w = bounds.width, h = bounds.height, x0 = Self.side + 1
    let t = label("Variables", 12, UI.ink, .semibold); t.frame = NSRect(x: 12, y: 11, width: 90, height: 16); let x = Button("", icon: "xmark", .ghost, size: .compact, help: "Close (Esc)") { [weak b] in b?.closeList() }; x.frame = NSRect(x: w - 32, y: 8, width: 22, height: 22)
    find.frame = NSRect(x: Self.side + 10, y: 5, width: min(280, w - Self.side - 60), height: 28); find.placeholder = "Find a variable"; find.typed = { [weak self] in self?.query = $0; self?.show() }
    left.frame = NSRect(x: 0, y: Self.top + 4, width: Self.side, height: h - Self.top - 8 - Self.bottom); head.frame = NSRect(x: x0, y: Self.top, width: w - x0 - 1, height: 28)
    let more = Button("Create collection", icon: "plus", .ghost, help: "Create a collection of variables, with modes of its own") { [weak self] in self?.newSet() }; more.frame = NSRect(x: 8, y: h - Self.bottom + 9, width: 88, height: 28)
    var place: Button!; place = Button("", icon: "ellipsis", .ghost, help: "Open or save variables as a JSON file") { [weak self] in guard let self else { return }; MenuList.show(self.fileMenu(), from: place.bounds, in: place) }; let files = place!; files.frame = NSRect(x: Self.side - 36, y: h - Self.bottom + 9, width: 28, height: 28)
    scroll.frame = NSRect(x: x0, y: Self.top + 28, width: w - x0 - 1, height: h - Self.top - 28 - Self.bottom); scroll.documentView = table; scroll.hasVerticalScroller = true; scroll.verticalScroller = SlimScroller(); scroll.hasHorizontalScroller = true; scroll.scrollerStyle = .overlay; scroll.drawsBackground = false; scroll.automaticallyAdjustsContentInsets = false
    foot.frame = NSRect(x: x0, y: h - Self.bottom, width: w - x0 - 1, height: Self.bottom - 1)
    for v in [t, x, find, left, more, files, head, scroll, foot] as [NSView] { addSubview(v) }
    let l = left.list; l.name = "Collections"; l.empty = ""; l.rowHeight = 42; l.below = { [weak self] in self?.group(at: $0) != nil }
    l.make = { [weak self] i in guard let self, self.lines.indices.contains(i) else { return QuickRow() }; guard let k = self.lines[i], self.groups.indices.contains(k) else { return QuickRow(title: i == 0 && self.groups.contains { !$0.library } ? "In this file" : "From libraries") }
      return QuickRow(title: self.groups[k].name, detail: self.brief(self.groups[k]), checked: k == self.at && self.query.isEmpty, dim: self.tally?.ofSet(self.groups[k].id).none ?? false) }
    l.act = { [weak self] i in if let k = self?.group(at: i) { self?.open(k) } }; l.help = { [weak self] i in guard let self, let k = self.group(at: i) else { return nil }; return self.told(self.groups[k]) }
    l.press = { [weak self] e, i in guard let self, let k = self.group(at: i) else { return }; if e.clickCount == 2 { self.renameSet(k) } else { self.open(k); self.dragSet(e, k) } }
    l.menuFor = { [weak self] i in self?.group(at: i).map { self?.setMenu($0) ?? [] } ?? [] }; l.menuAt = { [weak self] e, i in guard let self else { return }; ContextMenu.show(i.flatMap(self.group(at:)).map(self.setMenu) ?? [MenuEntry("Create collection", icon: "plus") { [weak self] in self?.newSet() }] + self.fileMenu(), at: e, in: self.left.list) }
    table.press = { [weak self] e, r, c in self?.pressed(e, r, c) }; table.menuAt = { [weak self] e, r, c in guard let self else { return }; let l = self.menu(r, c); if !l.isEmpty { ContextMenu.show(l, at: e, in: self.table) } }
    head.menuFor = { [weak self] i in self?.modeMenu(i) ?? [] }; head.rename = { [weak self] in self?.renameMode($0) }; head.add = { [weak self] in self?.newMode() }; head.drag = { [weak self] in self?.dragMode($0, $1) }; head.widened = { [weak self] in guard let self else { return }; self.finish(); self.table.resize(); self.slid() }; table.open = { [weak self] i, k in self?.edit(i, k, swatch: true) }; table.menuFor = { [weak self] i, k in self?.menu(i, k) ?? [] }; table.uses = { [weak self] in self?.told(variable: $0) }
    scroll.contentView.postsBoundsChangedNotifications = true; NotificationCenter.default.addObserver(self, selector: #selector(slid), name: NSView.boundsDidChangeNotification, object: scroll.contentView)
    start0.orientation = .vertical; start0.spacing = 12; start0.isHidden = true; start0.translatesAutoresizingMaskIntoConstraints = false; addSubview(start0); NSLayoutConstraint.activate([start0.centerXAnchor.constraint(equalTo: scroll.centerXAnchor), start0.centerYAnchor.constraint(equalTo: scroll.centerYAnchor)])
    setAccessibilityElement(true); setAccessibilityRole(.group); setAccessibilityLabel("Variables"); hint("Reading…") }
  required init?(coder: NSCoder) { nil }
  deinit { NotificationCenter.default.removeObserver(self) }
  /// The card takes every press on it, so nothing behind it moves.
  override func mouseDown(with e: NSEvent) { window?.makeFirstResponder(table) }
  override func rightMouseDown(with e: NSEvent) {}
  override func scrollWheel(with e: NSEvent) {}
  override func draw(_ r: NSRect) {}
  @objc private func slid() { head.offset = scroll.contentView.bounds.minX }

  /// Fields hand the keyboard to the table while the list is open, so that Delete never means a layer.
  func start() { Field.returnFocus = table; window?.makeFirstResponder(find); load() }
  func reload() { if loading { stale = true } else { load() } }
  /// Read away from the main thread, a few at a time.
  private func load() {
    guard let e = engine else { return }; loading = true
    let t = Thread { let from = CACurrentMediaTime()
      let (l, names, ends) = e.shared { pause -> ([Modes.Group], [GUID: String], [GUID: [NSColor?]]) in
        let m = e.scene.modes, l = m.groups(items: true, empty: true) { _ = pause() }; var names: [GUID: String] = [:], ends: [GUID: [NSColor?]] = [:], n = 0
        for g in l { for v in g.items where v.values.contains(where: { $0?.leads.isEmpty == false }) {
          n += 1; if n % 32 == 0 { _ = pause() }; for case let x? in v.values { for to in x.leads where names[to] == nil { names[to] = m.name(to) } }
          if v.kind == .color { ends[v.id] = g.modes.map { if case .color(let c)? = m.shown(v.id, set: g.id, mode: $0.id) { NSColor(srgbRed: c[0], green: c[1], blue: c[2], alpha: c[3]) } else { nil } } } } }
        return (l, names, ends) }
      let took = (CACurrentMediaTime() - from) * 1000
      DispatchQueue.main.async { [weak self] in guard let self else { return }; let from = CACurrentMediaTime(); self.loading = false; self.names = names; self.ends = ends; let was = self.wanted ?? (self.groups.indices.contains(self.at) ? self.groups[self.at].id : nil), first = !self.read; self.read = true; self.wanted = nil; self.groups = l; self.at = l.firstIndex { $0.id == was } ?? l.firstIndex { !$0.library && $0.modes.count > 1 } ?? l.firstIndex { !$0.library } ?? l.firstIndex { $0.modes.count > 1 } ?? 0
        self.listSets(); self.show(keep: !first); self.took = (took, (CACurrentMediaTime() - from) * 1000); if self.stale { self.stale = false; self.load() } else { if let f = self.then { self.then = nil; f() }; self.count() } } }
    t.stackSize = 4 << 20; t.qualityOfService = .userInitiated; t.start() }

  // MARK: What is shown
  /// The file's own sets first, then those of libraries.
  private func listSets() {
    let own = groups.indices.filter { !groups[$0].library }, lib = groups.indices.filter { groups[$0].library }; lines = (own.isEmpty ? [] : [nil] + own.map(Optional.some)) + (lib.isEmpty ? [] : [nil] + lib.map(Optional.some)); left.list.set(lines.map { $0 == nil ? .header : .item }) }
  func group(at i: Int) -> Int? { lines.indices.contains(i) ? lines[i].flatMap { groups.indices.contains($0) ? $0 : nil } : nil }
  func rect(set k: Int) -> NSRect { lines.firstIndex(of: k).map(left.list.rect) ?? .zero }
  var setList: QuickList { left.list }
  var set: Modes.Group? { groups.indices.contains(at) ? groups[at] : nil }
  func open(_ i: Int) { guard groups.indices.contains(i) else { return }; finish(); at = i; table.chosen = nil; if !query.isEmpty { query = ""; find.value = "" }; show(); left.list.needsDisplay = true }
  /// Rows of one set, or with something typed the matches in all of them.
  private func show(keep: Bool = false) {
    let w = FileSearch.split(query); var rows: [VariableTable.Row] = []
    for (k, g) in groups.enumerated() where w.isEmpty ? k == at : true {
      var section = "\u{0}", some = false
      for v in w.isEmpty ? Self.together(g.items) : g.items { let cut = v.name.lastIndex(of: "/"), path = cut.map { String(v.name[..<$0]) } ?? ""
        if !w.isEmpty { guard w.allSatisfy({ x in v.name.localizedCaseInsensitiveContains(x) || v.values.contains { $0.map { text($0).localizedCaseInsensitiveContains(x) } ?? false } }) else { continue } }
        if !w.isEmpty, !some { some = true; rows.append(.init(title: g.home, head: true, set: k)) }
        if w.isEmpty, path != section { section = path; if !path.isEmpty { rows.append(.init(title: path.replacingOccurrences(of: "/", with: " / "), head: true, set: k, path: path)) } }
        rows.append(.init(title: w.isEmpty ? cut.map { String(v.name[v.name.index(after: $0)...]) } ?? v.name : v.name.replacingOccurrences(of: "/", with: " / "), head: false, set: k, path: path, item: v)) } }
    let columns = w.isEmpty ? set?.modes.count ?? 1 : max(1, groups.map { $0.modes.count }.max() ?? 1), blank = read && w.isEmpty && (set?.items.isEmpty ?? true)
    head.titles = w.isEmpty ? set.map { g in g.modes.indices.map { board.title(g, $0) } } ?? [] : ["Values"]; head.columns = columns; head.open = w.isEmpty && set.map { !$0.library } ?? false; table.empty = blank || !read ? "" : "Nothing with that name."
    table.want = VariableTable.wanted(rows, words: !w.isEmpty); head.want = table.want
    table.cell = { [weak self] r, k in self?.cell(r, k) ?? .init(text: "") }; table.set(rows, columns: columns, words: w); if !keep { scroll.contentView.scroll(to: .zero); scroll.reflectScrolledClipView(scroll.contentView) }
    start0.isHidden = !blank; if blank { begin() }; footer() }
  /// What a set without variables, or a design without sets, offers.
  private func begin() {
    start0.arrangedSubviews.forEach { $0.removeFromSuperview() }; let lib = set?.library ?? false
    let t = label(groups.isEmpty ? "No variables yet" : "Nothing in this collection yet", 13, UI.ink, .semibold), d = label(lib ? "It comes from a library." : "A variable is a color, number, text or switch with a name. Use it in many places and change it once.", 12, UI.dim); d.maximumNumberOfLines = 3; d.lineBreakMode = .byWordWrapping; d.alignment = .center; d.preferredMaxLayoutWidth = 300
    for v in [t, d] { start0.addArrangedSubview(v) }; if !lib { start0.addArrangedSubview(adder("Create variable", .primary)) } }
  /// Everything with the same group under one heading, groups in the order the file has them.
  private static func together(_ l: [Modes.Item]) -> [Modes.Item] {
    var at: [Substring: Int] = [:], out: [[Modes.Item]] = []
    for v in l { let k = v.name.lastIndex(of: "/").map { v.name[..<$0] } ?? ""; if let i = at[k] { out[i].append(v) } else { at[k] = out.count; out.append([v]) } }; return out.flatMap { $0 } }
  static func number(_ d: Double) -> String { let r = d.rounded(); return r == d && abs(d) < 1e15 ? String(Int(d)) : String(format: "%.6g", d) }
  func text(_ v: Modes.Value) -> String {
    switch v { case .color(let c): return "#" + ColorField.hex(NSColor(srgbRed: c[0], green: c[1], blue: c[2], alpha: 1)) + (c[3] < 0.995 ? " \(Field.text(Double(c[3]) * 100))%" : ""); case .number(let d): return Self.number(d); case .text(let s): return s; case .bool(let b): return b ? "Yes" : "No"
      case .link(let g): return names[g].map { $0.split(separator: "/").suffix(2).joined(separator: "/") } ?? "Missing variable"; case .formula: return Modes.say(v) { names[$0].map(Modes.brief) ?? "Missing variable" } } }
  private func cell(_ r: VariableTable.Row, _ k: Int) -> VariableTable.Cell {
    guard let i = r.item, i.values.indices.contains(k) else { return .init(text: "") }; if let t = trial, t.id == i.id, t.mode == k { return .init(text: text(Self.value(t.color)), color: t.color) }
    guard let v = i.values[k] else { return .init(text: "–") }; var c: NSColor?, link = false; if !v.leads.isEmpty { link = true; c = ends[i.id]?[k] } else if case .color(let x) = v { c = NSColor(srgbRed: x[0], green: x[1], blue: x[2], alpha: x[3]) }
    var on: Bool?; if case .bool(let b) = v { on = b }; return .init(text: text(v), color: c, link: link, on: on) }
  private static func value(_ c: NSColor) -> Modes.Value { let q = c.usingColorSpace(.sRGB) ?? c; return .color([q.redComponent, q.greenComponent, q.blueComponent, q.alphaComponent]) }

  // MARK: The line at the bottom
  private func adder(_ t: String, _ style: Button.Style = .secondary) -> Button { var b: Button!; b = Button(t, icon: "plus", style, help: "Make a variable in this collection") { [weak self] in guard let self else { return }; MenuList.show(self.kinds(self.chosen?.path), from: b.bounds, in: b) }; return b }
  static let kinds: [(name: String, base: String, icon: String, kind: Modes.Kind)] = [("Color", "Color", "paintpalette", .color), ("Number", "Number", "number", .number), ("Text", "Text", "textformat", .text), ("Yes or No", "Switch", "switch.2", .bool)]
  private func kinds(_ path: String?) -> [MenuEntry] { Self.kinds.map { k in MenuEntry(k.name, icon: k.icon) { [weak self] in self?.newVariable(k.kind, (path.map { $0.isEmpty ? "" : $0 + "/" } ?? "") + k.base) } } }
  private func hint(_ s: String) { foot.subviews.forEach { $0.removeFromSuperview() }; let l = label(s, 12, UI.dim); l.frame = NSRect(x: 14, y: 16, width: foot.bounds.width - 28, height: 16); foot.addSubview(l); shownFoot = "" }
  private var chosen: VariableTable.Row? { table.chosen.flatMap { c in table.rows.first { $0.item?.id == c.item } } }
  /// The button that makes variables, and what is known about the chosen one.
  private func footer() {
    guard read else { return }; let r = chosen, lib = r.map { groups[$0.set].library } ?? set?.library ?? false, now = "\(r?.item?.id ?? 0) \(r?.item?.note ?? "") \(lib) \(groups.isEmpty) \(r?.item?.name ?? "")"; guard now != shownFoot else { return }; hint(""); shownFoot = now; foot.subviews.forEach { $0.removeFromSuperview() }
    var l: [NSView] = lib ? [label("From a library. Values changed here stay in this file.", 12, UI.dim)] : [adder("Create variable")]
    if let i = r?.item { var d: Button!; d = Button("Details", icon: "slider.horizontal.3", .secondary, help: "Where it is offered, its name in code, and who uses it") { [weak self] in self?.details(i, from: d.bounds, in: d) }; l.append(d) }
    if let i = r?.item, !lib { let f = Field("", numeric: false, help: "What “\(i.name)” is for"); f.placeholder = "What it is for"; f.value = i.note; f.commit = { [weak self] t in self?.act { m in try m.describe(i.id, t) } }; l.append(f); f.widthAnchor.constraint(equalToConstant: 220).isActive = true }; l.append(NSView())
    let row = NSStackView(views: l); row.distribution = .fill; row.spacing = 12; row.frame = NSRect(x: 10, y: 9, width: foot.bounds.width - 20, height: 28); row.autoresizingMask = [.width]; foot.addSubview(row) }

  // MARK: Changing things
  func act(_ f: (Modes) throws -> Step) { board.editor.act(sizes: false) { e in (try f(e.scene.modes), nil) } }
  /// The same for something new: `next` runs once it is in the list.
  func make(_ f: (Modes) throws -> (Step, GUID), _ next: @escaping (GUID) -> Void) { var id: GUID?; act { m in let r = try f(m); id = r.1; return r.0 }; if let id { then = { next(id) } } }
  func put(_ v: Modes.Value, _ id: GUID, _ mode: GUID) { act { try $0.assign(v, to: id, mode: mode) } }
  func newSet() { finish(); let n = groups.isEmpty ? "Variables" : "Collection \(groups.count + 1)"; make({ try $0.addSet(n) }) { [weak self] id in guard let self, let i = groups.firstIndex(where: { $0.id == id }) else { return }; self.open(i); renameSet(i) } }
  /// A new variable, named at once. In a design without any set it gets one.
  func newVariable(_ k: Modes.Kind, _ base: String) {
    finish(); if !query.isEmpty { query = ""; find.value = "" }; let home = set, after = chosen?.item?.id; guard home?.library != true else { return }
    board.editor.act(sizes: false) { e in let m = e.scene.modes; var id: GUID = 0, to: GUID = home?.id ?? 0
      let s = try e.scene.recorded { if home == nil { to = try m.addSet("Variables").1 }; id = try m.add([.init(m.freeName(base, in: to), k)], to: to, after: after).1[0] }
      wanted = to; then = { [weak self] in guard let self else { return }; self.table.chosen = (id, -1); self.reveal(id); self.renameItem(id) }; return (s, nil) } }
  func newMode() { finish(); guard let g = set, !g.library else { return }; var n = g.modes.count + 1; let taken = Swift.Set(g.modes.map(\.name)); if g.modes.count == 1, !taken.contains("Dark"), g.modes[0].name.lowercased() == "light" { make({ try $0.addMode("Dark", to: g.id) }) { [weak self] _ in self?.renameMode(1) }; return }
    while taken.contains("Mode \(n)") { n += 1 }; make({ try $0.addMode("Mode \(n)", to: g.id) }) { [weak self] id in guard let self, let k = self.set?.modes.firstIndex(where: { $0.id == id }) else { return }; self.renameMode(k) } }
  private func reveal(_ id: GUID) { if let i = table.rows.firstIndex(where: { $0.item?.id == id }) { table.scrollToVisible(NSRect(x: 0, y: CGFloat(i) * VariableTable.tall, width: 10, height: VariableTable.tall)) } }

  /// Types over one place in the table, the head or the list of sets. It goes away when it is left.
  func type(_ s: String, _ help: String, at r: NSRect, in v: NSView, always: Bool = false, _ done: @escaping (String) -> Void) {
    inline?.end(); let f = VariableEntry(s, help); f.frame = r; f.done = { [weak self, weak f] t in guard let self else { return }; if self.inline === f { self.inline = nil }; f?.removeFromSuperview(); if let t, always || t != s { done(t) }; if self.window?.firstResponder is NSText == false { self.window?.makeFirstResponder(self.table) } }
    v.addSubview(f); inline = f; f.begin() }
  func finish() { inline?.end() }
  func renameSet(_ i: Int) { guard groups.indices.contains(i), !groups[i].library else { return }; let g = groups[i]; type(g.name, "Name of the collection", at: { var q = rect(set: i).insetBy(dx: 6, dy: 0); q.origin.y += 2; q.size.height = 24; return q }(), in: left.list) { [weak self] t in self?.act { try $0.rename(set: g.id, to: t) } } }
  func renameMode(_ k: Int) { guard let g = set, !g.library, query.isEmpty, g.modes.indices.contains(k) else { return }; let r = head.rect(k); type(g.modes[k].name, "Name of the mode", at: NSRect(x: r.minX, y: 2, width: min(r.width, 200), height: 24), in: head) { [weak self] t in self?.act { try $0.rename(mode: g.modes[k].id, of: g.id, to: t) } } }
  func renameItem(_ id: GUID) {
    guard let i = table.rows.firstIndex(where: { $0.item?.id == id }), let v = table.rows[i].item, !groups[table.rows[i].set].library else { return }
    type(v.name, "Name. A / puts it in a group", at: NSRect(x: 8, y: CGFloat(i) * VariableTable.tall + 2, width: table.first - 12, height: VariableTable.tall - 4), in: table) { [weak self] t in self?.act { try $0.rename([id: t]) } } }
  private func renameGroup(_ r: VariableTable.Row, _ i: Int) {
    let l = inside(r); type(r.path, "Name of the group", at: NSRect(x: 8, y: CGFloat(i) * VariableTable.tall + 3, width: table.first - 12, height: VariableTable.tall - 4), in: table) { [weak self] t in let t = t.split(separator: "/").joined(separator: "/")
      self?.act { try $0.rename(Dictionary(uniqueKeysWithValues: l.map { ($0.id, (t.isEmpty ? "" : t + "/") + $0.name.dropFirst(r.path.count + 1)) })) } } }
  /// Everything in a group, and in the groups inside it.
  private func inside(_ r: VariableTable.Row) -> [Modes.Item] { groups[r.set].items.filter { $0.name.hasPrefix(r.path + "/") } }

  // MARK: Pressing
  private func pressed(_ e: NSEvent, _ i: Int, _ column: Int) {
    let r = table.rows[i]; finish(); window?.makeFirstResponder(table); if r.head { table.chosen = nil; footer(); if e.clickCount == 2, !r.path.isEmpty, !groups[r.set].library { renameGroup(r, i) }; return }
    guard let v = r.item else { return }; table.chosen = (v.id, column); footer(); if column < 0 { if e.clickCount == 2 { renameItem(v.id) } else { dragItem(e, i) } } else { edit(i, column, swatch: table.convert(e.locationInWindow, from: nil).x < table.column(column).minX + 30) } }
  /// Opens what a value needs: the colour picker, a place to type, or nothing for a switch, which just flips.
  func edit(_ i: Int, _ k: Int, swatch: Bool = false) {
    guard table.rows.indices.contains(i), let v = table.rows[i].item, case let g = groups[table.rows[i].set], g.modes.indices.contains(k) else { return }; let mode = g.modes[k].id, box = table.column(k).offsetBy(dx: 0, dy: CGFloat(i) * VariableTable.tall)
    func words(_ s: String, _ f: @escaping (String) -> Modes.Value?) { type(s, "Value", at: box.insetBy(dx: 2, dy: 2), in: table) { [weak self] t in if let x = f(t) { self?.put(x, v.id, mode) } else { NSSound.beep() } } }
    switch v.values[k] ?? Modes.start(v.kind) {
    case .color(let c): if swatch { pickColour(v.id, k, mode, c, box) } else { words(text(.color(c))) { Self.colour($0, c[3]).map { .color($0) } } }
    case .number(let d): words(Self.number(d)) { Field.evaluate($0).map { .number($0) } }
    case .text(let s): words(s) { .text($0) }
    case .bool(let b): put(.bool(!b), v.id, mode)
    case .link, .formula: MenuList.show(following(v, g, k), from: box, in: table) } }
  /// "#22AA66", "2a6", "22AA6680" or "#22AA66 50%". Without an opacity it keeps the one it had.
  static func colour(_ s: String, _ a: CGFloat) -> [CGFloat]? {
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
    func own() { out.append(MenuEntry("Give It Its Own Value", icon: "xmark") { [weak self] in guard let self, let x = self.engine.flatMap({ e in e.sync { e.scene.modes.shown(v.id, set: g.id, mode: mode) } }) else { return }; self.put(x, v.id, mode) }) }
    switch now {
    case .link(let to)?: goes(to); out.append(MenuEntry("Follow Another…", icon: "link") { [weak self] in self?.follow(v, k, v.kind) { .link($0) } })
      if v.kind == .color { out.append(MenuEntry("Set an Opacity…", icon: "circle.lefthalf.filled") { [weak self] in self?.fade(v, k, .link(to), nil) }) }; own()
    case .formula(let f)?: for to in f.args.flatMap(\.leads) { goes(to) }
      if let t = f.tint { out.append(MenuEntry("Another color…", icon: "link") { [weak self] in self?.follow(v, k, .color) { .formula(.tint(.link($0), t.percent)) } }); out.append(MenuEntry("Change Opacity…", icon: "circle.lefthalf.filled") { [weak self] in self?.fade(v, k, t.color, t.percent) })
        out.append(MenuEntry("Opacity From a Number…", icon: "number") { [weak self] in self?.follow(v, k, .number) { .formula(.tint(t.color, .link($0))) } }); if case .link = t.color { out.append(MenuEntry("Full Opacity", icon: "circle.fill") { [weak self] in self?.put(t.color, v.id, mode) }) } }; own()
    default: out.append(MenuEntry("Follow Another Variable…", icon: "link") { [weak self] in self?.follow(v, k, v.kind) { .link($0) } })
      if v.kind == .color { out.append(MenuEntry("Follow at an Opacity…", icon: "circle.lefthalf.filled") { [weak self] in self?.follow(v, k, .color) { .formula(.tint(.link($0), .number(50))) } }) } }
    return out }
  /// Asks how much of a colour shows. All of it is the colour itself.
  private func fade(_ v: Modes.Item, _ k: Int, _ c: Modes.Value, _ now: Modes.Value?) {
    guard let i = table.rows.firstIndex(where: { $0.item?.id == v.id }), let g = groups.first(where: { $0.items.contains { $0.id == v.id } }), g.modes.indices.contains(k) else { return }; var was = "50"; if case .number(let d)? = now { was = Self.number(d) }
    type(was + "%", "Opacity in percent", at: table.column(k).offsetBy(dx: 0, dy: CGFloat(i) * VariableTable.tall).insetBy(dx: 2, dy: 2), in: table, always: now == nil) { [weak self] t in
      guard let d = Field.evaluate(t.replacingOccurrences(of: "%", with: "")), d >= 0, d <= 100 else { NSSound.beep(); return }; self?.put(d == 100 ? c : .formula(.tint(c, .number(d))), v.id, g.modes[k].id) } }
  /// The others of a kind to choose from, without those that would lead in a circle. `f` makes the new value.
  private func follow(_ v: Modes.Item, _ k: Int, _ kind: Modes.Kind, _ f: @escaping (GUID) -> Modes.Value) {
    guard let i = table.rows.firstIndex(where: { $0.item?.id == v.id }), let mode = groups.first(where: { $0.items.contains { $0.id == v.id } })?.modes[k].id else { return }; let links = Dictionary(groups.flatMap(\.items).map { ($0.id, $0.values.flatMap { $0?.leads ?? [] }) }, uniquingKeysWith: { a, _ in a }); var known: [GUID: Bool] = [v.id: true]
    func back(_ g: GUID, _ deep: Int) -> Bool { if let k = known[g] { return k }; guard deep < 64 else { return true }; known[g] = false; let r = links[g]?.contains { back($0, deep + 1) } ?? false; known[g] = r; return r }
    var l: [MenuEntry] = []; for g in groups.filter({ !$0.library }) + groups.filter(\.library) { let ok = g.items.filter { $0.kind == kind && !back($0.id, 0) }; guard !ok.isEmpty else { continue }; l.append(.header(g.name + (g.library ? ", from a library" : ""))); let at = g.items.contains { $0.id == v.id } ? k : 0; for x in ok { var e = MenuEntry(x.name) { [weak self] in self?.put(f(x.id), v.id, mode) }; if x.values.indices.contains(at), let y = x.values[at] { if case .color(let c) = y { e.swatch = NSColor(srgbRed: c[0], green: c[1], blue: c[2], alpha: c[3]) } else if !y.leads.isEmpty { if let c = ends[x.id], c.indices.contains(at) { e.swatch = c[at] }; if kind != .color { e.shortcut = text(y) } } else { e.shortcut = String(text(y).prefix(24)) } }; l.append(e) } }
    guard !l.isEmpty else { board.editor.say(Refusal("There is no other variable of this kind to follow")); return }
    MenuList.show(l, from: table.column(k).offsetBy(dx: 0, dy: CGFloat(i) * VariableTable.tall), in: table, search: l.count > 8) }
  /// Shows one variable and lets its name be typed. While the list is still being read, as soon as it is there.
  func point(at id: GUID) { if read, !loading { go(id); renameItem(id) } else { then = { [weak self] in self?.go(id); self?.renameItem(id) } } }
  func go(_ id: GUID) { guard let i = groups.firstIndex(where: { $0.items.contains { $0.id == id } }) else { return }; open(i); table.chosen = (id, -1); footer(); reveal(id) }
  func menu(_ i: Int?, _ column: Int) -> [MenuEntry] {
    guard let i, table.rows.indices.contains(i) else { return set?.library == false || groups.isEmpty ? [.header("Create variable")] + kinds("") : [] }; let r = table.rows[i], g = groups[r.set]
    if r.head { guard !g.library, !r.path.isEmpty else { return [] }; let n = inside(r).count
      return [.header("New in This Group")] + kinds(r.path) + [.separator, MenuEntry("Rename Group", icon: "pencil") { [weak self] in self?.renameGroup(r, i) }, MenuEntry("Delete Group", icon: "trash", destructive: true) { [weak self] in guard let self else { return }; let l = self.inside(r).map(\.id); self.act { try $0.delete(l) }; self.said("Deleted \(n) variable\(n == 1 ? "" : "s")") }] }
    guard let v = r.item else { return [] }; table.chosen = (v.id, column); footer(); let own = column >= 0 && g.modes.indices.contains(column) ? following(v, g, column) : []
    let others = [MenuEntry("Show Layers That Use It", icon: "viewfinder", enabled: tally.map { $0[v.id].onPages > 0 } ?? true) { [weak self] in self?.showUses([v.id], v.name) }, MenuEntry("Details…", icon: "slider.horizontal.3") { [weak self] in guard let self else { return }; self.details(v, from: NSRect(x: 8, y: CGFloat(i) * VariableTable.tall, width: self.table.first - 16, height: VariableTable.tall), in: self.table) }]
    if g.library { return own + (own.isEmpty ? [] : [.separator]) + others }
    return own + (own.isEmpty ? [] : [.separator]) + others + [.separator, MenuEntry("Rename", icon: "pencil", shortcut: "⏎") { [weak self] in self?.renameItem(v.id) }, MenuEntry("Duplicate", icon: "plus.square.on.square", shortcut: "⌘D") { [weak self] in self?.copy(v.id) },
      MenuEntry("Move Up", icon: "arrow.up", shortcut: "⌥↑", enabled: neighbour(v.id, -1) != nil) { [weak self] in self?.shift(v.id, -1) }, MenuEntry("Move Down", icon: "arrow.down", shortcut: "⌥↓", enabled: neighbour(v.id, 1) != nil) { [weak self] in self?.shift(v.id, 1) }, .separator, MenuEntry("Delete", icon: "trash", shortcut: "⌫", destructive: true) { [weak self] in self?.remove(v.id) }] }
  func setMenu(_ i: Int) -> [MenuEntry] {
    guard groups.indices.contains(i) else { return [] }; let g = groups[i], new = MenuEntry("Create collection", icon: "plus") { [weak self] in self?.newSet() }
    let uses = [MenuEntry("Show Layers That Use It", icon: "viewfinder", enabled: tally.map { $0.ofSet(g.id).onPages > 0 } ?? true) { [weak self] in self?.showUses(Swift.Set(g.items.map(\.id)), g.name) }, MenuEntry(g.library ? "Use This File's Variables Instead…" : "Use another collection instead…", icon: "arrow.triangle.swap", enabled: groups.count > 1 && !g.items.isEmpty) { [weak self] in self?.swap(i) }, MenuEntry("Compare with another collection…", icon: "rectangle.split.2x1", enabled: groups.count > 1 && !g.items.isEmpty) { [weak self] in self?.compare(g.id) }, MenuEntry("Save as JSON…", icon: "square.and.arrow.up", enabled: !g.items.isEmpty) { [weak self] in self?.save([g.id], g.name) }]
    guard !g.library else { return uses + [.separator, new] }; let own = groups.indices.filter { !groups[$0].library }, k = own.firstIndex(of: i) ?? 0
    func move(_ t: String, _ icon: String, _ to: Int, _ before: Int) -> MenuEntry { MenuEntry(t, icon: icon, enabled: own.indices.contains(to)) { [weak self] in guard let self else { return }; let b = own.indices.contains(before) ? self.groups[own[before]].id : nil; self.act { try $0.move(set: g.id, before: b) } } }
    return uses + [.separator, new, MenuEntry("Rename", icon: "pencil") { [weak self] in self?.renameSet(i) }, MenuEntry("Duplicate", icon: "plus.square.on.square") { [weak self] in self?.copySet(g.id) }, move("Move Up", "arrow.up", k - 1, k - 1), move("Move Down", "arrow.down", k + 1, k + 2), .separator,
      MenuEntry("Delete", icon: "trash", destructive: true) { [weak self] in self?.act { try $0.delete(set: g.id) }; self?.said("Deleted “\(g.name)”") }] }
  func modeMenu(_ k: Int) -> [MenuEntry] {
    guard let g = set, !g.library, query.isEmpty, g.modes.indices.contains(k) else { return [] }; let m = g.modes[k]; func move(_ t: String, _ i: String, _ to: Int) -> MenuEntry { MenuEntry(t, icon: i, enabled: g.modes.indices.contains(to) && to != k) { [weak self] in self?.act { try $0.move(mode: m.id, of: g.id, to: to) } } }
    return [MenuEntry("Rename", icon: "pencil") { [weak self] in self?.renameMode(k) }, MenuEntry("Duplicate", icon: "plus.square.on.square") { [weak self] in let l = Swift.Set(g.modes.map(\.name)); var n = 2; while l.contains("\(m.name) \(n)") { n += 1 }; self?.act { try $0.addMode("\(m.name) \(n)", to: g.id, from: m.id).0 } }, move("Use Where None Is Chosen", "star", 0), move("Move Left", "arrow.left", k - 1), move("Move Right", "arrow.right", k + 1), .separator, MenuEntry("Delete", icon: "trash", enabled: g.modes.count > 1, destructive: true) { [weak self] in self?.act { try $0.delete(mode: m.id, of: g.id) } }] }
  func said(_ s: String) { if let v = board.editor.root { Toast.show(s + ". ⌘Z brings \(s.contains("“") ? "it" : "them") back", .info, in: v) } }
  /// The variable above or below in the same group.
  private func neighbour(_ id: GUID, _ d: Int) -> Int? { guard let i = table.rows.firstIndex(where: { $0.item?.id == id }), table.rows.indices.contains(i + d), !table.rows[i + d].head, query.isEmpty, !groups[table.rows[i].set].library else { return nil }; return i + d }
  private func shift(_ id: GUID, _ d: Int) {
    guard let j = neighbour(id, d), let g = set else { return }; let l = g.items.map(\.id); let to = d > 0 ? table.rows[j].item!.id : l.firstIndex(of: table.rows[j].item!.id).flatMap { k in l[..<k].last { $0 != id } }; act { try $0.move([id], after: to) } }
  private func copy(_ id: GUID) { make({ try $0.duplicate(id) }) { [weak self] n in self?.table.chosen = (n, -1); self?.reveal(n); self?.renameItem(n) } }
  private func remove(_ id: GUID) { let i = table.rows.firstIndex { $0.item?.id == id } ?? 0; act { try $0.delete([id]) }; then = { [weak self] in guard let self else { return }; let l = self.table.rows; if let n = (l.indices.contains(i) && !l[i].head ? l[i] : l[..<min(i, l.count)].last { !$0.head })?.item { self.table.chosen = (n.id, -1) } else { self.table.chosen = nil }; self.footer() } }

  // MARK: Keys
  /// Keys while the list has the keyboard. False: it is a menu's.
  func takes(_ e: NSEvent) -> Bool {
    let f = e.modifierFlags.intersection([.command, .option, .control, .shift]), typing = window?.firstResponder is NSText, onTable = window?.firstResponder === table
    if typing { return false }; if e.keyCode == 53 { board.closeList(); return true }; if f == .command, e.charactersIgnoringModifiers == "f" { window?.makeFirstResponder(find); return true }
    if e.charactersIgnoringModifiers?.lowercased() == "m", f == .shift { board.closeList(); return true }
    guard onTable else { return false }; if f == .command, e.charactersIgnoringModifiers == "d" { if let c = chosen, let i = c.item, !groups[c.set].library { copy(i.id) }; return true }
    if f.contains(.command) || f.contains(.control) { return false }; let c = table.chosen, free = chosen.map { !groups[$0.set].library } ?? false
    switch e.keyCode {
    case 125, 126: let d = e.keyCode == 125 ? 1 : -1; if f == .option, let c { shift(c.item, d) } else { step(d) }
    case 123, 124: if let c, let r = chosen { table.chosen = (c.item, min(max(c.mode + (e.keyCode == 124 ? 1 : -1), -1), groups[r.set].modes.count - 1)) }
    case 36, 76: if let c, let i = table.rows.firstIndex(where: { $0.item?.id == c.item }) { if c.mode < 0 { renameItem(c.item) } else { edit(i, c.mode, swatch: true) } }
    case 51, 117: if let c, free { remove(c.item) }
    case 48: return false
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
  func control(_ c: NSControl, textView t: NSTextView, doCommandBy s: Selector) -> Bool { if s == #selector(cancelOperation(_:)) { back = true; window?.makeFirstResponder(nil); return true }; if s == #selector(insertNewline(_:)) || s == #selector(insertTab(_:)) { window?.makeFirstResponder(nil); return true }; return false }
}

final class VariableHead: NSView {
  var titles: [String] = [] { didSet { needsDisplay = true } }
  var columns = 1 { didSet { needsLayout = true; needsDisplay = true } }
  var offset: CGFloat = 0 { didSet { if offset != oldValue { needsLayout = true; needsDisplay = true; subviews.compactMap { $0 as? VariableEntry }.forEach { $0.end() } } } }
  /// Modes can be added and changed here.
  var open = false { didSet { plus.isHidden = !open } }
  var drag: (NSEvent, Int) -> Void = { _, _ in }, menuFor: (Int) -> [MenuEntry] = { _ in [] }, rename: (Int) -> Void = { _ in }, add: () -> Void = {}
  private lazy var plus = Button("", icon: "plus", .ghost, size: .compact, help: "Add a mode, such as Dark") { [weak self] in self?.add() }
  private var hot: Int? { didSet { if hot != oldValue { needsDisplay = true } } }
  override var isFlipped: Bool { true }
  override func layout() { super.layout(); if plus.superview == nil { addSubview(plus) }; plus.frame = NSRect(x: bounds.width - 29, y: 3, width: 22, height: 22); if grip.superview == nil { addSubview(grip) }; grip.frame = NSRect(x: VariableTable.first(bounds.width, columns, want) - offset - 5, y: 0, width: 8, height: bounds.height) }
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
  private func title(_ s: String) -> NSAttributedString { let cut = NSMutableParagraphStyle(); cut.lineBreakMode = .byTruncatingTail; return NSAttributedString(string: s, attributes: [.font: NSFont.systemFont(ofSize: 11, weight: .medium), .foregroundColor: UI.dim, .paragraphStyle: cut]) }
  /// Where the small arrow behind a name stands.
  private func mark(_ k: Int) -> CGFloat { min(8 + ceil(title(titles[k]).size().width) + 4, rect(k).width - 18) }
  override func draw(_ r: NSRect) {
    UI.line.setFill(); NSRect(x: 0, y: 0, width: bounds.width, height: 1).fill(); NSRect(x: 0, y: bounds.height - 1, width: bounds.width, height: 1).fill()
    title("Name").draw(in: NSRect(x: 14 - offset, y: 7, width: VariableTable.first(bounds.width, columns, want) - 20, height: 15))
    for (k, t) in titles.enumerated() { let q = rect(k); guard q.minX < bounds.width - (open ? 34 : 0) else { break }; if hot == k { UI.raised.setFill(); NSBezierPath(roundedRect: q.insetBy(dx: 1, dy: 3), xRadius: 5, yRadius: 5).fill(); UI.symbol("chevron.down", 8, UI.dim)?.paint(in: NSRect(x: q.minX + mark(k), y: 0, width: 12, height: bounds.height)) }
      title(t).draw(in: NSRect(x: q.minX + 8, y: 7, width: max(0, q.width - 28), height: 15)) } }
  override func isAccessibilityElement() -> Bool { false }
  override func accessibilityChildren() -> [Any]? { kept(titles.indices.map { k in Part(self, .button, "Mode \(titles[k])", { [weak self] in self?.rect(k) ?? .zero }) { [weak self] in guard let self else { return }; MenuList.show(self.menuFor(k), from: self.rect(k), in: self) } }) as [Any] + (open ? [plus] : []) }
}

/// Draws only the rows in view, and asks what stands in a cell only then.
final class VariableTable: NSView {
  struct Cell { var text = "", color: NSColor?, link = false, on: Bool? }
  struct Row { var title = "", head = false, set = 0, path = "", item: Modes.Item? }
  private(set) var rows: [Row] = []; private var columns = 1, words: [String] = []
  private var hot: (row: Int, column: Int)? { didSet { if hot?.row != oldValue?.row || hot?.column != oldValue?.column { needsDisplay = true } } }
  var empty = "", cell: (Row, Int) -> Cell = { _, _ in Cell() }, uses: (GUID) -> (text: String, quiet: Bool)? = { _ in nil }, press: (NSEvent, Int, Int) -> Void = { _, _, _ in }, menuAt: (NSEvent, Int?, Int) -> Void = { _, _, _ in }
  /// Column -1 is the name.
  var chosen: (item: GUID, mode: Int)? { didSet { needsDisplay = true } }
  static let tall: CGFloat = 28, least: CGFloat = 112, end: CGFloat = 34
  override var isFlipped: Bool { true }
  override var acceptsFirstResponder: Bool { true }
  override func becomeFirstResponder() -> Bool { needsDisplay = true; return true }
  override func resignFirstResponder() -> Bool { needsDisplay = true; return true }
  /// How wide the names are: as wide as somebody made them, or as wide as they need while the values keep their room.
  static func first(_ w: CGFloat, _ n: Int, _ want: CGFloat) -> CGFloat {
    if let d = dragged { return min(max(d, 120), max(w * 0.7, 190)) }; let free = w - end - CGFloat(max(n, 1)) * least; return max(n > 2 ? 190 : max(190, w * 0.36), min(want, free, w * 0.6)).rounded() }
  static var dragged: CGFloat? = Share.store.object(forKey: "variableNames") as? CGFloat { didSet { if let d = dragged { Share.store.set(d, forKey: "variableNames") } else { Share.store.removeObject(forKey: "variableNames") } } }
  /// The room the longest names need. Only the ones with most letters are measured.
  static func wanted(_ l: [Row], words: Bool) -> CGFloat { let f: [NSAttributedString.Key: Any] = [.font: UI.font(12, words ? .medium : .regular)]; return 90 + ceil(l.lazy.filter { !$0.head }.map(\.title).sorted { $0.count > $1.count }.prefix(8).map { NSAttributedString(string: $0, attributes: f).size().width }.max() ?? 0) }
  var want: CGFloat = 0
  /// `w` is how much is in view. With many modes the table is wider than that.
  static func column(_ k: Int, _ w: CGFloat, _ n: Int, _ want: CGFloat) -> NSRect { let a = first(w, n, want), s = max(least, (w - a - end) / CGFloat(max(n, 1))); return NSRect(x: a + CGFloat(k) * s, y: 0, width: s, height: tall) }
  private var room: CGFloat { enclosingScrollView?.contentView.bounds.width ?? bounds.width }
  var first: CGFloat { Self.first(room, columns, want) }
  func column(_ k: Int) -> NSRect { Self.column(k, room, columns, want) }
  func set(_ r: [Row], columns: Int, words: [String]) { rows = r; self.columns = columns; self.words = words; hot = nil; resize() }
  func resize() { let c = enclosingScrollView?.contentView.bounds.size ?? .zero; setFrameSize(NSSize(width: max(c.width, column(columns - 1).maxX + (columns > 3 ? Self.end : 0)), height: max(CGFloat(rows.count) * Self.tall + 6, c.height))); needsDisplay = true }
  private func spot(_ e: NSEvent) -> (row: Int, column: Int)? { let p = convert(e.locationInWindow, from: nil), i = Int(p.y / Self.tall); guard p.y >= 0, rows.indices.contains(i) else { return nil }; if rows[i].head || p.x < first { return (i, -1) }; let n = rows[i].item?.values.count ?? 0; return (0..<n).first { column($0).minX <= p.x && p.x < column($0).maxX }.map { (i, $0) } }
  override func updateTrackingAreas() { trackingAreas.forEach(removeTrackingArea); addTrackingArea(NSTrackingArea(rect: bounds, options: [.mouseMoved, .mouseEnteredAndExited, .activeAlways, .inVisibleRect], owner: self)); super.updateTrackingAreas() }
  override func mouseMoved(with e: NSEvent) { hot = spot(e); let r = hot.flatMap { rows[$0.row].item }; let help = r.map { [cramped(hot!.row) ? $0.name : "", $0.note].filter { !$0.isEmpty }.joined(separator: "\n") } ?? ""; if hot?.column == -1, !help.isEmpty { Tooltip.schedule(help, for: NSRect(x: 0, y: CGFloat(hot!.row) * Self.tall, width: first, height: Self.tall), in: self) } else { Tooltip.hide() } }
  /// A name that doesn't fit is told in full.
  private func cramped(_ i: Int) -> Bool { 48 + (rows[i].item.flatMap { uses($0.id) }.map { $0.text.isEmpty ? 0 : 12 + CGFloat($0.text.count) * 7 } ?? 0) + NSAttributedString(string: rows[i].title, attributes: [.font: UI.font(12)]).size().width > first }
  override func mouseExited(with e: NSEvent) { hot = nil; Tooltip.hide() }
  override func acceptsFirstMouse(for e: NSEvent?) -> Bool { true }
  override func mouseDown(with e: NSEvent) { if let s = spot(e) { press(e, s.row, s.column) } else { chosen = nil; window?.makeFirstResponder(self) } }
  override func rightMouseDown(with e: NSEvent) { let s = spot(e); menuAt(e, s?.row, s?.column ?? -1) }
  static func icon(_ k: Modes.Kind) -> String { VariableList.kinds.first { $0.kind == k }!.icon }
  override func draw(_ dirty: NSRect) {
    let cut = NSMutableParagraphStyle(); cut.lineBreakMode = .byTruncatingTail; let lit = window?.firstResponder === self, wide = first
    func write(_ s: String, _ q: NSRect, _ c: NSColor, _ w: NSFont.Weight = .regular, _ size: CGFloat = 12, mark: Bool = false) { guard q.width > 8 else { return }; let t = NSMutableAttributedString(string: s.prefix(200).split(whereSeparator: \.isNewline).joined(separator: " "), attributes: [.font: UI.font(size, w), .foregroundColor: c, .paragraphStyle: cut])
      if mark { let n = t.string as NSString; for w in words { let f = n.range(of: w, options: .caseInsensitive); if f.location != NSNotFound { t.addAttributes([.foregroundColor: UI.accent, .font: UI.font(size, .semibold)], range: f) } } }; t.draw(in: NSRect(x: q.minX, y: q.midY - 8, width: q.width, height: 16)) }
    guard !rows.isEmpty else { write(empty, NSRect(x: 14, y: 4, width: bounds.width - 28, height: 28), UI.dim); return }
    for i in max(0, Int(dirty.minY / Self.tall))..<max(0, min(rows.count, Int(dirty.maxY / Self.tall) + 1)) where rows.indices.contains(i) {
      let r = rows[i], y = CGFloat(i) * Self.tall; guard let v = r.item else { write(r.title, NSRect(x: 14, y: y + 4, width: bounds.width - 28, height: Self.tall - 4), UI.dim, .semibold, 11); continue }
      func box(_ q: NSRect, _ k: Int) { let p = NSBezierPath(roundedRect: q.insetBy(dx: 1, dy: 1.5), xRadius: 6, yRadius: 6); if chosen?.item == v.id, chosen?.mode == k { UI.tint.setFill(); p.fill(); if lit { UI.accent.setStroke(); p.lineWidth = 1.5; p.stroke() } } else if hot?.row == i, hot?.column == k { UI.raised.setFill(); p.fill() } }
      box(NSRect(x: 6, y: y, width: wide - 8, height: Self.tall), -1); UI.symbol(Self.icon(v.kind), 11, UI.dim)?.paint(in: NSRect(x: 12, y: y, width: 18, height: Self.tall)); let u = uses(v.id), room = u.map { $0.text.isEmpty ? 0 : ceil(NSAttributedString(string: $0.text, attributes: [.font: UI.font(11)]).size().width) + 8 } ?? 0
      if let u, room > 0 { NSAttributedString(string: u.text, attributes: [.font: UI.font(11), .foregroundColor: UI.dim]).draw(at: NSPoint(x: wide - 2 - room, y: y + 7)) }; write(r.title, NSRect(x: 36, y: y, width: wide - 42 - room, height: Self.tall), u?.quiet == true ? UI.dim : UI.ink, mark: true)
      for k in v.values.indices { let q = column(k).offsetBy(dx: 0, dy: y); guard q.intersects(dirty) else { continue }; let c = cell(r, k); box(q, k); var x = q.minX + 8
        if let s = c.color { let b = NSRect(x: x + 0.5, y: q.midY - 8, width: 16, height: 16), p = NSBezierPath(roundedRect: b, xRadius: 4, yRadius: 4); Checker.draw(under: s, p, b); s.setFill(); p.fill(); UI.lineHover.setStroke(); p.stroke(); x += 24 }
        if let on = c.on { let b = NSRect(x: x, y: q.midY - 7, width: 24, height: 14); (on ? UI.accent : UI.track).setFill(); NSBezierPath(roundedRect: b, xRadius: 7, yRadius: 7).fill(); UI.knob.setFill(); NSBezierPath(ovalIn: NSRect(x: on ? b.maxX - 12 : b.minX + 2, y: b.minY + 2, width: 10, height: 10)).fill(); x += 32 }
        if c.link { UI.symbol("link", 9, UI.accent)?.paint(in: NSRect(x: x - 2, y: q.minY, width: 14, height: Self.tall)); x += 16 }
        write(c.text, NSRect(x: x, y: y, width: q.maxX - x - 6, height: Self.tall), c.link ? UI.accent : UI.ink, mark: true) } } }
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
