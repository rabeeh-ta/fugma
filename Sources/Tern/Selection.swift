import AppKit
import FigCodec

/// Copied layers. The clipboard carries a ticket for pasting them here, and promises them in the form Figma reads: that is only made when another app asks for it, see `FigmaOffer`.
final class Clip {
  static var current: Clip?
  static let kind = NSPasteboard.PasteboardType("local.tern.layers")
  let ticket = UUID().uuidString, copied: Scene.Copied, box: CGRect, page: Int; var home: CGRect?
  /// The same layers by the frame they come from, when that is more than one. Pasted into several frames, each gets those of one.
  var parts: [Clip] = []
  weak var engine: Engine?
  private var parcel: Result<Parcel, Error>?, packing: DispatchGroup?
  init(_ c: Scene.Copied, _ e: Engine, _ b: CGRect, page: Int) { copied = c; engine = e; box = b; self.page = page }
  /// Layers copied here, or in Figma.
  static var ready: Clip? { current.flatMap { Share.board.string(forType: kind) == $0.ticket ? $0 : nil } ?? FigmaBoard.clip }
  /// Whether there are any, without reading them.
  static var waits: Bool { current.map { Share.board.string(forType: kind) == $0.ticket } == true || FigmaBoard.has }
  /// What Figma didn't copy along.
  private(set) var short: (pictures: Int, fonts: [String], bare: Int)?
  var shortWords: [String] { guard let s = short else { return [] }; var o: [String] = []
    if s.pictures > 0 { o.append("Figma doesn’t copy pictures along, so \(s.pictures == 1 ? "one is" : "\(s.pictures) are") missing here") }
    if !s.fonts.isEmpty { o.append("Not on this Mac: " + s.fonts.prefix(4).joined(separator: ", ") + (s.fonts.count > 4 ? " and \(s.fonts.count - 4) more" : "")) }
    if s.bare > 0 { o.append(s.bare == 1 ? "Text on a path came without its letters and doesn’t show here yet" : "\(s.bare) texts on a path came without their letters and don’t show here yet") }; return o }
  init(_ f: FigmaClip) { copied = f.copied; box = f.box; page = -1; parcel = .success(f.parcel); if f.pictures > 0 || !f.fonts.isEmpty || f.bare > 0 { short = (f.pictures, f.fonts, f.bare) } }
  /// Takes along what the layers need. Runs aside while the file is being closed.
  func pack() {
    guard parcel == nil, packing == nil, let e = engine else { return }
    let g = DispatchGroup(); packing = g; g.enter()
    DispatchQueue.global(qos: .userInitiated).async { let r = Result { try e.sync { try e.scene.parcel(self.copied, e.archive) } }; self.parcel = r; g.leave() }
  }
  func contents() throws -> Parcel {
    pack(); packing?.wait()
    guard let p = parcel else { throw Refusal(message: "That file is closed. Open it and copy again") }
    return try p.get()
  }
  /// What the last pastes in another file had to leave behind.
  private var lost: [Unlinked] = []
  func takeLost() -> [Unlinked] { defer { lost = [] }; return lost }
  /// Pastes the layers in the file they are from, or in another one.
  func paste(_ g: Engine, into p: Node, above: Node?, place: (CGAffineTransform) -> CGAffineTransform) throws -> (Step, [Node]) {
    if engine === g { return try g.scene.paste(copied, into: p, above: above, place: place) }
    let c = try contents(), r = try g.scene.paste(c, into: p, above: above, g.archive, place: place); if let u = c.takeUnlinked() { lost.append(u) }; return r }
}
extension Refusal { init(_ m: String) { self.init(message: m) } }

extension Editor {
  var picked: [Node] { multi.part ?? canvas.selection }
  /// What the commands for one selection take when every variant has its own: the layers of the variant that was clicked last.
  var led: [Node] { let l = canvas.lead; return multi.part ?? (l.isEmpty ? canvas.selection : l) }
  /// The box around what a command works on.
  var pickedFrame: CGRect? { let l = led; return l.isEmpty ? nil : l.reduce(CGRect.null) { $0.union($1.pageFrame) } }
  func say(_ r: Refusal) { if let v = root { Toast.show(r.message, .info, in: v) } else { NSSound.beep() } }

  func wireSelection() {
    canvas.arranger.onRefuse = { [weak self] in self?.say($0) }
    canvas.arranger.onMove = { [weak self] dx, dy, copy in guard let self else { return }; if copy { self.duplicatePicked(CGPoint(x: dx, y: dy)) } else { self.shift(dx, dy) } }
    canvas.arranger.onResize = { [weak self] in self?.fitPicked(from: $0, to: $1) }
    canvas.arranger.onCarry = { [weak self] d, home in self?.numbers(by: d, into: home) }
    canvas.arranger.onTry = { [weak self] a, b in guard let self else { return }; self.hands.attempt(self.picked, self.fitting(a, b)) }; canvas.arranger.onStopTry = { [weak self] in self?.hands.stop() }
    canvas.arranger.onDrop = { [weak self] in self?.dropPicked($0, copy: $1) }
    canvas.onNudge = { [weak self] in guard let self, !self.picked.isEmpty, !self.stepSeated($0, $1) else { return }; self.shift($0, $1, keys: true) }
    layers.allowsMultipleSelection = true; layers.autoresizesOutlineColumn = false
    layers.drags = LayerDrag(self); wireTurning(); canvas.handles = hands.handles
  }

  // MARK: One action, one undo step

  /// Runs a change, records it, and shows it. `f` returns the layers to select afterwards, or nil to keep the selection.
  /// `sizes`: whether it can write down sizes of layers. A look with other sizes only stands in the way of those.
  /// `repeating`: with Multi-edit variants, what is new in one variant comes into the others.
  func act(sizes: Bool = true, filling: Bool = true, on more: [Node] = [], repeating: Bool = true, _ f: (Engine) throws -> (Step, [Node]?)) {
    // However it was asked for: in Dev Mode and alone in the focus view a design isn't changed.
    if looksOnly() { return }
    endTrial(); guard let g = engine, !sizes || !modes.holds() else { Self.refusals += 1; return }
    let old = picked, was = areas(old)
    do {
      let (s, new) = try g.sync { watch(g); return try multi.whole(g, repeating) { try fillSlots(fill(filling ? old + more : [], g) { g in try settled(old + more, g, f) }, g) } }; guard !s.isEmpty else { Self.refusals += 1; return }
      s.picks = (old, new ?? old); remember(s); show(s, was, select: new ?? old); warn(s); slotWarning(s)
    } catch let r as Refusal { Self.refusals += 1; say(r) } catch { Self.refusals += 1; if Driver.hidden { print("act failed:", error) } else { NSAlert(error: error).ask() } }
  }
  /// An instance that only shows another variant because it follows a variable has that one in the file before anything in it is changed.
  private func settled(_ l: [Node], _ g: Engine, _ f: (Engine) throws -> (Step, [Node]?)) throws -> (Step, [Node]?) {
    let t = g.scene.turned(around: l); guard !t.isEmpty else { return try f(g) }; var out: [Node]?, any = false
      let s = try g.scene.recorded { _ = try g.scene.settle(t); let r = try f(g); out = r.1; any = !r.0.isEmpty }; if !any { _ = g.scene.revert(s, g.archive); return (Step(), nil) }; return (s, out) }
  /// Puts a step on the undo list. It carries what was selected before and after; without that, the selection stays as it is.
  func remember(_ s: Step, _ name: String? = nil) {
    styleStep(s); let aside = focusBoard.writing || undo.aside
    undo.registerUndo(withTarget: undo) { u in
      guard let me = u.editor, let g = me.engine else { return }; u.aside = aside; defer { u.aside = false }
      // Made in another tab of this file: the layers it knows aren't the ones here.
      if me.browser.session?.file.twinned == true, let p = me.canvas.page { g.sync { me.watch(g); if g.scene.isForeign(s, to: p) { g.scene.loosen(s) } } }
      if s.isLoose { if let back = me.replay(s) { me.remember(back, name) }; return }
      let was = me.areas(me.touched(s)), back = g.sync { g.scene.revert(s, g.archive) }
      me.remember(back, name); me.show(back, was, select: back.picks.after ?? me.picked)
    }
    if let name { undo.setActionName(name) }; note(aside: aside); echo(s)
  }
  private func attached(_ n: Node) -> Bool { var k = n; while let p = k.parent { guard p === canvas.page || p.loaded else { return false }; if !p.children.contains(where: { $0 === k }) { return false }; k = p }; return k === canvas.page }
  func areas(_ l: [Node]) -> [CGRect] { engine.map { e in e.sync { e.painter.affected(l.filter(attached).map(\.reach)) } } ?? [] }
  /// Where those layers were before.
  func left(_ s: Step) -> [CGRect] { guard let g = engine, let p = canvas.page else { return [] }; return g.sync { g.painter.affected(g.scene.left(by: s, on: p)) } }
  /// The layers that look different now: ones with new values, and ones that came or went.
  private func touched(_ s: Step) -> [Node] {
    engine?.sync { s.changed + s.parents.flatMap { p in let was = Set(p.before.map(ObjectIdentifier.init)); return p.node.children.filter { !was.contains(ObjectIdentifier($0)) } + p.before.filter { b in !p.node.children.contains { $0 === b } } } } ?? [] }
  private func show(_ s: Step, _ was: [CGRect], select l: [Node]) {
    highlight(nil)
    if linker.on, !s.parents.isEmpty { linker.old(s.parents.map(\.node)) }     // a frame that lost a layer lost its connections too
    if linker.on { linker.old(s.changed) }     // their connections may be others now, also those of layers that aren't selected
    unsaved = exported || (engine?.scene.doc.hasChanges ?? false); titled()
    let keep = engine?.sync { l.filter(attached) } ?? []
    updateRows(s); canvas.select(keep); if !s.parents.isEmpty || keep.count != 1 || layers.item(atRow: layers.selectedRow) as? Node !== keep.first { reveal(canvas.selected) }
    if points?.spares != true { fill(canvas.selected) }; canvas.invalidate(s.changed.contains { $0 === canvas.page } ? [.infinite] : was + areas(touched(s)) + left(s) + fresher()); showStatus(); showCount(); modes.followed(s); layers.pointing.soon(canvas: true)
  }
  /// Changes only the rows that differ, so long lists stay quick and open rows stay open.
  private func updateRows(_ s: Step) {
    quiet = true; defer { quiet = false }
    let lists = s.parents
    if !lists.isEmpty, found != nil { if hands.kind != nil { found = found?.filter(attached); layers.reloadData(); find(search.value); return }; found = nil; search.value = ""; layers.reloadData(); return }
    let open = lists.compactMap { p in shelf(p.node).map { (p.node, $0.item, Array(p.before.reversed()), Array(kids(p.node).reversed())) } }
    // Most steps move or change layers without touching any list. Then the rows that are there stay.
    func same(_ a: [Node], _ b: [Node]) -> Bool { a.elementsEqual(b, by: ===) }
    if !open.allSatisfy({ same($0.2, $0.3) }) {
      layers.beginUpdates()
      var work = open.map { l -> (Any?, [Node], [Node]) in
        let stay = Set(l.3.map(ObjectIdentifier.init)), gone = IndexSet(l.2.indices.filter { !stay.contains(ObjectIdentifier(l.2[$0])) })
        if !gone.isEmpty { layers.removeItems(at: gone, inParent: l.1, withAnimation: []) }
        return (l.1, l.2.filter { stay.contains(ObjectIdentifier($0)) }, l.3) }
      for k in work.indices {
        let (item, _, new) = work[k]; var now = work[k].1
        for i in new.indices where i >= now.count || now[i] !== new[i] {
          if let j = now.indices.dropFirst(i).first(where: { now[$0] === new[i] }) { layers.moveItem(at: j, inParent: item, to: i, inParent: item); now.insert(now.remove(at: j), at: i) }
          else { layers.insertItems(at: [i], inParent: item, withAnimation: []); now.insert(new[i], at: i) } }
        work[k].1 = now
      }
      layers.endUpdates()
    }
    // The triangle of a parent only changes when it gets its first layer or loses its last. A folded one forgets what it held.
    for p in lists where p.node !== canvas.page { let now = kids(p.node); if !same(p.before, now), shelf(p.node) == nil || p.before.isEmpty != now.isEmpty { layers.reloadItem(p.node) } }
    // Rows out of sight are filled in when they scroll into view.
    let seen = layers.rows(in: layers.visibleRect), near = seen.location == NSNotFound ? 0..<0 : max(seen.location - 40, 0)..<(seen.location + seen.length + 40)
    if s.changed.count < 200 { for n in s.changed { let r = layers.row(forItem: n); if r >= 0, near.contains(r) || n.p.type == "INSTANCE" { refresh(n, r) } } } else { layers.reloadData() }
    // A copy built again can have other layers inside.
    for h in s.hosts.values where layers.isItemExpanded(h) { layers.reloadItem(h, reloadChildren: true) }
  }

  /// Shows a layer's new name and state in its row. Only an instance can also have got other layers inside.
  func refresh(_ n: Node, _ r: Int) {
    if n.p.type == "INSTANCE" { layers.reloadItem(n, reloadChildren: layers.isItemExpanded(n)); return }
    func tint() -> NSColor? { (layers.view(atColumn: 0, row: r, makeIfNecessary: false) as? NSTableCellView)?.imageView?.contentTintColor }
    if let was = tint() { layers.reloadData(forRowIndexes: [r], columnIndexes: [0])
      // A frame that became a component, or stopped being one, colors everything in it.
      if let now = tint(), now != was, layers.isItemExpanded(n) { let deep = layers.level(forRow: r); var k = r + 1; while k < layers.numberOfRows, layers.level(forRow: k) > deep, k < r + 400 { k += 1 }; if k > r + 1 { layers.reloadData(forRowIndexes: IndexSet(r + 1..<k), columnIndexes: [0]) } } }
    (layers.rowView(atRow: r, makeIfNecessary: false) as? LayerRow).map { $0.forced = n.p.visible == false; $0.locked = n.p.pinned == true }
  }

  // MARK: Moving and sizing

  /// The same move on the page for each layer, whatever its parent's own angle.
  func moved(_ n: Node, _ dx: CGFloat, _ dy: CGFloat) -> Edit {
    var up = n.parent?.toPage ?? .identity; up.tx = 0; up.ty = 0; let v = CGPoint(x: dx, y: dy).applying(up.inverted()), t = n.p.transform ?? .identity
    return .move(CGPoint(x: t.tx + v.x, y: t.ty + v.y)) }
  /// Sections take in what comes to lie in them, unless Space is held.
  func shift(_ dx: CGFloat, _ dy: CGFloat, keys: Bool = false) { let still = canvas.space && !keys; act { g in let all = g.scene.tops(picked), l = keys ? all.filter { !$0.isLocked } : all; if l.isEmpty, !all.isEmpty { throw Refusal.locked }; return (try g.scene.recorded { _ = try g.scene.change(l.map { ($0, [moved($0, dx, dy)]) }); if !still { try g.scene.settleSections(l, keys: keys) } }, nil) } }
  func change(_ e: @escaping (Node) -> [Edit]) { act { g in (try g.scene.change(picked.map { ($0, e($0)) }), nil) } }
  func fitPicked(from a: CGRect, to b: CGRect) {
    let f = fitting(a, b), l = picked, still = canvas.space; guard !still, l.contains(where: { $0.p.type == "SECTION" }) else { act { g in (try f(g), nil) }; return }
    act { g in (try g.scene.recorded { _ = try f(g); try g.scene.settleSections(l, keys: false) }, nil) } }
  /// What the layers become when the box around them, or around the marked ones, goes from `a` to `b`.
  func fitting(_ a: CGRect, _ b: CGRect) -> (Engine) throws -> Step {
    let l = picked, still = canvas.arranger.staying, hold = hands.handles, fills = canvas.arranger.full.ways, cells = canvas.arranger.full.cells; if !canvas.lead.isEmpty { let all = multi.parts; return { [unowned self] g in let sets = multi.boxes(all, a, b); return try g.scene.recorded { for m in sets { _ = try fit(g, g.scene.tops(m.layers), still) { Arranger.fit($0, from: m.from, to: m.to) } } } } }
    if l.count == 1, l[0].p.type == "SECTION" { return { g in try g.scene.reshape(section: l[0], to: b) } }
    if !hold.marks.isEmpty { return { g in try hold.fitted(g, a, b, still: still) } }
    return filling(fills, cells) { [unowned self] g in try fit(g, g.scene.tops(l), still) { Arranger.fit($0, from: a, to: b) } } }
  /// A new size. With ⌃ held a locked ratio doesn't count for this once: the lock stays on, and holds the new sides from now on.
  func sides(_ n: Node, _ z: CGSize) -> [Edit] { canvas.arranger.loose && n.proportions != nil && !n.sizesItself && !n.insideInstance ? [.look(.locked(false)), .resize(z), .look(.locked(true))] : [.resize(z)] }
  func fit(_ g: Engine, _ l: [Node], _ still: Bool, _ to: (CGRect) -> CGRect) throws -> Step {
    func plan(_ n: Node) -> (node: Node, edits: [Edit]) { let f = n.pageFrame, q = to(f), s = n.p.size ?? .zero, t = n.toPage
      if !Scene.straight(t) { let r = Scene.stretched(t, s, from: f, to: q); return (n, (g.scene.seated(n) ? [] : [self.moved(n, r.at.tx - t.tx, r.at.ty - t.ty)]) + sides(n, r.size)) }
      return (n, (g.scene.seated(n) ? [] : [self.moved(n, q.minX - f.minX, q.minY - f.minY)]) + sides(n, CGSize(width: s.width * (f.width > 0 ? q.width / f.width : 1), height: s.height * (f.height > 0 ? q.height / f.height : 1)))) }
    guard still, l.contains(where: { g.scene.canStay($0) || g.scene.canCrop($0) }) else { return try g.scene.change(l.map(plan)) }
    return try g.scene.recorded { for n in l { if g.scene.canStay(n), Scene.straight(n.toPage) { _ = try g.scene.resizeAlone(n, to: to(n.pageFrame)) } else if g.scene.canCrop(n) { _ = try g.scene.resizeCropping(n, to: to(n.pageFrame)) } else { _ = try g.scene.change([plan(n)]) } } } }
  /// Lines layers up with the box around all of them, or a single one with its parent.
  func alignPicked(_ h: Int, _ v: Int, own: Bool = false) {
    if own, picked.count > 1, !celled(picked) { alignHome(h, v); return }
    actEach { [self] g in
      let l = g.scene.tops(picked); guard let first = l.first else { throw Refusal("Select a layer first") }
      if celled(l) { return (try g.scene.change(l.map { ($0, [.flow(.cellSide(across: h < 0 ? nil : h, down: v < 0 ? nil : v))]) }), nil) }
      if l.count == 1, ["CANVAS", "SECTION"].contains(first.parent?.p.type ?? "CANVAS") { throw Refusal("Select two or more layers to align them") }
      let box = l.count == 1 ? CGRect(origin: .zero, size: first.parent!.p.size ?? .zero).applying(first.parent!.toPage) : pickedFrame!
      return (try g.scene.change(l.map { n in let f = n.pageFrame
        return (n, [moved(n, h < 0 ? 0 : box.minX + (box.width - f.width) * CGFloat(h) / 2 - f.minX, v < 0 ? 0 : box.minY + (box.height - f.height) * CGFloat(v) / 2 - f.minY)]) }), nil) }
  }
  /// Whether all of these stand in cells of grids. Then each is lined up in its own cell. https://help.figma.com/hc/en-us/articles/31289469907863
  func celled(_ l: [Node]) -> Bool { guard let s = engine?.scene, !l.isEmpty, l.count <= 500 else { return false }; return l.allSatisfy { $0.isLoose && !$0.isGroup && $0.parent?.isGrid == true && s.seated($0) && s.hindrance($0) == nil } }
  /// Every layer with the frame it is in, those of one frame together: the distances between them stay.
  private func alignHome(_ h: Int, _ v: Int) {
    act { g in
      var homes: [(home: Node, l: [Node])] = []
      for n in g.scene.tops(picked) where !g.scene.seated(n) { guard let p = g.scene.room(n), !["CANVAS", "SECTION"].contains(p.p.type ?? "CANVAS") else { continue }; if let i = homes.firstIndex(where: { $0.home === p }) { homes[i].l.append(n) } else { homes.append((p, [n])) } }
      guard !homes.isEmpty else { throw Refusal("Select layers inside a frame to align them with it") }
      return (try g.scene.change(homes.flatMap { p, l in
        let box = CGRect(origin: .zero, size: p.p.size ?? .zero).applying(p.toPage), f = l.reduce(CGRect.null) { $0.union($1.pageFrame) }
        let dx = h < 0 ? 0 : box.minX + (box.width - f.width) * CGFloat(h) / 2 - f.minX, dy = v < 0 ? 0 : box.minY + (box.height - f.height) * CGFloat(v) / 2 - f.minY
        return l.map { ($0, [moved($0, dx, dy)]) } }), nil) } }
  /// Makes the gaps between layers equal. The outer two stay where they are.
  func distribute(across: Bool) {
    actEach { [self] g in
      let l = g.scene.tops(picked); guard l.count > 2 else { throw Refusal("Select three or more layers to space them evenly") }; let b = l.map(\.pageFrame)
      return (try g.scene.settle(l, from: b, to: Spacing.distributed(b, across: across, whole: Prefs.whole)), nil) }
  }

  // MARK: Structure

  /// `growing`: a section around the copies grows with them, as it does for ⌘D.
  func duplicatePicked(_ by: CGPoint, chosen: Bool = true, turn: (angle: CGFloat, about: CGPoint)? = nil, growing: Bool = false) {
    guard let f = canvas.selectionFrame, let s = engine?.scene else { return }; var made = false; let was = s.tops(picked).map(CopyTrail.Place.init)
    act(repeating: false) { g in var l: [Node] = []; let r = try g.scene.recorded { l = try growing ? g.scene.duplicateGrowing(picked, by: by) : g.scene.duplicate(picked, by: by).1; if let t = turn { _ = try g.scene.change(g.scene.turned(l, by: t.angle, about: CGPoint(x: t.about.x + by.x, y: t.about.y + by.y))) } }; made = true; return (r, l) }
    if made { hands.copied(from: f, by: by, chosen: chosen, was: was) } }
  func deletePicked() { if tracks.removePicked() { return }
    guard !picked.isEmpty, !removeRows(), !hands.handles.deleteMarked() else { return }
    act { g in let l = picked, fixed = l.filter { g.scene.obstacle($0) == .instance }; guard !fixed.isEmpty else { return (try g.scene.delete(l), []) }
      // "Figma will only toggle the layer's visibility instead of removing it": https://help.figma.com/hc/en-us/articles/31289464393751
      let rest = l.filter { n in !fixed.contains { $0 === n } }; return (try g.scene.recorded { _ = try g.scene.change(fixed.filter { $0.p.visible != false }.map { ($0, [.visible(false)]) }); if !rest.isEmpty { _ = try g.scene.delete(rest) } }, fixed) } }
  func orderPicked(up: Bool, all: Bool) { guard !picked.isEmpty else { return }; act { g in (try g.scene.reorder(picked, up: up, all: all), nil) } }
  @objc func groupLayers() { actHomes { [self] g in guard !picked.isEmpty else { throw Refusal("Select the layers to group") }; return try numbered("Group", { try g.scene.group(picked, frame: false) }) } }
  @objc func frameLayers() { actHomes { [self] g in guard !picked.isEmpty else { throw Refusal("Select the layers to frame") }; return try numbered("Frame", { try g.scene.group(picked, frame: true) }) } }
  @objc func ungroupLayers() { act { g in let r = try g.scene.ungroup(picked); let rest = picked.filter { p in p.parent.map { q in q.children.contains { $0 === p } } ?? false && !r.1.contains { $0 === p } }; return (r.0, rest + r.1) } }
  func place(_ l: [Node], in p: Node, at: Int) { if multi.place(l, in: p, at: at) { return }; act { g in (try g.scene.place(l, into: p, at: at), l) } }
  @objc func bringForward() { orderPicked(up: true, all: false) }
  @objc func sendBackward() { orderPicked(up: false, all: false) }
  @objc func alignLeft() { alignPicked(0, -1) }
  @objc func alignMiddleAcross() { alignPicked(1, -1) }
  @objc func alignRight() { alignPicked(2, -1) }
  @objc func alignTop() { alignPicked(-1, 0) }
  @objc func alignMiddleDown() { alignPicked(-1, 1) }
  @objc func alignBottom() { alignPicked(-1, 2) }
  @objc func spaceAcross() { distribute(across: true) }
  @objc func spaceDown() { distribute(across: false) }

  /// Every layer beside the selected one, or everything on the page.
  @objc func selectAll(_ sender: Any?) {
    if let p = points { p.chooseAll(); return }
    guard let p = canvas.selected?.parent ?? canvas.page else { return }
    let l = kids(p).filter { $0.p.visible != false && $0.p.size != nil }; canvas.select(l); reveal(canvas.selected); fill(canvas.selected)
  }

  // MARK: Copy and paste

  @objc func copy(_ sender: Any?) { if !linker.copyChosen(), !copyRows() { _ = copyPicked() } }
  @objc func cut(_ sender: Any?) {
    if linker.cutChosen() { return }
    guard !picked.isEmpty, let g = engine else { return }; if copyRows() { _ = removeRows(); return }
    // Check first, so a refused cut leaves the clipboard alone. In an instance a layer is copied and hidden, as with Delete.
    do { let l = g.sync { g.scene.tops(picked) }; for n in l where g.scene.obstacle(n) != .instance { if let o = g.scene.hindrance(n) { throw o } } } catch { if let r = error as? Refusal { say(r) }; return }
    if copyPicked() { deletePicked() }
  }
  private func copyPicked() -> Bool {
    guard let g = engine, let f = canvas.selectionFrame else { return false }; let picked = led
    do {
      let c = Clip(try g.sync { try g.scene.copied(picked) }, g, f, page: pageIndex), b = Share.board; if let p = picked.last?.parent, p.p.type != "CANVAS" { c.home = p.pageFrame }
      let tops = g.sync { g.scene.tops(picked) }; var homes: [Node] = []; for n in tops { if let p = n.parent, !homes.contains(where: { $0 === p }) { homes.append(p) } }
      if homes.count > 1, !homes.contains(where: { $0.p.type == "CANVAS" }) { c.parts = try homes.map { p in let l = tops.filter { $0.parent === p }, q = Clip(try g.sync { try g.scene.copied(l) }, g, l.reduce(CGRect.null) { $0.union($1.pageFrame) }, page: pageIndex); q.home = p.pageFrame; return q } }
      let words = picked.compactMap(\.p.text), all = words.count == picked.count ? words.joined(separator: "\n") : nil
      Clip.current = c; b.clearContents(); b.writeObjects([FigmaOffer.item(c, all)])
      return true
    } catch let r as Refusal { say(r) } catch { NSSound.beep() }
    return false
  }
  @objc func paste(_ sender: Any?) {
    if pasteStyles() { return }
    if linker.pasteLinks() { return }
    if pasteRows() { return }; guard let g = engine, let page = canvas.page else { return }
    guard let c = Clip.ready else { if let r = FigmaBoard.trouble { say(r); return }; if pasteWords(svg: true) || pastePictures() || pasteWords() { return }; say(Refusal("Copy a layer first, then paste it here")); return }
    let here = c.engine === g, was = Self.refusals; if pasteIntoEach(c) { return }
    act { g in
      var into = page, above: Node?
      let l = g.scene.tops(led)
      if l.count == 1, let n = l.first, g.scene.holds(n), !n.isGroup, !(here && c.copied.isFrom(n)) { into = n } else if let n = l.last, let p = n.parent { into = p; above = n }
      // Frames that arrange their own layers can't take another, so go up to the first place that can.
      while g.scene.obstacle(into: into) != nil, let p = into.parent { above = into; into = p }
      let view = canvas.visiblePage, near = PastePlace.near(view); var d: CGPoint?
      if into !== page { let f = into.pageFrame, same = here && c.page == pageIndex, still = same && (c.copied.isBeside(into) || c.home == nil && f.contains(c.box))
        // In auto layout the order decides about the place, so only the distance counts.
        if g.scene.arranges(into) { d = near.intersects(above?.pageFrame ?? f) ? PastePlace.shift(c.box, from: c.home, into: f) : nil } else { d = PastePlace.inFrame(c.box, from: c.home, into: f, view: view, chosen: above == nil, still: still) } }
      // Too far away: the view stays, and the layers go on the page in the middle of it.
      if d == nil { if into !== page { into = page; above = nil; d = CGPoint(x: (view.midX - c.box.midX).rounded(), y: (view.midY - c.box.midY).rounded()) } else { d = PastePlace.onPage(c.box, view: view) } }
      let t = CGAffineTransform(translationX: d!.x, y: d!.y); return try c.paste(g, into: into, above: above) { $0.concatenating(t) }
    }
    if Self.refusals == was { follow() }; offerVariables(c)
  }
  /// The view goes along to what was just pasted, when that is near.
  func follow() {
    guard let f = canvas.selectionFrame, PastePlace.near(canvas.visiblePage).intersects(f), let to = Sight.follow(f, from: canvas.origin, zoom: canvas.zoom, room: canvas.bounds.size) else { return }
    canvas.onJump(); canvas.look(from: to.origin, to.zoom) }
  /// Where pictures and words from another app go: into the middle of the selected frame, or of the part of it that is in view. nil when no frame is selected. A frame too far away gives the page.
  func placeChosen() -> (at: CGPoint, home: Node)? {
    guard let g = engine, let page = canvas.page, picked.count == 1, let n = picked.first, g.scene.holds(n), !n.isGroup, g.sync({ g.scene.obstacle(into: n) }) == nil else { return nil }
    let view = canvas.visiblePage, f = n.pageFrame, dot = CGRect(x: f.midX, y: f.midY, width: 0, height: 0); if g.scene.arranges(n) { return PastePlace.near(view).intersects(f) ? (CGPoint(x: f.midX, y: f.midY), n) : (CGPoint(x: view.midX, y: view.midY), page) }
    if let d = PastePlace.inFrame(dot, from: nil, into: f, view: view, chosen: true) { return (CGPoint(x: dot.minX + d.x, y: dot.minY + d.y), n) }; return (CGPoint(x: view.midX, y: view.midY), page) }
  /// After layers were pasted that followed variables this file doesn't have: offers to copy those along. Says too what Figma left out.
  func offerVariables(_ c: Clip) {
    let l = c.takeLost(); guard let g = engine, let v = root else { return }; var say = c.shortWords; if l.isEmpty { if !say.isEmpty { Toast.show(say.joined(separator: ". "), .info, in: v, stay: 12) }; return }
    say.append("This file doesn’t have the variables these layers use")
    Toast.show(say.joined(separator: ". "), .info, in: v, stay: 20, action: ("Copy variables", { [weak self, weak g] in
      guard let self, let g, self.engine === g else { return }
      self.act { g in guard g.scene.canAdopt(l) else { throw Refusal("Those layers aren’t there any more") }; return (try g.scene.adopt(l, g.archive).step, nil) } })) }

  // MARK: Properties of several layers

  func fillMany() {
    let l = picked; guard let g = engine else { return }
    kind.stringValue = "\(l.count) selected"; let own = l.allSatisfy { $0.isLoose }, loose = own && l.allSatisfy { g.scene.hindrance($0) == nil && !g.scene.seated($0) }
    showEye(l.contains { $0.p.visible != false })
    note.stringValue = own ? "Some of these are placed by the frame around them, so they can't be moved by hand." : "Some of these are part of an instance. Their position and size come from the main component."; note.isHidden = loose
    hands.showGaps(loose); lineUp(loose || celled(l), spaces: loose)
    func set(_ k: String, _ on: Bool, _ v: (Node) -> Double) { let f = fields[k]!, a = l.map { Field.text(v($0)) }; f.isEnabled = on; if Set(a).count == 1 { f.value = a[0] } else { f.value = ""; f.isMixed = true } }
    let boxes = l.allSatisfy { Painter.boxes.contains($0.p.type ?? "") && !["SECTION", "ELLIPSE"].contains($0.p.type ?? "") || $0.isShape }, sized = l.allSatisfy(canvas.canResize); inspector.show(l, radius: boxes)
    set("X", loose) { Double($0.framed.tx) }; set("Y", loose) { Double($0.framed.ty) }
    set("Width", sized) { Double($0.p.size?.width ?? 0) }; set("Height", sized) { Double($0.p.size?.height ?? 0) }
    set("Rotation", loose) { angle($0.framed) }; set("Opacity", true) { Double($0.p.opacity ?? 1) * 100 }; set("Radius", boxes) { Double($0.p.radii?.max() ?? 0) }
    if boxes, l.contains(where: { Set($0.p.radii ?? []).count > 1 }), let f = fields["Radius"] { f.value = ""; f.isMixed = true }     // corners that differ say so here, as for one layer
    panel { [self] in
      clearPanel(); showStyles(l)
      sharedPanel(l)
      // "In the right sidebar, click Combine as variants": https://help.figma.com/hc/en-us/articles/360056440594
      if canvas.lead.isEmpty, l.allSatisfy({ n in n.p.type == "SYMBOL" && n.isLoose && n.parent.map { p in !g.sync { g.scene.isVariantSet(p) } } != false }) { inspector.add(Group("Components", [Button("Combine as variants", .secondary, help: "Make these components variants of one component set") { [weak self] in self?.combineVariants() }])) }
      guard l.allSatisfy({ $0.p.type != "SECTION" && !$0.isSlice }) else { inspector.arrange(l, size: nil); helpers.panel(l); return }
      showTexts(l); inspector.arrange(l, size: l.allSatisfy { $0.p.type == "TEXT" } ? textPanel?.box : nil); scaler.show(); if points != nil { pointRows(l[0]) }; manyPaints("Fill", .fills, l.map { $0.p.fills ?? [] }, l); manyPaints("Stroke", .strokes, l.map { $0.p.strokes ?? [] }, l)
      effects(l); modes.fill(l); wireVariables(l); helpers.panel(l); showKnobs(); multi.panel()
      if manyTexts != nil { let b = Button("", icon: "tern.manytexts", .ghost, help: "Multi-edit text (↩)") { [weak self] in self?.editTexts() }; b.identifier = .init("manytexts"); inspector.addAct(b) } }
  }
  private func manyPaints(_ title: String, _ list: PaintList, _ all: [[Paint]], _ l: [Node]) {
    func look(_ p: [Paint]) -> String { p.map { "\($0.type) \($0.visible) \(Field.text(Double($0.opacity * 100))) \($0.blend) \($0.type == 0 ? $0.color.prefix(3).map { Int(($0 * 255).rounded()) } : []) \($0.image ?? "") \($0.stops.count) \($0.stops.map { "\($0)" }) \($0.colorLink ?? 0) \($0.pattern.map { "\($0.source) \($0.kind) \($0.gap) \($0.across) \($0.down)" } ?? "") \($0.scale)" }.joined(separator: "|") }
    let same = Set(all.map(look)).count == 1, first = l[0], ps = all[0]
    let plus = Button("", icon: "plus", .ghost, help: same ? "Add " + title.lowercased() : "Replace with one " + title.lowercased()) { [weak self] in
      self?.change { n in same ? [.paint(list, .add)] : ((list == .fills ? n.p.fills : n.p.strokes) ?? []).indices.reversed().map { .paint(list, .remove($0)) } + [.paint(list, .add)] } }
    var rows: [NSView] = []
    if same { rows = styleRow(l, list) ?? ps.enumerated().reversed().map { paintRow(first, list, $0, $1) } }
    else { let t = label("Click + to replace mixed content", 11); t.lineBreakMode = .byWordWrapping; t.maximumNumberOfLines = 0; t.preferredMaxLayoutWidth = 180; rows = [t] }
    if list == .strokes, all.contains(where: { !$0.isEmpty }), l.allSatisfy({ Painter.boxes.contains($0.p.type ?? "") || $0.p.type == "LINE" || $0.isShape || $0.isWords }) {
      rows += strokeGroup(l)
    }
    if list == .fills { rows += shareOut.fillSwitch(l) }
    let g = Group(title, rows, accessory: styling(list == .fills ? .fill : .stroke, plus)); extra.addArrangedSubview(g); g.widthAnchor.constraint(equalTo: extra.widthAnchor).isActive = true
  }
  /// Turns off what the frame around a single layer decides.
  func limit(_ n: Node) {
    fields["Name"]!.isHidden = true; hands.showGaps(false)
    guard n.isLoose, let g = engine else { return }
    if g.scene.hindrance(n) == nil, g.scene.seated(n) {
      for k in ["X", "Y"] { fields[k]!.isEnabled = false }; lineUp(celled([n])); note.isHidden = false; note.stringValue = "The frame around it sets its position. Drag it, or use the arrow keys, to change the order."; return }
    guard let o = g.scene.hindrance(n) else { return }
    for k in ["X", "Y", "Width", "Height", "Rotation"] { fields[k]!.isEnabled = false }; lineUp(false)
    note.isHidden = false; note.stringValue = o == .combined ? "Part of a boolean group, so it can't be moved yet." : "Its position is set by the frame around it, so it can't be moved by hand."
  }
}

extension LayerList {
  override func selectAll(_ sender: Any?) { if let e = delegate as? Editor { e.selectAll(sender) } }
}
extension Editor {
  /// The fonts of the texts that were just selected are loaded beside everything else, so that the first step of a drag doesn't wait for them.
  func warmFonts() { Later.run("fonts", of: self) { [weak self] in guard let self else { return }; let l = Warmth.fonts(in: picked); guard !l.isEmpty else { return }; DispatchQueue.global(qos: .utility).async { Warmth.load(l) } } }
}
