import AppKit
import FigCodec

/// Light, dark and whatever other modes a file's variables have: the switch under the name of the file, the choice in the panel at the right, and the list of variables.
final class ModeBoard: NSObject {
  unowned let editor: Editor
  /// Sets with more than one mode. Looked up once per file, after its first page is complete.
  private(set) var sets: [Modes.Group] = []; private weak var known: Engine?, reading: Engine?
  /// Which pages look different in another mode. Counted beside the window, after the sets are known.
  private var use: ModeUse?, stale = false, counting: Engine?, soon: DispatchWorkItem?, ask: (mode: String, sets: Set<GUID>)?
  /// The ones worth a switch: something in the file looks different in another of their modes.
  private var offered: [Modes.Group] { let k = use?.sets ?? [], l = sets.filter { k.contains($0.id) }; return l.isEmpty && !look.isEmpty ? sets.filter { look[$0.id] != nil } : l }
  private var work: Relook?, partial = false, busy = false, again = false, asked = Date()
  /// For tests: how long the last change took until everything in view had its new values, until all of the page had, and how long the main thread was held.
  private(set) var times: (seen: Double, done: Double, longest: Double, layers: Int) = (0, 0, 0, 0)
  weak var list: VariableList?; private(set) lazy var ties = VariableTies(self)
  var settled: Bool { !busy }
  init(_ e: Editor) { editor = e }

  // MARK: The switch
  private lazy var flipButton = Button("", icon: "circle.lefthalf.filled", .secondary, size: .compact, help: "Switch mode, only to look (M)") { [weak self] in self?.flip() }
  private lazy var moreButton: Button = Button("", icon: "chevron.down", .ghost, size: .compact, help: "Choose modes to look at") { [weak self] in guard let self else { return }; MenuList.show(self.entries(), from: self.moreButton.bounds, in: self.moreButton) }
  private(set) lazy var bar: NSStackView = { let v = NSStackView(views: [flipButton, moreButton]); v.spacing = 0; v.isHidden = true; moreButton.widthAnchor.constraint(equalToConstant: 18).isActive = true; return v }()
  private var scene: Scene? { editor.engine?.scene }
  private var page: Node? { editor.canvas.page }
  /// Whether layers are still being brought up to date.
  var working: Bool { busy }
  private var look: [GUID: GUID] { scene?.modes.look ?? [:] }
  /// Sets that switch together: the ones whose modes have the same names. Most often a library's colours and the file's own.
  private var family: [Modes.Group] {
    var by: [String: [Modes.Group]] = [:]; for s in offered { by[s.modes.map { $0.name.lowercased() }.joined(separator: "|"), default: []].append(s) }
    func score(_ k: String) -> Int { (k.contains("dark") || k.contains("night") ? 1000 : 0) + by[k]!.count }; return by.keys.max { (score($0), $1) < (score($1), $0) }.flatMap { by[$0] } ?? [] }
  private func shown(_ s: Modes.Group) -> Int { let m = page.flatMap { mode(s, $0).id }; return s.modes.firstIndex { $0.id == m } ?? 0 }
  /// The mode in force at a layer, and whether it is its own. As `Modes.mode(of:at:)`, from what the main thread has at hand.
  private func mode(_ s: Modes.Group, _ n: Node) -> (id: GUID?, own: Bool) {
    guard let m = scene?.modes else { return (nil, false) }; let isPage = n.p.type == "CANVAS"; if !isPage, let mine = m.own(n)[s.id] { return (mine, true) }
    var k = isPage ? Optional(n) : n.parent; while let q = k { if q.p.type == "CANVAS" { return (m.look[s.id] ?? m.own(q)[s.id] ?? s.modes.first?.id, isPage && m.own(q)[s.id] != nil) }; if let o = m.own(q)[s.id] { return (o, false) }; k = q.parent }
    return (s.modes.first?.id, false) }
  /// The modes a layer has for itself, each with its collection.
  func tags(_ n: Node) -> [(home: String, mode: String)] {
    guard n.p.type != "CANVAS", !sets.isEmpty, let own = scene?.modes.own(n), !own.isEmpty else { return [] }
    return sets.compactMap { s in own[s.id].flatMap { m in s.modes.firstIndex { $0.id == m } }.map { (home: s.home, mode: title(s, $0)) } } }
  /// The tag in the row of a layer, and in all rows in view.
  func mark(_ v: NSView, _ n: Node) { v.subviews.lazy.compactMap { $0 as? ModeTag }.first?.show(tags(n)) }
  private func markRows() { let l = editor.layers; l.enumerateAvailableRowViews { [weak self] _, r in if let self, let n = l.item(atRow: r) as? Node, let v = l.view(atColumn: 0, row: r, makeIfNecessary: false) { mark(v, n) } } }
  func title(_ s: Modes.Group, _ i: Int) -> String { let n = s.modes[i].name.trimmingCharacters(in: .whitespaces); return n.isEmpty ? "Mode \(i + 1)" : n }

  /// One press: the next mode, in every set that has the same ones.
  @objc func flip() {
    guard editor.ready else { NSSound.beep(); return }; let l = family
    guard let first = l.first else { if use != nil, let v = editor.root { Toast.show("Nothing in this file looks different in another mode", .info, in: v, action: ("Variables", { [weak self] in self?.openList() })) }; return }; let to = (shown(first) + 1) % first.modes.count
    var p = look; for s in l { p[s.id] = s.modes[to].id }; show(p) }
  /// Shows the page in these modes. The design stays as it is.
  func show(_ picks: [GUID: GUID]) {
    guard let e = editor.engine, let page else { return }; editor.endTrial(); asked = Date()
    // A mode the page has anyway is not a choice.
    let was = look; e.sync { let own = e.scene.modes.own(page); e.scene.modes.show(picks.filter { s, m in (own[s] ?? e.scene.modes.modes(of: s).first?.id) != m }) }
    let new = look.filter { was[$0.key] != $0.value }, names = Set(new.compactMap { s, m in sets.first { $0.id == s }.flatMap { g in g.modes.firstIndex { $0.id == m }.map { title(g, $0) } } }); ask = names.count == 1 ? (names.first!, Set(new.keys)) : nil
    update(); refresh(); for t in editor.twins { t.modes.update(); t.modes.refresh() } }
  /// Where a few layers changed, that is said once for each page and mode.
  private let told = NSMapTable<Engine, NSMutableSet>.weakToStrongObjects()
  /// Nothing in view changed, or so little that it looks as if the button did nothing.
  private func tell(_ a: (mode: String, sets: Set<GUID>), few: Int) {
    guard let e = editor.engine, let page else { return }; if use == nil || stale { count(e) { [weak self] in self?.tell(a, few: few) }; return }
    guard !look.isEmpty, let u = use, let v = editor.root else { return }
    if few > 0 { let seen = told.object(forKey: e) ?? NSMutableSet(), key = "\(page.index) \(a.mode)"; if seen.contains(key) { return }; seen.add(key); told.setObject(seen, forKey: e) }
    Toast.show(u.words(a.mode, a.sets, on: page.index, few: few), .info, in: v, action: ("Variables", { [weak self] in self?.openList() })) }
  private func openList() { if list == nil { variables() } }
  private func count(_ e: Engine, _ then: (() -> Void)? = nil) {
    soon?.cancel(); soon = nil; guard counting !== e || then != nil else { return }; counting = e; stale = false
    let t = Thread { let u = ModeUse.read(e); DispatchQueue.main.async { [weak self] in guard let self else { return }; if self.counting === e { self.counting = nil }; guard self.editor.engine === e else { return }; self.use = u; self.update(); then?() } }
    t.stackSize = 4 << 20; t.qualityOfService = then == nil ? .utility : .userInitiated; t.start() }
  /// After changes: a layer may be the first to follow a set. Not looked at while somebody works.
  private func countSoon() {
    guard !sets.isEmpty, known != nil else { return }; stale = true; soon?.cancel(); guard use.map({ $0.sets.count < sets.count }) ?? true else { return }
    let w = DispatchWorkItem { [weak self] in guard let self, let e = self.editor.engine, self.known === e, self.stale else { return }; self.count(e) }; soon = w; DispatchQueue.main.asyncAfter(deadline: .now() + 2, execute: w) }
  func pageChanged() { update() }
  private func entries() -> [MenuEntry] {
    var out: [MenuEntry] = []
    for s in offered { if !out.isEmpty { out.append(.separator) }; out.append(.header(s.home)); let now = shown(s)
      for i in s.modes.indices { out.append(MenuEntry(title(s, i), checked: i == now) { [weak self] in guard let self else { return }; var p = self.look; p[s.id] = s.modes[i].id; self.show(p) }) } }
    out.append(.separator); out.append(MenuEntry("As designed", enabled: !look.isEmpty) { [weak self] in self?.show([:]) }); out.append(MenuEntry("Variables…") { [weak self] in self?.variables() }); return out }
  func update() {
    markRows(); let l = family; bar.isHidden = l.isEmpty; if let s = l.first { let t = title(s, shown(s)); if flipButton.title != t { flipButton.title = t }; flipButton.chosen = !look.isEmpty }; updatePage() }

  /// A page is complete. Only now is anything looked up.
  func ready() {
    guard let e = editor.engine else { return }; if again || e.scene.modes.numbers { again = false; refresh() }
    if known === e { update(); return }
    guard reading !== e else { return }; reading = e
    let t = Thread { let (l, words) = e.shared { pause in (e.scene.modes.groups(items: false) { _ = pause() }, VariableTies.read(e.scene) { _ = pause() }) }; DispatchQueue.main.async { [weak self] in guard let self else { return }; if self.editor.engine === e { self.ties.list = words }; if self.reading === e { self.reading = nil }; guard self.editor.engine === e else { return }; self.known = e; self.sets = l; if l.isEmpty { self.use = nil } else { self.count(e) }; self.update(); if self.editor.canvas.selected != nil { self.editor.fill(self.editor.canvas.selected) } } }
    t.stackSize = 4 << 20; t.qualityOfService = .utility; t.start() }
  /// Another tab, or none.
  func switched() { let e = editor.engine; ask = nil; if e == nil || known !== e { sets = []; use = nil; stale = false; soon?.cancel(); ties.list = []; known = nil; bar.isHidden = true; updatePage() }; closeList(); if e != nil, editor.complete { if busy { editor.canvas.invalidate(CGRect.infinite) }; ready() } }

  // MARK: Bringing layers up to date
  /// What is in view first. Another call takes over from one that is still busy.
  func refresh(_ nodes: [Node]? = nil) {
    guard let e = editor.engine, let page else { return }; let nodes = busy && !partial ? nil : busy ? nil : nodes; work?.stop(); partial = nodes != nil; busy = true; if !editor.complete { again = true }
    let r = Relook(e, page, nodes: nodes, view: editor.canvas.visiblePage), t = asked, c = editor.canvas, ask = ask, all = nodes == nil; var was = seenIn(c); self.ask = nil; r.compares = ask != nil; work = r
    r.changed = { [weak self, weak r] l in guard let self else { return }; if c.page === page { c.invalidate(l) } else if Desk.sessions.allSatisfy({ $0.session.page !== page }) { r?.stop() } }
    r.seen = { [weak self, weak r] in guard let self else { return }; self.times.seen = Date().timeIntervalSince(t) * 1000; if c.page === page { self.editor.redrawIfNeeded(); c.drawSelection(); was = self.retell(c, was, all: all); if let ask, let s = r?.sight, !s.unsure, s.changed == 0 || s.isFew { self.tell(ask, few: s.changed) } } }
    r.done = { [weak self, weak r] in guard let self, let r, self.work === r else { return }; self.busy = false; self.work = nil; self.editor.redrawIfNeeded(); if c.page === page { was = self.retell(c, was, all: all) }; self.times = (self.times.seen, Date().timeIntervalSince(t) * 1000, r.longest, r.layers) }
    r.start() }
  /// What the selected layers looked like, to fill the panel again only when that is another way now. Filling takes longer than asking.
  private func seenIn(_ c: Canvas) -> [Props] { c.selection.prefix(2000).map(\.p) }
  private func same(_ a: [Props], _ b: [Props]) -> Bool { a.count == b.count && zip(a, b).allSatisfy { $0.gap == $1.gap && $0.looksLike($1) } }
  /// The rows of the selection, the colours inside it, and what an open colour window offers. Returns what the panel says now.
  private func retell(_ c: Canvas, _ was: [Props], all: Bool) -> [Props] {
    let now = seenIn(c); if !same(was, now) { editor.fill(c.selected) } else if all { editor.helpers.colours.refresh() }; if all { PaintWindow.current?.picker.reread() }; return now }
  /// After any change, and after undo: only looks further when a mode or a variable is part of it.
  func followed(_ s: Step) {
    editor.lookAtProfile(after: s)
    countSoon()
    guard let e = editor.engine, let page else { return }; if e.sync({ e.scene.modes.about(s) }) { list?.reload(); lookAgain(e) } else if s.wide { list?.reload() }; guard e.scene.modes.on || s.wide else { return }; asked = Date(); let r = e.sync { e.scene.modes.reach(s, on: page) }
    switch r { case .nothing: return; case .some(let l): refresh(l); case .all: refresh() }; update() }
  /// Sets and modes may have come or gone, or have other names.
  private func lookAgain(_ e: Engine) { if reading === e { reading = nil }; if known === e || editor.complete { known = nil; ready() } }
  /// A look that changes sizes must not end up in the design with the next change.
  func holds() -> Bool { guard let m = scene?.modes, m.numbers, !m.look.isEmpty else { return false }; if let v = editor.root { Toast.show("This look has other sizes, so layers can’t be changed in it", .info, in: v, action: ("As Designed", { [weak self] in self?.show([:]) })) }; return true }

  // MARK: The panel at the right
  /// In the head of Page, and of Appearance for layers that can have a mode of their own.
  private(set) lazy var pageButton = button { [weak self] in self?.page.map { [$0] } ?? [] }
  private(set) lazy var layerButton = button { [weak self] in self?.editor.picked ?? [] }
  private func button(_ who: @escaping () -> [Node]) -> Button {
    weak var place: Button?; let b = Button("", icon: "tern.modes", .ghost, help: "Apply variable mode") { [weak self] in guard let self, let b = place else { return }; MenuList.show(rows(who()), from: b.bounds, in: b) }; place = b; b.isHidden = true; return b }
  private func updatePage() {
    guard let page, editor.engine != nil else { pageButton.isHidden = true; return }
    pageButton.isHidden = sets.isEmpty; let own = scene?.modes.own(page) ?? [:]; pageButton.chosen = sets.contains { own[$0.id] != nil }; tell(pageButton, [page]) }
  /// The modes somebody chose, in words.
  private func tell(_ b: Button, _ l: [Node]) { let t = l.count == 1 ? sets.compactMap { s -> String? in guard let m = now(s, l), m.own, let i = s.modes.firstIndex(where: { $0.id == m.id }) else { return nil }; return "\(s.home): \(title(s, i))" } : []; b.toolTip = t.isEmpty ? "Apply variable mode" : "Variable modes\n" + t.joined(separator: ", ") }
  /// The mode `l` has, and whether it is their own. nil when they differ.
  private func now(_ s: Modes.Group, _ l: [Node]) -> (id: GUID?, own: Bool)? {
    guard let n = l.first else { return nil }; if n.p.type == "CANVAS" { let o = scene?.modes.own(n)[s.id]; return (o ?? s.modes.first?.id, o != nil) }
    let m = mode(s, n); return l.allSatisfy { mode(s, $0) == m } ? (m.id, m.own) : nil }
  /// A line for each collection, with its modes beside it.
  private func rows(_ l: [Node]) -> [MenuEntry] {
    guard let n = l.first else { return [] }; let isPage = n.p.type == "CANVAS"
    return sets.map { s in let m = now(s, l), at = s.modes.firstIndex { $0.id == m?.id } ?? 0; var e = MenuEntry(s.home, shortcut: m == nil ? "Mixed" : m!.own ? title(s, at) : isPage ? "Default" : "Auto")
      e.more = [MenuEntry(isPage ? "Default (\(title(s, 0)))" : "Auto" + (m.map { !$0.own ? " (\(title(s, at)))" : "" } ?? ""), checked: m?.own == false) { [weak self] in self?.choose(nil, s, l) }, .separator] + s.modes.indices.map { i in MenuEntry(title(s, i), checked: m?.own == true && i == at) { [weak self] in self?.choose(s.modes[i].id, s, l) } }; return e } }
  func choose(_ mode: GUID?, _ s: Modes.Group, _ l: [Node]) { editor.act { g in (try g.scene.modes.choose(mode, for: s.id, on: l), nil) }; updatePage() }
  /// The button for what is selected.
  func fill(_ l: [Node]) {
    ties.fill(l); let can = !sets.isEmpty && !l.isEmpty && l.allSatisfy({ ["FRAME", "INSTANCE", "SYMBOL", "SECTION"].contains($0.p.type ?? "") }); layerButton.isHidden = !can; guard can else { return }
    layerButton.chosen = l.contains { n in sets.contains { mode($0, n).own } }; tell(layerButton, l) }

  // MARK: Keys and menus
  func key(_ e: NSEvent) -> Bool {
    let f = e.modifierFlags.intersection([.command, .option, .control, .shift]); if e.keyCode == 53, list != nil { closeList(); return true }
    guard f.isEmpty, e.charactersIgnoringModifiers?.lowercased() == "m" else { return false }; if !sets.isEmpty { flip() }; return true }
  func menus(_ m: NSMenu) { for (t, a) in [("Variables…", #selector(variables)), ("Change variable mode", #selector(flip))] { let i = NSMenuItem(title: t, action: a, keyEquivalent: ""); i.target = self; m.insertItem(i, at: 1) } }
  @objc func validateMenuItem(_ i: NSMenuItem) -> Bool { !editor.focusBoard.bars(i) && editor.ready && editor.browser.player == nil && (i.action != #selector(flip) || !sets.isEmpty && editor.focusBoard.view == nil) }
  @objc func variables() {
    if list != nil { closeList(); return }; guard editor.ready, let e = editor.engine, let root = editor.root, editor.browser.showing == nil else { return }; editor.focusBoard.close(); editor.readyBoard.close()
    let v = VariableList(self, e, frame: VariableList.room(editor, in: root)); root.addSubview(v); list = v; v.settle(); v.start(); editor.rail.update() }
  /// Opens the list at one variable, ready to be renamed.
  func show(variable g: GUID) { if list == nil { variables() }; list?.point(at: g) }
  func closeList() { guard let v = list else { return }; list = nil; editor.rail.update(); Field.returnFocus = editor.canvas; Popup.current?.close(); v.removeFromSuperview(); if editor.canvas.window != nil { editor.window.makeFirstResponder(editor.canvas) } }
}
