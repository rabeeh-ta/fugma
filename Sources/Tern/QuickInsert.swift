import AppKit
import FigCodec

/// The Assets part of Actions (⇧I): the components of the file, found by their name or by what is written about them, and put into the design from the keyboard.
final class AssetPicks: NSView {
  private enum Line { case head(String, String), part(Library.Component) }
  let box = QuickScroll(); private(set) var look: Button!
  /// A component was chosen. `instead`: with Option, so it takes the place of what is selected.
  var choose: (Library.Component, _ instead: Bool) -> Void = { _, _ in }
  private unowned let editor: Editor; private var parts: [Library.Component]?, names: [Fuzzy] = [], notes: [Int: String] = [:], lines: [Line] = [], query = "", thumbs: Thumbs?
  /// The same choice as in the Assets panel.
  private var asGrid: Bool { get { Share.store.bool(forKey: "libraryPictures") } set { Share.store.set(newValue, forKey: "libraryPictures") } }
  override var isFlipped: Bool { true }
  init(_ e: Editor, _ r: NSRect) {
    editor = e; super.init(frame: r); box.frame = bounds; addSubview(box); let l = box.list; l.sticky = true; l.name = "Assets"; l.below = { [weak self] i in self?.part(i) != nil }
    look = Button("", icon: "square.grid.2x2", .ghost, help: "Show as grid") { [weak self] in guard let self else { return }; self.asGrid.toggle(); self.renew(); self.show() }
    l.make = { [weak self] in self?.row($0) ?? QuickRow() }; l.act = { [weak self] i in if let c = self?.part(i) { self?.choose(c, Self.option) } }
    l.help = { [weak self] in self?.part($0).map { c in [c.name, self?.notes[c.node] ?? ""].filter { !$0.isEmpty }.joined(separator: "\n") } }
    l.showing = { [weak self] r in guard let self else { return }; self.thumbs?.want(r.compactMap { self.part($0)?.picture }) }
    renew(); show()
    e.browser.parts { [weak self] l in guard let self else { return }; self.parts = l; self.names = l.map { Fuzzy($0.name) }; self.show()
      // What is written about them comes a moment later. It only matters once something is typed.
      if let s = e.browser.session, let g = e.engine { s.queue.async { var n: [Int: String] = [:]; for k in stride(from: 0, to: l.count, by: 500) { g.shared { _ in n.merge(g.scene.notes(l[k..<min(l.count, k + 500)].map(\.node))) { a, _ in a } } }
        let all = n; DispatchQueue.main.async { [weak self] in guard let self else { return }; self.notes = all; if !self.query.isEmpty { self.show() } } } } } }
  required init?(coder: NSCoder) { nil }
  static var option: Bool { (Driver.held ?? NSApp.currentEvent?.modifierFlags ?? NSEvent.modifierFlags).contains(.option) }
  private func renew() { look.chosen = asGrid; look.toolTip = asGrid ? "Show as list" : "Show as grid"; look.setAccessibilityLabel(look.toolTip); thumbs = editor.engine.map { Thumbs($0, side: asGrid ? 176 : 88) }; thumbs?.arrived = { [weak self] in self?.box.list.needsDisplay = true } }
  private func part(_ i: Int) -> Library.Component? { if lines.indices.contains(i), case .part(let c) = lines[i] { return c }; return nil }
  private func row(_ i: Int) -> QuickRow {
    guard lines.indices.contains(i) else { return QuickRow() }
    switch lines[i] { case .head(let a, let b): return QuickRow(title: a, detail: b)
    case .part(let c): return QuickRow(title: c.name, detail: c.variants > 0 ? "\(c.variants) variants" : c.place, words: FileSearch.split(query), picture: thumbs?.picture(c.picture), card: true) } }

  func search(_ s: String) { guard s != query else { return }; query = s; show() }
  private func show() {
    lines = []; let l = box.list, q = Fuzzy.Query(query), words = FileSearch.split(query)
    guard let parts else { l.empty = "Reading the file…"; l.set([]); return }
    if words.isEmpty {
      let last = LastParts.of(editor.engine, editor.browser.session?.library?.recent ?? []).compactMap { i in parts.first { $0.node == i } }; if !last.isEmpty { lines.append(.head("Used last", "\(last.count)")); lines += last.map(Line.part) }
      let pages = editor.browser.session?.pages ?? []; var i = 0
      while i < parts.count { var k = i; while k < parts.count, parts[k].page == parts[i].page { k += 1 }; lines.append(.head(pages.indices.contains(parts[i].page) ? pages[parts[i].page] : "", "\(k - i)")); lines += parts[i..<k].map(Line.part); i = k }
    } else {
      func has(_ t: String) -> Bool { words.allSatisfy { t.localizedCaseInsensitiveContains($0) } }
      // Names first, the closest ones at the top; then what is only written about a component.
      let hits = parts.indices.compactMap { i -> (Int, Int)? in (names[i].score(q) ?? (has(parts[i].name) ? 500 : nil) ?? (has(parts[i].name + " " + (notes[parts[i].node] ?? "")) ? 100 : nil)).map { ($0, i) } }
      lines = hits.sorted { ($0.0, $1.1) > ($1.0, $0.1) }.map { .part(parts[$0.1]) } }
    l.empty = parts.isEmpty ? "This file has no components." : "No component matches “\(query)”."
    let heads = lines.map { if case .head = $0 { return true }; return false }, tiles = asGrid
    l.set(heads.map { $0 ? .header : .item }, heights: { heads[$0] ? 28 : 52 }, tiles: tiles ? { !heads[$0] } : nil); box.top(); if heads.contains(false) { l.step(1); box.top() } }

  /// The keys that go to the list while the words are typed.
  func press(_ s: Selector) -> Bool {
    let l = box.list
    switch s {
    case #selector(moveUp(_:)), #selector(insertBacktab(_:)): l.go(-1)
    case #selector(moveDown(_:)), #selector(insertTab(_:)): l.go(1)
    case #selector(moveLeft(_:)) where asGrid: l.step(-1)
    case #selector(moveRight(_:)) where asGrid: l.step(1)
    case #selector(scrollPageDown(_:)), #selector(pageDown(_:)): for _ in 0..<5 { l.go(1) }
    case #selector(scrollPageUp(_:)), #selector(pageUp(_:)): for _ in 0..<5 { l.go(-1) }
    case #selector(insertNewline(_:)): l.choose()
    case #selector(insertNewlineIgnoringFieldEditor(_:)): if let c = l.hot.flatMap(part) { choose(c, true) }     // what Option and Return send in a field
    default: return false }
    return true }
  /// For the test driver.
  var text: String { "\(asGrid ? "grid" : "list") of \(lines.count)" + (box.list.hot.flatMap(part).map { ", on \($0.name)" } ?? ", on nothing") + (lines.isEmpty ? ", says \(box.list.empty)" : "") + ": " + lines.prefix(14).map { l in switch l { case .head(let a, let b): "## \(a) \(b)"; case .part(let c): c.name } }.joined(separator: ", ") }
}

/// The components used last in an open file. The Assets panel has a list of its own once it was open.
final class LastParts {
  private static let all = NSMapTable<Engine, LastParts>.weakToStrongObjects(); private var list: [Int] = []
  static func used(_ i: Int, _ e: Engine?) { guard let e else { return }; let l = all.object(forKey: e) ?? LastParts(); all.setObject(l, forKey: e); l.list = [i] + l.list.filter { $0 != i }.prefix(5) }
  static func of(_ e: Engine?, _ more: [Int]) -> [Int] { let l = e.flatMap { all.object(forKey: $0) }?.list ?? []; return Array((l + more.filter { !l.contains($0) }).prefix(6)) }
}

extension Editor {
  @objc func quickInsert() { actions(assets: true) }
  /// What choosing in the Assets part does.
  func chosen(_ c: Library.Component, instead: Bool) {
    guard let page = canvas.page, engine != nil else { return }; browser.library.used(c.node); LastParts.used(c.node, engine); let l = instead ? picked : led, view = canvas.visiblePage; window.makeFirstResponder(canvas)
    if instead { guard !l.isEmpty else { say(Refusal("Select the layer or instance you want to swap")); return }; act { g in let (s, n) = try g.scene.putInstead(l, c.node); return (s, n) }; return }
    var made: Node?
    act { g in
      var (into, above) = g.scene.seat(l, on: page), room = into === page ? view : into.pageFrame
      // A frame far from what is in view takes nothing: the instance goes to where the person is looking.
      if into !== page, !room.intersects(view.insetBy(dx: -view.width / 4, dy: -view.height / 4)) { (into, above, room) = (page, nil, view) }
      let cut = room.intersection(view), r = cut.isEmpty ? room : cut
      let (s, n) = try g.scene.insertCopy(of: c.node, in: into, above: above, at: CGPoint(x: r.midX, y: r.midY)); made = n; return (s, [n]) }
    if let n = made, !n.pageFrame.intersects(canvas.visiblePage) { bring(n) } }
}
