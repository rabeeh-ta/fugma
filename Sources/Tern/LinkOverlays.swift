import AppKit
import FigCodec

/// Overlays in the prototype tab: which frames open over another one, their sign beside them, and the place of one that is set by hand.
/// https://help.figma.com/hc/en-us/articles/360039818254
extension LinkMode {
  /// Looks through the records of the page, beside the window and a moment after the last change.
  func seekOverlays() {
    guard on, let g = editor.engine, let page = editor.canvas.page else { return }; let now = OverlayNote(page: page.index, turn: g.scene.doc.turn); guard overlaysAt != now else { return }
    let first = overlaysAt?.page != now.page; overlaysAt = now; if first { overlays = [:] }
    DispatchQueue.main.asyncAfter(deadline: .now() + (first ? 0 : 0.25)) { [weak self] in guard let self, on, overlaysAt == now, editor.engine === g else { return }
      g.aside { let l = g.scene.overlayUses(now.page) { g.breathe() }
        DispatchQueue.main.async { [weak self] in guard let self, on, overlaysAt == now, editor.engine === g else { return }
          let i = editor.picked.count == 1 ? editor.picked[0].index : -1, other = (overlays[i] == nil) != (l[i] == nil); overlays = l; arrows.place(); if other { refill() } } } } }
  /// The sign of a frame was clicked: its settings are in the panel, and ⌫ means the interactions that open it instead of the frame.
  func choose(overlay i: Int) {
    guard let t = tops().first(where: { $0.index == i }) else { return }; picks = []; signed = i; editor.canvas.select([t]); editor.reveal(t); editor.fill(t); signed = i; arrows.place() }
  /// Takes away every interaction of the page that opens this frame over another one. The frame stays.
  func remove(overlay i: Int) {
    guard let g = editor.engine, let page = editor.canvas.page else { return }; signed = nil
    let l: [LinkSeat] = g.sync {
      var out: [LinkSeat] = []
      for k in g.scene.overlayUses(page.index)[i] ?? [] {
        guard let n = Self.made(k, g.scene, page) else { continue }; var todo = [n], left = 5000
        while let q = todo.popLast(), left > 0 { left -= 1; for x in g.scene.ownLinks(q) where !x.steps(over: i).isEmpty { out.append(LinkSeat(q, x.id)) }; if n.p.type == "INSTANCE" { todo += q.children } } }
      return out }
    guard !l.isEmpty else { editor.say(Refusal("A main component opens this overlay. Change the interaction there")); return }
    change(l) { _, x in guard let x else { return [] }; let k = x.steps(over: i); return k.count == x.steps.count ? [.remove] : k.reversed().map { .removeStep($0) } } }
  /// The layer of a record, made when it isn't there yet.
  private static func made(_ i: Int, _ s: Scene, _ page: Node) -> Node? {
    var way = [i], k = i; while way.count < 200, let p = s.parent(k), p != page.index { way.insert(p, at: 0); k = p }; var n = page; for w in way { guard let c = n.children.first(where: { $0.index == w }) else { return nil }; n = c }; return n }

  // MARK: By hand
  /// The overlay of the chosen connection, when its place is set by hand. Asked for whenever the panel is filled.
  func seekPlace(_ g: Engine) {
    var out: LinkArrows.Placing?; defer { arrows.placing = out; arrows.showPlacing() }; guard picks.count == 1, let x = live(g).first else { return }
    for (k, s) in x.item.steps.enumerated() { guard case .does(let a) = s, case .over = a.kind, let t = tops().first(where: { $0.index == a.target }), g.sync({ g.scene.playTraits(t).place }) == 7 else { continue }
      out = LinkArrows.Placing(from: x.node, frame: t, step: k, offset: a.offset ?? .zero, turn: g.scene.doc.turn); return } }
  func place(_ p: LinkArrows.Placing, at o: CGPoint) {
    change(picks) { _, i in guard let i, i.steps.indices.contains(p.step), case .does(var a) = i.steps[p.step] else { return [] }; a.offset = CGPoint(x: o.x.rounded(), y: o.y.rounded()); return [.step(p.step, a)] } }
}
/// The page and the state of the file that overlays were looked for in.
struct OverlayNote: Equatable { let page: Int, turn: Int }

extension LinkArrows {
  /// An overlay that stands where somebody put it: beside `from`, moved by `offset`.
  struct Placing { let from: Node, frame: Node, step: Int, offset: CGPoint, turn: Int }
  /// Where it is on the page, also while it is dragged.
  private var standing: CGRect? {
    guard let p = placing, let z = p.frame.p.size else { return nil }; var o = p.offset; if let d = drag, case .place = d.what { let a = page(d.from); o = CGPoint(x: (o.x + d.at.x - a.x).rounded(), y: (o.y + d.at.y - a.y).rounded()) }
    let f = p.from.pageFrame.origin; return CGRect(x: f.x + o.x, y: f.y + o.y, width: z.width, height: z.height) }
  func onOverlay(_ p: CGPoint) -> Bool { standing.map { canvas.screen($0).contains(p) } ?? false }
  /// Its picture over the screen it opens on.
  func showPlacing() {
    guard let r = standing, let p = placing else { ghost.isHidden = true; return }
    CATransaction.begin(); CATransaction.setDisableActions(true); ghost.isHidden = false; ghost.frame = canvas.screen(r); ghost.borderColor = effectiveAppearance.resolve(UI.accent).cgColor; ghost.borderWidth = 1.5; CATransaction.commit()
    guard let g = canvas.engine, pictured?.frame != p.frame.index || pictured?.turn != p.turn else { return }; if pictured?.frame != p.frame.index { ghost.contents = nil }; pictured = (p.frame.index, p.turn); let n = p.frame, k = min(2, 1600 / max(r.width, r.height, 1))
    g.aside { [weak self] in let im = g.second.picture(n, scale: k); DispatchQueue.main.async { guard let self, self.pictured?.frame == n.index, self.pictured?.turn == p.turn else { return }; CATransaction.begin(); CATransaction.setDisableActions(true); self.ghost.contents = im; CATransaction.commit() } } }
  /// The drag ended. `nil` when it didn't move.
  func putDown() { guard let p = placing, let r = standing else { return }; let f = p.from.pageFrame.origin; mode?.place(p, at: CGPoint(x: r.minX - f.x, y: r.minY - f.y)) }

  // MARK: Signs
  /// A blue sign beside every frame that opens as an overlay, under the name of its flow.
  func signs(_ l: [(screen: Int, frame: CGRect, below: Bool)]) {
    while signTiles.count < l.count { let s = CALayer(); s.bounds = CGRect(x: 0, y: 0, width: 16, height: 16); s.actions = ["position": NSNull(), "contents": NSNull(), "hidden": NSNull()]; layer!.insertSublayer(s, below: disc); signTiles.append((s, -1)) }
    for i in signTiles.indices { guard i < l.count else { signTiles[i].layer.isHidden = true; signTiles[i].screen = -1; continue }
      let f = l[i].frame, s = signTiles[i].layer; signTiles[i].screen = l[i].screen; s.isHidden = false; s.position = CGPoint(x: (f.minX - 16).rounded(), y: (f.minY + 8 + (l[i].below ? 28 : 0)).rounded()); s.contents = image("square.on.square", mode?.signed == l[i].screen || canvas.selection.contains { $0.index == l[i].screen }) } }
  func sign(at p: CGPoint) -> Int? { signTiles.first { $0.screen >= 0 && !$0.layer.isHidden && $0.layer.frame.insetBy(dx: -4, dy: -4).contains(p) }?.screen }

  // MARK: Matching layers
  /// The layers that match the one under the pointer in other frames light up, as in Figma. https://help.figma.com/hc/en-us/articles/21523793229463
  func seekKin(_ n: Node?) {
    kinTurn += 1; let t = kinTurn; if !kin.isEmpty { kin = []; showKin() }; guard let n, let g = canvas.engine, usable() else { return }
    Self.kinQueue.asyncAfter(deadline: .now() + 0.12) { [weak self] in guard let self, self.kinTurn == t else { return }; let l = g.shared { pause in g.scene.canMatch([n]) ? g.scene.matching([n]) { _ = pause() } : [] }
      DispatchQueue.main.async { guard self.kinTurn == t, self.mode?.on == true else { return }; self.kin = l.filter { $0 !== n }.prefix(500).map { WeakNode($0) }; self.showKin() } } }
  func showKin() {
    let p = CGMutablePath(); for n in kin.compactMap(\.node) { let f = canvas.screen(n.pageFrame); if f.intersects(bounds) { p.addRect(f) } }
    CATransaction.begin(); CATransaction.setDisableActions(true); kinLine.path = p.isEmpty ? nil : p; kinLine.strokeColor = effectiveAppearance.resolve(UI.accent).withAlphaComponent(0.6).cgColor; CATransaction.commit() }
  private static let kinQueue = DispatchQueue(label: "fugma.kin", qos: .utility)
}
struct WeakNode { weak var node: Node?; init(_ n: Node) { node = n } }
