import AppKit
import FigCodec

/// Making prototypes: the third use of the right panel. Links are arrows over the canvas, and are changed in the panel.
/// Nothing here runs, and nothing is read, while the panel is for editing or inspecting.
final class LinkMode {
  struct Row { weak var node: Node?; let items: [LinkItem], aims: [Int: Node] }
  unowned let editor: Editor; private(set) var on = false; let arrows: LinkArrows
  /// Links by the screen they are on.
  private var read: [ObjectIdentifier: (top: Node, rows: [Row])] = [:], reading: ObjectIdentifier?, stale = Set<ObjectIdentifier>(), turn = 0
  /// The link shown in the panel.
  private(set) var chosen: Data?
  /// The layer whose link was clicked. Only then does the delete key mean the link and not the layer.
  private weak var clicked: Node?
  /// How the last link moved. The next one does the same.
  var last = Link.Action(kind: .go)
  /// For tests: milliseconds for one reading step, and to fill the panel.
  private(set) var steps: [Double] = [], filled = 0.0
  init(_ e: Editor) { editor = e; arrows = LinkArrows(e.canvas); arrows.mode = self }

  func set(_ v: Bool) {
    guard v != on else { return }; on = v; let c = editor.canvas
    if v { arrows.frame = c.bounds; c.addSubview(arrows); c.arrows = arrows; arrows.place() } else { turn += 1; c.arrows = nil; arrows.removeFromSuperview(); read = [:]; reading = nil; stale = []; chosen = nil; keyWait = nil; editor.asides = editor.asides.filter { !$0.key.hasPrefix("link ") }; if SideWindow.current?.aside.key.hasPrefix("link ") == true { editor.settle() } } }

  /// The page is left, and with it the screens that were read.
  func forget() { turn += 1; read = [:]; reading = nil; stale = [] }

  // MARK: Reading the links in view
  /// Screens of the page, also those in sections, without building anything.
  func tops() -> [Node] { var out: [Node] = []; func add(_ l: [Node], _ deep: Int) { for n in l where n.p.visible != false { switch n.p.type { case "SECTION" where deep < 4: add(n.ready ?? [], deep + 1); case "FRAME", "SYMBOL", "INSTANCE": out.append(n); default: break } } }; add(editor.canvas.page?.ready ?? [], 0); return out }
  func top(_ n: Node) -> Node { var k = n; while let p = k.parent, p.p.type != "CANVAS", p.p.type != "SECTION" { k = p }; return k }
  private var near: [Node] { let c = editor.canvas, v = c.visiblePage; return tops().filter { let f = $0.pageFrame; return max(f.width, f.height) * c.zoom >= 40 && f.intersects(v) } }
  /// Reads the screens in view, one after another, a few milliseconds at a time.
  func look() {
    guard on, reading == nil, editor.ready, let g = editor.engine, let page = editor.canvas.page else { return }
    let mid = editor.canvas.visiblePage, l = near.filter { read[ObjectIdentifier($0)]?.top !== $0 || stale.contains(ObjectIdentifier($0)) }
    guard let n = l.min(by: { hypot($0.pageFrame.midX - mid.midX, $0.pageFrame.midY - mid.midY) < hypot($1.pageFrame.midX - mid.midX, $1.pageFrame.midY - mid.midY) }) else { return }
    let id = ObjectIdentifier(n), t = turn; reading = id; stale.remove(id); var todo = [n], out: [Row] = [], left = 5000; let memory = Scene.LinkMemory()
    func some() { g.run(urgent: false, keep: true) { [weak self] in
      let from = Date(), end = from.addingTimeInterval(0.005); while Date() < end, left > 0, let k = todo.popLast() { left -= 1; guard k.p.visible != false else { continue }
        let i = g.scene.linkItems(k, memory); if !i.isEmpty { out.append(Row(node: k, items: i, aims: Self.aims(k, i, g.scene, page))) }; if k.hasChildren, k.p.type != "BOOLEAN_OPERATION" { todo += k.children } }
      let took = Date().timeIntervalSince(from) * 1000, more = !todo.isEmpty && left > 0
      DispatchQueue.main.async { guard let self, self.on, self.turn == t, self.editor.canvas.page === page else { return }; self.steps.append(took); if more { some(); return }
        self.reading = nil; let had = self.read[id]?.rows.count ?? 0; self.read[id] = (n, out); if self.read.count > 300 { self.read = self.read.filter { var k: Node? = $0.value.top; while let q = k, q !== page { k = q.parent }; return k != nil } }; self.arrows.place(); if self.editor.picked.count == 1, self.editor.canvas.selected === n, out.count != had { self.refill() }; self.look() } } }
    some() }
  /// Where links lead that end on the canvas itself: another state of the component they are in, or a layer to scroll to.
  private static func aims(_ n: Node, _ l: [LinkItem], _ s: Scene, _ page: Node) -> [Int: Node] {
    var out: [Int: Node] = [:]; for i in l { for case .does(let a) in i.steps { guard let t = a.target else { continue }
      switch a.kind { case .state: if !n.insideInstance, n.p.type != "INSTANCE" { out[t] = place(t, s, page) }; case .scroll: out[t] = place(t, s, page); default: break } } }; return out }
  private static func place(_ i: Int, _ s: Scene, _ page: Node) -> Node? { var way = [i], k = i; while way.count < 200, let p = s.parent(k), p != page.index { way.insert(p, at: 0); k = p }; var n = page; for w in way { guard n.loaded, let c = n.children.first(where: { $0.index == w }) else { return nil }; n = c }; return n }
  func play(from s: Int) { editor.browser.start(playing: s) }
  /// Where the flows of the page start, for the labels beside their frames.
  private(set) var flows: [Start] = []
  var rows: [Row] { near.flatMap { read[ObjectIdentifier($0)]?.rows ?? [] } }
  func rows(on n: Node) -> [Row] { read[ObjectIdentifier(top(n))]?.rows ?? [] }

  // MARK: Choosing and changing
  func choose(_ n: Node, _ id: Data) { chosen = id; want(n, id); let e = editor; if e.canvas.selected !== n || e.picked.count != 1 { e.canvas.select([n]); e.reveal(n) }; e.fill(n); clicked = n; arrows.place() }
  /// The settings of this link open as soon as the panel shows it.
  private func want(_ n: Node, _ id: Data?) { if let g = editor.engine, let k = g.sync({ g.scene.linkItems(n) }).firstIndex(where: { $0.id == id }) { editor.wantsAside = Self.key(n, k) } }
  static func key(_ n: Node, _ k: Int) -> String { "link \(n.index) \(k)" }
  /// Runs a change as one undo step and shows it at once.
  func change(_ n: Node, _ id: Data?, _ c: LinkChange) {
    var new = id; editor.act { g in let r = try g.scene.changeLink(n, id, c); new = r.id; return (r.step, [n]) }
    if case .remove = c { chosen = nil } else { chosen = new; if id == nil { want(n, new) } }; again(n); editor.fill(editor.canvas.selected) }
  private func again(_ n: Node) {
    guard let g = editor.engine, let page = editor.canvas.page else { return }; let id = ObjectIdentifier(top(n)); stale.insert(id)
    let i = g.sync { g.scene.linkItems(n) }; if var r = read[id] { r.rows.removeAll { $0.node === n || $0.node == nil }; if !i.isEmpty { r.rows.append(Row(node: n, items: i, aims: g.sync { Self.aims(n, i, g.scene, page) })) }; read[id] = r }
    arrows.place(); look() }
  /// A new link from a layer to where the drag ended.
  func connect(_ n: Node, to p: CGPoint) {
    guard let g = editor.engine, let (to, kind) = aim(n, p) else { return }; var a = Link.Action(kind: kind, target: to.index)
    switch kind { case .state: a.move = "SMART_ANIMATE"; a.time = 0.3; a.bezier = Pace.curves["OUT_CUBIC"]!; if PlayMotion.smart.contains(last.move) { a.time = last.time; a.curve = last.curve; a.bezier = last.bezier }
    case .scroll: a.move = "SCROLL_ANIMATE"; a.time = 0.3; a.bezier = Pace.curves["OUT_CUBIC"]!
    default: a.move = last.move == "SCROLL_ANIMATE" ? a.move : last.move; a.time = last.time; a.curve = last.curve; a.bezier = last.bezier }
    _ = g; change(n, nil, .add(a)); LinkArrows.tap() }
  /// What a drag would lead to: another screen, another state of the same component, or a layer on the same screen.
  func aim(_ n: Node, _ p: CGPoint) -> (Node, Link.Kind)? {
    let mine = top(n); guard let t = tops().last(where: { $0.pageFrame.contains(p) }) else { return nil }
    if t !== mine { return isSet(t) ? editor.engine?.peek { kids in kids(t).last { $0.pageFrame.contains(p) } }.map { ($0, .go) } : (t, .go) }
    if isSet(t) { var own: Node? = n; while let k = own, k.p.type != "SYMBOL" { own = k.parent }; return editor.engine?.peek { kids in kids(t).last { $0.p.type == "SYMBOL" && $0.pageFrame.contains(p) } }.flatMap { $0 === own ? nil : ($0, .state) } }
    guard let k = editor.canvas.hit(p, deep: true), k !== t, k !== n else { return nil }; var up: Node? = k; while let q = up { if q === n { return nil }; up = q.parent }; up = n; while let q = up { if q === k { return nil }; up = q.parent }
    return k.insideInstance ? nil : (k, .scroll) }
  private func isSet(_ n: Node) -> Bool { n.p.type == "FRAME" && n.ready?.first?.p.type == "SYMBOL" }
  func removeChosen() -> Bool { guard on, let id = chosen, let n = editor.canvas.selected, clicked === n else { return false }; change(n, id, .remove); return true }

  // MARK: The panel
  func fill() {
    clicked = nil
    let l = editor.picked; for n in l { stale.insert(ObjectIdentifier(top(n))) }; look(); refill() }
  /// Also when the links inside the selected screen have been read, which is a moment after it was selected.
  private func refill() {
    Later.run("links") { [weak self] in self?.editor.steady("links") { guard let self, self.on, self.editor.ready else { return }; let p = self.editor.handover.panel, at = self.editor.focused(in: p); self.show(); self.editor.focus(at, in: p) } } }
  private func add(_ v: NSView) { editor.handover.add(v) }
  func words(_ s: String) -> NSTextField { let t = label(s, 11); t.lineBreakMode = .byWordWrapping; t.maximumNumberOfLines = 0; t.preferredMaxLayoutWidth = 184; return t }
  func show() {
    let t0 = CACurrentMediaTime(); defer { filled = (CACurrentMediaTime() - t0) * 1000 }; editor.handover.clear(); keyWait = nil; editor.asides = [:]; defer { editor.settle(); if editor.wantsAside?.hasPrefix("link ") == true { editor.wantsAside = nil } }
    guard let g = editor.engine else { return }; flows = g.sync { g.scene.flows(editor.pageIndex) }; defer { arrows.place() }
    guard editor.picked.count == 1, let n = editor.canvas.selected else { page(g); return }
    let (items, traits, closed) = g.sync { (g.scene.linkItems(n), g.scene.playTraits(n), g.scene.closed(n, text: false)) }
    if chosen == nil || !items.contains(where: { $0.id == chosen }) { chosen = items.first?.id }
    if closed == nil { start(n, traits) }
    let plus = Button("", icon: "plus", .ghost, help: "Add interaction") { [weak self] in self?.offer(n) }; plus.isEnabled = closed == nil
    var rows: [NSView] = items.enumerated().map { k, i in
      let row = LinkRow(Self.when(i.link), self.goal(i, g), icon: Self.icon(i)), key = Self.key(n, k); if closed != nil { return row }
      row.run = { [weak self] in guard let self, let a = editor.asides[key] else { return }; chosen = i.id; clicked = n; arrows.place(); SideWindow.toggle(a, editor) }; editor.offer(window(key, n, k, row))
      return Group.row(row, Button("", icon: "minus", .ghost, help: "Remove interaction") { [weak self] in self?.change(n, i.id, .remove) }) }
    if let closed { rows.append(words(closed)) }
    add(Group("Interactions", rows, accessory: plus)); if closed == nil { scrolls(n, traits) } }
  /// The links inside the screen that is selected, as a list. Asked for in Actions.
  func listInside() {
    guard let g = editor.engine, let n = editor.canvas.selected.map(top) else { return }; let l = rows(on: n).flatMap { r in r.items.map { (r, $0) } }
    guard !l.isEmpty else { if let v = editor.root { Toast.show("No interactions on this screen", .info, in: v) }; return }
    MenuList.show([.header("Interactions on “\(n.p.name ?? "Frame")”")] + l.map { r, i in MenuEntry((r.node?.p.name ?? "") + " → " + goal(i, g), icon: Self.icon(i)) { [weak self, weak node = r.node] in if let node { self?.choose(node, i.id) } } }, from: editor.handover.tabs.bounds, in: editor.handover.tabs, search: l.count > 12) }
  /// Nothing selected: where the prototypes of this page start.
  private func page(_ g: Engine) {
    if editor.picked.count > 1 { add(Group("Interactions", [words("Select one layer to add an interaction.")])); return }
    let s = g.sync { g.scene.flows(editor.pageIndex) }
    add(Group("Flows", s.isEmpty ? [words("Select a frame and add a flow starting point. Drag the round handle beside a layer to another frame to connect them.")] : s.map { f in Group.row(FlowRow(f.name) { [weak self] in _ = self?.editor.seek(f.screen) }, Button("", icon: "play", .ghost, help: "Play “\(f.name)”") { [weak self] in self?.editor.browser.start(playing: f.screen) }) })) }

  static let whens: [(String, Link.Event)] = [("On click", .click), ("On drag", .drag), ("While hovering", .hover), ("While pressing", .press), ("Key", .key), ("Mouse enter", .enter), ("Mouse leave", .leave), ("Mouse down", .down), ("Mouse up", .up), ("After delay", .wait)]
  static func place(_ e: Link.Event) -> Int { whens.firstIndex { $0.1 == e } ?? (e == .mouseIn ? 5 : 6) }
  static func when(_ l: Link) -> String { l.event == .key ? "Key " + keyName(l.keys) : l.event == .wait ? "After \(Field.text(l.wait * 1000))ms" : whens[place(l.event)].0 }
  static func keyName(_ k: [Int]) -> String { let names = [13: "Return", 27: "Esc", 32: "Space", 9: "Tab", 8: "Delete", 46: "Forward delete", 37: "←", 38: "↑", 39: "→", 40: "↓", 16: "⇧", 17: "⌃", 18: "⌥", 91: "⌘"]; return k.isEmpty ? "" : k.map { names[$0] ?? (UnicodeScalar($0).map { String(Character($0)) } ?? "\($0)") }.joined(separator: " ") }
  static func icon(_ i: LinkItem) -> String { if i.link.lost == .gone, case .nowhere? = i.steps.first { return "exclamationmark.triangle" }; guard case .does(let a)? = i.steps.first else { return "arrow.right" }; switch a.kind { case .go: return "arrow.right"; case .over, .swap: return "square.on.square"; case .state: return "diamond"; case .scroll: return "arrow.down"; case .back: return "chevron.left"; case .close: return "xmark"; case .url: return "link" } }
  func goal(_ i: LinkItem, _ g: Engine) -> String {
    guard let s = i.steps.first else { return "Nowhere" }; switch s { case .nowhere: return i.link.lost == .gone ? "Not in this file" : "Nowhere"; case .other: return "Something else"
    case .does(let a): switch a.kind { case .back: return "Back"; case .close: return "Close"; case .url(let u): return u; case .state: return a.target.map { Self.short(g.scene.title($0)) } ?? ""; default: return a.target.map { g.scene.title($0) } ?? "" } } }
  /// "Size=Small, State=Hover" as "Small, Hover".
  static func short(_ s: String) -> String { let p = s.split(separator: ","); return p.allSatisfy { $0.contains("=") } && !p.isEmpty ? p.map { $0.split(separator: "=", maxSplits: 1).last!.trimmingCharacters(in: .whitespaces) }.joined(separator: ", ") : s }

  private func offer(_ n: Node) { guard let g = editor.engine else { return }; let states = g.sync { g.scene.statesNear(n) }
    if let s = screens(n, g).first { change(n, nil, .add(with(last, .go, s))) } else if let s = states.first(where: { $0 != own(n, g) }) { var a = with(last, .state, s); if !PlayMotion.smart.contains(a.move) { a.move = "SMART_ANIMATE"; a.time = 0.3 }; change(n, nil, .add(a)) } else { change(n, nil, .add(.init(kind: .back))) } }
  func with(_ a: Link.Action, _ k: Link.Kind, _ t: Int?) -> Link.Action { var b = a; b.kind = k; b.target = t; b.offset = nil; if b.move == "SCROLL_ANIMATE" { b.move = "INSTANT_TRANSITION" }; return b }
  /// The nearest other screens first.
  func screens(_ n: Node, _ g: Engine) -> [Int] { let t = top(n), f = t.pageFrame; return tops().filter { $0 !== t && !isSet($0) }.sorted { hypot($0.pageFrame.midX - f.midX, $0.pageFrame.midY - f.midY) < hypot($1.pageFrame.midX - f.midX, $1.pageFrame.midY - f.midY) }.map(\.index) }
  func own(_ n: Node, _ g: Engine) -> Int? { var k: Node? = n; while let c = k { if c.p.type == "SYMBOL" { return c.index }; if let i = g.sync({ g.scene.component(of: c) }) { return i }; k = c.parent }; return nil }

  var keyWait: Any? { didSet { if let o = oldValue { NSEvent.removeMonitor(o) } } }

  // MARK: Frames
  func apply(_ n: Node, _ c: PlayChange) { editor.act { g in (try g.scene.changePlay(n, c), [n]) }; editor.fill(editor.canvas.selected) }
  private func whole(_ n: Node) -> Bool { n === top(n) && !n.insideInstance && !isSet(n) }
  private func start(_ n: Node, _ t: PlayTraits) {
    guard whole(n), n.p.type != "SYMBOL" || n.parent?.p.type != "FRAME" else { return }
    if let s = t.start { let f = Field("", numeric: false, help: "Name of this flow"); f.value = s; f.commit = { [weak self] v in self?.apply(n, .start(v)) }
      add(Group("Flow starting point", [f], accessory: Button("", icon: "minus", .ghost, help: "Remove flow starting point") { [weak self] in self?.apply(n, .start(nil)) }))
    } else { add(Group("Flow starting point", [], accessory: Button("", icon: "plus", .ghost, help: "Add flow starting point") { [weak self] in guard let self else { return }; let k = editor.engine.map { g in g.sync { g.scene.flows(self.editor.pageIndex).count } } ?? 0; apply(n, .start("Flow \(k + 1)")) })) } }
  private func scrolls(_ n: Node, _ t: PlayTraits) {
    let boxes = ["FRAME", "SYMBOL", "INSTANCE"], frames = boxes.contains(n.p.type ?? "") && !n.isGroup; var rows: [NSView] = []; func row(_ s: String, _ v: NSView) -> NSView { let w = label(s, 11); w.setAccessibilityElement(false); return Group.pair(w, v) }
    if !whole(n), n.parent.map({ boxes.contains($0.p.type ?? "") && !$0.isGroup && (t.stays == 1 || !$0.arranges || n.p.absolute == true) }) == true {
      let d = Dropdown(help: "Position while the frame around it scrolls"); d.items = ["Scroll", "Fixed"] + (t.stays == 2 ? ["Sticky"] : []); d.index = min(max(t.stays, 0), d.items.count - 1); d.pick = { [weak self] in self?.apply(n, .stays($0)) }; rows.append(row("Position", d))
      // On its own it does nothing: say so where it is chosen.
      if t.stays == 1, let up = n.parent, up !== top(up), let g = editor.engine, g.sync({ g.scene.playTraits(up).scrolls }) == 0 { rows.append(words("Works once the frame right around it, “\(up.p.name ?? "Frame")”, scrolls.")) } }
    if frames { let d = Dropdown(help: "Overflow: which way the contents scroll"); d.items = ["None", "Horizontal", "Vertical", "Both"]; d.index = min(max(t.scrolls, 0), 3); d.pick = { [weak self] in self?.apply(n, .scrolls($0)) }; rows.append(row("Overflow", d)) }
    if !rows.isEmpty { add(Group("Scroll behavior", rows)) } }
}

/// One interaction in the panel: when, and where to. A press opens its settings.
final class LinkRow: Control {
  let when: String, to: String, icon: String; var run: () -> Void = {}
  var glows = false { didSet { needsDisplay = true } }
  init(_ w: String, _ t: String, icon: String) { when = w; to = t; self.icon = icon; super.init(frame: .zero); setAccessibilityElement(true); setAccessibilityRole(.button); setAccessibilityLabel(t.isEmpty ? w : "\(w), \(t)"); toolTip = t.isEmpty ? w : "\(w) → \(t)" }
  required init?(coder: NSCoder) { nil }
  override var acceptsFirstResponder: Bool { takesFocus }
  override func draw(_ r: NSRect) {
    box(glows ? UI.tint : pressed ? UI.fieldDown : hovering ? UI.fieldHover : UI.field, .clear, focus: focused); let f = UI.font(11), w = min(width(when, f), bounds.width * (to.isEmpty ? 1 : 0.5) - 8), tone = icon == "exclamationmark.triangle" ? UI.danger : UI.dim
    write(when, f, UI.ink, in: NSRect(x: 8, y: 0, width: w + 2, height: bounds.height)); guard !to.isEmpty else { return }
    symbol(icon, 12, tone)?.paint(in: NSRect(x: w + 8, y: 0, width: 24, height: bounds.height)); write(to, f, tone, in: NSRect(x: w + 34, y: 0, width: max(bounds.width - w - 42, 0), height: bounds.height)) }
  override func mouseDown(with e: NSEvent) { guard isEnabled else { return }; settle(); if press(in: bounds, { pressed = $0 }) { run() } }
  override func keyDown(with e: NSEvent) { if [36, 49].contains(e.keyCode) { run() } else { super.keyDown(with: e) } }
  override func accessibilityPerformPress() -> Bool { run(); return true }
}

/// A flow of the page. A press goes to the frame it starts at.
final class FlowRow: Control {
  let name: String, run: () -> Void
  init(_ n: String, _ f: @escaping () -> Void) { name = n; run = f; super.init(frame: .zero); setAccessibilityElement(true); setAccessibilityRole(.button); setAccessibilityLabel(n) }
  required init?(coder: NSCoder) { nil }
  override var acceptsFirstResponder: Bool { takesFocus }
  // The gray under it reaches as far to the left as its words stand from the edge of a field.
  override var clipsToBounds: Bool { get { false } set {} }
  override func draw(_ r: NSRect) {
    if hovering || pressed || focused { let q = NSBezierPath(roundedRect: NSRect(x: -8, y: 0, width: bounds.width + 8, height: bounds.height).insetBy(dx: 0.5, dy: 0.5), xRadius: UI.radius, yRadius: UI.radius); (pressed ? UI.fieldDown : UI.field).setFill(); if hovering || pressed { q.fill() }; if focused { UI.brand.setStroke(); q.stroke() } }
    write(name, UI.font(11), UI.ink, in: bounds) }
  override func mouseDown(with e: NSEvent) { settle(); if press(in: bounds, { pressed = $0 }) { run() } }
  override func keyDown(with e: NSEvent) { if [36, 49].contains(e.keyCode) { run() } else { super.keyDown(with: e) } }
  override func accessibilityPerformPress() -> Bool { run(); return true }
}
