import AppKit
import FigCodec

/// One design alone in the middle: to look at it, to measure, to read its layers in Inspect, and to try other sizes and modes on it. It shows a copy, so nothing that is tried is in the design.
final class FocusView: NSView {
  static let head: CGFloat = 48, side: CGFloat = 240, foot: CGFloat = 40
  private unowned let board: FocusBoard, editor: Editor; let design: Int; private(set) weak var home: Engine?; private let from: FocusBoard.From
  let canvas = Canvas(frame: .zero); private let bench = Bench(), layers: FocusLayers, bar = FocusBar(), across: FocusHandle, down: FocusHandle, dots = FocusDots(), note = label("", 11)
  private var beside: Engine?, alone: FocusDesign?; private(set) var look: FocusDesign.Look?
  /// The ways from the design to the layers that are picked. The design itself is an empty way, and nothing at all is no way.
  private(set) var picked: [[Int]], tries: FocusDesign.Tries
  private var wanted: FocusDesign.Tries?, busy = false, late = false, seen = -1, turn = 0, first = true, begun: FocusBoard.Stay, pulled: (wide: Bool, from: CGFloat, now: CGFloat)?, under: [NSView] = [], notes: [(way: [Int], mark: PageExtras.Mark)] = [], badge: StatusTag!, over = false
  private let title = label("", 11, UI.ink, .semibold), back: Button; private var finish: Button!, more: Button!, shut: Button!
  /// Milliseconds until the design was there, until it was drawn, and for the slowest try, and what the main thread did for it at most. For tests.
  private(set) var times: [Double] = [], slowest = 0.0, work = (whole: 0.0, busy: 0.0); private var started = CACurrentMediaTime()
  override var isFlipped: Bool { true }

  init(_ b: FocusBoard, _ e: Editor, _ s: FocusBoard.Stay, _ g: Engine) {
    board = b; editor = e; design = s.design; home = g; from = s.from; picked = s.picked; tries = s.tries; begun = s; layers = FocusLayers(e)
    weak var me: FocusView?; back = Button("See all ready for dev", icon: "chevron.left", .ghost, help: "Go to the list of designs") { me?.board.close(.list) }
    across = FocusHandle(across: true) { me?.pull($0, $1) }; down = FocusHandle(across: false) { me?.pull($0, $1) }; super.init(frame: .zero); me = self; fill(UI.panel); setAccessibilityElement(true); setAccessibilityRole(.group); setAccessibilityLabel("Focus view")
    finish = Button("Mark as completed", .secondary) { me?.mark() }; shut = Button("", icon: "xmark", .ghost, help: "Close (Esc)") { me?.board.close(.back) }
    more = Button("", icon: "ellipsis", .ghost, help: "More") { me?.options() }; badge = StatusTag { t in if let v = me, let n = v.node { v.editor.pressMark(n, t) } }; badge.keyed = true
    title.lineBreakMode = .byTruncatingTail; note.alignment = .center; note.isHidden = true
    canvas.inspecting = true; canvas.names.hidden = true; canvas.budget = 72; canvas.onSelect = { _ in me?.chose() }; canvas.onEscape = { me?.escape(); return true }; canvas.menuFor = { _ in me?.rightMenu() ?? NSMenu() }; canvas.emptyMenu = { me?.rightMenu() }
    canvas.onView = { me?.moved(); me?.place(); me?.editor.showStatus() }; canvas.onSharp = { me?.sharp() }; canvas.covered = { p in me?.covers(p) ?? false }; dots.press = { me?.read($0, $1) }
    layers.pick = { l in me?.pick(l, by: .list) }; layers.aim = { n in if let v = me { v.canvas.hover(n.flatMap { v.way(of: $0) }.flatMap(v.shown)) } }; layers.isHidden = true
    bar.sized = { d, v in me?.resize(d == 0, v) }; bar.modes = { me?.modes() ?? [] }; bar.reset = { me?.attempt(.init()) }; bar.annotate = { me?.annotate() }
    for v in [canvas, dots, note, across, down, layers, bar, back, title, badge!, finish!, more!, shut!] as [NSView] { addSubview(v) }; across.isHidden = true; down.isHidden = true }
  required init?(coder: NSCoder) { nil }

  func start() {
    // What lies under it is out of reach, for a screen reader too.
    under = superview?.subviews.filter { $0 !== self && !$0.isAccessibilityHidden() && frame.contains($0.frame) } ?? []; under.forEach { $0.setAccessibilityHidden(true) }; editor.extras.reread = { [weak self] in self?.gather() }; needsLayout = true; layoutSubtreeIfNeeded(); load() }
  func stop() { coming?.cancel(); under.forEach { $0.setAccessibilityHidden(false) }; editor.extras.reread = {}; layers.drop(); bench.stop(); canvas.reset(); canvas.page = nil; canvas.engine = nil; let x = beside; beside = nil; alone = nil; x?.stop() }

  // MARK: The design
  /// Reads it from the file as it is now. What was drawn stays until the new one is there.
  private func load() {
    guard let g = home else { return }; seen = editor.revision; turn += 1; started = CACurrentMediaTime(); let mine = turn, i = design, t = tries, b = bench, w = picked; fillHead()
    b.add { [weak self] in
      let x = Engine(beside: g); var d: FocusDesign?, l: FocusDesign.Look?, n: [Node?] = [], wrong = "This design can’t be shown"
      do { try x.sync { let k = try FocusDesign(x, i); d = k; l = try (try? k.look(t)) ?? k.look(); n = l.map { l in w.map { Self.find($0, l.root) { $0.children } } } ?? [] } } catch { wrong = (error as? Refusal)?.message ?? wrong }
      let made = d, got = l, nodes = n, say = wrong
      DispatchQueue.main.async { guard let self, self.turn == mine, self.board.view === self else { x.stop(); return }; let t0 = CACurrentMediaTime(), b0 = Extras.busy; if self.times.isEmpty { self.times = [(t0 - self.started) * 1000] }
        guard let made, let got else { x.stop(); self.note.stringValue = say; self.note.isHidden = false; if !self.first { self.board.close(.back) }; return }
        let was = self.beside; self.beside = x; self.alone = made; self.busy = false; self.show(got, w, nodes); was?.stop(); self.next(); self.worked(t0, b0) }
      // Which modes there are takes longer in a large design, so it is found in an engine of its own while this one draws.
      guard let made, got != nil, made.sets == nil, !b.isOver else { return }; let y = Engine(beside: g), c = y.sync { FocusDesign.choices(y, i) }; y.stop(); made.know(c)
      DispatchQueue.main.async { guard let self, self.alone === made else { return }; self.look?.choices = c; self.fillBar() } } }
  /// Something in the file changed: a status, a note, or the design itself.
  func renew() { if editor.revision != seen { load() } }
  /// Puts a look on the canvas. Squares that are there stay until the new ones are drawn, so nothing flashes.
  private func show(_ l: FocusDesign.Look, _ w: [[Int]], _ n: [Node?]) {
    look = l; tries = wanted ?? l.tries; let c = canvas; c.hover(nil); c.engine = beside; c.page = l.page; over = true; c.select(w == picked ? n.compactMap { $0 } : picked.compactMap(shown)); over = false; if pulled == nil { place() }
    if first { first = false; if !picked.isEmpty { panel(true); pushed = 0 }; if let s = begun.sight { c.look(from: CGPoint(x: s.middle.x - c.bounds.width / 2 / s.zoom, y: s.middle.y - c.bounds.height / 2 / s.zoom), s.zoom) } else { fit() } } else { c.invalidate(.infinite); if whole, size != fitted { fit() } }
    if !layers.isHidden { rows() }; fillBar(); gather() }
  /// The rows are those of the file, so what is tried leaves them alone. While nobody sees them they aren't made.
  private func rows() { guard let r = real([]), layers.isEmpty || rowsAt != editor.revision else { return }; rowsAt = editor.revision; layers.show(r); layers.mark(picked.compactMap(real)) }
  private var rowsAt = -1
  /// Waits for the picture before the next one is made, or with a quick hand none would ever be finished.
  private func next() {
    guard !busy, let t = wanted, let d = alone, let x = beside else { return }; wanted = nil; busy = true; let w = picked, from = CACurrentMediaTime(), mine = turn
    bench.add { [weak self] in
      var l: FocusDesign.Look?, n: [Node?] = [], wrong: String?; x.sync { do { let k = try d.look(t); l = k; n = w.map { Self.find($0, k.root) { $0.children } } } catch { wrong = (error as? Refusal)?.message ?? "This can’t be tried"; l = try? d.look() } }; let got = l, nodes = n, say = wrong
      DispatchQueue.main.async { guard let self, self.turn == mine, self.beside === x else { return }; let t0 = CACurrentMediaTime(), b0 = Extras.busy; self.slowest = max(self.slowest, (t0 - from) * 1000); if let say { self.wanted = nil; self.pulled = nil; Toast.show(say, .info, in: self) }
        if let got { self.show(got, w, nodes) }; self.late = true; self.worked(t0, b0)
        if self.canvas.idle { self.sharp() } else { DispatchQueue.main.asyncAfter(deadline: .now() + 0.4) { [weak self] in if let self, self.late { self.sharp() } } } } } }
  private func worked(_ t: Double, _ b: Double) { let w = (CACurrentMediaTime() - t) * 1000; if w > work.whole { work = (w, Extras.busy - b) } }
  private func sharp() {
    if times.count == 1 { times.append((CACurrentMediaTime() - started) * 1000) }; guard late else { return }; late = false; busy = false; if wanted != nil { next() } else if pulled == nil { place(); fillBar(); settled() } }

  // MARK: Trying
  func attempt(_ t: FocusDesign.Tries) { guard alone != nil, t != tries else { return }; wanted = t; tries = t; fillBar(); next() }
  /// The size it has on the canvas, or that a hand is pulling it to.
  private var size: CGSize { var z = look?.box.size ?? .zero; if busy || wanted != nil { z.width = tries.width ?? z.width; z.height = tries.height ?? z.height }; if let p = pulled { if p.wide { z.width = p.now } else { z.height = p.now } }; return z }
  /// Tries one side. The other one stays as it is, or goes on fitting what is inside.
  private func resize(_ wide: Bool, _ v: CGFloat) { guard let d = alone, d.resizes else { return }; let n = min(max(v, 1), 100_000); var t = tries; if wide { t.width = n == d.size.width ? nil : n } else { t.height = n == d.size.height ? nil : n }; attempt(t) }
  /// A handle was moved. A drag that is cancelled leaves everything as it was before.
  private func pull(_ m: FocusHandle.Move, _ wide: Bool) {
    let now = wide ? size.width : size.height
    switch m {
    case .begin: whole = false; before = tries; pulled = (wide, now, now)
    case .by(let v): guard let p = pulled else { return }; let n = min(max((p.from + v / canvas.zoom).rounded(), 1), 100_000); if n != p.now { pulled?.now = n; resize(wide, n); place(); fillBar() }
    case .end: pulled = nil; place(); fillBar(); if !busy, wanted == nil { settled() }
    case .cancel: pulled = nil; attempt(before); place(); fillBar()
    case .step(let v): resize(wide, now + v); place() } }
  private var before = FocusDesign.Tries()
  /// Inspect says what the design is now.
  private func settled() { _ = editor.handover.fill(editor.canvas.selected) }
  private func modes() -> [MenuEntry] {
    guard let l = look else { return [] }; var out: [MenuEntry] = []
    for (k, c) in l.choices.enumerated() { if k > 0 { out.append(.separator) }; out.append(.header(c.name)); let now = tries.modes[c.set] ?? c.own; out += c.modes.map { m in MenuEntry(m.name, checked: m.id == now) { [weak self] in guard let self else { return }; var t = tries; t.modes[c.set] = m.id == c.own ? nil : m.id; attempt(t) } } }; return out }

  // MARK: Layers
  private static func find(_ w: [Int], _ root: Node, _ kids: (Node) -> [Node]) -> Node? { if w.isEmpty { return root }; guard let n = Session.find(w, in: root, kids) else { return nil }; var k: Node? = n, d = 0; while let q = k, q !== root { d += 1; k = q.parent }; return d == w.count ? n : nil }
  private func shown(_ w: [Int]) -> Node? { guard let x = beside, let r = look?.root else { return nil }; return x.peek { Self.find(w, r, $0) } }
  /// The layer of the file at a way, once its page is there.
  func real(_ w: [Int]) -> Node? {
    guard let g = home, editor.engine === g, let p = editor.canvas.page else { return nil }; if root?.isInside(p) != true || turnOf != editor.revision { root = editor.extras.layer(design); turnOf = editor.revision }; guard let r = root else { return nil }; return w.isEmpty ? r : g.peek { Self.find(w, r, $0) } }
  private weak var root: Node?; private var turnOf = -1
  /// The design in the file, also while its page isn't there yet.
  var node: Node? { real([]) ?? home.flatMap { g in g.sync { try? g.scene.layer(design) } } }
  /// The way from the design to one of its layers, in the file or in the view. nil for one outside it.
  func way(of n: Node) -> [Int]? { var out: [Int] = [], k: Node? = n; while let q = k { if q.index == design, !q.insideInstance { return out.reversed() }; out.append(q.index); k = q.parent }; return nil }
  enum By { case canvas, list, file, hand }
  /// Picks layers in the view, in its list and for Inspect. With nothing picked Inspect shows the design itself.
  func pick(_ l: [[Int]], by: By = .hand) {
    picked = l; over = true; if by != .canvas { canvas.select(l.compactMap(shown)) }; over = false; if by != .list, !layers.isHidden { layers.mark(l.compactMap(real)) }; panel(!l.isEmpty, later: by == .canvas); dots.light(l); if by != .file { tell() }
    if by == .list || by == .hand, let f = canvas.selectionFrame, !canvas.visiblePage.intersects(f) { canvas.bring(f) } }
  private func chose() { guard !over else { return }; pick(canvas.selection.compactMap(way(of:)), by: .canvas) }
  /// Selected somewhere else, for example by undoing something.
  func follow(_ l: [[Int]]) { if l != picked, !(picked.isEmpty && l == [[]]) { pick(l, by: .file) } else if !layers.isHidden { rows() } }
  /// Selects the same in the file, which Inspect reads.
  func tell() {
    guard let r = real([]) else { return }; if !layers.isHidden { rows() }; let l = picked.isEmpty ? [r] : picked.compactMap(real); guard !l.isEmpty, !l.elementsEqual(editor.picked, by: ===) else { return }; editor.canvas.select(l); editor.fill(l.last) }
  func tried(_ l: [Node]) -> (Engine, [Node])? { guard let x = beside, look?.tries.isEmpty == false else { return nil }; let n = l.compactMap(way(of:)).compactMap(shown); return n.count == l.count ? (x, n) : nil }
  /// Up to what a layer is in, down to what is in it, or to the next one beside it.
  private func walk(_ d: FocusStep) {
    guard let last = picked.last, let n = real(last) else { if d == .into, real([]) != nil { pick([[]]) }; return }; var to: Node?
    switch d { case .out: to = last.isEmpty ? nil : n.parent; case .into: to = editor.kids(n).last
    case .next, .previous: if !last.isEmpty, let s = n.parent.map({ editor.kids($0) }), let i = s.firstIndex(where: { $0 === n }) { to = s[(i + (d == .previous ? 1 : s.count - 1)) % s.count] } }
    if let to, let w = way(of: to) { pick([w]) } }
  enum FocusStep { case out, into, next, previous }

  // MARK: Annotations
  /// Where the annotations of the design are, with what is tried.
  private func gather() {
    guard let g = home, let x = beside, let r = look?.root, editor.extras.notes else { notes = []; dots.show([], nil); return }; let all = editor.extras.found.marks, i = design, b = bench; asked += 1; let mine = asked
    b.add { [weak self] in
      let ways: [([Int], PageExtras.Mark)] = all.compactMap { m in let w = g.sync { g.scene.way(to: m.layer) }; return w.firstIndex(of: i).map { (Array(w[($0 + 1)...]), m) } }
      let out = x.sync { ways.compactMap { w, m in Self.find(w, r) { $0.children }.map { (way: w, mark: m, box: $0.pageFrame) } } }
      DispatchQueue.main.async { guard let self, self.asked == mine, self.look?.root === r else { return }; self.notes = out.map { ($0.way, $0.mark) }; self.dots.show(out.map { .init(way: $0.way, mark: $0.mark, box: $0.box) }, self.editor.extras.view); self.dots.light(self.picked); self.place() } } }
  private var asked = 0
  private func read(_ i: Int, _ v: NSView) {
    guard notes.indices.contains(i), let g = home else { return }; pick([notes[i].way]); guard let n = real(notes[i].way) else { return }; let x = editor.extras
    let card = g.sync { NoteCard(x, n, g.scene.notes(n.index), g.scene.noteCategories(), g.scene) }; Popup.show(TitledPanel(n.p.name ?? "Annotation", card), from: v.bounds, in: v) }
  /// Writes one on the picked layer, or on the design.
  func annotate() {
    guard let g = home, picked.count < 2, let n = real(picked.last ?? []) else { if picked.count > 1 { editor.say(Refusal("Select one layer to annotate")) }; return }; if let r = g.sync({ g.scene.noteRefusal(n) }) { editor.say(Refusal(r)); return }
    var at: Int?; let f = NoteField("", blank: "Add annotation"), x = editor.extras; f.left = { Popup.current?.close() }
    f.commit = { s in let t = s.trimmingCharacters(in: .whitespacesAndNewlines); if let i = at { x.change(n, t.isEmpty ? .remove(i) : .set(i, LayerNote(text: s))); if t.isEmpty { at = nil } } else if !t.isEmpty { at = g.sync { g.scene.notes(n.index).count }; x.change(n, .add(LayerNote(text: s))) } }
    guard Popup.show(NoteSheet("Annotate " + (n.p.name ?? "layer"), f), from: bar.pen.bounds, in: bar.pen) != nil else { return }; f.edit() }

  // MARK: The bar at the top
  private func fillHead() {
    guard let g = home else { return }; let (m, can, name) = g.sync { () -> (Scene.Handoff, Bool, String) in guard let n = try? g.scene.layer(design) else { return (.none, false, "") }; return (g.scene.handoff(n), g.scene.canMark(n), n.p.name ?? "") }; state = m
    title.stringValue = name.split(whereSeparator: \.isNewline).joined(separator: " "); title.toolTip = name; badge.show(m, true); finish.isHidden = !can || m == .done; finish.title = m == .none ? "Mark as ready for dev" : "Mark as completed"; finish.toolTip = m == .none ? "Tell developers that it is ready" : "The design is built"; setAccessibilityLabel("Focus view, " + name); needsLayout = true }
  private var state = Scene.Handoff.none
  private func mark() { if let n = node { editor.mark([n], state == .none ? .ready : .done) } }
  private func options() { MenuList.show([MenuEntry("Inspect on page") { [weak self] in self?.board.close(.page) }], from: more.bounds, in: more) }
  private func rightMenu() -> NSMenu? { if picked.isEmpty { pick([[]]) }; return editor.canvas.selected.map(editor.readingMenu) }
  private func fillBar() { let d = alone, l = look; bar.fill(size: d?.resizes == true ? size : nil, sets: l?.choices.map { c in (c.name, c.modes.first { $0.id == (tries.modes[c.set] ?? c.own) }?.name ?? "") } ?? [], tried: !tries.isEmpty); let z = size; across.value = z.width; down.value = z.height; needsLayout = true }

  // MARK: Place
  /// Shows the whole design, never larger than it is.
  func fit() {
    let c = canvas, r = CGRect(origin: look?.box.origin ?? .zero, size: size), w = c.bounds.width, h = c.bounds.height; guard r.width > 0, r.height > 0, w > 160, h > 200 else { return }; let foot = Self.foot + 40, z = min(max(min((w - 128) / r.width, (h - 64 - foot) / r.height), 0.003), 1)
    mine { c.look(from: CGPoint(x: r.midX - w / 2 / z, y: r.midY - (h - foot + 16) / 2 / z), z) }; whole = true; fitted = r.size }
  /// Whether the whole design is in the middle, as `fit` put it. A hand that moves or zooms ends that.
  private var whole = false, fitted = CGSize.zero, own = false, last: (CGPoint, CGFloat) = (.zero, 0)
  private func mine(_ f: () -> Void) { let was = own; own = true; f(); own = was; last = (canvas.origin, canvas.zoom) }
  private func moved() { if !own, last != (canvas.origin, canvas.zoom) { whole = false }; last = (canvas.origin, canvas.zoom) }
  var sight: (middle: CGPoint, zoom: CGFloat)? { canvas.page == nil ? begun.sight : (CGPoint(x: canvas.origin.x + canvas.bounds.width / 2 / canvas.zoom, y: canvas.origin.y + canvas.bounds.height / 2 / canvas.zoom), canvas.zoom) }
  /// The layers show while something is picked. The design stays where it is, or makes room when they would cover it. After a click that waits, so that the second one of a double click finds the same layer.
  private func panel(_ on: Bool, later: Bool = false) {
    coming?.cancel(); coming = nil; guard layers.isHidden == on else { return }; let left = look.map { canvas.screen($0.box).minX } ?? 1000, by = on ? min(max(Self.side + 24 - left, 0), Self.side) : -pushed
    if later, on { let w = DispatchWorkItem { [weak self] in self?.panel(true) }; coming = w; DispatchQueue.main.asyncAfter(deadline: .now() + (by > 0 ? NSEvent.doubleClickInterval : 0), execute: w); return }
    if on { rows(); layers.mark(picked.compactMap(real)) }; layers.isHidden = !on; needsLayout = true; layoutSubtreeIfNeeded(); pushed = on ? by : 0; guard by != 0, canvas.page != nil else { return }
    if whole { fit() } else { mine { canvas.origin.x -= by / canvas.zoom; canvas.arrange() }; place() } }
  private var coming: DispatchWorkItem?, pushed: CGFloat = 0
  private var backWide: CGFloat = 0
  override func layout() {
    super.layout(); let w = bounds.width, h = bounds.height, left = layers.isHidden ? 0 : Self.side, room = NSRect(x: left, y: Self.head, width: max(w - left, 0), height: max(h - Self.head, 0)), old = canvas.frame; layers.frame = NSRect(x: 0, y: Self.head, width: Self.side, height: room.height)
    if old != room { let z = canvas.zoom, stays = old.maxX == room.maxX && old.height == room.height, dx = stays ? old.minX - room.minX : (old.width - room.width) / 2, dy = stays ? 0 : (old.height - room.height) / 2; canvas.hover(nil); canvas.measure(false)
      mine { if canvas.page != nil, old.width > 0 { canvas.origin = CGPoint(x: canvas.origin.x - (stays ? dx : -dx) / z, y: canvas.origin.y + dy / z) }; canvas.frame = room; dots.frame = room; if canvas.page != nil { canvas.arrange() } }; if whole, !stays { fit() } }
    func size(_ v: NSView) -> CGFloat { ceil(v.intrinsicContentSize.width) }
    // In a narrow half the way back is only its arrow, then the name goes, and last the status. Inspect tells both too.
    let t = StatusTag.width(state, true), f = finish.isHidden ? 0 : size(finish) + 8, words = "See all ready for dev"; if !back.title.isEmpty { backWide = size(back) }; let tight = 12 + backWide + 16 + 48 + 6 + t + 16 + f + 64 > w, say = tight ? "" : words; if back.title != say { back.title = say }
    let k = (Self.head - 24) / 2; back.frame = NSRect(x: 12, y: k, width: size(back), height: 24); shut.frame = NSRect(x: w - 36, y: k, width: 24, height: 24); more.frame = NSRect(x: w - 64, y: k, width: 24, height: 24); let end = more.frame.minX - f; finish.frame = NSRect(x: end, y: k, width: max(f - 8, 0), height: 24)
    let a = back.frame.maxX + 16, b = end - 16, n = min(ceil(title.intrinsicContentSize.width) + 4, max(b - a - t - 6, 0)), x = min(max(((w - n - t - 6) / 2).rounded(), a), max(b - n - t - 6, a)); title.frame = NSRect(x: x, y: (Self.head - 16) / 2 + 0.5, width: n, height: 16); badge.frame = NSRect(x: x + n + 6, y: (Self.head - 16) / 2, width: t, height: 16); title.isHidden = n < 24; badge.isHidden = b - a < t
    let z = bar.wide; bar.frame = NSRect(x: (room.midX - z / 2).rounded(), y: h - Self.foot - 12, width: z, height: Self.foot); note.frame = NSRect(x: room.minX + 24, y: room.midY - 8, width: max(room.width - 48, 0), height: 16); place() }
  /// The handles and the annotations go along with the design.
  private func place() {
    guard let l = look, let d = alone else { return }; let r = canvas.screen(CGRect(origin: l.box.origin, size: size)).offsetBy(dx: canvas.frame.minX, dy: canvas.frame.minY), v = canvas.frame, seen = r.intersection(v), out = CGFloat(20), on = d.resizes && !seen.isNull
    across.isHidden = !on || r.maxX + out > v.maxX; down.isHidden = !on || r.maxY + out > v.maxY
    if on { across.frame = NSRect(x: (r.maxX + 2).rounded(), y: (seen.midY - 24).rounded(), width: 16, height: 48); down.frame = NSRect(x: (seen.midX - 24).rounded(), y: (r.maxY + 2).rounded(), width: 48, height: 16) }; dots.place(canvas) }
  private func covers(_ p: NSPoint) -> Bool { let q = convert(p, from: nil); return [layers, bar, across, down].contains { !$0.isHidden && $0.frame.contains(q) } || dots.holds(dots.convert(p, from: nil)) }
  override func draw(_ r: NSRect) { super.draw(r); UI.line.setFill(); NSRect(x: 0, y: Self.head - 1, width: bounds.width, height: 1).fill() }
  // Nothing behind it gets the pointer.
  override func mouseDown(with e: NSEvent) { window?.makeFirstResponder(canvas) }
  override func rightMouseDown(with e: NSEvent) {}
  override func scrollWheel(with e: NSEvent) {}
  override func magnify(with e: NSEvent) {}
  override func resetCursorRects() { addCursorRect(NSRect(x: 0, y: 0, width: bounds.width, height: Self.head), cursor: .arrow) }

  // MARK: Keys
  /// Back one step: a drag, what is picked, and then the view itself.
  private func escape() { if across.stop() || down.stop() || canvas.arranger.cancel() { return }; if window?.firstResponder !== canvas, window?.firstResponder !== editor.canvas { window?.makeFirstResponder(canvas); return }; if picked.isEmpty { board.close(.back) } else { pick([]) } }
  /// Keys while the view is open, wherever the keyboard is but in words. Those that would change the design do nothing.
  func takes(_ e: NSEvent) -> Bool {
    let f = e.modifierFlags.intersection([.command, .option, .control, .shift]), c = e.charactersIgnoringModifiers?.lowercased() ?? "", k = e.keyCode; if window?.firstResponder === editor.canvas { window?.makeFirstResponder(canvas) }; let r = window?.firstResponder, own = r !== canvas && r !== self
    if k == 97, f.isEmpty || f == .shift { let side = window?.stops().first { $0.isDescendant(of: editor.handover.panel) }; window?.makeFirstResponder(own && r.map { ($0 as? NSView)?.isDescendant(of: editor.handover.panel) == true } == true ? canvas : side ?? canvas); return true }
    if k == 53 { escape(); return true }; if f == .shift, c == "d" { editor.handover.toggle(); return true }; if k == 48, f.contains(.option) { if f.contains(.shift) { window?.selectPreviousKeyView(nil) } else { window?.selectNextKeyView(nil) }; return true }
    if f.contains(.control) { return f == .control && c == "n" ? editor.extras.key(e) : editor.browser.key(e) }
    if f.contains(.command) { return Self.copies.contains { $0.0 == c && $0.1 == f } ? (c == "l" ? { editor.copyLink(); return true }() : false) : editor.isForLayers(e) }
    if own, f.isEmpty || f == .shift, let r, editor.keeps(k, r) { return false }; if own, r is FocusHandle, (123...126).contains(k) { return false }
    if own { window?.makeFirstResponder(canvas) }
    switch (k, f) {
    case (18, .shift): fit(); case (19, .shift): if let r = canvas.selectionFrame { canvas.fit(r) }; case (17, .shift): annotate(); case (24, []), (24, .shift): editor.zoomIn(); case (27, []): editor.zoomOut(); case (29, .shift): editor.actual()
    case (36, []), (76, []): walk(.into); case (36, .shift), (76, .shift): walk(.out)
    case (48, []), (48, .shift): if picked.isEmpty { if f == .shift { window?.selectPreviousKeyView(nil) } else { window?.selectNextKeyView(nil) } } else { walk(f == .shift ? .previous : .next) }
    // Space holds the design to move it, and the arrows move the view while nothing is picked.
    case (49, []), (123...126, _): return false
    default: break }; return true }
  private static let copies: [(String, NSEvent.ModifierFlags)] = [("c", .command), ("c", [.command, .shift]), ("s", [.command, .shift]), ("l", .command)]

  /// For the test driver.
  var told: String { "\(title.stringValue) | \(Editor.words(state)) | \(canvas.idle ? "drawn" : "drawing") \(Int((canvas.zoom * 100).rounded()))% | picked " + picked.compactMap { shown($0)?.p.name }.joined(separator: ",") + " | layers \(layers.isHidden ? "hidden" : layers.told) | \(bar.told) | box \(look.map { "\(Int($0.box.width))x\(Int($0.box.height))" } ?? "none") | notes \(dots.told.count) | finish \(finish.isHidden ? "hidden" : finish.title)\(note.isHidden ? "" : " | " + note.stringValue)" }
  func press(_ w: [String]) -> Bool {
    func num(_ i: Int) -> CGFloat? { w.indices.contains(i) ? Double(w[i]).map { CGFloat($0) } : nil }
    switch w.first ?? "" {
    case "wide", "high": bar.type(w[0] == "wide" ? 0 : 1, w.dropFirst().first ?? "")
    case "mode": let l = modes().filter { $0.kind == .item }; if let i = num(1), l.indices.contains(Int(i)) { l[Int(i)].run() }
    case "reset": bar.reset(); case "row": rows(); layers.press(row: Int(num(1) ?? 0)); case "note": dots.press(Int(num(1) ?? 0)); case "annotate": annotate()
    case "mark": mark(); case "list": board.close(.list); case "page": board.close(.page); case "back": board.close(.back); case "fit": fit()
    // Along a handle in small steps, as a hand does: `pull across 120`, with `hold` it isn't let go.
    case "pull": let h = w.count > 1 && w[1] == "down" ? down : across, by = num(2) ?? 0, from = h.convert(NSPoint(x: h.bounds.midX, y: h.bounds.midY), to: nil), wide = h === across
      func e(_ t: NSEvent.EventType, _ d: CGFloat) -> NSEvent { NSEvent.mouseEvent(with: t, location: NSPoint(x: from.x + (wide ? d : 0), y: from.y - (wide ? 0 : d)), modifierFlags: [], timestamp: ProcessInfo.processInfo.systemUptime, windowNumber: window?.windowNumber ?? 0, context: nil, eventNumber: 0, clickCount: 1, pressure: 1)! }
      h.mouseDown(with: e(.leftMouseDown, 0)); let n = 24; for k in 1...n { DispatchQueue.main.asyncAfter(deadline: .now() + Double(k) * 0.016) { h.mouseDragged(with: e(.leftMouseDragged, by * CGFloat(k) / CGFloat(n))); if k == n, !w.contains("hold") { h.mouseUp(with: e(.leftMouseUp, by)) } } }
    case "handle": window?.makeFirstResponder(w.count > 1 && w[1] == "down" ? down : across)
    default: return false }; return true }
}
