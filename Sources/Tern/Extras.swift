import AppKit
import FigCodec

/// What can be shown over the design besides the layers: the designer's notes, layout grids, and rulers with guides.
/// Looking at them changes nothing. While all of it is off, moving the canvas costs one question, and nothing is ever read from the file.
final class Extras: NSObject, NSMenuItemValidation {
  unowned let editor: Editor
  private(set) var notes: Bool, grids: Bool, rulers: Bool
  var on: Bool { notes || grids || rulers }
  /// What the open page has, once it has been read.
  private(set) var found = PageExtras(), page: Node?
  private var passed: ExtraIndex?, ticket = 0, turn = 0, asked: String?
  /// The file `passed` is about. Held weakly: another file can get the memory of a closed one.
  private weak var passedFor: Engine?
  private let queue = DispatchQueue(label: "fugma.extras", qos: .userInitiated), sheet = GridSheet()
  private(set) var view: ExtrasView?, list: NotesPanel?
  /// Told when the notes of the page were read again, or are hidden.
  var reread: () -> Void = {}
  /// A note being written that is not in the design yet, and which grid is open in the panel.
  var draft: (layer: Int, note: LayerNote)?, open: Int?
  /// Milliseconds: the last reading, and every drawing since they were last looked at. For tests.
  private(set) var readTime = 0.0; var drawTimes: [Double] = [], worst = (whole: 0.0, busy: 0.0)
  /// Time this thread itself worked, without the time other programs took.
  static var busy: Double { Double(clock_gettime_nsec_np(CLOCK_THREAD_CPUTIME_ID)) / 1e6 }
  func took(_ from: Double, _ busy: Double) { let t = (CACurrentMediaTime() - from) * 1000; if t > worst.whole { worst = (t, Self.busy - busy) }; if drawTimes.count > 20_000 { drawTimes.removeFirst(10_000) }; drawTimes.append(t) }

  /// Only the notes of one category, for each open file until it is closed. nil shows all.
  private let sieves = NSMapTable<Engine, NSNumber>.weakToStrongObjects(); private(set) var kinds: [NoteCategory] = []
  var only: GUID? { editor.engine.flatMap { sieves.object(forKey: $0)?.uint64Value } }
  func show(only g: GUID?) { guard let e = editor.engine else { return }; sieves.setObject(g.map(NSNumber.init(value:)), forKey: e); if !notes { set(.notes, true) }; changed() }
  private static func sieved(_ l: [LayerNote], _ g: GUID?) -> [LayerNote] { g == nil ? l : l.filter { $0.category == g } }
  /// All categories, and each one that notes of this file can have.
  func sieveMenu() -> [MenuEntry] {
    guard let g = editor.engine else { return [] }; let now = only, l = g.sync { g.scene.noteCategories() }.filter { $0.id != nil }
    return [MenuEntry("All categories", checked: now == nil) { [weak self] in self?.show(only: nil) }] + l.map { k in var m = MenuEntry(k.name, checked: k.id == now) { [weak self] in self?.show(only: k.id) }; m.swatch = k.shade; return m } }

  init(_ e: Editor) {
    editor = e; let s = Share.store; notes = s.bool(forKey: "showsNotes"); grids = s.bool(forKey: "showsGrids"); rulers = s.bool(forKey: "showsRulers"); super.init()
    let was = e.canvas.onOverlay; e.canvas.onOverlay = { [weak self] in was(); if let self, self.on { self.follow() } }
    e.canvas.guideEdges = { [weak self] in self?.edges() }
  }
  enum Kind: String { case notes = "showsNotes", grids = "showsGrids", rulers = "showsRulers" }
  func set(_ k: Kind, _ v: Bool, tell: Bool = false) {
    switch k { case .notes: notes = v; case .grids: grids = v; case .rulers: rulers = v }
    Share.store.set(v, forKey: k.rawValue); turn += 1; if !rulers { view?.drop() }
    if on { page = editor.canvas.page; asked = tell && v && k != .rulers ? (k == .notes ? "No annotations on this page" : "No layout guides on this page") : nil; read(); follow() } else { ticket += 1; found = PageExtras(); page = nil; sheet.clear(); view?.removeFromSuperview(); view = nil; reread() }
  }
  func flip(_ k: Kind) { set(k, !(k == .notes ? notes : k == .grids ? grids : rulers), tell: true) }

  // MARK: Reading
  /// Something in the design changed, or another tab came up.
  func changed() { guard on || list != nil else { return }; NSObject.cancelPreviousPerformRequests(withTarget: self, selector: #selector(again), object: nil); perform(#selector(again), with: nil, afterDelay: 0, inModes: [.common]) }
  @objc private func again() { if on { read() }; if list != nil { readList() } }
  /// The index of the open file. Made once, away from the main thread.
  private func pass(_ g: Engine) -> ExtraIndex { if let p = passed, passedFor === g { return p }; let i = ExtraIndex(g.scene); passed = i; passedFor = g; return i }     // only on `queue`
  private func read() {
    ticket += 1; let t = ticket; guard let g = editor.engine, let p = editor.canvas.page else { found = PageExtras(); turn += 1; return }
    let i = p.index, n = notes, r = grids, l = rulers, only = only
    queue.async { [weak self] in
      guard let self else { return }; let from = CACurrentMediaTime(), x = self.pass(g); var out = g.shared { pause in g.scene.extras(page: i, x, notes: n, grids: r, guides: l) { _ = pause() } }; if only != nil { out.marks = out.marks.compactMap { m in let k = Self.sieved(m.notes, only); return k.isEmpty ? nil : .init(layer: m.layer, box: m.box, notes: k) } }; let took = (CACurrentMediaTime() - from) * 1000
      DispatchQueue.main.async {
        guard self.ticket == t, self.page === p else { return }; self.readTime = took; self.found = out; self.sheet.found = out.grids; self.turn += 1; self.view?.settle(); defer { self.reread() }
        if let a = self.asked, a.contains("notes") ? out.marks.isEmpty : out.grids.isEmpty, let v = self.editor.root { Toast.show(a, .info, in: v) }; self.asked = nil; self.follow() } }
  }

  // MARK: Drawing
  private struct Look: Equatable { let origin: CGPoint, zoom: CGFloat, size: CGSize, turn: Int, hidden: Bool, picked: ObjectIdentifier?, frame: CGRect? }
  private var last: Look?
  func redraw() { turn += 1; if on { follow() } }
  /// Called whenever the canvas moves, or shows or selects something else.
  private func follow() {
    let from = CACurrentMediaTime(), work = Self.busy, c = editor.canvas
    if c.page !== page { page = c.page; found = PageExtras(); sheet.found = []; turn += 1; view?.drop(); read() }
    let away = c.only != nil || editor.browser.showing != nil || Comparison.current?.showsOld == true || c.page == nil
    let now = Look(origin: c.origin, zoom: c.zoom, size: c.bounds.size, turn: turn, hidden: away, picked: c.selected.map(ObjectIdentifier.init), frame: rulers ? c.selectionFrame : nil); if now == last { return }; last = now
    if sheet.root.superlayer == nil { c.layer?.insertSublayer(sheet.root, above: c.names.root) }     // under the selection
    if view == nil, notes || rulers { let v = ExtrasView(self); view = v; c.addSubview(v) }
    CATransaction.begin(); CATransaction.setDisableActions(true)
    if away || !grids { sheet.clear() } else { sheet.draw(origin: c.origin, zoom: c.zoom, bounds: c.bounds) }
    view?.isHidden = away || !(notes || rulers); if !away { view?.show() }
    CATransaction.commit(); took(from, work)
  }
  /// Guides that moving layers line up with. Only those in view, like everything else they line up with.
  private func edges() -> (x: [CGFloat], y: [CGFloat]) {
    guard rulers || grids else { return ([], []) }; let v = editor.canvas.visiblePage; var x: [CGFloat] = [], y: [CGFloat] = []
    if grids { // the columns and rows of the frames around what is moved
      var home = Set<Int>(), k = editor.canvas.selected?.parent; while let q = k { home.insert(q.index); k = q.parent }
      for g in found.grids where home.isEmpty || home.contains(g.layer) { let s = g.edges(); x += s.x.filter { $0 >= v.minX && $0 <= v.maxX }; y += s.y.filter { $0 >= v.minY && $0 <= v.maxY } } }
    if rulers { for l in found.lines where l.frame.map(v.intersects) ?? true { let p = l.place; if l.guide.upright { if p >= v.minX, p <= v.maxX { x.append(p) } } else if p >= v.minY, p <= v.maxY { y.append(p) } } }
    return (x, y) }

  // MARK: Going to a layer
  /// A layer of the open page by its record.
  func layer(_ i: Int) -> Node? {
    guard let g = editor.engine, let p = editor.canvas.page else { return nil }
    let way: [Int]? = g.sync { g.scene.climb(i)?.chain.dropLast().reversed() }; guard let way, !way.isEmpty else { return nil }
    return g.peek { Session.find(way, in: p, $0) }.flatMap { $0.index == i ? $0 : nil } }

  // MARK: The list of all notes
  func toggleList() {
    if let l = list { list = nil; l.removeFromSuperview(); editor.leftSide.isHidden = false; return }
    guard editor.ready, editor.engine != nil, let root = editor.root, editor.browser.showing == nil, editor.browser.player == nil else { NSSound.beep(); return }
    Comparison.current?.close(); editor.focusBoard.close(); editor.endTrial(); editor.browser.wide()
    let l = NotesPanel(), c = editor.canvas; list = l; l.translatesAutoresizingMaskIntoConstraints = false; root.addSubview(l)
    NSLayoutConstraint.activate([l.topAnchor.constraint(equalTo: c.topAnchor), l.bottomAnchor.constraint(equalTo: c.bottomAnchor), l.widthAnchor.constraint(equalTo: editor.leftSide.widthAnchor), l.trailingAnchor.constraint(equalTo: c.leadingAnchor, constant: -1)])
    editor.leftSide.isHidden = true; l.close = { [weak self] in self?.toggleList() }; l.go = { [weak self] n in self?.editor.browser.visit(n.layer) }; root.layoutSubtreeIfNeeded(); if !notes { set(.notes, true) }; readList()
  }
  private func readList() {
    guard let l = list else { return }; guard let g = editor.engine else { toggleList(); return }; let only = only
    queue.async { [weak self] in guard let self else { return }; let x = self.pass(g); let (all, kinds, pages) = g.shared { pause in (g.scene.allNotes(x) { _ = pause() }, g.scene.noteCategories(), g.scene.pages.map(g.scene.title)) }
      DispatchQueue.main.async { if self.list === l, self.editor.engine === g { l.show(only == nil ? all : all.compactMap { y in let k = Self.sieved(y.notes, only); return k.isEmpty ? nil : NotedLayer(layer: y.layer, page: y.page, title: y.title, notes: k) }, kinds, pages, only: only.flatMap { o in kinds.first { $0.id == o }?.name }) } } }
  }

  // MARK: Menu and keys
  /// Under the items of the View menu.
  static func add(to bar: NSMenu, _ e: Editor) {
    guard let m = bar.items.first(where: { $0.submenu?.title == "View" })?.submenu else { return }; let x = e.extras; m.addItem(.separator())
    for (t, a, k) in [("Annotations", #selector(Extras.flipNotes), ""), ("All annotations", #selector(Extras.flipList), ""), ("Layout guides", #selector(Extras.flipGrids), ""), ("Rulers", #selector(Extras.flipRulers), "")] {
      let i = NSMenuItem(title: t, action: a, keyEquivalent: k); i.keyEquivalentModifierMask = .control; i.target = x; m.addItem(i) } }
  @objc func flipNotes() { flip(.notes) }
  @objc func flipGrids() { flip(.grids) }
  @objc func flipRulers() { flip(.rulers) }
  @objc func flipList() { toggleList() }
  func validateMenuItem(_ i: NSMenuItem) -> Bool {
    switch i.action { case #selector(flipNotes): i.state = notes ? .on : .off; case #selector(flipGrids): i.state = grids ? .on : .off; case #selector(flipRulers): i.state = rulers ? .on : .off; default: i.state = list == nil ? .off : .on }
    return editor.ready && editor.engine != nil && editor.browser.player == nil && editor.browser.showing == nil }
  /// Keys on the canvas, before the tools get them: R alone draws rectangles.
  func key(_ e: NSEvent) -> Bool {
    let f = e.modifierFlags.intersection([.command, .option, .control, .shift]), c = e.charactersIgnoringModifiers?.lowercased() ?? ""
    if f == .shift, c == "r" { flip(.rulers); return true }
    if f == .control, c == "g" { flip(.grids); return true }
    if f == .control, c == "n" { flip(.notes); return true }
    if f.isEmpty, let v = view { if e.keyCode == 53, v.stop() { return true }; if [51, 117].contains(e.keyCode), v.deletePicked() { return true } }
    if f.isEmpty || f == .shift, (123...126).contains(e.keyCode), let v = view { let s: CGFloat = CGFloat(f == .shift ? Prefs.step : Prefs.small); if v.nudge(e.keyCode == 123 ? -s : e.keyCode == 124 ? s : 0, e.keyCode == 126 ? -s : e.keyCode == 125 ? s : 0) { return true } }
    return false }

  // MARK: Changes, each one undo step
  func change(_ n: Node, _ c: NoteChange, file preset: String? = nil) {
    if !notes, case .add = c { set(.notes, true) }
    editor.focusBoard.writes { editor.act { g in
      guard let preset else { return (try g.scene.change(notes: n, c), nil) }
      return (try g.scene.recorded { let id = try g.scene.adopt(category: preset)
        switch c { case .add(var v): v.category = id; _ = try g.scene.change(notes: n, .add(v)); case .set(let i, var v): v.category = id; _ = try g.scene.change(notes: n, .set(i, v)); case .remove: _ = try g.scene.change(notes: n, c) } }, nil) } } }
  func change(_ n: Node, _ c: GridChange) { if !grids { set(.grids, true) }; editor.act { g in (try g.scene.change(grids: n, c), nil) } }
  /// How many guides a page or a frame has. The next one gets this number.
  func guides(of owner: Int) -> Int { guard let g = editor.engine else { return 0 }; return g.sync { (try? g.scene.guideCount(owner)) ?? 0 } }
  /// Takes several away in one step, the last ones first, so the numbers of the others still hold.
  func remove(_ l: [PageExtras.Line]) { editor.act { g in (try g.scene.recorded { for x in l.sorted(by: { ($0.owner, $0.at) > ($1.owner, $1.at) }) { _ = try g.scene.change(guides: x.owner, .remove(x.at)) } }, nil) } }
  func change(_ owner: Int, _ c: GuideChange) { editor.act { g in (try g.scene.change(guides: owner, c), nil) } }
}
extension PageExtras.Line {
  /// Where it is on the page.
  var place: CGFloat { guide.at + (frame.map { guide.upright ? $0.minX : $0.minY } ?? 0) } }

/// Draws layout grids over the design. Only the part in view, so a page full of them costs no more than what can be seen.
private final class GridSheet {
  let root = CALayer(); private var shapes: [CAShapeLayer] = [], used = 0
  private struct Placed { let g: PageExtras.Grid, box: CGRect, back: CGAffineTransform }
  private var placed: [Placed] = []
  var found: [PageExtras.Grid] = [] { didSet { placed = found.compactMap { g in let t = g.toPage; guard abs(t.a * t.d - t.b * t.c) > 1e-9 else { return nil }
    return Placed(g: g, box: CGRect(origin: .zero, size: g.size).applying(t).intersection(g.seen), back: t.inverted()) } } }
  init() { root.actions = ["position": NSNull(), "bounds": NSNull(), "sublayers": NSNull(), "hidden": NSNull()]; root.anchorPoint = .zero }
  func clear() { for l in shapes.prefix(used) { l.path = nil; l.isHidden = true }; used = 0 }

  private struct Key: Hashable { let at: Int, color: [CGFloat] }
  func draw(origin o: CGPoint, zoom z: CGFloat, bounds: CGRect) {
    let view = CGRect(x: o.x, y: o.y, width: bounds.width / z, height: bounds.height / z), toScreen = CGAffineTransform(a: z, b: 0, c: 0, d: z, tx: -o.x * z, ty: -o.y * z)
    // One shape for each colour, and one more where two grids of a frame lie over each other.
    var paths: [Key: CGMutablePath] = [:], order: [Key] = []
    for p in placed where p.box.intersects(view) && max(p.box.width, p.box.height) * z > 8 {
      let g = p.g, t = g.toPage.concatenating(toScreen), k = hypot(t.a, t.b), down = hypot(t.c, t.d), part = view.intersection(p.box).applying(p.back).intersection(CGRect(origin: .zero, size: g.size)); guard !part.isNull else { continue }
      for (i, l) in g.grids.enumerated() where l.color[3] > 0 {
        let key = Key(at: i, color: l.color), path = paths[key] ?? { let q = CGMutablePath(); paths[key] = q; order.append(key); return q }()
        switch l.shape {
        case .columns: for s in l.strips(g.size.width) { let r = CGRect(x: s.at, y: part.minY, width: s.size, height: part.height).intersection(part); if !r.isEmpty { path.addRect(r, transform: t) } }
        case .rows: for s in l.strips(g.size.height) { let r = CGRect(x: part.minX, y: s.at, width: part.width, height: s.size).intersection(part); if !r.isEmpty { path.addRect(r, transform: t) } }
        case .squares:
          // Lines a point wide at any zoom. Closer together than this they would only be a grey cloud.
          guard l.size > 0, l.size * min(k, down) >= 4 else { continue }
          let straight = abs(t.b) < 1e-6 && abs(t.c) < 1e-6 && t.a > 0 && t.d > 0; func whole(_ v: CGFloat) -> CGFloat { (v * 2).rounded() / 2 }
          var n = max(1, ceil(part.minX / l.size)); while n * l.size < min(part.maxX, g.size.width - 1e-3) { let r = CGRect(x: n * l.size, y: part.minY, width: 1 / k, height: part.height); n += 1
            if straight { var q = r.applying(t); q.origin.x = whole(q.minX); q.size.width = 1; path.addRect(q) } else { path.addRect(r, transform: t) } }
          n = max(1, ceil(part.minY / l.size)); while n * l.size < min(part.maxY, g.size.height - 1e-3) { let r = CGRect(x: part.minX, y: n * l.size, width: part.width, height: 1 / down); n += 1
            if straight { var q = r.applying(t); q.origin.y = whole(q.minY); q.size.height = 1; path.addRect(q) } else { path.addRect(r, transform: t) } } } } }
    while shapes.count < order.count { let l = CAShapeLayer(); l.actions = ["path": NSNull(), "hidden": NSNull(), "fillColor": NSNull()]; shapes.append(l); root.addSublayer(l) }
    for (l, k) in zip(shapes, order) { l.path = paths[k]; l.fillColor = NSColor(k.color).cgColor; l.isHidden = false }
    for l in shapes.prefix(used).dropFirst(order.count) { l.path = nil; l.isHidden = true }; used = order.count
  }
}
