import AppKit
import FigCodec

/// Everything about shapes outside the canvas: menus, shortcuts and the panel.
extension Editor {
  // MARK: Actions
  private func joined(_ how: Combine) { act { g in let r = try g.scene.combine(picked, how); return (r.0, [r.1]) } }
  @objc func combineUnion() { joined(.union) }
  @objc func combineSubtract() { joined(.subtract) }
  @objc func combineIntersect() { joined(.intersect) }
  @objc func combineExclude() { joined(.exclude) }
  @objc func flattenShapes() { act { g in let r = try g.scene.flatten(picked); return (r.0, [r.1]) } }
  @objc func outlineBorders() { act { g in let r = try g.scene.outlineStroke(picked); return (r.0, r.1) } }
  @objc func useAsMask() { act { g in let r = try g.scene.useAsMask(picked); return (r.0, [r.1]) } }
  @objc func editPicked() { if picked.count == 1, let n = canvas.selected, hasPoints(n) { editPoints(n) } else { say(Refusal("Select one shape to change its points")) } }
  private static let ways: [(Combine, Selector, String)] = [(.union, #selector(combineUnion), "U"), (.subtract, #selector(combineSubtract), "S"), (.intersect, #selector(combineIntersect), "I"), (.exclude, #selector(combineExclude), "E")]
  func shapeMenus(_ bar: NSMenu) {
    let m = NSMenu(title: "Shape"), h = NSMenuItem(); h.submenu = m; bar.insertItem(h, at: max(0, min(bar.numberOfItems, (bar.items.firstIndex { $0.submenu?.title == "Arrange" } ?? 3) + 1)))
    func item(_ t: String, _ a: Selector, _ k: String = "", _ f: NSEvent.ModifierFlags = .command) { let i = m.addItem(withTitle: t, action: a, keyEquivalent: k); i.keyEquivalentModifierMask = f; i.target = self }
    for w in Self.ways { item(w.0.title, w.1) }; m.addItem(.separator()); item("Flatten", #selector(flattenShapes), "e"); item("Outline Stroke", #selector(outlineBorders), "o", [.command, .shift]); item("Use as Mask", #selector(useAsMask), "m", [.command, .control]); m.addItem(.separator()); item("Edit Points", #selector(editPicked)) }
  /// For a right-click.
  func shapeMenu(_ n: Node, _ item: (String, Selector, String, NSEvent.ModifierFlags, Bool) -> Void) {
    let own = picked.allSatisfy { !$0.insideInstance }; if picked.count > 1 { for w in Self.ways { item(w.0.title, w.1, "", .command, own) } }
    if picked.count == 1, hasPoints(n) { item("Edit Points", #selector(editPicked), "", .command, own) }
    item("Flatten", #selector(flattenShapes), "e", .command, own); if picked.contains(where: { $0.p.strokes?.isEmpty == false }) { item("Outline Stroke", #selector(outlineBorders), "o", [.command, .shift], own) }
    item(picked.count == 1 && n.p.mask == true ? "Stop Using as Mask" : "Use as Mask", #selector(useAsMask), "m", [.command, .control], own) }
  /// ⌥⇧ and a letter. Not in the menu bar, since these write characters while typing.
  func shapeKey(_ e: NSEvent) -> Bool {
    guard e.modifierFlags.intersection([.command, .option, .shift, .control]) == [.option, .shift] else { return false }
    switch e.keyCode { case 32: joined(.union); case 1: joined(.subtract); case 34: joined(.intersect); case 14: joined(.exclude); case 3: flattenShapes(); default: return false }; return true }

  func moreTools() -> NSView {
    var b: Button!; b = Button("", icon: "chevron.down", .ghost, size: .compact, help: "More shapes") { [weak self] in guard let self else { return }; let s = self.canvas.shape
      MenuList.show([MenuEntry("Polygon", icon: "triangle", checked: s == "REGULAR_POLYGON") { [weak self] in self?.tool(shape: "REGULAR_POLYGON") }, MenuEntry("Star", icon: "star", checked: s == "STAR") { [weak self] in self?.tool(shape: "STAR") }, MenuEntry("Pencil", icon: "pencil", shortcut: "⇧P", checked: s == "PENCIL") { [weak self] in self?.tool(shape: "PENCIL") }], from: b.bounds, in: b) }
    b.widthAnchor.constraint(equalToConstant: 18).isActive = true; return b }
  func drawPoints(_ star: Bool, _ f: CGRect, _ parent: Node) {
    let r = f.applying(parent.toPage.inverted()); act { g in var n: Node!; let s = try g.scene.recorded { n = try g.scene.create(star, in: parent, frame: r) }; return (s, [n]) }; tool() }

  // MARK: Panel
  private func add(_ g: NSView) { extra.addArrangedSubview(g); g.widthAnchor.constraint(equalTo: extra.widthAnchor).isActive = true }
  private func number(_ caption: String, _ help: String, _ v: CGFloat, _ range: ClosedRange<Double>, _ suffix: String = "", _ n: Node, _ e: @escaping (CGFloat) -> Edit) -> Field {
    let f = Field(caption, suffix: suffix, range: range, help: help); f.value = Field.text(Double(v)); f.commit = { [weak self] in if let x = Double($0) { self?.apply(n, e(CGFloat(x))) } }
    f.scrubbing = { [weak self] in self?.tryOut(n, [e(CGFloat($0))]) }; f.scrubbed = { [weak self] in self?.apply(n, e(CGFloat($0))) }; return f }
  private func choice(_ help: String, _ items: [(String, Int)], _ now: Int, _ pick: @escaping (Int) -> Void) -> Dropdown { let d = Dropdown(help: help); d.items = items.map(\.0); d.index = items.firstIndex { $0.1 == now } ?? 0; d.pick = { pick(items[$0].1) }; return d }
  func showShape(_ n: Node) {
    guard !n.insideInstance, let g = engine else { return }
    if let p = points, p.node === n { let s = NSStackView(); s.orientation = .vertical; s.alignment = .leading; s.spacing = 0; add(s); p.host = s; showPointPanel() }
    if n.isCombined { let how = g.sync { g.scene.operation(n) }; let s = choice("How the layers inside make one shape", Self.ways.map { ($0.0.title, $0.0.rawValue) }, how.rawValue) { [weak self] v in self?.apply(n, .shape(.combine(Combine(rawValue: v)!))) }
      add(Group("Combined shape", [s, Button("Flatten", .secondary, help: "Make one vector of it (⌘E)") { [weak self] in self?.flattenShapes() }])) }
    if let q = g.sync({ g.scene.points(n) }) { let c = number("N", "Number of points", CGFloat(q.count), 3...60, "", n) { .shape(.count(Int($0.rounded()))) }
      add(Group(n.p.type == "STAR" ? "Star" : "Polygon", [n.p.type == "STAR" ? Group.pair(c, number("In", "How far out the inner points lie", q.inner * 100, 0.1...100, "%", n) { .shape(.inner($0 / 100)) }) : Group.pair(c, NSView())])) }
    if n.p.type == "ELLIPSE" { let a = Arc(n)
      add(Group("Arc", [Group.pair(number("S", "Where the arc starts", a.start * 180 / .pi, -360...360, "°", n) { .shape(.arc(Arc(start: $0 * .pi / 180, sweep: a.sweep, inner: a.inner).values)) }, number("A", "How much of the ellipse there is", a.sweep / (2 * .pi) * 100, -100...100, "%", n) { .shape(.arc(Arc(start: a.start, sweep: $0 / 100 * 2 * .pi, inner: a.inner).values)) }),
        Group.pair(number("In", "Size of the hole", a.inner * 100, 0...100, "%", n) { .shape(.arc(Arc(start: a.start, sweep: a.sweep, inner: $0 / 100).values)) }, NSView())])) }
    if n.p.mask == true { let d = choice("What the mask goes by", [("Transparency", 0), ("Outline", 1), ("Brightness", 2)], Int(n.p.maskType ?? 0)) { [weak self] v in self?.apply(n, .shape(.maskKind(v))) }
      add(Group("Mask", [d, Button("Stop Using as Mask", .secondary, help: "Show the layers above it in full (⌃⌘M)") { [weak self] in self?.useAsMask() }])) }
  }
  /// How the border of a shape runs, for the stroke group.
  func borderRows(_ n: Node) -> [NSView] {
    guard !n.insideInstance, n.isShape || Painter.boxes.contains(n.p.type ?? ""), let g = engine else { return [] }; let look = g.sync { g.scene.look(n) }
    var rows: [NSView] = [Group.pair(choice("Where the stroke lies", [("Inside", 1), ("Centre", 0), ("Outside", 2)], look.align) { [weak self] v in self?.apply(n, .shape(.align(v))) }, choice("Corners of the stroke", [("Sharp", 0), ("Cut", 1), ("Round", 2)], look.join) { [weak self] v in self?.apply(n, .shape(.join(v))) })]
    if n.p.type == "VECTOR" { let all = LineCap.allCases.map { ($0.title, $0.rawValue) }, d = choice("Ends of the line", all, look.cap) { [weak self] v in self?.apply(n, .shape(.cap(v))) }, dash = Field("Dash", numeric: false, help: "Dash and gap, such as 4, 2"); dash.value = look.dash.map { Field.text(Double($0)) }.joined(separator: ", ")
      dash.commit = { [weak self] t in self?.apply(n, .shape(.dash(t.split { !"0123456789.".contains($0) }.compactMap { Double($0) }.map { CGFloat($0) }.filter { $0 >= 0 }.prefix(8).map { $0 }))) }; rows.append(Group.pair(d, dash)) }
    return rows }
  /// For several layers at once.
  func showCombine() {
    guard picked.count > 1, picked.allSatisfy({ !$0.insideInstance }) else { return }
    let l = Self.ways.map { w in Button(w.0.title, .secondary, help: "\(w.0.title) (⌥⇧\(w.2))") { [weak self] in self?.joined(w.0) } }; add(Group("Combine", [Group.pair(l[0], l[1]), Group.pair(l[2], l[3]), Group.pair(Button("Flatten", .secondary, help: "Make one vector (⌘E)") { [weak self] in self?.flattenShapes() }, Button("Mask", .secondary, help: "Use the lowest as mask (⌃⌘M)") { [weak self] in self?.useAsMask() })])) }
  func showPointPanel() {
    guard let p = points, let h = p.host, p.node != nil else { return }; h.arrangedSubviews.forEach { $0.removeFromSuperview() }; let c = p.chosen, at = p.spotText
    func f(_ cap: String, _ help: String, _ v: Double?, _ set: @escaping (CGFloat) -> Void) -> Field { let f = Field(cap, help: help); if let v { f.value = Field.text(v) } else { f.isMixed = !c.isEmpty }; f.isEnabled = !c.isEmpty; f.commit = { if let x = Double($0) { set(CGFloat(x)) } }; f.scrubbed = { set(CGFloat($0)) }; return f }
    let kind = Segmented([.init("Corner", help: "Straight lines on both sides"), .init("Free", help: "Each handle on its own"), .init("Angle", help: "Handles in one line"), .init("Equal", help: "Handles in one line, same length")], index: c.isEmpty ? nil : p.kindOfChosen, help: "How the line goes through the point"); kind.isEnabled = !c.isEmpty
    kind.pick = { [weak p] i in if i == 0 { p?.straight() } else { p?.curved(i - 1) } }
    let r = Set(c.map { p.shape.radius(of: $0) }), round = f("R", "Rounding of the corner", r.count == 1 ? Double(r.first!) : nil) { [weak p] in p?.radius($0) }
    let g = Group(c.count > 1 ? "\(c.count) points" : "Point", [Group.pair(f("X", "Across", at.x) { [weak p] in p?.place(x: $0) }, f("Y", "Down", at.y) { [weak p] in p?.place(y: $0) }), kind, Group.pair(round, Button("Join", .secondary, help: "Join two ends (⌘J)") { [weak p] in p?.join() }), Group.pair(Button("Open", .secondary, help: "Open the line at this point") { [weak p] in p?.open() }, Button("Done", .secondary, help: "Leave the points (Esc)") { [weak self] in self?.leavePoints() })])
    h.addArrangedSubview(g); g.widthAnchor.constraint(equalTo: h.widthAnchor).isActive = true }

  // MARK: Arc handles
  func arcKnobs(_ k: Knobs, _ n: Node) {
    guard let g = engine, g.scene.obstacle(n) == nil, let z = n.p.size, min(n.pageFrame.width, n.pageFrame.height) * canvas.zoom > 60 || Arc(n).isPart else { return }
    func place(_ t: CGFloat, _ r: CGFloat) -> CGPoint { CGPoint(x: z.width / 2 * (1 + r * cos(t)), y: z.height / 2 * (1 + r * sin(t))).applying(n.toPage) }
    func turn(_ p: CGPoint) -> (CGFloat, CGFloat) { let q = p.applying(n.toPage.inverted()), x = q.x / max(z.width / 2, 0.001) - 1, y = q.y / max(z.height / 2, 0.001) - 1; return (atan2(y, x), hypot(x, y)) }
    let first = Arc(n), full = CGFloat.pi * 2; var last = first
    // Handles sit a little inside the edge, away from those that change the size.
    k.dots = { let a = Arc(n), r = (1 + a.inner) / 2, m = a.inner > 0 ? r : 0.8; return [.init(at: place(a.start + a.sweep, m), shape: .side, help: "Sweep")] + (a.isPart ? [.init(at: place(a.start, m), shape: .side, help: "Start")] : []) + (a.isPart || a.inner > 0 ? [.init(at: place(a.start + a.sweep / 2, a.inner), shape: .end, help: "Hole")] : []) }
    k.cancel = { [unowned self] in endTrial(); showKnobs() }
    k.drag = { [unowned self] d, at, keys, done in if keys.contains(.function) { last = first; return }; let (t, r) = turn(at), step = CGFloat.pi / 12, u = keys.contains(.shift) ? (t / step).rounded() * step : t; var a = first; let names = first.isPart ? ["Sweep", "Start", "Hole"] : ["Sweep", "Hole"]
      switch names[min(d, names.count - 1)] {
      case "Sweep": var s = u - first.start; let was = last.sweep; while s - was > .pi { s -= full }; while s - was < -.pi { s += full }; a.sweep = min(max(s, -full), full); if abs(abs(a.sweep) - full) < 0.05 { a.sweep = full }
      case "Start": var s = u; while s - last.start > .pi { s -= full }; while s - last.start < -.pi { s += full }; a.start = s; a.sweep = min(max(first.start + first.sweep - s, -full), full)
      default: a.inner = min(max(r, 0), 0.999); if a.inner < 0.03 { a.inner = 0 } }
      last = a; let e = Edit.shape(.arc(a.values)); if done { apply(n, e) } else { tryOut(n, [e]) } } }
}
/// Which part of an ellipse is there: where it starts, how far it goes round, and how large the hole is. Angles run clockwise from the right.
struct Arc { var start: CGFloat = 0, sweep: CGFloat = 2 * .pi, inner: CGFloat = 0
  init(start: CGFloat, sweep: CGFloat, inner: CGFloat) { self.start = start; self.sweep = sweep; self.inner = inner }
  init(_ n: Node) { if let a = n.p.arc, a.count == 3 { start = a[0]; sweep = a[1] - a[0]; inner = a[2] } }
  var isPart: Bool { abs(abs(sweep) - 2 * .pi) > 1e-3 }
  var values: [CGFloat] { [start, start + sweep, inner] } }
