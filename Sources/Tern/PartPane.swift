import AppKit
import FigCodec

/// The Instance menu: the components to put in place of one. The related ones or those its maker prefers come first, then groups to go into; a search looks through all of them, as a list or as pictures.
/// "Figma orders components in the Instance menu based on the component's Name and Location." https://help.figma.com/hc/en-us/articles/360039150413
final class PartPane: NSView, NSTextFieldDelegate {
  private enum Line { case back, head(String), folder(String, Int), part(Library.Component, String, String) }
  private let input = NSTextField(), box = QuickScroll(), look: Segmented, pick: (Int) -> Void, now: Int?, first: String; private var few: [Int], tree: PartTree?, all: [Library.Component] = [], lines: [Line] = [], way: [String] = [], thumbs: Thumbs?; private weak var editor: Editor?
  private static let wide: CGFloat = SideWindow.wide - 2, high: CGFloat = 400
  private static var tiles: Bool { get { Share.store.bool(forKey: "instancePictures") } set { Share.store.set(newValue, forKey: "instancePictures") } }
  override var isFlipped: Bool { true }
  override var intrinsicContentSize: NSSize { NSSize(width: Self.wide, height: Self.high) }
  /// `first`: what stands above everything else, and what it is called. `now`: the component that is there, or the set it is in.
  init(_ e: Editor, now: Int?, first: (String, [Int]), pick: @escaping (Int) -> Void) {
    editor = e; self.now = now; self.first = first.0; few = first.1; self.pick = pick; look = Segmented([.init(icon: "list.bullet", help: "List"), .init(icon: "square.grid.2x2", help: "Grid")], index: Self.tiles ? 1 : 0, help: "List or grid")
    super.init(frame: NSRect(x: 0, y: 0, width: Self.wide, height: Self.high)); heightAnchor.constraint(equalToConstant: Self.high).isActive = true
    input.isBordered = false; input.drawsBackground = false; input.focusRingType = .none; input.font = UI.font(11); input.textColor = UI.ink; input.delegate = self; input.cell?.isScrollable = true; input.cell?.wraps = false
    input.placeholderAttributedString = NSAttributedString(string: "Search", attributes: [.font: UI.font(11), .foregroundColor: UI.dim]); input.setAccessibilityLabel("Search components"); input.toolTip = "Search components"
    input.frame = NSRect(x: 38, y: 5, width: Self.wide - 38 - 78, height: 17); look.frame = NSRect(x: Self.wide - 70, y: 0, width: 56, height: 24); box.frame = NSRect(x: 0, y: 34, width: Self.wide, height: Self.high - 34); for v in [input, look, box] as [NSView] { addSubview(v) }
    look.pick = { [weak self] i in Self.tiles = i == 1; self?.pictures(); self?.fill() }
    let l = box.list; l.sticky = true; l.name = "Components"; l.empty = "Reading the file…"; l.make = { [weak self] in self?.row($0) ?? QuickRow() }; l.act = { [weak self] in self?.act($0) }; l.below = { [weak self] i in if let self, lines.indices.contains(i), case .part = lines[i] { return true }; return false }
    l.help = { [weak self] i in guard let self, lines.indices.contains(i) else { return nil }; switch lines[i] { case .part(let c, _, _): return c.name; case .folder(let n, _): return "Open \(n)"; case .back: return "Back"; case .head: return nil } }
    l.showing = { [weak self] r in guard let self else { return }; thumbs?.want(r.compactMap { i in if self.lines.indices.contains(i), case .part(let c, _, _) = self.lines[i] { return c.picture }; return nil }) }
    pictures(); fill() }
  required init?(coder: NSCoder) { nil }
  private func pictures() { thumbs = editor?.engine.map { Thumbs($0, side: Self.tiles ? 176 : 88) }; thumbs?.arrived = { [weak self] in self?.box.list.needsDisplay = true } }
  override func draw(_ r: NSRect) { UI.symbol("magnifyingglass", 11, UI.dim)?.paint(in: NSRect(x: 10, y: 1, width: 24, height: 24)); UI.line.setFill(); NSRect(x: 0, y: 32, width: bounds.width, height: 1).fill() }
  /// The components are there. A main component that this file's pages don't have can still be among the first ones.
  func show(_ l: [Library.Component], pages: [String], few: [Int]? = nil) { all = l; if let few { self.few = few }; tree = PartTree(l, pages: pages); fill() }
  func type() { window?.makeFirstResponder(input) }

  private func fill() {
    lines = []; let w = FileSearch.split(input.stringValue)
    if let tree {
      if !w.isEmpty { lines = tree.found(w).map { .part($0.part, $0.part.name, $0.place) } }
      else {
        if way.isEmpty { let l = few.compactMap { i in all.first { $0.node == i } }; if !l.isEmpty { lines.append(.head(first)); lines += l.map { .part($0, $0.name.split(separator: "/").last.map { $0.trimmingCharacters(in: .whitespaces) } ?? $0.name, "") }; lines.append(.head("All components")) } } else { lines.append(.back) }
        let q = tree.at(way); lines += q.folders.map { .folder($0.name, $0.count) }; lines += q.parts.map { .part($0.part, $0.name, "") } }
      box.list.empty = all.isEmpty ? "This file has no components." : "No component with that name." }
    let tiles = lines.map { l in if Self.tiles, case .part = l { return true }; return false }, tall: [CGFloat] = lines.map { if case .part = $0 { return 40 }; return 28 }
    box.list.set(lines.map { if case .head = $0 { return .header }; return .item }, heights: { tall[$0] }, tiles: Self.tiles ? { tiles[$0] } : nil); box.top()
    if !w.isEmpty, !lines.isEmpty { box.list.hot = 0 } }
  private func row(_ i: Int) -> QuickRow {
    guard lines.indices.contains(i) else { return QuickRow() }
    switch lines[i] { case .back: return QuickRow(title: way.last ?? "", icon: "chevron.left", strong: true); case .head(let t): return QuickRow(title: t); case .folder(let n, let k): var q = QuickRow(title: n, detail: "\(k)", icon: "folder"); q.mark = "chevron.right"; return q
    case .part(let c, let n, let place): var q = QuickRow(title: n, detail: place.isEmpty ? c.variants > 0 ? "\(c.variants) variants" : "" : place, words: FileSearch.split(input.stringValue)); q.checked = c.node == now; q.picture = thumbs?.picture(c.picture); q.card = true; return q } }
  private func act(_ i: Int) {
    guard lines.indices.contains(i) else { return }
    switch lines[i] { case .back: way.removeLast(); fill(); case .folder(let n, _): way.append(n); fill(); case .part(let c, _, _): pick(c.node); case .head: break } }
  func controlTextDidChange(_ n: Notification) { fill() }
  func control(_ c: NSControl, textView t: NSTextView, doCommandBy s: Selector) -> Bool {
    switch s { case #selector(moveUp(_:)): box.list.step(-1); case #selector(moveDown(_:)): box.list.step(1); case #selector(insertNewline(_:)): box.list.choose(); case #selector(cancelOperation(_:)): window?.close()
    case #selector(deleteBackward(_:)) where input.stringValue.isEmpty && !way.isEmpty: act(0); default: return false }; return true }
  /// What is listed, for test scripts.
  var told: [String] { lines.map { switch $0 { case .back: "< " + (way.last ?? ""); case .head(let t): "[\(t)]"; case .folder(let n, let k): "\(n) (\(k)) >"; case .part(let c, let n, let p): n + (c.node == now ? "*" : "") + (p.isEmpty ? "" : " in \(p)") } } }
  /// Where a row is in the window, for a press there.
  func place(of name: String) -> NSPoint? { for (i, l) in lines.enumerated() { switch l { case .folder(name, _), .part(_, name, _): break; case .back where name == "back": break; default: continue }; let r = box.list.rect(i); return box.list.convert(NSPoint(x: r.midX, y: r.midY), to: nil) }; return nil }
  func turnLook() { look.index = 1 - (look.index ?? 0); look.pick(look.index ?? 0) }
  func search(_ s: String) { input.stringValue = s; fill() }
}

/// The same list in a small window of its own, on the canvas or under a button.
final class PartBox: NSView {
  override var isFlipped: Bool { true }
  init(_ p: PartPane) { super.init(frame: NSRect(x: 0, y: 0, width: p.frame.width, height: p.frame.height + 10)); p.setFrameOrigin(NSPoint(x: 0, y: 10)); addSubview(p) }
  required init?(coder: NSCoder) { nil }
}

/// The name of the component an instance shows, at the top of its group. A press opens the Instance menu.
/// "Figma will display the name of the component in the right sidebar. Click the name of the component to open the Instance menu."
final class PartName: Control {
  private let name: String, run: () -> Void; var lies = false { didSet { needsDisplay = true } }
  init(_ name: String, missing: Bool, run: @escaping () -> Void) { self.name = name; self.run = run; super.init(frame: .zero); isEnabled = !missing; toolTip = missing ? name : "\(name)\nSwap instance"; setAccessibilityElement(true); setAccessibilityRole(.popUpButton); setAccessibilityLabel("\(name), swap instance"); setContentCompressionResistancePriority(.init(1), for: .horizontal); setContentHuggingPriority(.defaultHigh, for: .horizontal) }
  required init?(coder: NSCoder) { nil }
  override var acceptsFirstResponder: Bool { takesFocus }
  override var clipsToBounds: Bool { get { false } set {} }
  private var words: CGFloat { ceil(width(name, UI.font(11, .semibold))) + 1 }
  override var intrinsicContentSize: NSSize { NSSize(width: words + (isEnabled ? 18 : 0), height: UI.height) }
  override func draw(_ r: NSRect) {
    let w = min(words, bounds.width - (isEnabled ? 18 : 0)), q = NSBezierPath(roundedRect: NSRect(x: -5.5, y: 0.5, width: bounds.width + 7, height: bounds.height - 1), xRadius: UI.radius, yRadius: UI.radius)
    if isEnabled, hovering || pressed || lies { (pressed || lies ? UI.fieldDown : UI.field).setFill(); q.fill() }; if focused { UI.brand.setStroke(); q.stroke() }
    write(name, UI.font(11, .semibold), isEnabled ? UI.ink : UI.dim, in: NSRect(x: 0, y: 0, width: w, height: bounds.height)); if isEnabled { symbol("chevron.down", 8, UI.dim)?.paint(in: NSRect(x: w + 4, y: 0, width: 12, height: bounds.height)) } }
  override func mouseDown(with e: NSEvent) { guard isEnabled else { return }; settle(); if press(in: bounds, { pressed = $0 }) { run() } }
  override func keyDown(with e: NSEvent) { if [36, 49, 125].contains(e.keyCode), isEnabled { run() } else { super.keyDown(with: e) } }
  override func accessibilityPerformPress() -> Bool { guard isEnabled else { return false }; run(); return true }
}

extension Editor {
  /// The Instance menu beside the panel, kept open by its `key` while the panel is made anew. `near`: the component whose relatives come first; `at`: a property whose preferred ones do.
  /// `pick` gets the component for the place of `now`, of a set the variant that fits best.
  func instanceMenu(_ key: String, now: Int?, near: Int? = nil, at: (part: Int, def: GUID)? = nil, from b: NSView, pick: @escaping (Int) -> Void) -> Aside {
    Aside(key, "Swap instance", from: b) { [weak self] in
      guard let self, let g = engine else { return [] }; let (home, kin) = g.sync { (now.map(g.scene.whole), near.map { g.scene.related($0) } ?? []) }
      let p = PartPane(self, now: home, first: (at == nil ? "Related components" : "Preferred", kin)) { [weak self] to in guard let self, let g = engine else { return }; let i = g.sync { g.scene.counterpart(now, in: to) }; SideWindow.current?.close(); if i != now { pick(i) } }
      browser.parts(for: at) { [weak p] l, few in p?.show(l, pages: g.sync { g.scene.pages.map(g.scene.title) }, few: at == nil ? nil : few) }; DispatchQueue.main.async { [weak p] in p?.window?.makeKey(); p?.type() }; return [p] } }
  /// Puts another component in place of the selected instances.
  func swapMenu(_ l: [Node], from b: NSView) {
    guard let g = engine else { return }; let all = Set(g.sync { l.map { g.scene.component(of: $0) } }), now = all.count == 1 ? all.first! : nil
    offer(instanceMenu("swap", now: now, near: g.sync { g.scene.component(of: l[0]) }, from: b) { [weak self] i in guard let self else { return }; let l = picked.filter { $0.p.type == "INSTANCE" }; act { g in (try g.scene.swap(l, to: i), nil) } }) }
  func partName(_ l: [Node], _ name: String?) -> PartName {
    let v = PartName(name ?? "Missing component", missing: name == nil) { [weak self] in guard let self, let a = asides["swap"] else { return }; SideWindow.toggle(a, self) }; v.lies = SideWindow.current?.aside.key == "swap"; if name != nil { swapMenu(l, from: v) }; return v }
}
