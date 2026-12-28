import AppKit
import FigCodec

/// Ways around a design: back to an earlier view, the list narrowed to one kind of layer, and links to a layer.
extension Editor {
  private var place: ViewTrail.Place? { canvas.page.map { ViewTrail.Place(page: $0.index, origin: canvas.origin, zoom: canvas.zoom) } }
  /// Call before the view jumps somewhere else, so there is a way back.
  func leaving() { guard ready, complete, !hands.travelling, browser.showing == nil, canvas.only == nil, let s = browser.session, let p = place else { return }; s.places.trail.leave(p, at: CACurrentMediaTime()) }
  func travel(_ way: Int) {
    guard ready, complete, browser.showing == nil, let s = browser.session, let g = engine, let now = place else { return }
    var to = s.places.trail.step(way, from: now); while let t = to, g.scene.pages.firstIndex(of: t.page) == nil { to = s.places.trail.step(way, from: now) }     // a page that was deleted
    guard let to, let i = g.scene.pages.firstIndex(of: to.page) else { NSSound.beep(); return }
    hands.travelling = true; defer { hands.travelling = false }
    if to.page == now.page { canvas.look(from: to.origin, to.zoom) } else { pages.index = i; changePage(i, LastView(page: i, x: to.origin.x, y: to.origin.y, zoom: to.zoom)) } }
  @objc func viewBack() { travel(-1) }
  @objc func viewForward() { travel(1) }

  // MARK: Links

  /// A link that opens this design and shows the layer. It works on this Mac, as the design is a file on it.
  @objc func copyLink() {
    var n = canvas.selected; while let k = n, k.insideInstance { n = k.parent }; link(to: (n ?? canvas.page)?.index) }
  /// To a page, whichever one is open.
  func linkPage(_ i: Int) { link(to: engine.flatMap { g in g.sync { g.scene.pages.indices.contains(i) ? g.scene.pages[i] : nil } }) }
  private func link(to i: Int?, focus: Bool = false) {
    guard let g = engine, let u = url, let l = LayerLink(file: u.standardizedFileURL.path, layer: i.map { k in g.sync { g.scene.guid(of: k) } }, focus: focus).url else { NSSound.beep(); return }
    Share.copy(l.absoluteString); if let r = root { Toast.show("Copied a link that works on this Mac", .done, in: r) } }
  /// To a design alone in the focus view.
  func copyFocusLink(_ n: Node) { link(to: n.index, focus: true) }
  /// Opens the focus view from a link: closing it leads to the list of designs, as there is nothing else to go back to.
  func showFocus(_ id: GUID) {
    guard let g = engine, let (i, p) = g.sync({ g.scene.position(id).flatMap { i in g.scene.climb(i).map { (i, $0.page) } } }) else { say(Refusal("The layer this link was made for is gone")); return }; if !handover.inspecting { handover.choose(1) }; focusBoard.open(i, page: p, from: .list) }
  func go(link l: LayerLink) {
    let name = (l.file as NSString).lastPathComponent, all = Desk.sessions.map(\.session)
    // A design that was moved can still be found when it is open.
    if let s = all.first(where: { $0.url.standardizedFileURL.path == l.file }) ?? (FileManager.default.fileExists(atPath: l.file) ? nil : all.first { $0.url.lastPathComponent == name }) { browser.open(s.url) }
    else if FileManager.default.fileExists(atPath: l.file) { browser.open(URL(fileURLWithPath: l.file)) }
    else { say(Refusal("“\(name)” isn't where the link says")); return }
    // It may be open in another window, which is in front now.
    guard let id = l.layer, let e = Desk.front, let s = e.browser.session else { return }
    if l.focus { if s.engine != nil, e.engine === s.engine, e.complete { e.showFocus(id) } else { let was = s.then; s.then = { [weak e] in was?(); DispatchQueue.main.async { e?.showFocus(id) } } }; return }
    if s.engine != nil, e.engine === s.engine { e.land(id); if l.plays { e.play(from: id) } } else { s.linked = id; if l.plays { let was = s.then; s.then = { [weak e] in was?(); DispatchQueue.main.async { e?.play(from: id) } } } } }
  /// Shows a layer by its id, on whatever page it is, as large as fits. In Figma a link does the same.
  func land(_ id: GUID) {
    guard let g = engine else { return }; let way = g.sync { g.scene.position(id).flatMap(g.scene.climb) }
    guard let way else { say(Refusal("The layer this link was made for is gone")); return }; let path = Array(way.chain.reversed().dropFirst())
    if path.isEmpty { if way.page != pageIndex { pages.index = way.page; changePage(way.page) } } else { open(page: way.page, g, path, close: true) } }
}

/// The button that narrows the list to one kind of layer.
extension Hands {
  static let kinds: [(LayerKind, String, String)] = [(.frame, "Frames", "square.dashed"), (.group, "Groups", "rectangle.on.rectangle.square"), (.section, "Sections", "rectangle.dashed"), (.component, "Components", "shippingbox.fill"), (.instance, "Instances", "shippingbox"), (.text, "Text", "character"), (.image, "Images", "photo"), (.shape, "Shapes", "square.on.circle")]
  func makeSieve() -> Button { Button("", icon: "line.3.horizontal.decrease", .ghost, size: .compact, help: "Show one kind of layer") { [weak self] in self?.chooseKind() } }
  private func chooseKind() {
    let e = editor; guard e.ready, e.engine != nil else { return }; func set(_ k: LayerKind?) { kind = k; e.find(e.search.value) }
    MenuList.show([MenuEntry("Everything", icon: "list.bullet", checked: kind == nil) { set(nil) }, .separator] + Self.kinds.map { k, t, i in MenuEntry(t, icon: i, checked: kind == k) { set(k) } }, from: sieve.bounds, in: sieve) }
  /// Looks through the records of the page beside the window, then shows what was found.
  func sift(_ words: String) {
    guard let k = kind, let g = editor.engine, let p = editor.canvas.page else { return }; sifting += 1; let turn = sifting
    DispatchQueue.global(qos: .userInitiated).async { [weak self] in let r = g.sync { g.scene.sift(p, k, words) }
      DispatchQueue.main.async { guard let self, turn == self.sifting, self.kind == k, self.editor.engine === g, self.editor.canvas.page === p else { return }
        // `found` is back to front, like the layers themselves.
        self.editor.found = r.nodes; self.editor.layers.reloadData(); self.editor.showCount(); if r.total > r.nodes.count { self.editor.count.stringValue = "\(r.nodes.count) of \(r.total)" }
        self.editor.reveal(self.editor.canvas.selected) } } }
}
