import AppKit
import FigCodec

/// The file's variables: sets at the left, then every variable with its value in each mode. Press a value to change it.
final class VariableList: NSView {
  private unowned let board: ModeBoard; private weak var engine: Engine?
  private let find = Field(icon: "magnifyingglass", numeric: false, help: "Find a variable by name or value"), left = QuickScroll(), table = VariableTable(), scroll = PanelScroll(), foot = NSView(), head = VariableHead()
  private(set) var groups: [Modes.Group] = [], at = 0, query = ""; /// Names of what links lead to, and the colours they end at, read together with the list.
  private var names: [GUID: String] = [:], ends: [GUID: [NSColor?]] = [:]
  private var picked: (item: GUID, mode: Int)?, loading = false, stale = false
  private static let side: CGFloat = 180, top: CGFloat = 38, bottom: CGFloat = 48
  override var isFlipped: Bool { true }
  init(_ b: ModeBoard, _ e: Engine, frame f: NSRect) {
    board = b; engine = e; super.init(frame: f); wantsLayer = true; let s = NSShadow(); s.shadowBlurRadius = 24; s.shadowOffset = NSSize(width: 0, height: -6); s.shadowColor = NSColor.black.withAlphaComponent(0.28); shadow = s
    let surface = Surface(frame: bounds); surface.autoresizingMask = [.width, .height]; addSubview(surface); let w = bounds.width, h = bounds.height
    let t = label("Variables", 12, UI.ink, .semibold); t.frame = NSRect(x: 12, y: 11, width: 90, height: 16); let x = Button("", icon: "xmark", .ghost, size: .compact, help: "Close (Esc)") { [weak b] in b?.closeList() }; x.frame = NSRect(x: w - 32, y: 8, width: 22, height: 22)
    find.frame = NSRect(x: Self.side + 10, y: 5, width: min(280, w - Self.side - 60), height: 28); find.placeholder = "Find a variable"; find.typed = { [weak self] in self?.query = $0; self?.show() }
    left.frame = NSRect(x: 0, y: Self.top + 4, width: Self.side, height: h - Self.top - 8); head.frame = NSRect(x: Self.side + 1, y: Self.top, width: w - Self.side - 2, height: 28)
    scroll.frame = NSRect(x: Self.side + 1, y: Self.top + 28, width: w - Self.side - 2, height: h - Self.top - 28 - Self.bottom); scroll.documentView = table; scroll.hasVerticalScroller = true; scroll.verticalScroller = SlimScroller(); scroll.scrollerStyle = .overlay; scroll.drawsBackground = false; scroll.automaticallyAdjustsContentInsets = false
    foot.frame = NSRect(x: Self.side + 1, y: h - Self.bottom, width: w - Self.side - 2, height: Self.bottom - 1)
    for v in [t, x, find, left, head, scroll, foot] as [NSView] { addSubview(v) }
    left.list.name = "Sets"; left.list.empty = ""; left.list.make = { [weak self] i in guard let self, self.groups.indices.contains(i) else { return QuickRow() }; let g = self.groups[i]; return QuickRow(title: g.name, detail: "\(g.items.count)", checked: i == self.at && self.query.isEmpty) }
    left.list.act = { [weak self] in guard let self else { return }; self.at = $0; self.picked = nil; if !self.query.isEmpty { self.query = ""; self.find.value = "" }; self.show(); self.left.list.needsDisplay = true }
    left.list.help = { [weak self] i in guard let self, self.groups.indices.contains(i) else { return nil }; return self.groups[i].library ? "\(self.groups[i].name), from a library" : self.groups[i].name }
    table.press = { [weak self] id, m in self?.pick(id, m) }; setAccessibilityElement(true); setAccessibilityRole(.group); setAccessibilityLabel("Variables"); hint("Reading…") }
  required init?(coder: NSCoder) { nil }
  /// The card takes every press on it, so nothing behind it moves.
  override func mouseDown(with e: NSEvent) {}
  override func scrollWheel(with e: NSEvent) {}
  override func draw(_ r: NSRect) {}

  func start() { window?.makeFirstResponder(find); load() }
  func reload() { if loading { stale = true } else { load() } }
  /// Read away from the main thread, a few at a time.
  private func load() {
    guard let e = engine else { return }; loading = true
    let t = Thread {
      let (l, names, ends) = e.shared { pause -> ([Modes.Group], [GUID: String], [GUID: [NSColor?]]) in
        let m = e.scene.modes, l = m.groups(items: true) { _ = pause() }; var names: [GUID: String] = [:], ends: [GUID: [NSColor?]] = [:], n = 0
        for g in l { for v in g.items where v.values.contains(where: { if case .link? = $0 { true } else { false } }) {
          n += 1; if n % 32 == 0 { _ = pause() }; for case .link(let to)? in v.values where names[to] == nil { names[to] = m.name(to) }
          if v.kind == .color { ends[v.id] = g.modes.map { if case .color(let c)? = m.shown(v.id, set: g.id, mode: $0.id) { NSColor(srgbRed: c[0], green: c[1], blue: c[2], alpha: c[3]) } else { nil } } } } }
        return (l, names, ends) }
      DispatchQueue.main.async { [weak self] in guard let self else { return }; self.loading = false; self.names = names; self.ends = ends; let was = self.groups.indices.contains(self.at) ? self.groups[self.at].id : nil, first = self.groups.isEmpty; self.groups = l; self.at = l.firstIndex { $0.id == was } ?? l.firstIndex { $0.modes.count > 1 } ?? 0
        self.left.list.set(l.map { _ in .item }); self.show(keep: !first); if self.stale { self.stale = false; self.load() } } }
    t.stackSize = 4 << 20; t.qualityOfService = .userInitiated; t.start() }

  /// Rows of one set, or with something typed the matches in all of them.
  private func show(keep: Bool = false) {
    let w = FileSearch.split(query); var rows: [VariableTable.Row] = []
    for (k, g) in groups.enumerated() where w.isEmpty ? k == at : true {
      var section = "\u{0}", some = false
      for v in w.isEmpty ? together(g.items) : g.items { let parts = v.name.split(separator: "/").map { $0.trimmingCharacters(in: .whitespaces) }, group = parts.dropLast().joined(separator: " / ")
        if !w.isEmpty { let all = v.name + " " + v.values.map { $0.map(text) ?? "" }.joined(separator: " "); guard w.allSatisfy({ all.localizedCaseInsensitiveContains($0) }) else { continue } }
        if !w.isEmpty, !some { some = true; rows.append(.init(title: g.name, head: true)) }
        if w.isEmpty, group != section { section = group; if !group.isEmpty { rows.append(.init(title: group, head: true)) } }
        rows.append(.init(title: w.isEmpty ? parts.last ?? v.name : parts.joined(separator: " / "), head: false, id: v.id, cells: v.values.enumerated().map { k, x in cell(x, v.id, k) })) } }
    let columns = w.isEmpty ? groups.indices.contains(at) ? groups[at].modes.count : 1 : max(1, groups.map { $0.modes.count }.max() ?? 1)
    head.titles = w.isEmpty ? groups.indices.contains(at) ? groups[at].modes.indices.map { board.title(groups[at], $0) } : [] : ["Values"]; head.columns = columns; table.empty = groups.isEmpty ? loading ? "" : "This file has no variables." : "Nothing with that name."
    table.set(rows, columns: columns, words: w); if !keep { scroll.contentView.scroll(to: .zero); scroll.reflectScrolledClipView(scroll.contentView) }; edit() }
  /// Everything with the same group under one heading, groups in the order the file has them.
  private func together(_ l: [Modes.Item]) -> [Modes.Item] {
    var at: [Substring: Int] = [:], out: [[Modes.Item]] = []
    for v in l { let k = v.name.lastIndex(of: "/").map { v.name[..<$0] } ?? ""; if let i = at[k] { out[i].append(v) } else { at[k] = out.count; out.append([v]) } }; return out.flatMap { $0 } }
  private func text(_ v: Modes.Value) -> String {
    switch v { case .color(let c): return "#" + ColorField.hex(NSColor(srgbRed: c[0], green: c[1], blue: c[2], alpha: 1)) + (c[3] < 0.995 ? " \(Field.text(Double(c[3]) * 100))%" : ""); case .number(let d): return Field.text(d); case .text(let s): return s; case .bool(let b): return b ? "On" : "Off"
      case .link(let g): return names[g].map { $0.split(separator: "/").suffix(2).joined(separator: "/") } ?? "Missing variable"; case .formula: return "Worked out" } }
  private func cell(_ v: Modes.Value?, _ id: GUID, _ k: Int) -> VariableTable.Cell {
    guard let v else { return .init(text: "–") }; var c: NSColor?, link = false; if case .link = v { link = true; c = ends[id]?[k] } else if case .color(let x) = v { c = NSColor(srgbRed: x[0], green: x[1], blue: x[2], alpha: x[3]) }
    return .init(text: text(v), color: c, link: link) }

  // MARK: Changing a value
  func pick(_ id: GUID, _ mode: Int) { picked = (id, mode); edit() }
  private func hint(_ s: String) { foot.subviews.forEach { $0.removeFromSuperview() }; let l = label(s, 12, UI.dim); l.lineBreakMode = .byTruncatingTail; l.frame = NSRect(x: 14, y: 16, width: foot.bounds.width - 28, height: 16); foot.addSubview(l) }
  /// The line at the bottom: the chosen value with the control it needs.
  private func edit() {
    guard let p = picked, let g = groups.first(where: { $0.items.contains { $0.id == p.item } }), let v = g.items.first(where: { $0.id == p.item }), g.modes.indices.contains(p.mode) else { table.chosen = nil; hint(groups.isEmpty ? "" : "Press a value to change it."); return }
    table.chosen = p; foot.subviews.forEach { $0.removeFromSuperview() }; let mode = g.modes[p.mode].id, value = v.values[p.mode]
    func set(_ x: Modes.Value) { board.editor.act { e in (try e.scene.modes.assign(x, to: v.id, mode: mode), nil) } }
    var controls: [NSView] = []
    switch value {
    case .link(let to)?:
      let l = label("Follows " + (names[to] ?? "a missing variable"), 12, UI.dim); l.lineBreakMode = .byTruncatingTail; controls = [l]
      if let x = engine.flatMap({ e in e.sync { e.scene.modes.shown(v.id, set: g.id, mode: mode) } }) { controls.append(Button("Give it its own value", .secondary, help: "Stops following, and keeps what it shows now") { set(x) }) }
    case .color(let c)?: let f = ColorField(); f.set(NSColor(srgbRed: c[0], green: c[1], blue: c[2], alpha: 1), enabled: true); f.alpha.value = Field.text(Double(c[3]) * 100)
      f.commit = { x in if let q = x.usingColorSpace(.sRGB) { set(.color([q.redComponent, q.greenComponent, q.blueComponent, q.alphaComponent])) } }; f.pick = { x in if let q = x.usingColorSpace(.sRGB) { set(.color([q.redComponent, q.greenComponent, q.blueComponent, c[3]])) } }
      f.alpha.commit = { t in if let d = Double(t) { set(.color([c[0], c[1], c[2], min(max(CGFloat(d) / 100, 0), 1)])) } }; f.widthAnchor.constraint(equalToConstant: 190).isActive = true; controls = [f]
    case .number(let d)?: let f = Field("", help: "Value"); f.value = Field.text(d); f.commit = { t in if let d = Double(t) { set(.number(d)) } }; f.widthAnchor.constraint(equalToConstant: 110).isActive = true; controls = [f]
    case .text(let s)?: let f = Field("", numeric: false, help: "Value"); f.value = s; f.commit = { set(.text($0)) }; f.widthAnchor.constraint(equalToConstant: 220).isActive = true; controls = [f]
    case .bool(let b)?: let t = Toggle("", isOn: b, help: "On or off"); t.changed = { set(.bool($0)) }; controls = [t]
    case .formula?: controls = [label("Worked out from others, so it can't be changed here.", 12, UI.dim)]
    case nil: controls = [label("No value in this mode.", 12, UI.dim)] }
    let name = label((v.name.split(separator: "/").last.map(String.init) ?? v.name) + (g.modes.count > 1 ? " · " + board.title(g, p.mode) : ""), 12, UI.ink, .medium); name.lineBreakMode = .byTruncatingTail; name.setContentCompressionResistancePriority(.init(200), for: .horizontal); name.toolTip = g.library ? "From a library. A change here stays in this file." : v.name
    let more = g.library ? [label("From a library", 11)] : []; let row = NSStackView(views: [name] + controls + [NSView()] + more); row.spacing = 12; row.frame = NSRect(x: 14, y: 9, width: foot.bounds.width - 28, height: 28); row.autoresizingMask = [.width]; foot.addSubview(row) }
  /// For tests.
  var state: String { "\(groups.count) sets, \(groups.reduce(0) { $0 + $1.items.count }) variables, showing \(table.rows.count) rows, \(head.columns) columns, picked \(picked != nil)" }
  func pickFirst(_ mode: Int) -> GUID? { guard let r = table.rows.first(where: { !$0.head && $0.cells.indices.contains(mode) && $0.cells[mode].color != nil && !$0.cells[mode].link }) else { return nil }; pick(r.id, mode); return r.id }
  func search(_ s: String) { query = s; find.value = s; show() }
  func set(at i: Int) { left.list.act(i) }
}

final class VariableHead: NSView {
  var titles: [String] = [] { didSet { needsDisplay = true } }
  var columns = 1 { didSet { needsDisplay = true } }
  override var isFlipped: Bool { true }
  override func draw(_ r: NSRect) {
    UI.line.setFill(); NSRect(x: 0, y: 0, width: bounds.width, height: 1).fill(); NSRect(x: 0, y: bounds.height - 1, width: bounds.width, height: 1).fill(); let cut = NSMutableParagraphStyle(); cut.lineBreakMode = .byTruncatingTail
    for (k, t) in (["Name"] + titles).enumerated() { let q = k == 0 ? NSRect(x: 14, y: 0, width: VariableTable.first(bounds.width, columns) - 20, height: 0) : VariableTable.column(k - 1, bounds.width, columns).insetBy(dx: 8, dy: 0)
      NSAttributedString(string: t, attributes: [.font: NSFont.systemFont(ofSize: 11, weight: .medium), .foregroundColor: UI.dim, .paragraphStyle: cut]).draw(in: NSRect(x: q.minX, y: 7, width: max(0, q.width), height: 15)) } }
}

/// Draws only the rows in view.
final class VariableTable: NSView {
  struct Cell { var text = "", color: NSColor?, link = false }
  struct Row { var title = "", head = false, id: GUID = 0, cells: [Cell] = [] }
  private(set) var rows: [Row] = []; private var columns = 1, words: [String] = []
  private var hot: (row: Int, column: Int)? { didSet { if hot?.row != oldValue?.row || hot?.column != oldValue?.column { needsDisplay = true } } }
  var empty = "", press: (GUID, Int) -> Void = { _, _ in }
  var chosen: (item: GUID, mode: Int)? { didSet { needsDisplay = true } }
  static let tall: CGFloat = 28
  override var isFlipped: Bool { true }
  static func first(_ w: CGFloat, _ n: Int) -> CGFloat { n > 4 ? 170 : max(170, w * 0.36) }
  static func column(_ k: Int, _ w: CGFloat, _ n: Int) -> NSRect { let a = first(w, n), s = (w - a - 8) / CGFloat(max(n, 1)); return NSRect(x: a + CGFloat(k) * s, y: 0, width: s, height: tall) }
  func set(_ r: [Row], columns: Int, words: [String]) { rows = r; self.columns = columns; self.words = words; hot = nil; let c = enclosingScrollView?.contentView.bounds.size ?? .zero; setFrameSize(NSSize(width: c.width, height: max(CGFloat(r.count) * Self.tall + 6, c.height))); needsDisplay = true }
  private func spot(_ e: NSEvent) -> (row: Int, column: Int)? { let p = convert(e.locationInWindow, from: nil), i = Int(p.y / Self.tall); guard p.y >= 0, rows.indices.contains(i), !rows[i].head else { return nil }; return rows[i].cells.indices.first { Self.column($0, bounds.width, columns).insetBy(dx: 0, dy: -1e6).contains(p) }.map { (i, $0) } }
  override func updateTrackingAreas() { trackingAreas.forEach(removeTrackingArea); addTrackingArea(NSTrackingArea(rect: bounds, options: [.mouseMoved, .mouseEnteredAndExited, .activeAlways, .inVisibleRect], owner: self)); super.updateTrackingAreas() }
  override func mouseMoved(with e: NSEvent) { hot = spot(e) }
  override func mouseExited(with e: NSEvent) { hot = nil }
  override func acceptsFirstMouse(for e: NSEvent?) -> Bool { true }
  override func mouseDown(with e: NSEvent) { if let s = spot(e) { press(rows[s.row].id, s.column) } }
  override func draw(_ dirty: NSRect) {
    let cut = NSMutableParagraphStyle(); cut.lineBreakMode = .byTruncatingTail
    func write(_ s: String, _ q: NSRect, _ c: NSColor, _ w: NSFont.Weight = .regular, _ size: CGFloat = 12) { guard q.width > 8 else { return }; NSAttributedString(string: s.prefix(200).split(whereSeparator: \.isNewline).joined(separator: " "), attributes: [.font: NSFont.systemFont(ofSize: size, weight: w), .foregroundColor: c, .paragraphStyle: cut]).draw(in: NSRect(x: q.minX, y: q.midY - 8, width: q.width, height: 16)) }
    guard !rows.isEmpty else { write(empty, NSRect(x: 14, y: 4, width: bounds.width - 28, height: 28), UI.dim); return }
    for i in max(0, Int(dirty.minY / Self.tall))..<max(0, min(rows.count, Int(dirty.maxY / Self.tall) + 1)) where rows.indices.contains(i) {
      let r = rows[i], y = CGFloat(i) * Self.tall; if r.head { write(r.title, NSRect(x: 14, y: y + 4, width: bounds.width - 28, height: Self.tall - 4), UI.dim, .semibold, 11); continue }
      write(r.title, NSRect(x: 14, y: y, width: Self.first(bounds.width, columns) - 20, height: Self.tall), UI.ink)
      for (k, c) in r.cells.enumerated() { let q = Self.column(k, bounds.width, columns).offsetBy(dx: 0, dy: y), box = NSBezierPath(roundedRect: q.insetBy(dx: 1, dy: 1.5), xRadius: 6, yRadius: 6)
        if chosen?.item == r.id, chosen?.mode == k { UI.tint.setFill(); box.fill() } else if hot?.row == i, hot?.column == k { UI.raised.setFill(); box.fill() }; var x = q.minX + 8
        if let s = c.color { let p = NSBezierPath(roundedRect: NSRect(x: x + 0.5, y: q.midY - 8, width: 16, height: 16), xRadius: 4, yRadius: 4); if s.alphaComponent < 1 { UI.c(255, 255, 255).setFill(); p.fill() }; s.setFill(); p.fill(); UI.lineHover.setStroke(); p.stroke(); x += 24 }
        write(c.text, NSRect(x: x, y: y, width: q.maxX - x - 6, height: Self.tall), c.link ? UI.dim : UI.ink) } } }
}
