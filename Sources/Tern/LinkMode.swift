import AppKit
import FigCodec

/// Making prototypes: the third use of the right panel. Links are arrows over the canvas, and are changed in the panel.
/// Nothing here runs, and nothing is read, while the panel is for editing or inspecting.
final class LinkMode {
  /// `alike`: for each item what it has in common with those that match it in other frames, nil on a frame itself.
  /// `below`: those of the items that come from its component.
  struct Row { weak var node: Node?; let items: [LinkItem], aims: [Int: Node], alike: [Int?], below: Set<Data> }
  private static func row(_ n: Node, _ l: [LinkItem], _ s: Scene, _ page: Node) -> Row { let w = l.isEmpty ? nil : s.likeness(n); return Row(node: n, items: l, aims: aims(n, l, s, page), alike: l.map { i in w.map { "\($0) \(i.way)".hashValue } }, below: !l.isEmpty && (n.insideInstance || n.p.type == "INSTANCE") ? Set(l.map(\.id)).subtracting(s.ownLinks(n).map(\.id)) : []) }
  unowned let editor: Editor; private(set) var on = false; let arrows: LinkArrows
  /// Links by the screen they are on.
  private var read: [ObjectIdentifier: (top: Node, rows: [Row])] = [:], reading: ObjectIdentifier?, stale = Set<ObjectIdentifier>(), turn = 0
  /// The links that were clicked, on the canvas or in the panel. The keys mean them and not their layers. See `LinkPicks.swift`.
  var picks: [LinkPick] = [] { didSet { if picks != oldValue { typing = nil; if on, let g = editor.engine { seekPlace(g) } }; if picks != oldValue, SideWindow.current?.aside.key == Self.windowKey { SideWindow.current?.unused() } } }
  /// Those that match them in other frames, and at which state of the file they were looked for. See `LinkClip.swift`.
  var alike: (of: [LinkPick], stamp: Int, others: [LinkPick])?
  /// How the last link moved. The next one does the same. Those that scroll have their own.
  var last = Link.Action(kind: .go), lastScroll = Link.Action(kind: .scroll)
  /// Actions folded in the window, see `mark`.
  var folded = Set<Data>()
  /// Frames that open over another one, each with the layers that do it, and for which state of the page that was looked up. See `LinkOverlays.swift`.
  var overlays: [Int: [Int]] = [:], overlaysAt: OverlayNote?
  /// The frame whose sign was clicked.
  var signed: Int?
  /// The step that becomes a link once an address is typed.
  var typing: Int?
  /// The layer that the settings of the page were opened beside.
  private var settled: Int?
  /// A flow was just made: its name is typed next.
  private var naming = false
  /// A flow made from a menu: its name is typed at once, as after the plus in the panel.
  func nameNext() { naming = on }
  /// For tests: milliseconds for one reading step, and to fill the panel.
  private(set) var steps: [Double] = [], filled = 0.0
  init(_ e: Editor) { editor = e; arrows = LinkArrows(e.canvas); arrows.mode = self }

  func set(_ v: Bool) {
    guard v != on else { return }; on = v; let c = editor.canvas
    if v { arrows.frame = c.bounds; c.addSubview(arrows); c.arrows = arrows; arrows.place() } else { turn += 1; c.arrows = nil; arrows.removeFromSuperview(); read = [:]; reading = nil; stale = []; picks = []; signed = nil; overlaysAt = nil; settled = nil; keyWait = nil; folded = []; editor.asides = editor.asides.filter { !$0.key.hasPrefix("link ") }; if SideWindow.current?.aside.key.hasPrefix("link ") == true { editor.settle() } } }

  /// Where all interactions were removed, see `recheck`.
  var swept: [Sweep] = []
  func reread() { forget(); arrows.place() }
  /// The page is left, and with it the screens that were read.
  func forget() { turn += 1; read = [:]; reading = nil; stale = []; picks = []; signed = nil; overlaysAt = nil }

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
        let i = g.scene.linkItems(k, memory); if !i.isEmpty { out.append(Self.row(k, i, g.scene, page)) }; if k.hasChildren, k.p.type != "BOOLEAN_OPERATION" { todo += k.children } }
      let took = Date().timeIntervalSince(from) * 1000, more = !todo.isEmpty && left > 0
      DispatchQueue.main.async { guard let self, self.on, self.turn == t else { return }
        // Another page came while this one was read: go on with that one.
        guard self.editor.canvas.page === page else { self.reading = nil; self.look(); return }; self.steps.append(took); if more { some(); return }
        self.reading = nil; let had = self.read[id]?.rows.count ?? 0; self.read[id] = (n, out); if self.read.count > 300 { self.read = self.read.filter { var k: Node? = $0.value.top; while let q = k, q !== page { k = q.parent }; return k != nil } }; self.arrows.place(); if self.editor.picked.count == 1, self.editor.canvas.selected === n, out.count != had { self.refill() }; self.look() } } }
    some() }
  /// Where links lead that end on the canvas itself: another state of the component they are in, or a layer to scroll to.
  private static func aims(_ n: Node, _ l: [LinkItem], _ s: Scene, _ page: Node) -> [Int: Node] {
    var out: [Int: Node] = [:]; for i in l { for case .does(let a) in i.steps { guard let t = a.target else { continue }
      switch a.kind { case .state: if s.drawn(n, to: t) { out[t] = place(t, s, page) }; case .scroll: out[t] = place(t, s, page); default: break } } }; return out }
  private static func place(_ i: Int, _ s: Scene, _ page: Node) -> Node? { var way = [i], k = i; while way.count < 200, let p = s.parent(k), p != page.index { way.insert(p, at: 0); k = p }; var n = page; for w in way { guard n.loaded, let c = n.children.first(where: { $0.index == w }) else { return nil }; n = c }; return n }
  func play(from s: Int) { editor.browser.preview(from: s) }
  /// Where the flows of the page start, for the labels beside their frames.
  private(set) var flows: [Start] = []
  var rows: [Row] { near.flatMap { read[ObjectIdentifier($0)]?.rows ?? [] } }
  func rows(on n: Node) -> [Row] { read[ObjectIdentifier(top(n))]?.rows ?? [] }

  // MARK: Choosing and changing
  /// Shows changed links at once. The rest of what was read is looked at again a moment later: copies follow their component.
  func again(_ l: [Node]) {
    guard let g = editor.engine, let page = editor.canvas.page else { return }
    let new = g.sync { let memory = Scene.LinkMemory(); return l.map { n in Self.row(n, g.scene.linkItems(n, memory), g.scene, page) } }
    for (n, row) in zip(l, new) { let id = ObjectIdentifier(top(n)); if var r = read[id] { r.rows.removeAll { $0.node === n || $0.node == nil }; if !row.items.isEmpty { r.rows.append(row) }; read[id] = r } }
    old(l); arrows.place(); look() }
  /// These may have other links than were read.
  func old(_ l: [Node]) { if l.contains(where: { $0.p.type == "SYMBOL" || $0.ancestor("SYMBOL") != nil }) { stale.formUnion(read.keys) }; for n in l { stale.insert(ObjectIdentifier(top(n))) } }
  /// The sections of the page, the outer ones first.
  func sections() -> [Node] { var out: [Node] = []; func add(_ l: [Node], _ deep: Int) { for n in l where n.p.visible != false && n.p.type == "SECTION" && deep < 4 { out.append(n); add(n.ready ?? [], deep + 1) } }; add(editor.canvas.page?.ready ?? [], 0); return out }
  /// Those that a layer is not in itself, and so can lead to.
  func sections(for n: Node) -> [Node] { var up = Set<ObjectIdentifier>(), k = n.parent; while let q = k { up.insert(ObjectIdentifier(q)); k = q.parent }; return sections().filter { !up.contains(ObjectIdentifier($0)) } }
  /// The innermost section there, beside its frames.
  func section(at p: CGPoint, for n: Node) -> Node? { guard let s = sections().last(where: { $0.pageFrame.contains(p) }), sections(for: n).contains(where: { $0 === s }) else { return nil }; return s }
  /// The frame there, or one that is close enough for a connection to snap to.
  func frame(at p: CGPoint) -> Node? {
    let l = tops(); if let t = l.last(where: { $0.pageFrame.contains(p) }) { return t }; let near = 16 / editor.canvas.zoom; func far(_ f: CGRect) -> CGFloat { hypot(max(f.minX - p.x, p.x - f.maxX, 0), max(f.minY - p.y, p.y - f.maxY, 0)) }
    return l.map { ($0, far($0.pageFrame)) }.filter { $0.1 <= near }.min { $0.1 < $1.1 }?.0 }
  /// What a drag would lead to: another screen, another state of the same component, or a layer on the same screen.
  func aim(_ n: Node, _ p: CGPoint) -> (Node, Link.Kind)? {
    let mine = top(n); guard let t = frame(at: p) else { return section(at: p, for: n).map { ($0, .go) } }
    if t !== mine { return isSet(t) ? editor.engine?.peek { kids in kids(t).last { $0.pageFrame.contains(p) } }.map { ($0, .go) } : (t, .go) }
    if isSet(t) { var own: Node? = n; while let k = own, k.p.type != "SYMBOL" { own = k.parent }; return editor.engine?.peek { kids in kids(t).last { $0.p.type == "SYMBOL" && $0.pageFrame.contains(p) } }.flatMap { $0 === own ? nil : ($0, .state) } }
    guard let k = editor.canvas.hit(p, deep: true), k !== t, k !== n else { return nil }; var up: Node? = k; while let q = up { if q === n { return nil }; up = q.parent }; up = n; while let q = up { if q === k { return nil }; up = q.parent }
    return k.insideInstance ? nil : (k, .scroll) }
  func isSet(_ n: Node) -> Bool { n.p.type == "FRAME" && n.ready?.first?.p.type == "SYMBOL" }

  // MARK: The panel
  private(set) lazy var ground = PlayGroundRow(editor); private lazy var device = DeviceRow(editor)
  func fill() {
    let l = editor.picked; follow(l); recheck(); old(l); look(); refill() }
  /// Also when the links inside the selected screen have been read, which is a moment after it was selected.
  func refill() {
    Later.run("links", of: editor) { [weak self] in self?.editor.steady("links") { guard let self, self.on, self.editor.ready else { return }; let p = self.editor.handover.panel, at = self.editor.focused(in: p); self.show(); self.editor.focus(at, in: p) } } }
  func add(_ v: NSView) { editor.handover.add(v) }
  func words(_ s: String) -> NSTextField { let t = label(s, 11); t.lineBreakMode = .byWordWrapping; t.maximumNumberOfLines = 0; t.preferredMaxLayoutWidth = 184; return t }
  func show() {
    let t0 = CACurrentMediaTime(); defer { filled = (CACurrentMediaTime() - t0) * 1000 }; editor.handover.clear(); keyWait = nil; editor.asides = [:]; defer { editor.settle(); if editor.wantsAside?.hasPrefix("link ") == true { editor.wantsAside = nil } }
    guard let g = editor.engine else { return }; flows = g.sync { g.scene.flows(editor.pageIndex) }; defer { seekPlace(g); arrows.place() }
    let l = editor.picked; guard let n = l.first else { page(g); return }; guard l.count == 1 else { _ = interactions(l, g); return }
    let (traits, closed) = g.sync { (g.scene.playTraits(n), g.scene.closed(n, text: false)) }
    if closed == nil { start(n, traits) }; if whole(n), overlays[n.index] != nil || signed == n.index { add(Group("Overlay", overlay(n, g))) }
    if interactions(l, g) { scrolls(n, traits) }; settings(n, g) }
  /// The device and the background are settings of the page. They are there without letting go of the layer too. https://help.figma.com/hc/en-us/articles/360039832014
  private func settings(_ n: Node, _ g: Engine) {
    guard settled == n.index else { settled = nil; add(Group("Prototype settings", [], accessory: Button("", icon: "plus", .ghost, help: "Show prototype settings") { [weak self] in self?.settled = n.index; self?.refill() })); return }
    add(device.group(g)); add(ground.group(g)) }
  /// The links inside the screen that is selected, as a list. Asked for in Actions.
  func listInside() {
    guard let g = editor.engine, let n = editor.canvas.selected.map(top) else { return }; let l = rows(on: n).flatMap { r in r.items.map { (r, $0) } }
    guard !l.isEmpty else { if let v = editor.root { Toast.show("No interactions on this screen", .info, in: v) }; return }
    MenuList.show([.header("Interactions on “\(n.p.name ?? "Frame")”")] + l.map { r, i in MenuEntry((r.node?.p.name ?? "") + " → " + goal(i, g), icon: Self.icon(i)) { [weak self, weak node = r.node] in if let node { self?.choose(node, i.id) } } }, from: editor.handover.tabs.bounds, in: editor.handover.tabs, search: l.count > 12) }
  /// Nothing selected: where the prototypes of this page start.
  private func page(_ g: Engine) {
    let s = g.sync { g.scene.flows(editor.pageIndex) }
    add(device.group(g)); add(ground.group(g))
    add(Group("Flows", s.isEmpty ? [words("Select a frame and add a flow starting point. Drag the round handle beside a layer to another frame to connect them.")] : s.map(editor.flowLine))) }

  static let whens: [(String, Link.Event)] = [("On click", .click), ("On drag", .drag), ("While hovering", .hover), ("While pressing", .press), ("Key/Gamepad", .key), ("Mouse enter", .enter), ("Mouse leave", .leave), ("Mouse down", .down), ("Mouse up", .up), ("After delay", .wait)]
  /// Those of interactions made before 16 November 2023, which only these still have. https://help.figma.com/hc/en-us/articles/360040035834
  static let older: [(String, Link.Event)] = [("Mouse move inside", .mouseIn), ("Mouse move outside", .mouseOut)]
  static func place(_ e: Link.Event) -> Int { (whens + older).firstIndex { $0.1 == e } ?? 0 }
  static func when(_ l: Link) -> String { l.event == .key ? "Key " + keyName(l) : l.event == .wait ? "After \(Field.text(l.wait * 1000))ms" : l.event == .hit ? "When video hits \(Field.text(l.wait))s" : l.event == .ended ? "When video ends" : (whens + older)[place(l.event)].0 }
  static func icon(_ i: LinkItem) -> String { if i.link.lost == .gone, case .nowhere? = i.lead { return "exclamationmark.triangle" }; guard case .does(let a)? = i.lead else { return "arrow.right" }; switch a.kind { case .set, .mode, .when: return "arrow.right"; case .go: return "arrow.right"; case .over, .swap: return "square.on.square"; case .state: return "diamond"; case .scroll: return "arrow.down"; case .back: return "chevron.left"; case .close: return "xmark"; case .url: return "link" } }
  func goal(_ i: LinkItem, _ g: Engine) -> String {
    guard let s = i.lead else { return "Nowhere" }; if case .other(let w) = s { return w }; return goal(s, i, g) }
  func goal(_ s: LinkItem.Step, _ i: LinkItem, _ g: Engine) -> String {
    switch s { case .nowhere: return i.link.lost == .gone ? "Not in this file" : "Nowhere"; case .other: return ""
    case .does(let a): switch a.kind { case .back: return "Back"; case .close: return "Close"; case .url(let u): return u.isEmpty ? "No address yet" : u; case .set, .mode, .when: return ""; case .state: return a.target.map { Self.short(g.scene.title($0)) } ?? ""; default: return a.target.map { g.scene.title($0) } ?? "" } } }
  /// "Size=Small, State=Hover" as "Small, Hover".
  static func short(_ s: String) -> String { let p = s.split(separator: ","); return p.allSatisfy { $0.contains("=") } && !p.isEmpty ? p.map { $0.split(separator: "=", maxSplits: 1).last!.trimmingCharacters(in: .whitespaces) }.joined(separator: ", ") : s }

  func with(_ a: Link.Action, _ k: Link.Kind, _ t: Int?) -> Link.Action { var b = a; b.kind = k; b.target = t; b.offset = nil; if case .over = k, PlayMotion.smart.contains(b.move) { b.move = "DISSOLVE" }; if b.move == "SCROLL_ANIMATE" { b.move = "INSTANT_TRANSITION" }; return b }
  /// The nearest other screens first.
  func screens(_ n: Node, _ g: Engine, own: Bool = false) -> [Int] { let t = top(n), f = t.pageFrame; return tops().filter { (own || $0 !== t) && !isSet($0) }.sorted { hypot($0.pageFrame.midX - f.midX, $0.pageFrame.midY - f.midY) < hypot($1.pageFrame.midX - f.midX, $1.pageFrame.midY - f.midY) }.map(\.index) }

  var keyWait: KeyWait? { didSet { oldValue?.end() } }

  // MARK: Frames
  /// A setting of another frame, such as the overlay that a connection opens, leaves alone what is selected and the connections that are chosen.
  func apply(_ n: Node, _ c: PlayChange) {
    let mine = editor.picked.contains { $0 === n }, had = picks; editor.act { g in (try g.scene.changePlay(n, c), mine ? [n] : nil) }; if !mine { picks = had; old([n]) }; editor.fill(editor.canvas.selected) }
  private func whole(_ n: Node) -> Bool { n === top(n) && !n.insideInstance && !isSet(n) }
  private func start(_ n: Node, _ t: PlayTraits) {
    guard whole(n), n.p.type != "SYMBOL" || n.parent?.p.type != "FRAME" else { return }
    if let s = t.start { let f = Field("", numeric: false, help: "Name of this flow"); f.value = s; f.commit = { [weak self] v in self?.apply(n, .start(v)) }; if naming { naming = false; Self.type(in: f) }
      let link = Button("", icon: "link", .ghost, help: "Copy link") { [weak self] in self?.editor.copyFlow(n.index) }, less = Button("", icon: "minus", .ghost, help: "Remove flow starting point") { [weak self] in self?.apply(n, .start(nil)) }; link.setAccessibilityLabel("Copy link to “\(s)”")
      let both = NSStackView(views: [link, less]); both.spacing = 0; let g = Group("Flow starting point", [f], accessory: both); _ = NearGroup(g, [link]); add(g)
    } else { add(Group("Flow starting point", [], accessory: Button("", icon: "plus", .ghost, help: "Add flow starting point") { [weak self] in guard let self else { return }; guard let g = editor.engine else { return }; naming = true; apply(n, .start(g.sync { g.scene.nextFlow(self.editor.pageIndex) })) })) } }
  /// The keyboard goes to this field as soon as it is in the window, with all of it selected.
  static func type(in f: Field) { DispatchQueue.main.async { [weak f] in guard let f, let w = f.window, let t = f.subviews.compactMap({ $0 as? NSTextField }).first(where: \.isEditable) else { return }; w.makeFirstResponder(t); t.currentEditor()?.selectAll(nil) } }
  private func scrolls(_ n: Node, _ t: PlayTraits) {
    let boxes = ["FRAME", "SYMBOL", "INSTANCE"], frames = boxes.contains(n.p.type ?? "") && !n.isGroup; var rows: [NSView] = []; func row(_ s: String, _ v: NSView) -> NSView { let w = label(s, 11); w.setAccessibilityElement(false); w.widthAnchor.constraint(equalToConstant: 56).isActive = true; let b = NSStackView(views: [w, v]); b.spacing = 8; v.setContentHuggingPriority(.init(1), for: .horizontal); return b }
    if !whole(n), let up = n.parent, boxes.contains(up.p.type ?? ""), !up.isGroup {
      // What auto layout places can't be fixed, unless it is one of those that ignore auto layout.
      let l = [("Scroll with parent", 0), ("Fixed", 1), ("Sticky", 2)].filter { $0.1 != 1 || t.stays == 1 || !up.arranges || n.p.absolute == true }, d = Dropdown(help: "Position while the frame around it scrolls")
      d.items = l.map(\.0); d.index = l.firstIndex { $0.1 == t.stays } ?? 0; d.pick = { [weak self] in self?.apply(n, .stays(l[$0].1)) }; rows.append(row("Position", d))
      // On its own it does nothing: say so where it is chosen.
      if t.stays == 1, let up = n.parent, up !== top(up), let g = editor.engine, g.sync({ g.scene.playTraits(up).scrolls }) == 0 { rows.append(words("Works once the frame right around it, “\(up.p.name ?? "Frame")”, scrolls.")) } }
    if frames { let d = Dropdown(help: "Overflow: which way the contents scroll"); d.items = ["No scrolling", "Horizontal", "Vertical", "Both directions"]; d.index = min(max(t.scrolls, 0), 3); d.pick = { [weak self] in self?.apply(n, .scrolls($0)) }; rows.append(row("Overflow", d))
      if t.scrolls > 0, let g = editor.engine, !g.sync({ g.scene.overflows(n, t.scrolls) }) { rows.append(words("For scrolling to work on this frame, the content needs to be bigger than the frame.")) } }
    if !rows.isEmpty { add(Group("Scroll behavior", rows)) } }
}

/// One interaction in the panel: when, and where to. A press opens its settings.
final class LinkRow: Control {
  let when: String, to: String, icon: String; var run: () -> Void = {}
  /// The interactions it stands for.
  var members: [LinkPick] = []
  /// `note` says more where the pointer rests, such as how many of the selected layers have it.
  var glows = false { didSet { needsDisplay = true } }
  init(_ w: String, _ t: String, icon: String, note: String? = nil) { when = w; to = t; self.icon = icon; super.init(frame: .zero); setAccessibilityElement(true); setAccessibilityRole(.button); setAccessibilityLabel((t.isEmpty ? w : "\(w), \(t)") + (note.map { ", " + $0 } ?? "")); toolTip = (t.isEmpty ? w : "\(w) → \(t)") + (note.map { "\n" + $0 } ?? "") }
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
