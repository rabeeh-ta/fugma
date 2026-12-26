import AppKit
import FigCodec

/// Everything about shapes outside the canvas: menus, shortcuts and the panel.
extension Editor {
  // MARK: Actions
  private func joined(_ how: Combine) { actHomes(2) { [self] g in let r = try g.scene.combine(picked, how); return (r.0, [r.1]) } }
  @objc func combineUnion() { joined(.union) }
  @objc func combineSubtract() { joined(.subtract) }
  @objc func combineIntersect() { joined(.intersect) }
  @objc func combineExclude() { joined(.exclude) }
  @objc func flattenShapes() { actEach { [self] g in let r = try g.scene.flatten(picked); return (r.0, [r.1]) } }
  @objc func outlineBorders() { actEach { [self] g in let r = try g.scene.outlineStroke(picked); return (r.0, r.1) } }
  @objc func useAsMask() { actHomes { [self] g in let r = try g.scene.useAsMask(picked); return (r.0, [r.1]) } }
  @objc func editPicked() { if pickedHavePoints { editPoints(pointed) } else { say(Refusal("Select one or more shapes to change their points")) } }
  private static let ways: [(Combine, Selector, String)] = [(.union, #selector(combineUnion), "U"), (.subtract, #selector(combineSubtract), "S"), (.intersect, #selector(combineIntersect), "I"), (.exclude, #selector(combineExclude), "E")]
  func shapeMenus(_ bar: NSMenu) {
    let m = NSMenu(title: "Shape"), h = NSMenuItem(); h.submenu = m; bar.insertItem(h, at: max(0, min(bar.numberOfItems, (bar.items.firstIndex { $0.submenu?.title == "Arrange" } ?? 3) + 1)))
    func item(_ t: String, _ a: Selector, _ k: String = "", _ f: NSEvent.ModifierFlags = .command) { let i = m.addItem(withTitle: t, action: a, keyEquivalent: k); i.keyEquivalentModifierMask = f; i.target = self }
    for w in Self.ways { item(w.0.title, w.1) }; m.addItem(.separator()); item("Flatten", #selector(flattenShapes), "e"); item("Outline stroke", #selector(outlineBorders), "o", [.command, .option]); item("Use as mask", #selector(useAsMask), "m", [.command, .control]); m.addItem(.separator()); item("Edit object", #selector(editPicked)); vectorMenus(item); repeatMenu(m) }
  /// For a right-click.
  func shapeMenu(_ n: Node, _ item: (String, Selector, String, NSEvent.ModifierFlags, Bool) -> Void) {
    let own = picked.allSatisfy { $0.isLoose }; if picked.count > 1 { for w in Self.ways { item(w.0.title, w.1, "", .command, own) } }
    if pickedHavePoints { item("Edit object", #selector(editPicked), "", .command, own) }
    item("Flatten", #selector(flattenShapes), "e", .command, own); if picked.contains(where: { $0.p.strokes?.isEmpty == false || $0.isWords }) { item("Outline stroke", #selector(outlineBorders), "o", [.command, .option], own) }
    vectorMenu(n, own, item)
    item(picked.count == 1 && n.p.mask == true ? "Remove mask" : "Use as mask", #selector(useAsMask), "m", [.command, .control], own) }
  /// ⌥⇧ and a letter. Not in the menu bar, since these write characters while typing.
  func shapeKey(_ e: NSEvent) -> Bool {
    guard e.modifierFlags.intersection([.command, .option, .shift, .control]) == [.option, .shift] else { return false }
    switch e.keyCode { case 32: joined(.union); case 1: joined(.subtract); case 34: joined(.intersect); case 14: joined(.exclude); case 3: flattenShapes(); default: return false }; return true }

  func drawPoints(_ star: Bool, _ f: CGRect, _ parent: Node) {
    let r = f.applying(parent.toPage.inverted()); land(in: parent) { g in var n: Node!; let s = try g.scene.recorded { let name = g.scene.numbered(star ? "Star" : "Polygon", near: parent); n = try g.scene.create(star, in: parent, frame: r); try g.scene.edit(n, .rename(name)); try rise(n, g) }; return (s, [n]) }; tool() }

  // MARK: Panel
  private func add(_ g: NSView) { extra.addArrangedSubview(g); g.widthAnchor.constraint(equalTo: extra.widthAnchor).isActive = true }
  private func number(_ caption: String, _ help: String, _ v: CGFloat, _ range: ClosedRange<Double>, _ suffix: String = "", _ n: Node, _ e: @escaping (CGFloat) -> Edit) -> Field {
    let f = Field(caption, suffix: suffix, range: range, help: help); f.value = Field.text(Double(v)); f.commit = { [weak self] in if let x = Double($0) { self?.apply(n, e(CGFloat(x))) } }
    f.scrubbing = { [weak self] in self?.tryOut(n, [e(CGFloat($0))]) }; f.scrubbed = { [weak self] in self?.apply(n, e(CGFloat($0))) }; return f }
  private func choice(_ help: String, _ items: [(String, Int)], _ now: Int, _ pick: @escaping (Int) -> Void) -> Dropdown { let d = Dropdown(help: help); d.items = items.map(\.0); d.index = items.firstIndex { $0.1 == now } ?? 0; d.pick = { pick(items[$0].1) }; return d }
  func showVector(_ n: Node) {
    guard n.isLoose, let g = engine else { return }
    pointRows(n)
    if n.isCombined { let how = g.sync { g.scene.operation(n) }; let s = choice("How the layers inside make one shape", Self.ways.map { ($0.0.title, $0.0.rawValue) }, how.rawValue) { [weak self] v in self?.apply(n, .shape(.combine(Combine(rawValue: v)!))) }
      add(Group("Boolean group", [s, Button("Flatten", .secondary, help: "Make one vector of it (⌘E)") { [weak self] in self?.flattenShapes() }])) }
    if let q = g.sync({ g.scene.points(n) }) { let c = number("N", "Number of points", CGFloat(q.count), 3...60, "", n) { .shape(.count(Int($0.rounded()))) }
      add(Group(n.p.type == "STAR" ? "Star" : "Polygon", [n.p.type == "STAR" ? Group.pair(c, number("In", "How far out the inner points lie", q.inner * 100, 0.1...100, "%", n) { .shape(.inner($0 / 100)) }) : Group.pair(c, NSView())])) }
    if n.p.type == "ELLIPSE" { let a = Arc(n)
      add(Group("Arc", [Group.pair(number("S", "Where the arc starts", a.start * 180 / .pi, -360...360, "°", n) { .shape(.arc(Arc(start: $0 * .pi / 180, sweep: a.sweep, inner: a.inner).values)) }, number("A", "How much of the ellipse there is", a.sweep / (2 * .pi) * 100, -100...100, "%", n) { .shape(.arc(Arc(start: a.start, sweep: $0 / 100 * 2 * .pi, inner: a.inner).values)) }),
        Group.pair(number("In", "Size of the hole", a.inner * 100, 0...100, "%", n) { .shape(.arc(Arc(start: a.start, sweep: a.sweep, inner: $0 / 100).values)) }, NSView())])) }
    if n.p.mask == true { let d = choice("Mask type", [("Alpha", 0), ("Vector", 1), ("Luminance", 2)], Int(n.p.maskType ?? 0)) { [weak self] v in self?.apply(n, .shape(.maskKind(v))) }; tries(d, [n]) { [.shape(.maskKind([0, 1, 2][$0]))] }
      add(Group("Mask", [d, Button("Remove mask", .secondary, help: "Show the layers above it in full (⌃⌘M)") { [weak self] in self?.useAsMask() }])) }
  }
  /// The place, mirroring and rounding of the chosen points, while the points of a layer are open.
  func pointRows(_ n: Node) { guard let p = points, p.nodes.contains(where: { $0 === n }) else { return }; let s = NSStackView(); s.orientation = .vertical; s.alignment = .leading; s.spacing = 0; add(s); p.host = s; showPointPanel() }
  /// How the border of a shape runs, for the stroke group.
  func joinRows(_ n: Node) -> [NSView] {
    guard n.isShape || n.isWords || Painter.boxes.contains(n.p.type ?? ""), let g = engine else { return [] }; let look = g.sync { g.scene.look(n) }
    let join = Segmented([.init(icon: "tern.join.miter", help: "Miter"), .init(icon: "tern.join.bevel", help: "Bevel"), .init(icon: "tern.join.round", help: "Round")], index: (0...2).contains(look.join) ? look.join : nil, help: "Join"); join.pick = { [weak self] v in self?.apply(n, .shape(.join(v))) }; tries(join, [n]) { [.shape(.join($0))] }
    var l: [NSView] = [Setting("Join", join, wide: 88)]; guard look.join == 0 else { return l }
    let angle = Miter.angle(look.miter), f = Field("", suffix: "°", range: 1...180, help: "Corners sharper than this are cut off"); f.value = Field.text(Double(angle))
    func set(_ v: CGFloat) { if Field.text(Double(v)) != Field.text(Double(angle)) { apply(n, .shape(.miter(v))) } }; f.commit = { if let v = Double($0) { set(CGFloat(v)) } }; f.scrubbed = { set(CGFloat($0)) }
    f.scrubbing = { [weak self] v in self?.tryOut(n, [.shape(.miter(CGFloat(v)))]) }; l.append(Setting("Miter angle", f, wide: 88)); return l }
  /// How the ends of an open line look, under its position and weight.
  func endRows(_ n: Node) -> [NSView] {
    n.p.type == "LINE" ? lineRows(n) : vectorEnds(n) }
  /// Making one shape of several, for the button in the head of the panel.
  var booleans: [MenuEntry] { Self.ways.map { w in MenuEntry(w.0.title, shortcut: "⌥⇧" + w.2) { [weak self] in self?.joined(w.0) } } + [.separator, MenuEntry("Flatten", shortcut: "⌘E") { [weak self] in self?.flattenShapes() }] }
  func showPointPanel() {
    guard let p = points, let h = p.host, p.node != nil else { return }; let c = p.chosenSpots, at = p.spotText, some = !c.isEmpty, r = p.radii; kind.stringValue = some ? "\(c.count) selected" : p.title; vectorBar.follow(p)
    // Built once. After that only what the rows say changes, since this follows every press and every change.
    let brush = RubberWork.brush, key = "\(ObjectIdentifier(h))" + (p.tool == .erase ? " eraser \(brush.weight) \(brush.square)" : p.tool == .width ? " width" : ""), l = p.rows?.key == key ? p.rows! : pointRows(p, h, key); p.rows = l
    func put(_ f: Field, _ v: Double?) { f.value = v.map { Field.text($0) } ?? ""; f.isMixed = some && v == nil; f.isEnabled = some }
    put(l.x, at.x); put(l.y, at.y); put(l.round, r.count == 1 ? Double(r.first!) : nil); l.way.index = some ? p.kindOfChosen : nil; l.way.isEnabled = some; p.showWidthRow() }
  private func pointRows(_ p: PointEditor, _ h: NSStackView, _ key: String) -> PointRows {
    h.arrangedSubviews.forEach { $0.removeFromSuperview() }; func f(_ cap: String, _ help: String, icon: String? = nil, _ set: @escaping (CGFloat) -> Void) -> Field { let f = Field(cap, icon: icon, help: help); f.commit = { if let x = Double($0) { set(CGFloat(x)) } }; f.scrubbed = { set(CGFloat($0)) }; return f }
    let way = Segmented([.init(icon: "tern.point.corner", help: "No curve"), .init(icon: "tern.point.free", help: "No mirroring"), .init(icon: "tern.point.angle", help: "Mirror angle"), .init(icon: "tern.point.equal", help: "Mirror angle and length")], index: nil, help: "Mirroring"); way.pick = { [weak p] i in if i == 0 { p?.straight() } else { p?.curved(i - 1) } }
    let round = f("", "Corner radius", icon: "tern.corner") { [weak p] in p?.radius($0) }; h.spacing = 8; h.edgeInsets = NSEdgeInsets(top: 8, left: 16, bottom: 16, right: 40)
    let x = f("X", "X position") { [weak p] in p?.place(x: $0) }, y = f("Y", "Y position") { [weak p] in p?.place(y: $0) }; x.each = { [weak p] in p?.place(each: $0, across: true) }; y.each = { [weak p] in p?.place(each: $0, across: false) }
    round.each = { [weak p] in p?.radius(each: $0) }
    for v in (p.tool == .erase ? [p.eraserRows()] : p.tool == .width ? [p.widthRows()] : []) + [Captioned("Position", row: Group.pair(x, y)), Captioned("Mirroring", row: way), Captioned("Corner radius", row: Group.pair(round, NSView()))] { h.addArrangedSubview(v); v.widthAnchor.constraint(equalTo: h.widthAnchor, constant: -56).isActive = true }
    return PointRows(key: key, x: x, y: y, round: round, way: way) }
  /// While points are edited the panel has only what belongs to them, and the fill and the stroke.
  func onlyPoints() {
    guard let p = points, !p.nodes.isEmpty, p.nodes.contains(where: { $0 === canvas.selected }) else { return }; for (i, g) in groups.enumerated() where i > 0 && i < groups.count - 1 && g !== extra { g.isHidden = true }
    kind.stringValue = p.chosenCount == 0 ? p.title : "\(p.chosenCount) selected"; for v in extra.arrangedSubviews { if let g = v as? Group ?? v.subviews.lazy.compactMap({ $0 as? Group }).first, !["Fill", "Stroke"].contains(g.title) { v.isHidden = true } } }

  // MARK: Arc handles
  func arcKnobs(_ k: Knobs, _ n: Node) {
    guard let g = engine, !n.isLocked, g.scene.hindrance(n) == nil, let z = n.p.size else { return }; k.inside = { [unowned self] in reached(n, $0) }
    func place(_ t: CGFloat, _ r: CGFloat) -> CGPoint { CGPoint(x: z.width / 2 * (1 + r * cos(t)), y: z.height / 2 * (1 + r * sin(t))).applying(n.toPage) }
    func turn(_ p: CGPoint) -> (CGFloat, CGFloat) { let q = p.applying(n.toPage.inverted()), x = q.x / max(z.width / 2, 0.001) - 1, y = q.y / max(z.height / 2, 0.001) - 1; return (atan2(y, x), hypot(x, y)) }
    let first = Arc(n), full = CGFloat.pi * 2; var last = first; func said(_ v: CGFloat) -> String { Field.text(Double(v.rounded())) }
    // Handles sit a little inside the edge, away from those that change the size.
    k.dots = { let a = Arc(n), r = (1 + a.inner) / 2, m = a.inner > 0 ? r : 0.8; return [.init(at: place(a.start + a.sweep, m), shape: .side, help: "Sweep \(said(a.sweep / full * 100))%")] + (a.isPart ? [.init(at: place(a.start, m), shape: .start, help: "Start \(said(a.start * 180 / .pi))°")] : []) + (a.isPart || a.inner > 0 ? [.init(at: place(a.start + a.sweep / 2, a.inner), shape: .side, help: "Ratio \(said(a.inner * 100))%")] : []) }
    k.cancel = { [unowned self] in endTrial(); showKnobs() }
    k.drag = { [unowned self] d, at, keys, done in if keys.contains(.function) { last = first; return }; let (t, r) = turn(at), step = CGFloat.pi / 12, u = keys.contains(.shift) ? (t / step).rounded() * step : t; var a = first; let names = first.isPart ? ["Sweep", "Start", "Ratio"] : ["Sweep", "Ratio"]
      switch names[min(d, names.count - 1)] {
      case "Sweep": var s = u - first.start, was = last.sweep
        // A whole ellipse opens either way: pulled up it stays a positive part of the circle, pulled down a negative one.
        if !first.isPart, was == first.sweep { let d = atan2(sin(s), cos(s)); if d > 0 { was = -full } }
        while s - was > .pi { s -= full }; while s - was < -.pi { s += full }; a.sweep = min(max(s, -full), full); if abs(abs(a.sweep) - full) < 0.05 { a.sweep = full }
      case "Start": var s = u; while s - last.start > .pi { s -= full }; while s - last.start < -.pi { s += full }; a.start = s; a.sweep = min(max(first.start + first.sweep - s, -full), full)
      default: a.inner = min(max(r, 0), 0.999); if a.inner < 0.03 { a.inner = 0 }
        // Pulled into the gap, the handle shows the gap instead of what was there.
        if first.isPart, a.inner > 0 { let way: CGFloat = first.sweep < 0 ? -1 : 1; var t = (t - first.start) * way; while t < 0 { t += full }; while t >= full { t -= full }; if t > abs(first.sweep) { a.sweep = first.sweep - way * full } } }
      follow("Where the arc starts", Double((a.start * 180 / .pi * 100).rounded() / 100)); follow("How much of the ellipse there is", Double((a.sweep / full * 1e4).rounded() / 100)); follow("Size of the hole", Double((a.inner * 1e4).rounded() / 100))
      last = a; let e = Edit.shape(.arc(a.values)); if done { apply(n, e) } else { tryOut(n, [e]) } } }
}
/// Which part of an ellipse is there: where it starts, how far it goes round, and how large the hole is. Angles run clockwise from the right.
struct Arc { var start: CGFloat = 0, sweep: CGFloat = 2 * .pi, inner: CGFloat = 0
  init(start: CGFloat, sweep: CGFloat, inner: CGFloat) { self.start = start; self.sweep = sweep; self.inner = inner }
  init(_ n: Node) { if let a = n.p.arc, a.count == 3 { start = a[0]; sweep = a[1] - a[0]; inner = a[2] } }
  var isPart: Bool { abs(abs(sweep) - 2 * .pi) > 1e-3 }
  var values: [CGFloat] { [start, start + sweep, inner] } }
