import AppKit
import FigCodec

/// Rows that change with the selection, inside a group that stays.
final class Shelf: NSStackView {
  init() { super.init(frame: .zero); orientation = .vertical; alignment = .leading; spacing = 8; isHidden = true }
  required init?(coder: NSCoder) { nil }
  func fill(_ l: [NSView]) {
    arrangedSubviews.forEach { $0.removeFromSuperview() }; isHidden = l.isEmpty
    for v in l { addArrangedSubview(v); v.widthAnchor.constraint(equalTo: widthAnchor, constant: Group.ends(v) ? 0 : -Group.icons).isActive = true }; for (a, b) in zip(l, l.dropFirst()) where b is Captioned { setCustomSpacing(5, after: a) } }
}
/// Icons side by side on one ground, such as the ways to line layers up.
final class IconBar: NSStackView {
  init(_ l: [Button]) { super.init(frame: .zero); spacing = 1; distribution = .fillEqually; for (i, b) in l.enumerated() { b.tile = (i == 0, i == l.count - 1); b.setContentHuggingPriority(.init(1), for: .horizontal); addArrangedSubview(b) } }
  required init?(coder: NSCoder) { nil }
}

/// The panel on the right while layers are selected: what they are, then Position, Layout and Appearance. These stay as they are and only take new values; what differs from layer to layer follows below.
final class Inspector {
  private unowned let e: Editor
  /// What belongs to a component stands right under the head.
  let above = NSStackView(), head = NSStackView(), acts = NSStackView()
  /// The words of a text, before everything else.
  private let wordy = NSStackView()
  var words: TextWords? { didSet { wordy.arrangedSubviews.forEach { $0.removeFromSuperview() }; if let g = words?.group { wordy.addArrangedSubview(g); g.widthAnchor.constraint(equalTo: wordy.widthAnchor).isActive = true } } }
  private(set) var position: Group!, layout: Group!, appearance: Group!
  private let pins = Shelf(), holds = Shelf(), lead = Shelf(), limits = Shelf(), rest = Shelf(), corners = Shelf(), clip = Toggle("Clip content", help: "Hide what lies outside the frame (⌥C)")
  private var hold: Button!, lock: Button!, apart: Button!, blend: Button!, spread: Button!, flowMenu: Button!, snug: Button!, bind: Button!
  private(set) var flow: FlowPanel?
  private var round: Captioned!, nodes: [Node] = []
  /// What they were when the head was made: a frame that became a component gets other buttons.
  private var kinds: [String] = []
  /// Open for the next selection too, as long as it applies.
  private var holding = false

  init(_ e: Editor) { self.e = e
    for v in [above, head, wordy] { v.orientation = .vertical; v.alignment = .leading; v.spacing = 0 }
    let f = e.fields; func button(_ icon: String, _ help: String, _ run: @escaping () -> Void) -> Button { Button("", icon: icon, .ghost, help: help, run: run) }
    // Head
    e.kind.font = UI.font(13, .semibold); e.kind.textColor = UI.ink; e.kind.lineBreakMode = .byTruncatingTail; e.kind.setContentCompressionResistancePriority(.init(1), for: .horizontal)
    acts.spacing = 4; let top = NSStackView(views: [e.kindMenu, NSView(), acts]); top.spacing = 4; top.heightAnchor.constraint(equalToConstant: 32).isActive = true
    head.edgeInsets = NSEdgeInsets(top: 9, left: Group.left, bottom: 8, right: Group.right); e.note.maximumNumberOfLines = 0; e.note.lineBreakMode = .byWordWrapping; e.note.preferredMaxLayoutWidth = 200
    let name = e.fields["Name"]!; name.isHidden = true
    for (v, less) in [(top, 0), (name, Group.icons)] as [(NSView, CGFloat)] { head.addArrangedSubview(v); v.widthAnchor.constraint(equalTo: head.widthAnchor, constant: -Group.left - Group.right - less).isActive = true }
    // Position
    func sides(_ l: [(String, String, Int, Int)]) -> IconBar { IconBar(l.map { i in button(i.0, i.1) { [weak e] in e?.alignPicked(i.2, i.3, own: NSApp.currentEvent?.modifierFlags.contains(.shift) == true) } }) }
    let bars = Group.pair(sides([("align.horizontal.left", "Align left (⌥A)", 0, -1), ("align.horizontal.center", "Align horizontal centers (⌥H)", 1, -1), ("align.horizontal.right", "Align right (⌥D)", 2, -1)]),
      sides([("align.vertical.top", "Align top (⌥W)", -1, 0), ("align.vertical.center", "Align vertical centers (⌥V)", -1, 1), ("align.vertical.bottom", "Align bottom (⌥S)", -1, 2)]))
    spread = button("distribute.horizontal.center", "Tidy up and distribute") { [weak self] in guard let self else { return }; let e = self.e
      MenuList.show([MenuEntry("Tidy up", icon: "square.grid.3x3", shortcut: "⌃⌥T") { e.tidyPicked() }, MenuEntry("Distribute vertical spacing", icon: "distribute.vertical.center", shortcut: "⌃⌥V", enabled: e.picked.count > 2) { e.distribute(across: false) }, MenuEntry("Distribute horizontal spacing", icon: "distribute.horizontal.center", shortcut: "⌃⌥H", enabled: e.picked.count > 2) { e.distribute(across: true) }], from: self.spread.bounds, in: self.spread) }
    let lines = Captioned("Alignment", row: Group.row(bars, slot(spread))); e.aligns = lines; e.spaces = spread
    hold = button("dot.squareshape.split.2x2", "Constraints") { [weak self] in guard let self else { return }; holding.toggle(); fillHolds() }
    let turn = IconBar([button("rotate.right", "Rotate 90° right") { [weak e] in e?.quarter() }, button("arrow.left.and.right.righttriangle.left.righttriangle.right", "Flip horizontal (⇧H)") { [weak e] in e?.flip(true) }, button("arrow.up.and.down.righttriangle.up.righttriangle.down", "Flip vertical (⇧V)") { [weak e] in e?.flip(false) }])
    let place = Captioned("Position", row: Group.row(Group.pair(f["X"]!, f["Y"]!), slot(hold)))
    position = Group("Position", [lines, e.hands.gapRow, place, holds, Captioned("Rotation", row: Group.row(Group.pair(f["Rotation"]!, turn), nil))], accessory: e.placed)
    // Layout
    snug = button("arrow.down.right.and.arrow.up.left", "Resize to fit (⌥⇧⌘R)") { [weak e] in e?.fitFrames() }
    flowMenu = button("plus.rectangle.on.rectangle", "Use auto layout (⇧A)") { [weak self] in guard let self else { return }; if nodes.allSatisfy(Self.flows), let f = flow { f.set(.direction(0)) } else { e.autoLayout() } }
    lock = button("tern.ratio", "Lock aspect ratio") { [weak self] in guard let self else { return }; let on = !self.nodes.allSatisfy { $0.proportions != nil }; self.e.change { _ in [.look(.locked(on))] } }
    clip.changed = { [weak self] on in guard let self else { return }; let l = self.nodes; self.e.act { g in (try g.scene.recorded { for n in l { try g.scene.setClip(n, on) } }, nil) } }
    layout = Group("Layout", [lead, Captioned("Dimensions", row: Group.row(Group.pair(f["Width"]!, f["Height"]!), slot(lock))), limits, rest, clip], accessory: { let s = NSStackView(views: [snug, flowMenu]); s.spacing = 4; return s }())
    // Appearance
    e.eye = button("eye", "Show or hide (⇧⌘H)") { [weak e] in e?.toggleShown() }
    blend = button("drop", "Blend mode") { [weak self] in self?.blends() }; bind = button("diamond", "Apply component property") {}; bind.isHidden = true
    apart = button("viewfinder", "Individual corners") { [weak e] in if let e, let a = e.asides["corners"] { SideWindow.toggle(a, e) } }
    let radius = NSView(), r = f["Radius"]!; r.translatesAutoresizingMaskIntoConstraints = false; radius.addSubview(r)
    NSLayoutConstraint.activate([r.topAnchor.constraint(equalTo: radius.topAnchor), r.bottomAnchor.constraint(equalTo: radius.bottomAnchor), r.leadingAnchor.constraint(equalTo: radius.leadingAnchor), r.trailingAnchor.constraint(equalTo: radius.trailingAnchor)])
    round = Captioned("Opacity", "Corner radius", row: Group.row(Group.pair(f["Opacity"]!, radius), slot(apart)))
    let two = NSStackView(views: [bind, e.modes.layerButton, e.eye, blend]); two.spacing = 4; appearance = Group("Appearance", [pins, round, corners], accessory: two)
  }
  /// A button that can be away without the fields beside it growing.
  private func slot(_ b: Button) -> IconSlot { let v = IconSlot(); b.translatesAutoresizingMaskIntoConstraints = false; v.addSubview(b); NSLayoutConstraint.activate([b.centerXAnchor.constraint(equalTo: v.centerXAnchor), b.centerYAnchor.constraint(equalTo: v.centerYAnchor), b.widthAnchor.constraint(equalToConstant: 24)]); return v }
  /// What `Editor.groups` starts with. The rest of the panel and the page come after these.
  var fixed: [NSView] { [head, wordy, above, position, layout, appearance] }

  // MARK: What is selected
  /// The part that is there at once. `words` names the kind of layer, `radius` says whether there are corners.
  func show(_ l: [Node], radius: Bool) {
    let same = l.count == nodes.count && zip(l, nodes).allSatisfy { $0 === $1 } && kinds == l.map { $0.p.type ?? "" }; nodes = l; kinds = l.map { $0.p.type ?? "" }; let boxes = l.allSatisfy { ["FRAME", "SYMBOL"].contains($0.p.type ?? "") && !$0.isGroup && !$0.insideInstance }
    let section = l.contains { $0.p.type == "SECTION" }; e.kindMenu.opens = !e.holders.isEmpty || !e.resizable.isEmpty
    let cuts = l.allSatisfy { ["FRAME", "SYMBOL", "INSTANCE"].contains($0.p.type ?? "") && !$0.isGroup && !$0.insideInstance }; clip.isHidden = !cuts; if cuts { let on = Set(l.map { $0.p.noClip != true }); clip.isOn = on.count == 1 ? on.first : nil }
    lock.isHidden = !l.allSatisfy { $0.isLoose && !["TEXT_PATH", "LINE", "SECTION", "SLICE"].contains($0.p.type ?? "") && !$0.sizesItself && !$0.isGroup }; let kept = !lock.isHidden && l.allSatisfy { $0.proportions != nil }; lock.chosen = kept; lock.toolTip = kept ? "Unlock aspect ratio" : "Lock aspect ratio"
    snug.isHidden = !boxes || !l.contains { $0.hasChildren }; let on = boxes && l.count <= FlowPanel.most && l.allSatisfy(Self.flows)
    // Any layers can have it: what is no frame, and several at once, come into a new one, as with ⇧A.
    flowMenu.isHidden = !on && !(l.count == 1 && boxes) && !l.allSatisfy { $0.isLoose && $0.p.type != "SECTION" && !$0.isSlice }; flowMenu.icon = on ? "minus" : "plus.rectangle.on.rectangle"; flowMenu.toolTip = on ? "Remove auto layout" : "Use auto layout (⇧A)"
    e.fields["Radius"]!.isHidden = !radius; round.words[1].isHidden = !radius; apart.isHidden = !radius || !l.allSatisfy(\.isSquare)
    let mix = Set(l.map { $0.p.blend ?? 0 }); blend.isHidden = section; blend.chosen = mix.contains { $0 > 1 }; blend.toolTip = "Blend mode" + (mix.count == 1 ? ": " + (mix.first! == 0 ? "Pass through" : Blend.name(mix.first!)) : "")
    appearance.isHidden = l.contains(where: \.isSlice); if !same { buttons(l); above.arrangedSubviews.forEach { $0.removeFromSuperview() }; bind.isHidden = true }
    fillHolds(); fillCorners() }

  /// The part that takes a little longer: how a frame arranges what is in it. `size` is the row that says how a text gets its size.
  func arrange(_ l: [Node], size: NSView?) {
    let l = e.multi.single ?? l
    let some = FlowPanel.shares(l); flow = l.count == 1 ? FlowPanel(e, l[0]) : some ? FlowPanel(e, l[0], with: l) : nil; layout.title = (l.count == 1 || some) && l.allSatisfy(Self.flows) ? "Auto layout" : "Layout"
    lead.fill(size.map { [Captioned("Resizing", row: $0)] } ?? flow?.lead ?? []); rest.fill(flow?.rest ?? []); limits.fill([])
    if e.celled(l) { let c = FlowPanel.cell(e, l); e.extra.addArrangedSubview(c); c.widthAnchor.constraint(equalTo: e.extra.widthAnchor).isActive = true }; markCells(l) }
  /// Which of the buttons that line layers up is how layers sit in their cells. None where they aren't in a grid.
  private func markCells(_ l: [Node]) {
    let on = e.celled(l), at = [Set(l.map(\.cellSides.across)), Set(l.map(\.cellSides.down))]; var b: [Button] = []
    func look(_ v: NSView) { if let x = v as? Button { if x !== spread { b.append(x) } } else { v.subviews.forEach(look) } }; look(e.aligns)
    for (i, x) in b.enumerated() { x.chosen = on && at[min(i / 3, 1)] == [i % 3] } }
  private static func flows(_ n: Node) -> Bool { n.p.stack ?? 0 > 0 }
  func limit(_ rows: [NSView]) { limits.fill(rows) }
  /// Nothing of the layers that were selected is kept.
  func clear() { nodes = []; flow = nil; words = nil; for s in [pins, holds, lead, limits, rest, corners] { s.fill([]) }; above.arrangedSubviews.forEach { $0.removeFromSuperview() } }
  /// Before the groups of a component or an instance are made anew, as after every change. Without this the old ones stayed beside them.
  /// What there is to reset is looked up anew each time: after a reset the button goes.
  func again() { above.arrangedSubviews.forEach { $0.removeFromSuperview() }; acts.arrangedSubviews.filter { $0.identifier == .init("reset") }.forEach { $0.removeFromSuperview() } }
  func add(_ g: NSView) { above.addArrangedSubview(g); g.widthAnchor.constraint(equalTo: above.widthAnchor).isActive = true }

  private func blends() {
    let e = self.e, l = nodes, now = Set(l.map { $0.p.blend ?? 0 }), group = l.contains { $0.hasChildren }
    MenuList.show(BlendMenu.entries(now, pass: group || now.contains(0), tries: { i in e.hands.attempt(l) { g in try g.scene.change(l.map { ($0, [.look(.blend(i))]) }) } }, pick: { i in e.change { _ in [.look(.blend(i))] } }), from: blend.bounds, in: blend) { [weak e] in e?.hands.stop() } }

  // MARK: Constraints
  private func fillHolds() {
    let can = !nodes.isEmpty && nodes.allSatisfy(\.holdable); hold.isHidden = !can; hold.chosen = can && holding; e.canvas.ties.show(can ? nodes : []); guard can, holding else { holds.fill([]); return }
    let l = nodes.contains(where: \.isBundle) ? e.engine?.sync { nodes.flatMap(\.held) } ?? [] : nodes; guard let first = l.first else { holds.fill([]); return }
    func same(_ d: Int) -> Int? { let v = first.hold(d); return l.allSatisfy { $0.hold(d) == v } ? v : nil }
    let v = [same(0), same(1)], box = HoldBox(v[0], v[1]), set = { [weak self] (a: Int?, b: Int?) in self?.e.act { g in (try g.scene.change(l.map { ($0, [.flow(.hold(across: a, down: b))]) }), nil) }; return () }; box.pick = set
    let menus = (0...1).map { d in let m = Dropdown(help: d == 0 ? "Horizontal constraint" : "Vertical constraint"); m.icon = d == 0 ? "arrow.left.and.right" : "arrow.up.and.down"
      m.items = HoldBox.names[d]; if let x = v[d] { m.index = HoldBox.order.firstIndex(of: x) ?? 0 } else { m.isMixed = true }; m.pick = { i in d == 0 ? set(HoldBox.order[i], nil) : set(nil, HoldBox.order[i]) }; return m }
    let two = NSStackView(views: menus); two.orientation = .vertical; two.spacing = 8; for m in menus { m.widthAnchor.constraint(equalTo: two.widthAnchor).isActive = true }
    let row = Group.pair(two, box); row.alignment = .top; box.heightAnchor.constraint(equalToConstant: 56).isActive = true; holds.fill([Captioned("Constraints", row: row)]) }

  private func fillCorners() {
    corners.fill([]); guard !apart.isHidden else { e.asides["corners"] = nil; return }; let l = nodes
    e.offer(Aside("corners", "Corner radius", from: apart) { [weak e] in e?.cornerRows(l) ?? [] }); apart.chosen = SideWindow.current?.aside.key == "corners" }

  // MARK: Head
  private func buttons(_ l: [Node]) {
    acts.arrangedSubviews.forEach { $0.removeFromSuperview() }; guard let n = l.last else { return }; let e = e, loose = l.allSatisfy { $0.isLoose && $0.p.type != "SECTION" }
    func put(_ icon: String, _ help: String, _ run: @escaping () -> Void) { acts.addArrangedSubview(Button("", icon: icon, .ghost, help: help, run: run)) }
    func menu(_ icon: String, _ help: String, _ m: @escaping () -> [MenuEntry]) { weak var b: Button?; let v = Button("", icon: icon, .ghost, help: help) { if let b { MenuList.show(m(), from: b.bounds, in: b) } }; b = v; acts.addArrangedSubview(v) }
    let set = l.count == 1 && n.p.type == "FRAME" && e.engine.map { g in g.sync { g.scene.isVariantSet(n) } } == true
    if l.count == 1, n.p.type == "INSTANCE" { put("scope", "Go to main component") { e.goToMain() } }
    else if loose, l.count == 1, n.p.type == "SYMBOL" || set { put("plus.square.on.square", "Add variant") { e.addVariant() } }
    else if loose, l.count == 1 { put("tern.layer.component", "Create component (⌥⌘K)") { e.makeComponent() } }
    else if loose, e.canvas.lead.isEmpty, !l.allSatisfy({ $0.p.type == "SYMBOL" }) { menu("tern.layer.component", "Create component") { [MenuEntry("Create component", shortcut: "⌥⌘K") { e.makeComponent() }, MenuEntry("Create multiple components") { e.makeComponents() }, MenuEntry("Create component set") { e.combineVariants() }] } }
    // A set has so many buttons that this one stays among the other actions, or its name would be cut off.
    if l.count == 1, !set { put("link", "Copy link to selection (⌘L)") { e.copyLink() } }
    if l.allSatisfy({ $0.isLoose && e.hasPoints($0) }) { put("pencil.and.outline", "Edit object (Return)") { e.editPicked() } }
    if loose, l.count > 1 { menu("square.on.square.intersection.dashed", "Boolean groups") { e.booleans } }
    if loose, l.count > 1 || n.p.mask == true { put("circle.lefthalf.filled", n.p.mask == true && l.count == 1 ? "Remove mask (⌃⌘M)" : "Use as mask (⌃⌘M)") { e.useAsMask() } }
    e.seekTwins(l)
    menu("ellipsis", "More actions") { [weak n] in n.map { e.menu($0).entries() } ?? [] } }
  /// A button of the head that only comes once more is known about the layer, before the one for everything else.
  func addAct(_ b: Button) { if let i = b.identifier { acts.arrangedSubviews.filter { $0.identifier == i }.forEach { $0.removeFromSuperview() } }; 
    // Which of the two is known first differs, their places don't.
    let end = max(acts.arrangedSubviews.count - 1, 0), twin = b.identifier?.rawValue == "multiedit" ? acts.arrangedSubviews.firstIndex { $0.identifier?.rawValue == "matching" } : nil; acts.insertArrangedSubview(b, at: twin ?? end) }
  /// What can be reset in a copy.
  func resets(_ m: @escaping () -> [MenuEntry]) { weak var b: Button?; let v = Button("", icon: "arrow.uturn.backward", .ghost, help: "Reset changes") { if let b { MenuList.show(m(), from: b.bounds, in: b) } }; b = v; v.identifier = .init("reset"); addAct(v) }
  /// Lets a component property decide whether a layer shows, what it says or which component it is. Where one does, its name stands in the section of that setting, and otherwise there is a button to apply one.
  func property(_ field: LinkField, _ now: String?, detach: @escaping () -> Void = {}, _ m: @escaping (NSView) -> [MenuEntry]) {
    if field == .text, let words { words.property = .init(name: now, entries: m, drop: detach); return }
    let word = [LinkField.visible: "visibility", .text: "text", .component: "instance swap", .slot: "slot"][field] ?? "value", at = Spot(); if field == .visible { pins.fill([]) }
    acts.arrangedSubviews.filter { $0.identifier == .init("property " + word) }.forEach { $0.removeFromSuperview() }
    if let now, field != .slot {
      let r = PropertyPill.row(now, word, menu: { at.view.map(m) ?? [] }, detach: detach); at.view = r.arrangedSubviews.first
      switch field { case .visible: pins.fill([r]); bind.isHidden = true; case .component: if let g = above.arrangedSubviews.lazy.compactMap({ $0 as? Group }).first { g.lead(r) } else { add(Group("Instance", [r])) }; default: add(Group("Text", [r])) }; return }
    let v = Button("", icon: "diamond", .ghost, help: now.map { "Component property for \(word): \($0)" } ?? "Apply \(word) property") { if let b = at.view { MenuList.show(m(b), from: b.bounds, in: b) } }; at.view = v; v.chosen = now != nil; v.identifier = .init("property " + word)
    guard field == .visible, let s = bind.superview as? NSStackView else { addAct(v); return }; s.insertArrangedSubview(v, at: 0); bind.removeFromSuperview(); bind = v }
}

extension Editor {
  /// The ways to line layers up are always there, and only answer where a layer can move.
  func lineUp(_ on: Bool, spaces some: Bool = false) { func set(_ v: NSView) { if let b = v as? Button { b.isEnabled = b === spaces ? some : on } else { v.subviews.forEach(set) } }; set(aligns) }
  /// Figma's words for the kinds of layers.
  func kindName(_ n: Node) -> String {
    if n.isGroup { return "Group" }; if n.p.type == "BOOLEAN_OPERATION" { return engine.map { g in g.sync { g.scene.operation(n) }.title } ?? "Union" }
    return ["FRAME": "Frame", "TEXT": "Text", "TEXT_PATH": "Text", "INSTANCE": "Instance", "SYMBOL": "Component", "SECTION": "Section", "SLICE": "Slice", "ROUNDED_RECTANGLE": "Rectangle", "RECTANGLE": "Rectangle", "ELLIPSE": "Ellipse", "VECTOR": "Vector", "LINE": "Line", "STAR": "Star", "REGULAR_POLYGON": "Polygon", "TRANSFORM": "Repeat group"][n.p.type ?? ""] ?? "Layer" }
  func quarter() { change { [self] n in let t = n.p.transform ?? .identity; return [.transform(turned(t, n.p.size ?? .zero, -90))] } }
  func cornersDiffer(_ l: [Node]) -> Bool { l.contains { Set($0.p.radii ?? []).count > 1 } }
  /// Takes everything that belongs to the last selection out of the panel.
  /// Everything that is built anew each time the selection or what it shows changes.
  func clearPanel() { inspector.words = nil; inspector.above.arrangedSubviews.forEach { $0.removeFromSuperview() }; asides = asides.filter { $0.key.hasPrefix("export") || $0.key == "corners" }; extra.arrangedSubviews.forEach { $0.removeFromSuperview() } }
  private static let places = ["Scale", "Point", "Star", "Polygon", "Arc", "Mask", "Repeat", "Cell", "Variable modes", "Typography", "Image", "Fill", "Stroke", "Effects", "Selection colors", "Layout guide", "Annotations", "Variables"]
  /// Brings the sections into the order they always have, however they came in.
  func sortPanel() {
    func rank(_ v: NSView) -> Int { let g = v as? Group ?? v.subviews.lazy.compactMap { $0 as? Group }.first; return g.flatMap { g in Self.places.firstIndex(of: g.title) } ?? 1 }
    let l = extra.arrangedSubviews, to = l.enumerated().sorted { (rank($0.element), $0.offset) < (rank($1.element), $1.offset) }.map(\.element); guard !zip(l, to).allSatisfy({ $0 === $1 }) else { return }
    for (i, v) in to.enumerated() where extra.arrangedSubviews[i] !== v { extra.removeArrangedSubview(v); extra.insertArrangedSubview(v, at: i) } }
}

/// Dotted lines from a layer to the sides of the frame it is held to.
final class HoldTies {
  private let line = CAShapeLayer(); private unowned let canvas: Canvas; private var nodes: [Node] = [], ways: [Int?] = [nil, nil]
  init(_ c: Canvas) { canvas = c; line.fillColor = nil; line.lineWidth = 1; line.lineDashPattern = [2, 2]; line.strokeColor = UI.c(13, 153, 255).cgColor }
  func show(_ l: [Node]) {
    nodes = l.count == 1 ? l : []; if let n = nodes.first { let all = n.isBundle ? canvas.engine?.sync { n.held } ?? [] : [n]; ways = [0, 1].map { d in let v = all.first?.hold(d); return all.allSatisfy { $0.hold(d) == v } ? v : nil } }; place() }
  /// Follows the view and the layer.
  func place() {
    CATransaction.begin(); CATransaction.setDisableActions(true); defer { CATransaction.commit() }
    guard let n = nodes.first, canvas.selected === n, !canvas.arranger.moving, canvas.ghost == nil, let up = n.holder?.frame, up.p.size != nil else { line.path = nil; return }
    if line.superlayer == nil { canvas.layer?.addSublayer(line) }
    let a = canvas.screen(n.pageFrame), b = canvas.screen(up.pageFrame), p = CGMutablePath(), x = ways[0], y = ways[1]; func go(_ x0: CGFloat, _ y0: CGFloat, _ x1: CGFloat, _ y1: CGFloat) { p.move(to: CGPoint(x: x0, y: y0)); p.addLine(to: CGPoint(x: x1, y: y1)) }
    if x == 0 || x == 3 { go(b.minX, a.midY, a.minX, a.midY) }; if x == 2 || x == 3 { go(a.maxX, a.midY, b.maxX, a.midY) }
    if y == 0 || y == 3 { go(a.midX, b.minY, a.midX, a.minY) }; if y == 2 || y == 3 { go(a.midX, a.maxY, a.midX, b.maxY) }
    if x == 1 { go(b.midX, b.minY, b.midX, b.maxY) }; if y == 1 { go(b.minX, b.midY, b.maxX, b.midY) }
    line.path = p }
}
