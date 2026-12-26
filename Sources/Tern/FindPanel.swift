import AppKit
import FigCodec

/// What someone looks for in one design. It stays with its tab.
final class Finding {
  var words = "", with = "", replacing = false, everywhere = false, exact = false, whole = false, kinds: Set<LayerKind> = [], open = true
}

/// Find and Replace, in the panel at the left in place of the pages and layers. The list stays while someone goes from result to result.
final class FindPanel: NSView {
  private unowned let editor: Editor; let ask: Finding; private weak var session: Session?, engine: Engine?
  let find = Field(icon: "magnifyingglass", numeric: false, help: "Find"), with = Field("", numeric: false, help: "Replace with"), scope = Dropdown(help: "Where to look")
  let count = label("", 11), lost = label("", 11), box = QuickScroll()
  private(set) var tune: Button!, shut: Button!, up: Button!, down: Button!, one: Button!, all: Button!
  private enum Line { case head(String, Int), sheet(Int), hit(FileSearch.Hit), place(Int), more(Int) }
  private var lines: [Line] = [], chosen = Set<Int>(), pivot: Int?, places: [Place] = [], away = 0, total = 0
  private(set) var busy = false; private var seen = -1, page = -1, source: FileSearch?, shown: [ObjectIdentifier] = [], watch: Timer?, keys: Any?, top: CGFloat = 0; private weak var lit: Node?
  // Read by the searching thread.
  private let lock = NSLock(); private var ticket = 0
  override var isFlipped: Bool { true }

  init(_ e: Editor, _ s: Session, _ a: Finding) {
    editor = e; session = s; engine = e.engine; ask = a; super.init(frame: .zero); fill(UI.panel); setAccessibilityElement(true); setAccessibilityRole(.group); setAccessibilityLabel("Find")
    tune = Button("", icon: "slider.horizontal.3", .ghost, help: "Settings") { [weak self] in guard let self else { return }; MenuList.show(self.entries(), from: self.tune.bounds, in: self.tune) }
    shut = Button("", icon: "xmark", .ghost, help: "Close (Esc)") { [weak self] in self?.close() }
    up = Button("", icon: "chevron.up", .ghost, size: .compact, help: "Previous result (⇧↩)") { [weak self] in self?.step(-1) }; down = Button("", icon: "chevron.down", .ghost, size: .compact, help: "Next result (↩)") { [weak self] in self?.step(1) }
    one = Button("Replace", .secondary, help: "Replace in the selected layers") { [weak self] in self?.replace(all: false) }; all = Button("Replace all", .primary, help: "Replace in every layer of the list, as one step") { [weak self] in self?.replace(all: true) }
    find.placeholder = "Find…"; with.placeholder = "Replace with…"; find.value = ask.words; with.value = ask.with; scope.items = ["This page", "All pages"]; scope.index = ask.everywhere ? 1 : 0
    find.typed = { [weak self] in guard let self, self.ask.words != $0 else { return }; self.ask.words = $0; self.search() }; find.commit = find.typed!; with.typed = { [weak self] in self?.ask.with = $0; self?.tell() }; with.commit = with.typed!
    scope.pick = { [weak self] in self?.ask.everywhere = $0 == 1; self?.search() }; lost.lineBreakMode = .byTruncatingTail; count.alignment = .right
    for v in [find, tune, shut, with, one, all, scope, count, up, down, lost, box] as [NSView] { addSubview(v) }
    let l = box.list; l.plain = true; l.rowHeight = 32; l.name = "Results"; l.make = { [weak self] in self?.row($0) ?? QuickRow() }; l.act = { [weak self] in self?.press($0, []) }; l.press = { [weak self] e, i in self?.press(i, e.modifierFlags) }
    l.help = { [weak self] in self?.home($0) }; l.lit = { [weak self] in self?.point($0) }
    let w = Timer(timeInterval: 0.2, repeats: true) { [weak self] _ in self?.look() }; RunLoop.main.add(w, forMode: .common); watch = w
    keys = NSEvent.addLocalMonitorForEvents(matching: .keyDown) { [weak self] e in self?.key(e) == true ? nil : e }
    turn(ask.replacing)
  }
  required init?(coder: NSCoder) { nil }
  deinit { watch?.invalidate(); if let k = keys { NSEvent.removeMonitor(k) } }
  override func resizeSubviews(withOldSize o: NSSize) { super.resizeSubviews(withOldSize: o); arrange() }
  override func draw(_ r: NSRect) { UI.line.setFill(); NSRect(x: 0, y: top, width: bounds.width, height: 1).fill() }
  private func arrange() {
    let w = bounds.width, h = UI.height; var y: CGFloat = 8; find.frame = NSRect(x: 12, y: y, width: max(40, w - 12 - 2 * h - 12), height: h); tune.frame = NSRect(x: w - 8 - 2 * h, y: y, width: h, height: h); shut.frame = NSRect(x: w - 8 - h, y: y, width: h, height: h); y += h + 8
    for v in [with, one, all] as [NSView] { v.isHidden = !ask.replacing }
    if ask.replacing { with.frame = NSRect(x: 12, y: y, width: w - 24, height: h); y += h + 8; let a = all.intrinsicContentSize.width, b = one.intrinsicContentSize.width; all.frame = NSRect(x: w - 12 - a, y: y, width: a, height: h); one.frame = NSRect(x: w - 20 - a - b, y: y, width: b, height: h); y += h + 8 }
    scope.frame = NSRect(x: 12, y: y, width: 92, height: h); down.frame = NSRect(x: w - 8 - 22, y: y + (h - 22) / 2, width: 22, height: 22); up.frame = NSRect(x: w - 8 - 44, y: y + (h - 22) / 2, width: 22, height: 22); count.frame = NSRect(x: 108, y: y + (h - 15) / 2, width: max(0, w - 108 - 56), height: 15); y += h + 8
    lost.isHidden = lost.stringValue.isEmpty; if !lost.isHidden { lost.frame = NSRect(x: 16, y: y - 2, width: w - 28, height: 15); y += 20 }
    top = y; box.frame = NSRect(x: 0, y: y + 1, width: w, height: max(0, bounds.height - y - 1)); box.needsLayout = true; needsDisplay = true
  }

  // MARK: What to look for
  static let kinds: [(LayerKind, String)] = [(.text, "Text"), (.frame, "Frame"), (.group, "Group"), (.section, "Section"), (.component, "Component"), (.instance, "Instance"), (.image, "Image"), (.shape, "Shape"), (.other, "Other")]
  func entries() -> [MenuEntry] {
    func flip(_ k: LayerKind?) { if let k { ask.kinds.formSymmetricDifference([k]) } else { ask.kinds = [] }; look(at: ask); search() }
    return [MenuEntry("Find", checked: !ask.replacing) { [weak self] in self?.turn(false) }, MenuEntry("Replace", checked: ask.replacing) { [weak self] in self?.turn(true) }, .separator]
      + (ask.replacing ? [MenuEntry("Match case", checked: ask.exact) { [weak self] in self?.ask.exact.toggle(); self?.search() }, MenuEntry("Whole words", checked: ask.whole) { [weak self] in self?.ask.whole.toggle(); self?.search() }]
        : [MenuEntry("All layers", checked: ask.kinds.isEmpty) { flip(nil) }] + Self.kinds.map { k, t in MenuEntry(t, checked: ask.kinds.contains(k)) { flip(k) } }) }
  private func look(at a: Finding) { let on = !a.replacing && !a.kinds.isEmpty; tune.chosen = on; tune.toolTip = on ? "Settings: " + Self.kinds.filter { a.kinds.contains($0.0) }.map(\.1).joined(separator: ", ") : "Settings" }
  func turn(_ replacing: Bool) { ask.replacing = replacing; look(at: ask); arrange(); search(); type() }
  /// Puts the keyboard in the field, with everything in it chosen.
  func type() { guard window != nil else { return }; if let t = find.subviews.compactMap({ $0 as? NSTextField }).first(where: \.isEditable) { window?.makeFirstResponder(t); t.currentEditor()?.selectAll(nil) } }
  private var swap: Swap { .text(ask.words, with: ask.with, matchCase: ask.exact, wholeWord: ask.whole) }

  private func isLive(_ t: Int) -> Bool { lock.lock(); defer { lock.unlock() }; return ticket == t }
  private func next() -> Int { lock.lock(); defer { lock.unlock() }; ticket += 1; return ticket }
  /// Starts over. `keep` leaves the list and what is chosen in it alone until the new results are in.
  func search(keep: Bool = false) {
    guard let g = editor.engine, let s = session, s === editor.browser.session else { return }; let t = next(); seen = editor.revision; page = editor.pageIndex; let first = page, only = ask.everywhere ? nil : page
    let (f, prepare) = editor.browser.fileSearch(s, g); source = f; busy = true; if !keep { chosen = []; pivot = nil }
    let words = ask.words, kinds = ask.kinds, what = ask.replacing ? swap : nil; if !f.ready { box.list.empty = "Reading the file…"; count.stringValue = "" }
    s.queue.async { [weak self] in
      prepare(); func live() -> Bool { self?.isLive(t) ?? false }; guard live() else { return }
      guard let what else { guard let l = f.find(words, kinds: kinds, page: only, first: first, live: live) else { return }; DispatchQueue.main.async { if live() { self?.took(l) } }; return }
      guard !words.isEmpty else { DispatchQueue.main.async { if live() { self?.took([], 0, more: false) } }; return }
      let finder = g.sync { SwapFinder(g.scene, f) }; var got: [Place] = [], sent = Date.distantPast
      func sorted() -> [Place] { var by: [Int: [Place]] = [:]; for p in got { by[p.page, default: []].append(p) }; return by.keys.sorted { ($0 == first ? 0 : 1, $0) < ($1 == first ? 0 : 1, $1) }.flatMap { by[$0]! } }
      finder.find(what, only: only, in: g, live: live) { l in got += l; if Date().timeIntervalSince(sent) > 0.3 { sent = Date(); let now = sorted(); DispatchQueue.main.async { if live() { self?.took(now, 0, more: true) } } } }
      let end = sorted(), n = finder.away; DispatchQueue.main.async { if live() { self?.took(end, n, more: false) } } }
  }
  private var names: [String] { editor.pages.items }
  private func took(_ groups: [FileSearch.Group]) {
    var l: [Line] = []; places = []; away = 0; total = 0; busy = false; let w = FileSearch.split(ask.words)
    // "Search in Figma includes text layers, as well as layer and page names": Figma's release notes, October 2022.
    if ask.everywhere, ask.kinds.isEmpty, !w.isEmpty { let p = names.indices.filter { i in w.allSatisfy { names[i].localizedCaseInsensitiveContains($0) } }; if !p.isEmpty { total += p.count; l.append(.head("Pages", p.count)); l += p.map(Line.sheet) } }
    for g in groups { total += g.total; if ask.everywhere { l.append(.head(names.indices.contains(g.page) ? names[g.page] : "", g.total)) }; for h in g.hits { l.append(.hit(h)) }; if g.total > g.hits.count { l.append(.more(g.total - g.hits.count)) } }
    show(l) }
  private func took(_ p: [Place], _ n: Int, more: Bool) { places = p; away = n; busy = more; list() }
  private func list() {
    var l: [Line] = [], now = -1; let see = places.indices.filter { !places[$0].quiet }; var many: [Int: Int] = [:]; for i in see { many[places[i].page, default: 0] += 1 }; total = see.count
    for i in see.prefix(20_000) { let p = places[i].page; if p != now, ask.everywhere { l.append(.head(names.indices.contains(p) ? names[p] : "", many[p] ?? 0)) }; now = p; l.append(.place(i)) }
    show(l) }
  private func show(_ l: [Line]) {
    let was = Set(chosen.compactMap(id)), from = pivot.flatMap(id); lines = l; chosen = was.isEmpty ? [] : Set(l.indices.filter { id($0).map(was.contains) == true }); pivot = from.flatMap { f in l.indices.first { id($0) == f } }
    let q = ask.words.trimmingCharacters(in: .whitespaces), at = box.list.enclosingScrollView?.contentView.bounds.origin.y ?? 0
    box.list.empty = busy ? "Looking…" : q.isEmpty && (ask.replacing || ask.kinds.isEmpty) ? ask.replacing ? "Type the text to replace." : "Type a name, or words in the design." : q.isEmpty ? "Nothing of this kind\(ask.everywhere ? "" : " on this page")." : "No results for “\(ask.words)”\(ask.everywhere ? "" : " on this page")."
    box.list.set(l.map { if case .head = $0 { return .header }; return .item }); if was.isEmpty { box.top() } else { box.list.scroll(NSPoint(x: 0, y: min(at, max(0, box.list.frame.height - box.bounds.height)))) }; tell() }

  // MARK: The rows
  private func id(_ i: Int) -> Int? { guard lines.indices.contains(i) else { return nil }; switch lines[i] { case .hit(let h): return h.node &* 4 &+ Int(h.kind.rawValue); case .place(let k): return places.indices.contains(k) ? places[k].id : nil; case .sheet(let k): return -2 - k; default: return nil } }
  private func way(_ i: Int) -> (page: Int, path: [Int])? { guard lines.indices.contains(i) else { return nil }
    switch lines[i] { case .hit(let h): return source.flatMap { f in f.page(h.node).map { ($0, f.path(h.node)) } }; case .place(let k): return places.indices.contains(k) && !places[k].trail.isEmpty ? (places[k].page, places[k].trail) : nil; case .sheet(let k): return (k, []); default: return nil } }
  private func home(_ i: Int) -> String? { guard lines.indices.contains(i), let f = source else { return nil }
    switch lines[i] { case .hit(let h): return f.screen(of: h.node).map { "In \($0)" }; case .place(let k): guard places.indices.contains(k) else { return nil }; let p = places[k]; return [p.linked ? "Follows a style" : p.reason, f.screen(of: p.host).map { "In \($0)" }].compactMap { $0 }.joined(separator: "\n"); default: return nil } }
  private func row(_ i: Int) -> QuickRow {
    guard lines.indices.contains(i), let f = source else { return QuickRow() }; let on = chosen.contains(i)
    /// A long text starts a little before what was found.
    func cut(_ s: String, _ w: String?, _ o: String.CompareOptions) -> String { let t = s.split(whereSeparator: \.isNewline).joined(separator: " "); guard let w, let r = t.range(of: w, options: o), t.distance(from: t.startIndex, to: r.lowerBound) > 20 else { return t }; return "…" + t[t.index(r.lowerBound, offsetBy: -10)...] }
    switch lines[i] {
    case .head(let a, let n): return QuickRow(title: a, detail: n.formatted())
    case .sheet(let k): return QuickRow(title: names.indices.contains(k) ? names[k] : "", icon: "doc", checked: on, blue: on, words: FileSearch.split(ask.words))
    case .more(let n): return QuickRow(title: "\(n.formatted()) more. Type more to narrow it down.", dim: true)
    case .hit(let h): let w = FileSearch.split(ask.words); return QuickRow(title: cut(f.title(h), w.first, .caseInsensitive), icon: h.kind == .text ? "tern.layer.text" : SearchPanel.icon(f.type(h.node)), checked: on, blue: on, words: w)
    case .place(let k): guard places.indices.contains(k) else { return QuickRow() }; let p = places[k], no = p.reason != nil || p.linked
      return QuickRow(title: cut(p.text.isEmpty ? p.name : p.text, ask.words, ask.exact ? .literal : [.literal, .caseInsensitive]), detail: p.hits > 1 ? "\(p.hits)" : "", icon: no ? "lock" : "tern.layer.text", checked: on, dim: no, blue: on, words: [ask.words]) } }
  private func tell() {
    let n = lines.indices.contains(pivot ?? -1) && chosen.contains(pivot!) ? lines[0...pivot!].reduce(0) { a, l in switch l { case .hit, .place, .sheet: return a + 1; default: return a } } : 0, any = lines.contains { switch $0 { case .hit, .place, .sheet: return true; default: return false } }
    count.stringValue = busy && total == 0 ? "" : chosen.count > 1 ? "\(chosen.count.formatted()) selected" : n > 0 ? "\(n.formatted()) of \(total.formatted())" : total == 0 ? "" : "\(total.formatted()) \(total == 1 ? "result" : "results")"
    up.isEnabled = any; down.isEnabled = any; guard ask.replacing else { if !lost.stringValue.isEmpty { lost.stringValue = ""; arrange() }; return }
    let l = places.filter { !$0.quiet }, no = l.filter { $0.reason != nil || $0.linked }.count, same = ask.words == ask.with
    let s = [no > 0 ? "\(no.formatted()) can’t change" : nil, away > 0 && !busy ? "\(away.formatted()) in other files’ components" : nil].compactMap { $0 }.joined(separator: ", ")
    if s != lost.stringValue { lost.stringValue = s; lost.toolTip = away > 0 ? "Components from another file, or deleted ones, can’t be changed here" : nil; arrange() }
    all.isEnabled = l.count > no && !busy && !same; one.isEnabled = !same && !open(chosen).isEmpty }
  private func open(_ l: Set<Int>) -> [Int] { l.sorted().compactMap { guard lines.indices.contains($0), case .place(let k) = lines[$0], places.indices.contains(k), places[k].reason == nil, !places[k].linked, !places[k].quiet else { return nil }; return k } }

  // MARK: Going to a result
  private func press(_ i: Int, _ f: NSEvent.ModifierFlags) {
    guard id(i) != nil, let here = way(i)?.page else { return }
    // Layers on two pages can't be selected together. For replacing it is the list that counts.
    let far = !ask.replacing && chosen.contains { way($0)?.page != here }
    if f.contains(.shift), let p = pivot, !far { let r = min(p, i)...max(p, i); chosen = Set(r.filter { id($0) != nil }).union(f.contains(.command) ? chosen : []) }
    else if f.contains(.command), !far { chosen.formSymmetricDifference([i]); pivot = chosen.contains(i) ? i : chosen.max() } else { chosen = [i]; pivot = i }
    if chosen.count == 1, let c = chosen.first { go(c) } else { together() }
    box.list.needsDisplay = true; tell(); window?.makeFirstResponder(editor.canvas) }
  /// The one after or before the chosen one, and round again at the end.
  func step(_ d: Int) {
    let l = lines.indices.filter { id($0) != nil }; guard !l.isEmpty else { return }; let now = pivot.flatMap { p in l.firstIndex(of: p) }, i = l[now.map { ($0 + d + l.count) % l.count } ?? (d > 0 ? 0 : l.count - 1)]
    chosen = [i]; pivot = i; go(i); box.list.show(i); box.list.needsDisplay = true; tell(); let r = row(i); Spoken.say(r.title, box.list) }
  private func go(_ i: Int) { guard let w = way(i) else { return }; shown = []; if w.path.isEmpty { editor.pages.pick(w.page); return }; editor.browser.go(along: w.path, page: w.page) }
  private func nodes(_ l: Set<Int>) -> [Node] {
    guard let p = editor.canvas.page, let g = engine else { return [] }; let ways = l.sorted().compactMap(way).filter { $0.page == editor.pageIndex }.map(\.path)
    return g.sync { var had = Set<ObjectIdentifier>(); return ways.compactMap { w in Session.find(w, in: p).flatMap { $0.index == w.last && had.insert(ObjectIdentifier($0)).inserted ? $0 : nil } } } }
  private func together() { let n = nodes(chosen); editor.canvas.select(n); editor.fill(editor.canvas.selected); shown = n.map(ObjectIdentifier.init) }
  /// Outlines the layer of the row under the pointer, when it is there already.
  private func point(_ i: Int?) {
    let c = editor.canvas, w = i.flatMap(way), n = w.flatMap { w in w.page != editor.pageIndex ? nil : c.page.flatMap { Session.find(w.path, in: $0) { $0.ready ?? [] } }.flatMap { $0.index == w.path.last ? $0 : nil } }
    if let n { c.hover(n); lit = n } else if let l = lit { if c.hovered === l { c.hover(nil) }; lit = nil } }
  /// The design, the page or the selection may change under the list: by hand, by undo or by an agent.
  private func look() {
    guard window != nil else { return }; let b = editor.browser; if b.session !== session || editor.engine !== engine || b.showing != nil { leave(); return }
    if !busy, seen != editor.revision || page != editor.pageIndex && !ask.everywhere { search(keep: true) }
    let l = editor.canvas.selection, now = l.map(ObjectIdentifier.init); guard now != shown, !busy, b.session?.goal == nil else { return }; shown = now
    let was = nodes(chosen); guard Set(was.map(ObjectIdentifier.init)) != Set(now) else { return }
    let ids = Set(l.map(\.index)); let paths = Set(l.prefix(1000).map(Session.path))
    let here = Set(lines.indices.filter { i in switch lines[i] { case .hit(let h): return ids.contains(h.node); case .place(let k): return places.indices.contains(k) && paths.contains(places[k].trail); default: return false } })
    let kept = ask.replacing ? chosen.filter { way($0)?.page != editor.pageIndex } : []; chosen = here.union(kept); if pivot.map(chosen.contains) != true { pivot = here.min() ?? kept.min() }; box.list.needsDisplay = true; tell() }

  // MARK: Replacing
  func replace(all whole: Bool) {
    guard ask.replacing, !ask.words.isEmpty, ask.words != ask.with else { return }; let k = whole ? places.indices.filter { !places[$0].quiet } : open(chosen); guard !k.isEmpty else { NSSound.beep(); return }
    guard seen == editor.revision else { search(keep: true); return }
    // The next one is chosen afterwards.
    let last = chosen.max() ?? -1, after = whole ? nil : lines.indices.first { $0 > last && !open([$0]).isEmpty }.flatMap(id); _ = next(); busy = false
    let r = editor.swap(whole ? places : k.map { places[$0] } + places.filter(\.quiet), swap, whole ? "Replace All" : "Replace"); guard let r, r.layers > 0, !whole else { search(); return }
    let done = Set(k.map { places[$0].id }); places.removeAll { done.contains($0.id) }; seen = editor.revision; chosen = []; pivot = nil; list()
    if let after, let i = lines.indices.first(where: { id($0) == after }) { chosen = [i]; pivot = i; go(i); box.list.show(i); tell() } }

  // MARK: Keys and closing
  private func key(_ e: NSEvent) -> Bool {
    guard e.window === window, !isHiddenOrHasHiddenAncestor, Popup.current == nil, editor.browser.player == nil, let r = window?.firstResponder as? NSView else { return false }
    let inside = r.isDescendant(of: self), typing = inside && r is NSText, inFind = typing && r.isDescendant(of: find)
    // On the canvas Escape first does what it always does there. Only when nothing is selected it goes back to the layers.
    if e.keyCode == 53 { guard inside || r === editor.canvas && editor.canvas.selection.isEmpty && editor.canvas.shape == nil else { return false }; close(); return true }
    guard inFind else { return false }
    switch e.keyCode { case 36, 76: step(e.modifierFlags.contains(.shift) ? -1 : 1); return true; case 125: step(1); return true; case 126: step(-1); return true; default: return false } }
  /// Back to the layers. What was typed is still there the next time.
  func close() { ask.open = false; leave(); if editor.ready { window?.makeFirstResponder(editor.canvas); editor.window.makeFirstResponder(editor.canvas); editor.reveal(editor.canvas.selected) } }
  /// Goes away with its tab, and comes back with it.
  func leave() { _ = next(); point(nil); watch?.invalidate(); watch = nil; if let k = keys { NSEvent.removeMonitor(k) }; keys = nil; if editor.seeking === self { editor.seeking = nil }; removeFromSuperview(); editor.browser.pickMode(editor.browser.mode.index ?? 0) }
}

extension Editor {
  private static var seek: UInt8 = 0
  var seeking: FindPanel? { get { objc_getAssociatedObject(self, &Self.seek) as? FindPanel } set { objc_setAssociatedObject(self, &Self.seek, newValue, .OBJC_ASSOCIATION_RETAIN) } }
  /// Opens the search in the panel at the left, or puts the keyboard in it when it is open.
  func seek(replacing: Bool) {
    guard ready, engine != nil, browser.showing == nil, browser.player == nil, let s = browser.session else { NSSound.beep(); return }; Popup.current?.close(); endTrial()
    if let v = seeking { browser.look(0); if replacing, !v.ask.replacing { v.turn(true) } else { v.type() }; return }
    let a = s.finding ?? Finding(); s.finding = a; a.open = true; a.replacing = replacing; put(FindPanel(self, s, a)); browser.look(0); seeking?.type() }
  private func put(_ v: FindPanel) {
    seeking = v; v.translatesAutoresizingMaskIntoConstraints = false; leftSide.addSubview(v)
    NSLayoutConstraint.activate([v.topAnchor.constraint(equalTo: leftSide.topAnchor), v.bottomAnchor.constraint(equalTo: leftSide.bottomAnchor), v.leadingAnchor.constraint(equalTo: leftSide.leadingAnchor), v.trailingAnchor.constraint(equalTo: leftSide.trailingAnchor)]); leftSide.layoutSubtreeIfNeeded() }
  /// A tab that was left with the search open shows it again.
  func seekAgain(_ s: Session) { guard engine != nil, seeking == nil, let a = s.finding, a.open else { return }; put(FindPanel(self, s, a)); browser.pickMode(browser.mode.index ?? 0) }
  @objc func findAndReplace() { seek(replacing: true) }

  /// One change and one step to undo. A long one shows how far it is and can be stopped with Esc, which leaves everything as it was. nil when nothing could be done.
  func swap(_ l: [Place], _ what: Swap, _ name: String, took: (Double) -> Void = { _ in }) -> SwapResult? {
    if looksOnly() { return nil }
    guard let g = engine, let root else { return nil }; endTrial(); let start = Date(), wait = Waiting(l.filter { $0.reason == nil && !$0.linked }.count); var next = start.addingTimeInterval(0.35); defer { wait.removeFromSuperview() }
    do {
      let (step, r) = try g.sync { try g.scene.swap(l, what) { n in guard Date() > next else { return true }; next = Date().addingTimeInterval(0.06); return wait.show(n, over: root) } }; took(Date().timeIntervalSince(start) * 1000)
      if !step.isEmpty { remember(step, name); agents.edits.forget(); land(step) }; let done = "\(r.layers.formatted()) \(r.layers == 1 ? "layer" : "layers")"
      if r.refused.isEmpty || r.layers == 0 && l.count == 1 { Toast.show(r.layers == 0 ? r.refused.first?.reason ?? "Nothing changed" : "Changed \(done)", r.layers == 0 ? .info : .done, in: root) }
      else { let by = Dictionary(grouping: r.refused, by: { $0.reason ?? "" }).sorted { $0.value.count > $1.value.count }, why = by.first.map { $0.key.prefix(1).lowercased() + $0.key.dropFirst() } ?? ""; Toast.show("Changed \(done). \(r.refused.count.formatted()) stayed: " + why + (by.count > 1 ? ", and other reasons" : ""), .info, in: root) }
      return r
    } catch is CancellationError { Toast.show("Stopped. Nothing was changed.", .info, in: root) } catch { Toast.show((error as? Refusal)?.message ?? "This couldn't be replaced. Nothing was changed.", .info, in: root) }
    return nil }
}
