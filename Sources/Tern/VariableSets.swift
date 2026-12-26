import AppKit
import FigCodec
import UniformTypeIdentifiers

/// How much variables are used and where, exchanging one set for another, files of variables, and moving things around by hand.
extension VariableList {
  // MARK: Uses
  /// Counted aside once the list is there. The first time the whole file is read, after that only what changed.
  func count() {
    guard let e = engine, !counting else { countAgain = true; return }; counting = true; countAgain = false
    let t = Thread { let s = e.shared { pause in VariableSearch(e.scene) { _ = pause() } }, l = s.count()
      DispatchQueue.main.async { [weak self] in guard let self else { return }; self.counting = false; if self.tally != l { self.tally = l; self.setList.needsDisplay = true; self.table.needsDisplay = true }; if self.countAgain { self.count() } } }
    t.stackSize = 4 << 20; t.qualityOfService = .utility; t.start() }
  private static func many(_ n: Int, _ one: String, _ more: String) -> String { "\(n.formatted(.number.locale(Locale(identifier: "en_US")))) \(n == 1 ? one : more)" }
  /// Under the name of a set: how much is in it and how much of the design follows it.
  func brief(_ g: Modes.Group) -> String {
    let a = "\(g.items.count) variable\(g.items.count == 1 ? "" : "s")"; guard let c = tally?.ofSet(g.id) else { return a }
    return a + " · " + (c.onPages > 0 ? Self.many(c.onPages, "layer", "layers") : c.away > 0 ? "only components" : c.styles > 0 ? "only styles" : c.variables > 0 ? "only variables" : "not used") }
  /// All of it, for the tooltip and the details.
  static func uses(_ c: UseCount) -> String {
    if c.none { return "Nothing uses it." }; var l: [String] = []
    if c.layers > 0 { l.append(many(c.layers, "layer", "layers") + " on the pages") }; if c.changes > 0 { l.append(many(c.changes, "change", "changes") + " in copies of components") }; if c.away > 0 { l.append(many(c.away, "layer", "layers") + " in library components") }
    if c.styles > 0 { l.append(many(c.styles, "style", "styles")) }; if c.variables > 0 { l.append(many(c.variables, "other variable", "other variables")) }; return "Used by " + l.joined(separator: ", ") + "." }
  func told(_ g: Modes.Group) -> String { "\(g.home). \(g.modes.map(\.name).joined(separator: ", ")). " + (tally.map { Self.uses($0.ofSet(g.id)) } ?? "Counting…") }
  func told(variable g: GUID) -> (text: String, quiet: Bool)? { guard let c = tally?[g] else { return nil }; return (c.onPages > 0 ? c.onPages.formatted(.number.notation(.compactName).locale(Locale(identifier: "en_US"))) : "", c.none) }

  /// Finds the layers that follow any of these, asks which page when there are several, and goes there.
  func showUses(_ ids: Set<GUID>, _ name: String) {
    guard let e = engine else { return }; let editor = board.editor, title = Modes.brief(name)
    let t = Thread { let l = e.shared { pause in VariableSearch(e.scene) { _ = pause() } }.find(ids); DispatchQueue.main.async { [weak self] in guard let self, editor.engine === e else { return }
      let by = Dictionary(grouping: l, by: { $0.page ?? -1 }), here = editor.pageIndex; guard !by.isEmpty else { self.toast("No layer on a page uses “\(title)” directly"); return }
      if by.count == 1, let p = by.first { self.go(p.key, p.value, title); return }
      let names = editor.pages.items; func row(_ p: Int) -> MenuEntry { let n = by[p]!.count; return MenuEntry(p == here ? "This Page" : names.indices.contains(p) ? names[p] : "Page \(p + 1)", shortcut: "\(n)") { [weak self] in self?.go(p, by[p]!, title) } }
      let out = (by[here] == nil ? [] : [row(here), .separator]) + by.keys.filter { $0 != here }.sorted().map(row); MenuList.show([.header("Layers that use “\(title)”")] + out, from: NSRect(x: self.table.visibleRect.minX + 20, y: self.table.visibleRect.minY + 20, width: 1, height: 1), in: self.table, search: out.count > 12) } }
    t.stackSize = 4 << 20; t.qualityOfService = .userInitiated; t.start() }
  /// On this page they are all selected. On another one it goes to the first.
  private func go(_ p: Int, _ l: [VariableUse], _ title: String) {
    let editor = board.editor; guard let e = engine, let root = editor.root else { return }
    guard p == editor.pageIndex, editor.complete, let page = editor.canvas.page else { let way = e.sync { l.first.map { e.scene.way(to: $0.record) } }; board.closeList(); if let way { editor.browser.go(along: way, page: p) }; if l.count > 1 { Toast.show("The first of \(l.count) layers that use “\(title)”", .info, in: root) }; return }
    let t = Thread { let found = e.shared { pause in e.scene.layers(l, on: page) { _ = pause() } }
      DispatchQueue.main.async { [weak self] in guard let self, editor.engine === e, editor.canvas.page === page else { return }; let shown = found.filter { n in var k = n; while let u = k.parent { k = u }; return k === page }; guard !shown.isEmpty else { self.toast("Those layers aren't there any more"); return }
        self.board.closeList(); editor.canvas.select(shown); editor.reveal(editor.canvas.selected); editor.fill(editor.canvas.selected); editor.canvas.fit(shown.prefix(400).reduce(CGRect.null) { $0.union($1.pageFrame) }); if shown.count < l.count { Toast.show("Selected the first \(shown.count) of \(l.count) layers", .info, in: root) } else { Toast.show("Selected \(shown.count) layer\(shown.count == 1 ? "" : "s") that use\(shown.count == 1 ? "s" : "") “\(title)”", .info, in: root) } } }
    t.stackSize = 16 << 20; t.qualityOfService = .userInitiated; t.start() }
  private func toast(_ s: String) { if let v = board.editor.root { Toast.show(s, .info, in: v) } }

  // MARK: One set for another
  func swap(_ i: Int, to: GUID? = nil) { guard let e = engine, groups.indices.contains(i) else { return }; finish(); let p = SwapPanel(self, e, groups[i], groups, to); Popup.show(TitledPanel("Use another collection", p), from: rect(set: i), in: setList, side: .left, focus: p) }

  // MARK: Files
  func fileMenu() -> [MenuEntry] {
    let own = groups.filter { !$0.library && !$0.items.isEmpty }.map(\.id), all = groups.filter { !$0.items.isEmpty }.map(\.id), into = set.flatMap { $0.library ? nil : $0 }
    return [.header("JSON design tokens"), MenuEntry("Open as new collections…", icon: "square.and.arrow.down") { [weak self] in self?.bring(nil) }, MenuEntry(into.map { "Open Into “\($0.name)”…" } ?? "Open into a collection…", icon: "square.and.arrow.down.on.square", enabled: into != nil) { [weak self] in self?.bring(into?.id) }, .separator,
      MenuEntry(set.map { "Save “\($0.name)”…" } ?? "Save a collection…", icon: "square.and.arrow.up", enabled: set?.items.isEmpty == false) { [weak self] in if let self, let g = self.set { self.save([g.id], g.name) } },
      MenuEntry("Save this file's collections…", icon: "square.and.arrow.up", enabled: !own.isEmpty) { [weak self] in self?.save(own, "Variables") }, MenuEntry("Save all collections…", icon: "square.and.arrow.up", enabled: all.count > own.count) { [weak self] in self?.save(all, "All variables") }] }
  func save(_ l: [GUID], _ name: String) {
    guard let e = engine else { return }; let p = NSSavePanel(); p.allowedContentTypes = [.json]; p.nameFieldStringValue = name.replacingOccurrences(of: "/", with: "-") + ".tokens.json"; guard p.ask() == .OK, let u = p.url else { return }
    DispatchQueue.global(qos: .userInitiated).async { let r = Result { let t = try e.shared { pause in try e.scene.modes.tokens(of: l) { _ = pause() } }; try t.data.write(to: u, options: .atomic) }
      DispatchQueue.main.async { [weak self] in switch r { case .success: self?.toast("Saved “\(u.lastPathComponent)”"); case .failure(let x as Refusal): self?.board.editor.say(x); case .failure(let x): NSAlert(error: x).ask() } } } }
  func bring(_ into: GUID?) {
    let p = NSOpenPanel(); p.allowedContentTypes = [.json]; p.allowsMultipleSelection = true; p.prompt = "Open"; p.message = "Choose a file of design tokens, or one file for each mode of a collection"; guard p.ask() == .OK, !p.urls.isEmpty else { return }; bring(p.urls, into) }
  /// Read aside, made in one step here.
  func bring(_ l: [URL], _ into: GUID?) {
    guard let e = engine else { return }; let editor = board.editor
    DispatchQueue.global(qos: .userInitiated).async { let r = Result { try TokenFile(l.map { u in guard (try u.resourceValues(forKeys: [.fileSizeKey]).fileSize ?? 0) < 50 << 20 else { throw Refusal("“\(u.lastPathComponent)” is too large for a file of variables") }; return (u.lastPathComponent, try Data(contentsOf: u)) }) }
      DispatchQueue.main.async { [weak self] in guard let self, editor.engine === e else { return }
        switch r { case .failure(let x as Refusal): editor.say(x); case .failure(let x): NSAlert(error: x).ask()
        case .success(let f): var told = ""; self.act { m in let r = try f.apply(to: m, into: into); var s: [String] = []; if r.made > 0 { s.append("Added \(r.made) variable\(r.made == 1 ? "" : "s")") }; if r.changed > 0 { s.append(s.isEmpty ? "Changed \(r.changed)" : "changed \(r.changed)") }; if s.isEmpty { s.append("Nothing in it is new") }
            if !f.skipped.isEmpty { s.append("left out \(f.skipped.count) that variables can't hold") }; if r.lost > 0 { s.append("\(r.lost) followed something that isn't here") }; told = s.joined(separator: ", "); return r.step }; if !told.isEmpty { self.toast(told) } } } } }

  // MARK: Moving by hand
  func copySet(_ g: GUID) { make({ try $0.duplicate(set: g) }) { [weak self] id in guard let self, let i = self.groups.firstIndex(where: { $0.id == id }) else { return }; self.open(i); self.renameSet(i) } }
  /// Follows the mouse until it is let go. `at` says where a line should show for a point. Nil when it hardly moved.
  fileprivate func pull(_ e: NSEvent, in v: NSView, _ at: (NSPoint) -> NSRect?) -> NSPoint? {
    let from = v.convert(e.locationInWindow, from: nil), line = VariableDropLine(); var moved = false, last = from; defer { line.removeFromSuperview() }
    while let n = (v.window ?? window)?.nextEvent(matching: [.leftMouseDragged, .leftMouseUp, .keyDown]) {
      if n.type == .keyDown { if n.keyCode == 53 { return nil }; continue }; last = v.convert(n.locationInWindow, from: nil); if n.type == .leftMouseUp { return moved ? last : nil }
      if !moved, hypot(last.x - from.x, last.y - from.y) < 5 { continue }; moved = true; v.autoscroll(with: n); if let r = at(last) { line.frame = r; if line.superview == nil { v.addSubview(line) } } else { line.removeFromSuperview() } }
    return nil }
  func dragSet(_ e: NSEvent, _ k: Int) {
    guard groups.indices.contains(k), !groups[k].library, e.type == .leftMouseDown else { return }; let own = groups.indices.filter { !groups[$0].library }, l = setList; guard own.count > 1 else { return }
    func gap(_ p: NSPoint) -> Int { own.firstIndex { p.y < rect(set: $0).midY } ?? own.count }
    guard let p = pull(e, in: l, { p in let i = gap(p), y = i < own.count ? self.rect(set: own[i]).minY : self.rect(set: own.last!).maxY; return NSRect(x: 8, y: y - 1, width: l.bounds.width - 16, height: 2) }) else { return }
    let i = gap(p), id = groups[k].id, before = i < own.count ? groups[own[i]].id : nil; guard before != id else { return }; act { try $0.move(set: id, before: before) } }
  func dragMode(_ e: NSEvent, _ k: Int) {
    guard let g = set, !g.library, g.modes.count > 1, g.modes.indices.contains(k) else { return }; let n = g.modes.count, h = head
    func gap(_ p: NSPoint) -> Int { (0..<n).first { p.x < h.rect($0).midX } ?? n }
    guard let p = pull(e, in: h, { p in let i = gap(p); return NSRect(x: (i < n ? h.rect(i).minX : h.rect(n - 1).maxX) - 1, y: 3, width: 2, height: h.bounds.height - 6) }) else { return }; let i = gap(p), to = i > k ? i - 1 : i; if to != k { act { try $0.move(mode: g.modes[k].id, of: g.id, to: to) } } }
  /// Between two rows, or into another group, which changes the start of its name.
  /// Everything that is chosen moves along. False when it hardly moved.
  @discardableResult func dragItem(_ e: NSEvent, _ i: Int) -> Bool {
    guard query.isEmpty, e.type == .leftMouseDown, let g = set, !g.library, table.rows.indices.contains(i), let v = table.rows[i].item else { return false }; let rows = table.rows, t = VariableTable.tall, chosen = table.several, ids = chosen.contains(v.id) ? chosen : [v.id], gone = Swift.Set(ids)
    func gap(_ p: NSPoint) -> Int { let n = min(max(Int((p.y / t).rounded()), 0), rows.count); return n == 0 && rows.first?.head == true ? 1 : n }
    guard let p = pull(e, in: table, { p in NSRect(x: 8, y: CGFloat(gap(p)) * t - 1, width: self.table.first - 12, height: 2) }) else { return false }; let at = gap(p); if ids.count == 1, at == i || at == i + 1 { return true }
    let path = (at > 0 ? rows[at - 1] : rows.first)?.path ?? ""; var k = at - 1; while k >= 0, let x = rows[k].item, gone.contains(x.id) { k -= 1 }
    let order = g.items.map(\.id).filter { !gone.contains($0) }, after: GUID?
    if k >= 0, let u = rows[k].item { after = u.id } else { let first = g.items.first { x in !gone.contains(x.id) && Modes.split(x.name).up == path }?.id; after = first.flatMap { f in order.firstIndex(of: f) }.flatMap { $0 > 0 ? order[$0 - 1] : nil } }
    let names = Dictionary(uniqueKeysWithValues: g.items.filter { gone.contains($0.id) }.compactMap { x -> (GUID, String)? in let n = Modes.split(x.name), to = path.isEmpty ? n.last : path + "/" + n.last; return to == x.name ? nil : (x.id, to) })
    board.editor.act(sizes: false) { e in let m = e.scene.modes; return (try e.scene.recorded { if !names.isEmpty { _ = try m.rename(names) }; _ = try m.move(ids, after: after) }, nil) }; return true }
  /// A group between two others, or into one, which changes the start of the names in it.
  func dragGroup(_ e: NSEvent, _ from: String) {
    guard query.isEmpty, e.type == .leftMouseDown, let g = set, !g.library else { return }; let l = setList, all = paths.filter { !$0.path.isEmpty }; guard let last = all.last else { return }
    func spot(_ p: NSPoint) -> (into: String, before: String?, line: NSRect) {
      for x in all { let r = l.rect(x.row); if p.y >= r.maxY { continue }; let deep = CGFloat(x.path.filter { $0 == "/" }.count) * 16; if p.y < r.minY + r.height / 4 { return (Modes.split(x.path).up, x.path, NSRect(x: 8 + deep, y: r.minY - 1, width: l.bounds.width - 16 - deep, height: 2)) }
        if p.y < r.maxY - r.height / 4 { return (x.path, nil, r.insetBy(dx: 8, dy: 2)) } }
      return ("", nil, NSRect(x: 8, y: l.rect(last.row).maxY - 1, width: l.bounds.width - 16, height: 2)) }
    guard let p = pull(e, in: l, { spot($0).line }) else { return }; let to = spot(p); guard to.into != from, !to.into.hasPrefix(from + "/"), to.before != from else { return }
    act { [weak self] m in let r = try m.move(group: from, into: to.into, before: to.before, in: g.id); self?.goTo(group: r.1); return r.0 } }

  // MARK: Details
  func details(_ v: Modes.Item, from r: NSRect, in host: NSView) {
    if fixed { board.editor.handover.tell(variable: v.id, from: host, spot: r); return }
    guard let e = engine, let d = e.sync({ e.scene.modes.details(v.id) }), let g = groups.first(where: { $0.items.contains { $0.id == v.id } }) else { return }
Popup.show(DetailsPanel(self, v, d, g), from: r, in: host) }
}

/// Where something will land.
final class VariableDropLine: NSView {
  /// A line between two things, or a frame around the one it will go into.
  override func draw(_ r: NSRect) { if bounds.height > 4 { UI.accent.setStroke(); let p = NSBezierPath(roundedRect: bounds.insetBy(dx: 0.75, dy: 0.75), xRadius: UI.radius, yRadius: UI.radius); p.lineWidth = 1.5; p.stroke(); return }; UI.accent.setFill(); NSBezierPath(roundedRect: bounds, xRadius: 1, yRadius: 1).fill() }
  override func hitTest(_ p: NSPoint) -> NSView? { nil }
}

/// What a variable is called and for, its values and its names in code, and on a second page where it is offered. Every change is one step.
final class DetailsPanel: NSView {
  override var isFlipped: Bool { true }
  override var acceptsFirstResponder: Bool { true }
  private var now: Modes.Details, name: String, note: String; private weak var list: VariableList?; private let item: Modes.Item, set: Modes.Group; private var page = 0, codes: [String]; private let body = NSStackView(); private var tabs: Segmented!
  private static let wide: CGFloat = 280, field: CGFloat = 160
  init(_ l: VariableList, _ v: Modes.Item, _ d: Modes.Details, _ g: Modes.Group) {
    list = l; now = d; item = v; set = g; name = v.name; note = v.note; codes = Modes.platforms.map(\.code).filter { d.code[$0] != nil }; super.init(frame: NSRect(x: 0, y: 0, width: Self.wide, height: 10)); setAccessibilityElement(true); setAccessibilityRole(.group); setAccessibilityLabel("Edit variable")
    let places = !Modes.places(for: v.kind).isEmpty; tabs = Segmented(places ? [.init("Details"), .init("Scope")] : [.init("Details")], index: 0, help: "Edit variable"); tabs.tabs = true; tabs.pick = { [weak self] in self?.page = $0; self?.fill() }; tabs.frame = NSRect(x: 8, y: 8, width: tabs.intrinsicContentSize.width, height: 24); addSubview(tabs)
    let x = Button("", icon: "xmark", .ghost, help: "Close (Esc)") { Popup.current?.close() }; x.frame = NSRect(x: Self.wide - 32, y: 8, width: 24, height: 24); addSubview(x)
    body.orientation = .vertical; body.alignment = .centerX; body.spacing = 8; body.translatesAutoresizingMaskIntoConstraints = false; addSubview(body); NSLayoutConstraint.activate([body.leadingAnchor.constraint(equalTo: leadingAnchor), body.topAnchor.constraint(equalTo: topAnchor, constant: 52), body.widthAnchor.constraint(equalToConstant: Self.wide)]); fill() }
  required init?(coder: NSCoder) { nil }
  override func draw(_ r: NSRect) { UI.line.setFill(); NSRect(x: 1, y: 39, width: bounds.width - 2, height: 1).fill() }
  private func fill() {
    body.arrangedSubviews.forEach { $0.removeFromSuperview() }
    for v in page == 0 ? details() : scope() { body.addArrangedSubview(v); v.widthAnchor.constraint(equalToConstant: Self.wide - (v is SideLine ? 2 : 32)).isActive = true }
    let h = 52 + body.fittingSize.height + 16; guard h != frame.height else { return }; setFrameSize(NSSize(width: Self.wide, height: h)); if window != nil { Popup.current?.resize(NSSize(width: Self.wide, height: h)) } }
  private func row(_ n: String, _ v: NSView, _ end: NSView? = nil) -> Setting { Setting(n, v, wide: end == nil ? Self.field : Self.field - 28, end: end) }
  private func details() -> [NSView] {
    let own = !set.library, n = Field("", numeric: false, help: "Name. A / puts it in a group"), d = Field("", numeric: false, help: "What it is for"); n.value = name; d.value = note; d.placeholder = "How to use this variable"; for f in [n, d] { f.isEnabled = own }
    let id = item.id; n.commit = { [weak self] t in guard let self, !t.isEmpty else { return }; name = t; list?.act { try $0.rename([id: t]) } }; d.commit = { [weak self] t in self?.note = t; self?.list?.act { try $0.describe(id, t) } }
    var out: [NSView] = [row("Name", n), row("Description", d), SideLine(), Setting.head(set.modes.count == 1 ? "Value" : "Values")]
    for (k, m) in set.modes.enumerated() where item.values.indices.contains(k) { out.append(row(set.modes.count == 1 && m.name == "Mode 1" ? "Value" : m.name, value(k, m.id))) }
    out.append(SideLine()); let left = Modes.platforms.filter { !codes.contains($0.code) }; var place: Button!
    place = Button("", icon: "plus", .ghost, help: "Add code syntax") { [weak self] in MenuList.show(left.map { p in MenuEntry(p.title) { [weak self] in self?.codes.append(p.code); self?.fill() } }, from: place.bounds, in: place) }; place.isEnabled = own && !left.isEmpty
    let t = label("Code syntax", 11, codes.isEmpty ? UI.dim : UI.ink, .semibold), head = NSStackView(views: [t, NSView(), place]); head.distribution = .fill; out.append(head)
    for p in Modes.platforms where codes.contains(p.code) { let f = Field("", numeric: false, help: "What it is called on \(p.title)"); f.placeholder = "Same as its name"; f.value = now.code[p.code] ?? ""; f.isEnabled = own; f.commit = { [weak self] s in self?.now.code[p.code] = s.isEmpty ? nil : s; self?.list?.act { try $0.code(id, p.code, s) } }
      let less = Button("", icon: "minus", .ghost, help: "Remove") { [weak self] in guard let self else { return }; codes.removeAll { $0 == p.code }; if now.code[p.code] != nil { now.code[p.code] = nil; list?.act { try $0.code(id, p.code, "") } }; fill() }; less.isEnabled = own; out.append(row(p.title, f, less)) }
    let h = Toggle("Hide from publishing", isOn: now.hidden); h.isEnabled = own; h.changed = { [weak self] on in self?.now.hidden = on; self?.list?.act { try $0.hide([id], on) } }; return out + [SideLine(), h] }
  /// The value in one mode, with what its kind needs to change it.
  private func value(_ k: Int, _ mode: GUID) -> NSView {
    guard let list else { return NSView() }; let id = item.id, v = item.values[k] ?? Modes.start(item.kind); func put(_ x: Modes.Value) { list.put(x, id, mode) }
    switch v {
    case .color(let c): let f = ColorField(); f.set(NSColor(srgbRed: c[0], green: c[1], blue: c[2], alpha: 1), enabled: true); f.alpha.value = Field.text((Double(c[3]) * 100).rounded())
      func parts(_ x: NSColor) -> [CGFloat] { let q = x.usingColorSpace(.sRGB) ?? x; return [q.redComponent, q.greenComponent, q.blueComponent] }
      f.pick = { [weak f] x in put(.color(parts(x) + [f?.full.alphaComponent ?? 1])) }; f.commit = { x in put(.color(parts(x) + [x.alphaComponent])) }; f.alpha.commit = { [weak f] _ in if let x = f?.full { put(.color(parts(x) + [x.alphaComponent])) } }; f.swatch.tapped = { [weak self, weak list] _ in Popup.current?.close(); if let i = list?.table.rows.firstIndex(where: { $0.item?.id == id }) { list?.edit(i, k, swatch: true) }; _ = self }; return f
    case .number(let d): let f = Field("", help: "Value"); f.value = VariableList.number(d); f.commit = { if let x = Double($0) { put(.number(x)) } }; f.scrubbed = { put(.number($0)) }; return f
    case .text(let s): let f = Field("", numeric: false, help: "Value"); f.value = s; f.commit = { put(.text($0)) }; return f
    case .bool(let b): let s = Segmented([.init("False"), .init("True")], index: b ? 1 : 0, help: "Value"); s.pick = { put(.bool($0 == 1)) }; return s
    case .motion(let m): let f = Field("", numeric: false, help: "Value"); f.value = m.text; f.isEnabled = false; return f
    case .link, .formula: let b = Button(list.text(v), .secondary, help: "Choose another variable") { [weak list] in Popup.current?.close(); if let i = list?.table.rows.firstIndex(where: { $0.item?.id == id }) { list?.edit(i, k) } }; b.setContentCompressionResistancePriority(.init(1), for: .horizontal); return b } }
  private func scope() -> [NSView] {
    let id = item.id, k = item.kind
    return ScopeBoxes.make(k, own: !set.library, state: { [weak self] l in guard let self else { return false }; return l.isEmpty ? now.isEverywhere : l.reduce(Bool??.none) { a, c in let b = Modes.isOn(c, self.now.scopes); return a == nil || a! == b ? .some(b) : .some(nil) } ?? false }) { [weak self] l, on in
      guard let self else { return }; now.scopes = l.isEmpty ? (on ? [Modes.everywhere] : []) : l.reduce(now.scopes) { Modes.turned($1, on, $0, k) }; let s = now.scopes; list?.act { try $0.offer([id], in: s) } } }
}

/// The boxes for where variables are offered. No codes mean everywhere at once, several stand for the words over a few boxes.
enum ScopeBoxes {
  static func make(_ k: Modes.Kind, own: Bool, state: @escaping ([String]) -> Bool?, turn: @escaping ([String], Bool) -> Void) -> [NSView] {
    final class Paint { var l: [() -> Void] = []; func run() { l.forEach { $0() } } }; let paint = Paint(), places = Modes.places(for: k)
    func box(_ t: String, _ codes: [String], inset: Bool = false) -> NSView {
      let b = Toggle(t, isOn: false); b.isEnabled = own; paint.l.append { [weak b] in b?.isOn = state(codes) }; b.changed = { on in turn(codes, on); paint.run() }; guard inset else { return b }
      let gap = NSView(); gap.widthAnchor.constraint(equalToConstant: 16).isActive = true; let s = NSStackView(views: [gap, b]); s.spacing = 8; s.distribution = .fill; return s }
    var out: [NSView] = [box("Show in all supported properties", []), SideLine()], told = ""
    for p in places { if let u = p.under, u != told { told = u; out.append(box(u, places.filter { $0.under == u }.map(\.code))) }; out.append(box(p.title, [p.code], inset: p.within != nil || p.under != nil)) }
    paint.run(); return out }
}

/// Which set layers should follow instead, what goes with what, and the button that does it.
final class SwapPanel: NSView {
  override var isFlipped: Bool { true }
  override var acceptsFirstResponder: Bool { true }
  private let list: VariableList, e: Engine, from: Modes.Group, groups: [Modes.Group], first: GUID?; private var found: [(set: GUID, match: VariableSwap.Match)] = [], busy = false
  private let pick = Dropdown(help: "Collection to follow instead"), scope = Segmented([.init("Whole File"), .init("This Page")], index: 0, help: "Which layers"), note = label("Looking for collections with the same names…", 11, UI.dim); private var run: Button!, look: Button!
  init(_ l: VariableList, _ e: Engine, _ g: Modes.Group, _ all: [Modes.Group], _ to: GUID? = nil) {
    list = l; self.e = e; from = g; groups = all; first = to; super.init(frame: NSRect(x: 0, y: 0, width: 320, height: 226)); let w: CGFloat = 296
    let t = label("Layers that follow “\(g.name)”\(g.library ? " from a library" : "") will follow", 11, UI.dim); t.lineBreakMode = .byWordWrapping; t.maximumNumberOfLines = 3; t.preferredMaxLayoutWidth = w; t.toolTip = g.home; let tall = min(48, ceil(t.cell!.cellSize(forBounds: NSRect(x: 0, y: 0, width: w, height: 200)).height)), d = max(0, tall - 16); t.frame = NSRect(x: 12, y: 2, width: w, height: tall); frame.size.height += d; pick.frame = NSRect(x: 12, y: 24 + d, width: w, height: 28); scope.frame = NSRect(x: 12, y: 60 + d, width: w, height: 28)
    note.frame = NSRect(x: 12, y: 98 + d, width: w, height: 80); note.maximumNumberOfLines = 5; note.lineBreakMode = .byWordWrapping; note.preferredMaxLayoutWidth = w
    run = Button("Use It Instead", .primary, help: "Change the layers, as one step") { [weak self] in self?.start() }; run.frame = NSRect(x: 12 + 96 + 8, y: 186 + d, width: w - 104, height: 28); run.isEnabled = false
    look = Button("Compare", .secondary, help: "See both values of every variable") { [weak self] in guard let self, self.found.indices.contains(self.pick.index) else { return }; let l = self.list, a = self.from.id, b = self.found[self.pick.index].set; Popup.current?.close(); l.compare(a, b) }; look.frame = NSRect(x: 12, y: 186 + d, width: 96, height: 28); look.isEnabled = false; addSubview(look); pick.isEnabled = false; for v in [t, pick, scope, note, run] as [NSView] { addSubview(v) }; pick.pick = { [weak self] _ in self?.tell() }
    DispatchQueue.global(qos: .userInitiated).async { let p = e.shared { _ in e.scene.modes.partners(of: g.id) }; DispatchQueue.main.async { [weak self] in self?.show(p) } } }
  required init?(coder: NSCoder) { nil }
  /// The file's own sets first, each told apart by how much of it fits.
  private func show(_ p: [(set: GUID, match: VariableSwap.Match)]) {
    let own = Set(groups.filter { !$0.library }.map(\.id)); found = p.filter { own.contains($0.set) } + p.filter { !own.contains($0.set) }; guard !found.isEmpty else { note.stringValue = "No other collection has variables with the same names. Rename them, or duplicate this collection, and try again."; return }
    pick.items = found.map { f in let g = groups.first { $0.id == f.set }; return "\(g?.home ?? "") (\(f.match.count) of \(from.items.count))" }; pick.index = found.firstIndex { $0.set == first } ?? 0; pick.isEnabled = true; run.isEnabled = true; look.isEnabled = true; tell() }
  private func tell() {
    guard found.indices.contains(pick.index) else { return }; let m = found[pick.index].match; var s = "\(m.count) of \(from.items.count) variables have the same name there."
    if m.differ > 0 { s += " \(m.differ) of them \(m.differ == 1 ? "has another value" : "have other values"), so some layers will look different." }; if !m.missing.isEmpty { s += " Not there: " + m.missing.prefix(3).map(Modes.brief).joined(separator: ", ") + (m.missing.count > 3 ? " and \(m.missing.count - 3) more" : "") + ". Layers with those stay as they are." }; note.stringValue = s; note.toolTip = m.missing.joined(separator: "\n") }
  private func start() {
    guard !busy, found.indices.contains(pick.index) else { return }; busy = true; run.isEnabled = false; look.isEnabled = false; pick.isEnabled = false; scope.isEnabled = false; note.stringValue = "Changing layers…"
    let m = found[pick.index].match, editor = list.board.editor, page = scope.index == 1 ? editor.canvas.page?.index : nil, name = (groups.first { $0.id == found[pick.index].set }?.home ?? ""), list = list, e = e
    let t = Thread { let r = Result { try VariableSwap.work(e, m.from, m.to, page: page) }
      DispatchQueue.main.async { [weak self] in guard editor.engine === e else { return }
        switch r { case .failure(let x as Refusal): editor.say(x); self?.reset(); case .failure(let x): NSAlert(error: x).ask(); self?.reset()
        case .success(let w): var done = false; editor.act(sizes: false) { g in let s = try g.scene.apply(w); done = true; return (s, nil) }; guard done else { self?.reset(); return }; Popup.current?.close()
          let n = w.uses.onPages, left = w.left.onPages, away = w.uses.away; var s = n > 0 ? "\(n.formatted()) layer\(n == 1 ? "" : "s")\(page != nil ? " on this page" : "") now follow\(n == 1 ? "s" : "") “\(name)”" : "Everything that followed it now follows “\(name)”"; if n > 0, away > 0 { s += ", and \(away.formatted()) in library components" }; if left > 0 { s += ". \(left.formatted()) had no match and stay\(left == 1 ? "s" : "")" }
          if let v = editor.root { Toast.show(s, .done, in: v, stay: 12, action: ("Undo", { [weak editor] in editor?.undoEdit() })) }; list.count() } } }
    t.stackSize = 16 << 20; t.qualityOfService = .userInitiated; t.start() }
  private func reset() { busy = false; run.isEnabled = true; look.isEnabled = true; pick.isEnabled = true; scope.isEnabled = true; tell() }
}

extension VariableList {
  /// A small window with the file's own collections: dragged to another place, or all of them by name. https://help.figma.com/hc/en-us/articles/15145852043927
  func reorder() { finish(); let v = SetOrder(self); order = v; Popup.show(TitledPanel("Collections", v), from: rect(set: at), in: setList, side: .right, focus: v.list) }
}

/// The order collections have here and wherever modes and variables are chosen.
final class SetOrder: NSView {
  private weak var board: VariableList?; private let rows = QuickScroll(); private var sort: Button!; private var ids: [GUID] = []; var list: QuickList { rows.list }
  override var isFlipped: Bool { true }
  init(_ b: VariableList) {
    board = b; let n = b.groups.filter { !$0.library }.count, tall = CGFloat(min(max(n, 2), 10)) * 32; super.init(frame: NSRect(x: 0, y: 0, width: 240, height: tall + 48))
    rows.frame = NSRect(x: 0, y: 0, width: 240, height: tall); addSubview(rows); sort = Button("Sort A to Z", .secondary, help: "Put collections in the order of their names") { [weak self] in self?.byName() }; sort.frame = NSRect(x: 16, y: tall + 10, width: 208, height: UI.height); addSubview(sort)
    let l = rows.list; l.name = "Collections"; l.rowHeight = 32; l.plain = true; l.make = { [weak self] i in guard let self, let g = group(i) else { return QuickRow() }; return QuickRow(title: g.name, detail: "\(g.items.count)", icon: "line.3.horizontal") }
    l.help = { _ in "Drag it to another place, or press ⌥↑ or ⌥↓" }; l.press = { [weak self] e, i in self?.drag(e, i) }
    l.menuFor = { [weak self] i in self?.menu(i) ?? [] }; l.menuAt = { [weak self] e, i in guard let self, let i else { return }; ContextMenu.show(menu(i), at: e, in: rows.list) }
    l.keys = { [weak self] e in guard let self, e.modifierFlags.contains(.option), [125, 126].contains(e.keyCode) else { return false }; if let i = rows.list.hot { shift(i, e.keyCode == 125 ? 1 : -1) }; return true }; show() }
  required init?(coder: NSCoder) { nil }
  private func group(_ i: Int) -> Modes.Group? { ids.indices.contains(i) ? board?.groups.first { $0.id == ids[i] } : nil }
  /// Reads them again, as after every change.
  func show() { let l = rows.list, was = l.hot.flatMap { ids.indices.contains($0) ? ids[$0] : nil }; ids = board?.groups.filter { !$0.library }.map(\.id) ?? []; l.set(ids.map { _ in .item }); l.hot = was.flatMap(ids.firstIndex); sort.isEnabled = ids != sorted() }
  private func sorted() -> [GUID] { (board?.groups.filter { !$0.library } ?? []).sorted { $0.name.localizedStandardCompare($1.name) == .orderedAscending }.map(\.id) }
  private func byName() { let l = sorted(); board?.act { try $0.order(sets: l) } }
  private func menu(_ i: Int) -> [MenuEntry] { [MenuEntry("Move up", icon: "arrow.up", shortcut: "⌥↑", enabled: i > 0) { [weak self] in self?.shift(i, -1) }, MenuEntry("Move down", icon: "arrow.down", shortcut: "⌥↓", enabled: i + 1 < ids.count) { [weak self] in self?.shift(i, 1) }] }
  private func shift(_ i: Int, _ d: Int) { guard ids.indices.contains(i), ids.indices.contains(i + d) else { return }; put(i, d < 0 ? i - 1 : i + 2) }
  /// Puts one in front of the row `to`, or at the end.
  private func put(_ i: Int, _ to: Int) { let id = ids[i], before = ids.indices.contains(to) ? ids[to] : nil; guard to != i, to != i + 1 else { return }; board?.act { try $0.move(set: id, before: before) } }
  private func drag(_ e: NSEvent, _ i: Int) {
    let l = rows.list, n = ids.count; func gap(_ p: NSPoint) -> Int { (0..<n).first { p.y < l.rect($0).midY } ?? n }
    guard e.type == .leftMouseDown, let p = board?.pull(e, in: l, { p in let k = gap(p); return NSRect(x: 8, y: (k < n ? l.rect(k).minY : l.rect(n - 1).maxY) - 1, width: l.bounds.width - 16, height: 2) }) else { return }; put(i, gap(p)) }
}

/// Words, fonts and visibility that follow a variable. They are chosen where the panel has them: a right click on the eye, a button beside the name of a text, and the lists of fonts and weights.
final class VariableTies {
  /// `flag`: every value says whether something shows.
  struct Tie: Sendable { let id: GUID, name: String, set: String, library: Bool, kind: Modes.Kind, text: String, uses: Set<String>, flag: Bool }
  private unowned let board: ModeBoard; var list: [Tie] = []
  init(_ b: ModeBoard) { board = b }
  private static let uses = ["TEXT_CONTENT", "FONT_FAMILY", "FONT_STYLE"]
  /// Everything but colours, with the uses of this panel it is offered for. Needs the document.
  static func read(_ s: Scene, _ pause: () -> Void) -> [Tie] {
    let m = s.modes; return m.groups(items: true, pause).flatMap { g in g.items.filter { $0.kind != .color }.map { v in
      let flag = v.kind == .bool || v.kind == .text && !v.values.isEmpty && Swift.zip(v.values, g.modes).allSatisfy { x, q in (x?.leads.isEmpty == false ? m.shown(v.id, set: g.id, mode: q.id) : x)?.shows != nil }
      return Tie(id: v.id, name: v.name, set: g.name, library: g.library, kind: v.kind, text: m.plain(v.id).map(m.say) ?? "", uses: Set(uses.filter { m.offered(v.id, for: $0) }), flag: flag) } } }
  func fill(_ l: [Node]) {
    let ed = board.editor; ed.eye.other = nil; ed.eye.chosen = false; ed.textPanel?.tie(nil, nil)
    guard let e = ed.engine, let n = l.first, l.count <= 200, n.p.type != "CANVAS" else { return }; let now = e.sync { l.prefix(20).map(e.scene.bindings) }
    /// What can go in one place: the entries for it, and the name of what is there.
    func place(_ codes: [Int], _ fits: @escaping (Tie) -> Bool) -> (name: String?, entries: () -> [MenuEntry])? {
      let tied = now.map { $0[codes[0]] }, at = tied[0], same = tied.allSatisfy { $0 == at }, fit = list.filter { fits($0) || $0.id == at }; guard !fit.isEmpty || at != nil else { return nil }
      let name = same ? at.map { t in list.first { $0.id == t }?.name ?? "Missing variable" } : "different variables"
      return (name, { [weak self] in var m: [MenuEntry] = [], last = ""
        for t in fit.filter({ !$0.library }) + fit.filter(\.library) { let h = t.set + (t.library ? ", from a library" : ""); if h != last { m.append(.header(h)); last = h }; m.append(MenuEntry(t.name, shortcut: String(t.text.prefix(20)), checked: same && t.id == at) { [weak self] in self?.bind(l, codes, t.id) }) }
        if tied.contains(where: { $0 != nil }) { m += (m.isEmpty ? [] : [.separator]) + [.detach { [weak self] in self?.bind(l, codes, nil) }] }; return m }) }
    if let p = place(Bound.visible, \.flag) { ed.eye.other = p.entries; ed.eye.chosen = p.name != nil; if let n = p.name { ed.eye.toolTip = (ed.eye.toolTip ?? "") + "\nFollows " + n } else { ed.eye.toolTip = (ed.eye.toolTip ?? "") + "\nRight-click to apply a variable" } }
    guard l.allSatisfy({ $0.p.type == "TEXT" }) else { return }
    if let p = place(Bound.words, { ($0.kind == .text || $0.kind == .number) && $0.uses.contains("TEXT_CONTENT") }) {
      if let w = ed.inspector.words { w.variable = .init(name: p.name, entries: { _ in p.entries() }) { [weak self] in self?.bind(l, Bound.words, nil) } } else { weak var b: Button?
      let v = Button("", icon: p.name == nil ? "hexagon" : "hexagon.fill", .ghost, help: p.name.map { "Text follows " + $0 } ?? "Apply variable") { if let b { let m = p.entries(); MenuList.show(m, from: b.bounds, in: b, search: m.count > 12) } }; b = v; v.chosen = p.name != nil; v.identifier = .init("variable text"); ed.inspector.addAct(v) } }
    func lead(_ p: (name: String?, entries: () -> [MenuEntry])?) -> (name: String?, entries: () -> [MenuEntry])? {
      p.map { p in (p.name, { var a = MenuEntry("Apply variable", icon: "hexagon"); let l = p.entries(); a.more = l.filter { !$0.erases }; if a.more.last?.kind == .separator { a.more.removeLast() }; return [a] + l.filter(\.erases) + [.separator] }) } }
    ed.textPanel?.tie(lead(place(Bound.family) { $0.kind == .text && $0.uses.contains("FONT_FAMILY") }), lead(place(Bound.style) { ($0.kind == .text || $0.kind == .number) && $0.uses.contains("FONT_STYLE") })) }
  private func bind(_ l: [Node], _ codes: [Int], _ g: GUID?) { board.editor.act { e in (try e.scene.bind(l, codes, to: g), nil) }; board.editor.fill(board.editor.canvas.selected) }
}
