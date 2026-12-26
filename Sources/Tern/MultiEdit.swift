import AppKit
import FigCodec

/// Editing all variants of a set together. While it is on, what is selected in one variant is selected in the others too, so every change reaches them, and what is new in one comes into all.
/// "Click Multi-edit variants at the top of the right sidebar, or press Q. To exit, press Q. You can also double-click anywhere on the canvas outside the component set." https://help.figma.com/hc/en-us/articles/21635177948567
final class MultiEdit {
  private final class Held { let index: Int; weak var node: Node?; init(_ n: Node) { index = n.index; node = n } }
  private unowned let editor: Editor; private var canvas: Canvas { editor.canvas }
  /// By file, so each tab has its own.
  private let sets = NSMapTable<Engine, Held>.weakToStrongObjects()
  private let dots = CAShapeLayer()
  /// The layers of the one variant that a command works on at this moment.
  private(set) var part: [Node]?
  private var known: (ids: [ObjectIdentifier], lead: [Node]) = ([], [])
  init(_ e: Editor) { editor = e; dots.fillColor = nil; dots.lineWidth = 1.5; dots.lineDashPattern = [1.5, 3]; dots.actions = ["path": NSNull(), "strokeColor": NSNull(), "hidden": NSNull()] }

  func wire() {
    let c = canvas, was = c.onOverlay; c.layer?.addSublayer(dots); c.onOverlay = { [weak self] in was(); self?.draw() }
    c.leading = { [weak self] l in self?.lead(of: l) ?? [] }; c.onTwice = { [weak self] p in if let self, let s = set, !s.pageFrame.contains(p) { end() } }
    c.along = { [weak c] n, a, b in guard let c, c.arranger.moving else { return n.pageFrame }; return n.pageFrame.offsetBy(dx: b.minX - a.minX, dy: b.minY - a.minY) }
    c.arranger.mates = { [weak self] n in self?.mates(n) ?? [n] }; c.arranger.onLead = { [weak self] p in self?.lead(at: p) }
    c.arranger.keeps = { [weak self] in guard let self, let n = c.lead.first else { return false }; return n.parent === set } }

  // MARK: On and off

  /// The set whose variants are edited together. nil when that is off, on another page and in Dev Mode.
  var set: Node? {
    guard let g = editor.engine, let h = sets.object(forKey: g), !editor.handover.inspecting, let p = canvas.page, !g.scene.isGone(h.index) else { return nil }
    if let n = h.node { var k = n; while let up = k.parent, up.children.contains(where: { $0 === k }) { k = up }; if k === p { return n } }
    h.node = g.sync { g.scene.node(h.index, below: p) }; return h.node }
  var isOn: Bool { self.set != nil }
  /// The set that what is selected belongs to.
  private var found: Node? { guard let g = editor.engine, !editor.handover.inspecting, let n = canvas.selected else { return nil }; return g.sync { g.scene.variantSet(around: n) } }
  var canStart: Bool { found != nil }
  func toggle() {
    if isOn { end(); return }; guard !editor.handover.inspecting else { return }
    guard let g = editor.engine, let s = found else { editor.say(Refusal("Select a component set, a variant or a layer in one to edit variants together")); return }
    editor.endTrial(); sets.setObject(Held(s), forKey: g); known = ([], []); editor.inspector.clear(); editor.fill(canvas.selected); canvas.drawSelection(); Spoken.say("Multi-edit variants on", canvas) }
  /// What was selected in the variant that was clicked last stays selected.
  func end() {
    guard let g = editor.engine, sets.object(forKey: g) != nil else { return }; editor.endTrial(); let l = canvas.lead; sets.removeObject(forKey: g); known = ([], []); if !l.isEmpty { canvas.select(l); editor.reveal(canvas.selected) }
    editor.inspector.clear(); editor.fill(canvas.selected); canvas.drawSelection(); Spoken.say("Multi-edit variants off", canvas) }

  // MARK: What is selected

  /// After every new selection: the layers that match come along. The set may be gone by now, or another page is open.
  func widen() {
    guard let g = editor.engine, sets.object(forKey: g) != nil, part == nil, canvas.page != nil, !editor.handover.inspecting else { return }
    guard let s = set, g.sync({ g.scene.isVariantSet(s) }) else { sets.removeObject(forKey: g); known = ([], []); draw(); return }
    guard editor.points == nil, editor.texting == nil else { return }; let l = canvas.selection, all = expanded(l, s, g)
    guard all.count != l.count || all.last !== l.last else { return }; canvas.select(all)
    Later.run("reveal", of: editor) { [weak self] in guard let self, canvas.selected === all.last else { return }; editor.reveal(canvas.selected) } }
  private func expanded(_ l: [Node], _ s: Node, _ g: Engine) -> [Node] {
    g.sync { let e = g.scene, mine = l.filter { e.variant(around: $0, in: s) != nil }; guard let last = mine.last, let v = e.variant(around: last, in: s) else { return l }
      let all = e.matching(mine), had = l.filter { k in !mine.contains { $0 === k } }; func of(_ n: Node) -> Bool { e.variant(around: n, in: s) === v }
      return had + all.filter { !of($0) } + all.filter { of($0) && $0 !== last } + [last] } }
  /// The layers in the variant of the last one, when others have some too.
  private func lead(of l: [Node]) -> [Node] {
    guard part == nil, l.count > 1, let g = editor.engine, sets.object(forKey: g) != nil, let s = set else { return [] }
    let ids = l.map(ObjectIdentifier.init); if ids == known.ids { return known.lead }
    var out: [Node] = []; if let v = g.scene.variant(around: l.last!, in: s) { out = l.filter { g.scene.variant(around: $0, in: s) === v }; if out.count == l.count { out = [] } }
    known = (ids, out); return out }
  /// A drag that starts on a layer of another variant takes hold of that one.
  private func lead(at p: CGPoint) {
    let l = canvas.selection, now = canvas.lead; guard !now.isEmpty, !now.contains(where: { $0.pageFrame.contains(p) }), let s = set, let e = editor.engine?.scene, let n = l.last(where: { $0.pageFrame.contains(p) }), let v = e.variant(around: n, in: s) else { return }
    canvas.select(l.filter { e.variant(around: $0, in: s) !== v } + l.filter { e.variant(around: $0, in: s) === v }) }
  /// A layer with the ones that match it, itself first.
  func mates(_ n: Node) -> [Node] { guard part == nil, let g = editor.engine, let s = set, g.scene.variant(around: n, in: s) != nil else { return [n] }; return g.sync { g.scene.matching([n]) } }
  /// The only selected layer of its variant, when others have one too: the panel shows it, and changes go to all.
  var single: [Node]? { let l = canvas.lead; return l.count == 1 ? l : nil }
  /// What is selected, by variant, the one that was clicked last first. Nothing when only one variant has something selected.
  var parts: [[Node]] {
    guard !canvas.lead.isEmpty, let g = editor.engine, let s = set else { return [] }; let l = canvas.selection, out = l.filter { g.scene.variant(around: $0, in: s) == nil }
    return g.scene.byVariant(l, in: s).map(\.layers) + (out.isEmpty ? [] : [out]) }
  /// Commands that make one thing of everything selected, for which there is no place in each variant.
  func stops() -> Bool { guard !canvas.lead.isEmpty else { return false }; editor.say(Refusal("This doesn't work with Multi-edit variants. Press Q to leave it first")); return true }

  // MARK: Changes

  /// What a change brought into one variant only comes into the others, as a part of the same step.
  func whole(_ g: Engine, _ on: Bool, _ f: () throws -> (Step, [Node]?)) throws -> (Step, [Node]?) {
    guard let s = set else { return try f() }; let n = g.scene.total(), first = canvas.selection.last.flatMap { g.scene.variant(around: $0, in: s) }; var r = try f(); guard !r.0.isEmpty, set != nil else { return r }
    if on, g.scene.total() > n { do { try g.scene.repeatNew(since: n, of: s, as: r.0) } catch { _ = g.scene.revert(r.0, g.archive); throw error } }
    // What was clicked last stays in front, whatever order the layers came in.
    if let first, let l = r.1 { func of(_ k: Node) -> Bool { g.scene.variant(around: k, in: s) === first }; r.1 = l.filter { !of($0) } + l.filter(of) }; return r }
  /// Runs a command once for each variant, with the layers of that variant as the selected ones. All of it is one step.
  func each(_ f: @escaping (Engine) throws -> (Step, [Node]?)) {
    let all = parts; guard all.count > 1 else { editor.act(repeating: false, f); return }
    editor.act(repeating: false) { [self] g in
      var made: [[Node]] = []; let n = g.scene.total(); defer { part = nil }
      let s = try g.scene.recorded { for l in all { part = l; made.append(try f(g).1 ?? l) }; try g.scene.sameNames(made, since: n) }
      return (s, made.dropFirst().flatMap { $0 } + made[0]) } }

  /// Runs a command once for each frame, group or section that has selected layers in it, as one step. "Grouping, masking, boolean operations, adding auto layout frames": "these actions work even if the selected
  /// objects live in different types of containers". Where one of those lies in another, or has fewer layers than it takes, everything goes together: https://help.figma.com/hc/en-us/articles/21635177948567
  func homes(_ least: Int = 1, _ f: @escaping (Engine) throws -> (Step, [Node]?)) {
    guard canvas.lead.isEmpty, let g = editor.engine else { each(f); return }; var by: [(home: Node, l: [Node])] = []
    for n in g.sync({ g.scene.tops(editor.picked) }) { guard let p = n.parent else { continue }; if let i = by.firstIndex(where: { $0.home === p }) { by[i].l.append(n) } else { by.append((p, [n])) } }
    guard by.count > 1, by.allSatisfy({ $0.l.count >= least }), !by.contains(where: { a in by.contains { a.home.isInside($0.home) } }) else { each(f); return }
    editor.act { [self] g in var made: [Node] = []; defer { part = nil }; let s = try g.scene.recorded { for b in by { part = b.l; made += try f(g).1 ?? b.l } }; return (s, made) } }

  private func box(_ l: [Node]) -> CGRect { l.reduce(CGRect.null) { $0.union($1.pageFrame) } }
  /// The box around the layers of every variant, before and after the one of the lead goes from `a` to `b`: moved and stretched by as much. Asked when nothing is tried on them any more.
  func boxes(_ all: [[Node]], _ a: CGRect, _ b: CGRect) -> [(layers: [Node], from: CGRect, to: CGRect)] {
    all.map { l in let f = box(l); func side(_ v: CGFloat, _ d: CGFloat) -> CGFloat { d == 0 ? v : max(1, v + d) }
      return (l, f, CGRect(x: f.minX + b.minX - a.minX, y: f.minY + b.minY - a.minY, width: side(f.width, b.width - a.width), height: side(f.height, b.height - a.height))) } }
  /// The point each variant's layers turn or grow about: as far across their own box as `p` is across the one of the lead.
  func turns(_ l: [Node], about p: CGPoint) -> [(layers: [Node], about: CGPoint)] {
    let all = parts; guard all.count > 1 else { return [(l, p)] }; let f = box(all[0]), x = f.width > 0 ? (p.x - f.minX) / f.width : 0.5, y = f.height > 0 ? (p.y - f.minY) / f.height : 0.5
    return all.enumerated().map { i, l in let r = box(l); return (l, i == 0 ? p : CGPoint(x: r.minX + r.width * x, y: r.minY + r.height * y)) } }

  /// Dropped on the canvas or in the list. Every variant's own layers go into the frame that matches, and something from outside comes into all of them. False when this is an ordinary drop.
  func drop(_ d: Arranger.Drop, copy: Bool) -> Bool { let f = canvas.selectionFrame
    guard bring(canvas.selection, into: d.into, at: d.at, { g, l, p, i in try g.scene.drop(l, into: p, at: i, by: d.by, copy: copy, free: d.free) }) else { return false }
    if copy, !d.seated, let f { editor.hands.copied(from: f, by: d.by, chosen: true, was: []) }; return true }
  func place(_ l: [Node], in p: Node, at: Int) -> Bool { bring(l, into: p, at: at) { g, l, p, i in (try g.scene.place(l, into: p, at: i), l) } }
  private func bring(_ l: [Node], into p: Node, at: Int, _ go: @escaping (Engine, [Node], Node, Int) throws -> (Step, [Node])) -> Bool {
    guard let s = set, let e = editor.engine?.scene else { return false }; let home = e.variant(around: p, in: s), inside = l.filter { e.variant(around: $0, in: s) != nil }, all = e.byVariant(l, in: s).map(\.layers)
    // Variants themselves only change their order in the set.
    if all.count > 1, inside.count == l.count, !l.contains(where: { $0.parent === s }) {
      if let home, let first = canvas.lead.first ?? l.last, e.variant(around: first, in: s) !== home { editor.say(Refusal("With Multi-edit variants, layers stay in their own variant")); return true }
      editor.act(repeating: false) { g in let to = g.scene.places(all, of: s, into: p, at: at); var out: [[Node]] = []; let t = try g.scene.recorded { for m in to { out.append(try go(g, m.layers, m.into, m.at).1) } }; return (t, out.dropFirst().flatMap { $0 } + (out.first ?? [])) }
      return true }
    guard inside.isEmpty, home != nil else { return false }
    editor.act(repeating: false) { g in var out: [Node] = []; let t = try g.scene.recorded { out = try go(g, l, p, at).1; try g.scene.repeatInVariants(out, of: s) }; return (t, out) }; return true }

  /// Arrow keys on layers that a frame arranges: each goes past its own neighbor.
  func step(_ dx: CGFloat, _ dy: CGFloat) -> Bool {
    guard let g = editor.engine else { return false }; let all = parts; guard all.count > 1, g.sync({ all.allSatisfy { l in l.allSatisfy { g.scene.seated($0) && $0.parent === l[0].parent } } }) else { return false }
    editor.act(repeating: false) { g in (try g.scene.recorded { for l in all { guard let p = l[0].parent else { continue }
      if p.isGrid { _ = try g.scene.nudge(l, Int(dx.sign == .minus ? -1 : dx == 0 ? 0 : 1), Int(dy.sign == .minus ? -1 : dy == 0 ? 0 : 1)) } else { let d = p.p.stack == 2 ? dy : dx; if d != 0 { _ = try g.scene.reorder(l, up: d > 0, all: false) } } } }, nil) }; return true }
  /// The gap between the layers of each variant.
  func space(_ v: CGFloat, across: Bool, live: Bool) -> Bool {
    let all = parts; guard all.count > 1 else { return false }
    let go = { (g: Engine) throws -> Step in try g.scene.recorded { for l in all { guard let q = g.scene.spacing(l) else { throw Refusal("These layers don't stand in rows or columns. Tidy up first") }
      _ = try g.scene.settle(q.layers, from: q.spacing.boxes, to: q.spacing.spaced(across: across ? v : nil, down: across ? nil : v)) } } }
    if live { editor.hands.attempt(canvas.selection, go) } else { editor.act { g in (try go(g), nil) } }; return true }
  /// A property of an instance, and of the ones that match it as far as they have it.
  func set(_ n: Node, _ id: GUID, _ v: Scene.Value, _ g: Engine) throws -> Step { let l = mates(n); return try g.scene.recorded { for (i, m) in l.enumerated() where i == 0 || g.scene.properties(m).contains(where: { $0.id == id }) { _ = try g.scene.setProperty(m, id, v) } } }

  // MARK: On screen

  /// A dotted line around each variant.
  private func draw() {
    guard let s = set, canvas.only == nil else { if dots.path != nil { dots.path = nil }; return }; let p = CGMutablePath(), seen = canvas.visiblePage
    for v in s.ready ?? [] where v.p.type == "SYMBOL" && v.p.visible != false { guard let z = v.p.size, v.pageFrame.intersects(seen) else { continue }; let t = v.toPage
      p.addLines(between: [CGPoint.zero, CGPoint(x: z.width, y: 0), CGPoint(x: z.width, y: z.height), CGPoint(x: 0, y: z.height)].map { canvas.screen(CGRect(origin: $0.applying(t), size: .zero)).origin }); p.closeSubpath() }
    CATransaction.begin(); CATransaction.setDisableActions(true); NSAppearance(named: canvas.names.darkPage ? .darkAqua : .aqua)?.performAsCurrentDrawingAppearance { dots.strokeColor = UI.part.cgColor }; dots.path = p; CATransaction.commit() }
  /// How many variants have the line around them. For test scripts.
  var outlined: Int { guard dots.path != nil, let s = set else { return 0 }; return (s.ready ?? []).filter { $0.p.type == "SYMBOL" && $0.pageFrame.intersects(canvas.visiblePage) }.count }

  /// The button at the top of the panel, and what one instance is set to when all variants have it.
  func panel() {
    let on = isOn; if on || canStart {
      let b = Button("", icon: "tern.multiedit", .ghost, help: on ? "Exit multi-edit (Q)" : "Multi-edit variants (Q)") { [weak self] in self?.toggle() }; b.chosen = on; b.identifier = .init("multiedit"); b.setAccessibilityLabel("Multi-edit variants"); editor.inspector.addAct(b) }
    guard on, let n = single?.first, n.p.type == "INSTANCE", let g = editor.engine else { return }; let l = mates(n).filter { $0.p.type == "INSTANCE" }
    // Only while they are of one component: the properties of another one would be others.
    guard let name = g.sync({ () -> String? in guard let m = g.scene.component(of: n), l.allSatisfy({ g.scene.component(of: $0) == m }) else { return nil }; return g.scene.componentName(m) }) else { return }
    editor.inspector.add(Group(name, editor.settings(n, g), accessory: editor.swapButton(n))) }
}

extension Editor {
  /// A change that makes something of the selected layers. With Multi-edit variants each variant gets its own.
  func actEach(_ f: @escaping (Engine) throws -> (Step, [Node]?)) { multi.each(f) }
  /// The same, and layers from several frames get one in each of those.
  func actHomes(_ least: Int = 1, _ f: @escaping (Engine) throws -> (Step, [Node]?)) { multi.homes(least, f) }
}
