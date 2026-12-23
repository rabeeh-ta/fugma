import AppKit
import FigCodec

/// Plays the prototype that the designer made: links between screens, buttons that react, frames that scroll.
///
/// Every screen is a canvas of its own on layers of its own. The next screen is drawn as soon as the pointer is on a link to it and
/// the last ones are kept, so that a click only has to show what is there already.
final class Player: NSView {
  /// One screen that is ready to be shown.
  final class Screen { let stage: Stage, canvas: Canvas; var touched = false, used = 0, spots: [Spot] = [], looked = false, start = Date()
    init(_ s: Stage, _ c: Canvas) { stage = s; canvas = c } }
  struct Spot { weak var node: Node?; let links: [Link] }
  /// A layer the pointer is on or a timer belongs to. Copies are known by their key, since another state means other layers.
  private struct Mark { let key: Stage.Key?; weak var node: Node?; func same(_ o: Mark) -> Bool { key != nil ? key == o.key : node != nil && node === o.node } }
  private struct Held { let mark: Mark, back: Int, to: Int, how: Link.Action }
  private(set) lazy var motion = PlayMotion(engine)

  let engine: Engine, ground: Int; private(set) var now: Screen!
  private let bar = NSView(), area = TopView(), touch = PlayTouch(), title: Button, back: Button, hints = CAShapeLayer(), name = NSTextField(labelWithString: "")
  private var ready: [Screen] = [], clock = 0, past: [Int] = [], first: Int, waits: [Timer] = [], moving = 0
  private var inside: [(mark: Mark, links: [Link])] = [], hovering: [Held] = [], pressing: [Held] = [], pressed: [Mark] = [], last: CGPoint?, linked = false
  private(set) var actual = false; var onClose: () -> Void = {}, starts: [Start]
  /// What happened, for tests.
  private(set) var story = "", stateTimes: [Double] = [], switchTimes: [Double] = []

  init(_ g: Engine, page p: Int, screen i: Int, starts s: [Start]) throws {
    engine = g; ground = g.scene.pages[p]; first = i; starts = s; var go: () -> Void = {}, menu: () -> Void = {}
    back = Button("", icon: "chevron.left", .ghost, help: "Back (←)") { go() }; title = Button("Start", icon: "flag", .ghost, help: "Where to start") { menu() }
    super.init(frame: .zero); go = { [weak self] in self?.goBack() }; menu = { [weak self] in self?.chooseStart() }
    fill(UI.c(20, 20, 22)); bar.fill(UI.panel); area.fill(UI.c(20, 20, 22)); area.layer?.masksToBounds = true
    for v in [area, bar] as [NSView] { v.translatesAutoresizingMaskIntoConstraints = false; addSubview(v) }
    let links = Button("Links", icon: "hand.point.up.left", .ghost, help: "Show what can be clicked (L)") { [weak self] in self?.flash(2) }
    let size = Button("Actual size", .ghost, help: "Fit the window or show at 100% (F)") { [weak self] in self?.toggleSize() }; sizer = size
    let left = NSStackView(views: [back, Button("", icon: "arrow.counterclockwise", .ghost, help: "Start again (R)") { [weak self] in self?.restart() }, title]), right = NSStackView(views: [links, size, Button("Close", .secondary, help: "Stop playing (Esc)") { [weak self] in self?.close() }])
    name.font = UI.font(12, .medium); name.textColor = UI.ink; name.lineBreakMode = .byTruncatingMiddle; name.alignment = .center; name.setContentCompressionResistancePriority(.init(1), for: .horizontal)
    for v in [left, name, right] as [NSView] { v.translatesAutoresizingMaskIntoConstraints = false; bar.addSubview(v); v.centerYAnchor.constraint(equalTo: bar.centerYAnchor).isActive = true }; left.spacing = 4; right.spacing = 6
    NSLayoutConstraint.activate([bar.topAnchor.constraint(equalTo: topAnchor), bar.leadingAnchor.constraint(equalTo: leadingAnchor), bar.trailingAnchor.constraint(equalTo: trailingAnchor), bar.heightAnchor.constraint(equalToConstant: 48),
      area.topAnchor.constraint(equalTo: bar.bottomAnchor), area.leadingAnchor.constraint(equalTo: leadingAnchor), area.trailingAnchor.constraint(equalTo: trailingAnchor), area.bottomAnchor.constraint(equalTo: bottomAnchor),
      left.leadingAnchor.constraint(equalTo: bar.leadingAnchor, constant: 12), right.trailingAnchor.constraint(equalTo: bar.trailingAnchor, constant: -12), name.centerXAnchor.constraint(equalTo: bar.centerXAnchor),
      name.leadingAnchor.constraint(greaterThanOrEqualTo: left.trailingAnchor, constant: 12), name.trailingAnchor.constraint(lessThanOrEqualTo: right.leadingAnchor, constant: -12)])
    title.isHidden = starts.count < 2; touch.player = self; touch.autoresizingMask = [.width, .height]; touch.wantsLayer = true; area.addSubview(touch)
    hints.fillColor = UI.accent.withAlphaComponent(0.22).cgColor; hints.strokeColor = UI.accent.cgColor; hints.lineWidth = 1; hints.opacity = 0; touch.layer?.addSublayer(hints)
    now = try make(i)
  }
  required init?(coder: NSCoder) { nil }
  private var sizer: Button!
  /// Called once it is in the window and has its size.
  func begin() { touch.frame = area.bounds; for s in ready { s.canvas.frame = area.bounds }; let s = now!; settle(s); s.canvas.isHidden = false; arrived(s); window?.makeFirstResponder(touch) }
  override func setFrameSize(_ n: NSSize) { super.setFrameSize(n); layoutSubtreeIfNeeded(); guard now != nil, area.bounds.width > 10 else { return }; for s in ready { let c = s.canvas, y = c.origin.y; settle(s); if tall(s) { scroll(s, to: y) } }; hints.opacity = 0 }

  // MARK: Screens
  private func make(_ i: Int) throws -> Screen {
    clock += 1
    let st = try engine.sync { guard engine.scene.pages.contains(ground) else { throw FigError.truncated }; return try Stage(engine.scene, screen: i, ground: ground) }, c = Canvas(frame: area.bounds)
    c.autoresizingMask = [.width, .height]; c.budget = 48; c.names.hidden = true; c.isHidden = true; c.engine = engine; c.page = st.page; c.only = CGRect(origin: .zero, size: st.size); area.addSubview(c, positioned: .below, relativeTo: touch)
    let s = Screen(st, c); s.used = clock; ready.append(s); if area.bounds.width > 10 { settle(s) }
    while ready.count > 4, let k = ready.indices.filter({ ready[$0] !== now && ready[$0] !== s }).min(by: { ready[$0].used < ready[$1].used }) { drop(ready[k]) }
    return s
  }
  private func drop(_ s: Screen) { s.canvas.reset(); s.canvas.engine = nil; s.canvas.page = nil; s.canvas.removeFromSuperview(); ready.removeAll { $0 === s } }
  /// A screen as the design has it, from the ones that are ready if possible.
  private func screen(_ i: Int, asLeft: Bool = false) -> Screen? {
    if let s = ready.last(where: { $0.stage.index == i && $0 !== now && (asLeft || !$0.touched) }) { clock += 1; s.used = clock; return s }
    return try? make(i) }
  private func settle(_ s: Screen) {
    let b = area.bounds.size, z = s.stage.size, c = s.canvas; guard z.width > 0, z.height > 0 else { return }
    var k = min(1, b.width / z.width); if !actual, z.width < 700, z.height / z.width < 2.6 { k = min(k, b.height / z.height) }; if actual { k = 1 }
    c.zoom = k; let v = CGSize(width: b.width / k, height: b.height / k)
    c.origin = CGPoint(x: z.width / 2 - v.width / 2, y: z.height <= v.height + 0.5 ? z.height / 2 - v.height / 2 : 0); c.arrange() }
  private func tall(_ s: Screen) -> Bool { s.stage.size.height * s.canvas.zoom > area.bounds.height + 0.5 }
  private func view(_ s: Screen) -> CGRect { s.canvas.visiblePage.intersection(CGRect(origin: .zero, size: s.stage.size)) }
  /// Moves the whole screen. What the designer pinned, and what is open over it, stays where it is in the window.
  private func scroll(_ s: Screen, to y: CGFloat) {
    let c = s.canvas, most = s.stage.size.height - c.visiblePage.height, to = min(max(y, 0), max(most, 0)), d = to - c.origin.y; guard tall(s), abs(d) > 0.01 else { return }; c.origin.y = to
    let stay: [CGRect] = engine.sync { let st = s.stage, l = st.pinned() + st.over.flatMap { [$0.veil, $0.node].compactMap { $0 } }; return l.map { n in let a = st.area(n); st.move(n, by: CGPoint(x: 0, y: d)); return a.union(st.area(n)) } }
    if stay.isEmpty { c.arrange() } else { c.invalidate(stay); c.arrange() } }

  /// The new screen is on show: look for what can be used on it, a little at a time, and get ready for where it leads.
  private func arrived(_ s: Screen) {
    s.start = Date(); inside = []; hovering = []; pressing = []; name.stringValue = engine.sync { engine.scene.title(s.stage.index) }; back.isEnabled = !past.isEmpty; back.isOn = !past.isEmpty
    waits.forEach { $0.invalidate() }; waits = []; if s.looked { for q in s.spots { arm(q.node, q.links, s) } } else { look(s) }
    if let p = last { move(p) }; NSAccessibility.post(element: self, notification: .layoutChanged) }
  private func look(_ s: Screen) {
    s.looked = true; var list: [Node] = []
    func some() { engine.run(urgent: false, keep: true) { [weak self, weak s] in
      guard let self, let s else { return }; var out: [Spot] = []
      if list.isEmpty { s.stage.each { list.append($0); return list.count < 6000 && $0.p.type != "BOOLEAN_OPERATION" }; list.reverse() }
      let end = Date().addingTimeInterval(0.006); while Date() < end, let n = list.popLast() { let l = s.stage.links(n); if !l.isEmpty { out.append(Spot(node: n, links: l)) } }
      let more = !list.isEmpty
      DispatchQueue.main.async { guard self.window != nil else { return }; s.spots += out; if s === self.now { for q in out { self.arm(q.node, q.links, s) } }; if more { if s === self.now { some() } else { s.looked = false; s.spots = [] } } else if s === self.now { self.foresee(s) } } } }
    some() }
  /// Draws the screens that most links lead to, once this one is done.
  private func foresee(_ s: Screen) {
    guard s === now, s.canvas.idle else { if s === now { DispatchQueue.main.asyncAfter(deadline: .now() + 0.1) { [weak self] in self?.foresee(s) } }; return }
    var n: [Int: Int] = [:]; for q in s.spots { for l in q.links where l.event == .click { for a in l.actions { if case .go = a.kind, let t = a.target { n[engine.sync { engine.scene.screen(of: t) }, default: 0] += 1 } } } }
    for (i, _) in n.sorted(by: { ($0.value, $1.key) > ($1.value, $0.key) }).prefix(2) where !ready.contains(where: { $0.stage.index == i }) { _ = screen(i) } }

  // MARK: Going somewhere
  private func go(_ i: Int, _ a: Link.Action? = nil, remember: Bool = true, asLeft: Bool = false) {
    guard let to = screen(i, asLeft: asLeft) else { return }; let from = now!, t = Date(); guard to !== from else { return }
    if remember { past.append(from.stage.index); if past.count > 200 { past.removeFirst() } }
    if !asLeft { settle(to); if a?.keepsPlace == true { scroll(to, to: from.canvas.origin.y) } }
    now = to; moving += 1; let turn = moving; hints.opacity = 0; motion.settle(); let smart = motion.turn(from, to, a)
    func show() {
      guard turn == moving else { return }
      // Whatever is there already is shown at once. Otherwise the old screen stays for a moment, never a blank one.
      if to.canvas.coverage.any < 0.99 && Date().timeIntervalSince(t) < 0.4 || smart?.waiting == true && Date().timeIntervalSince(t) < 0.18 { DispatchQueue.main.asyncAfter(deadline: .now() + 0.004) { show() }; return }
      switchTimes.append(Date().timeIntervalSince(t) * 1000); to.canvas.isHidden = false; for s in ready where s !== to && s !== from { s.canvas.isHidden = true; s.canvas.layer?.removeAllAnimations() }
      smart?.going = false; if let m = smart?.motion { from.canvas.isHidden = true; area.addSubview(to.canvas, positioned: .below, relativeTo: touch); motion.play(m, on: to, a!); arrived(to); return }
      area.addSubview(to.canvas, positioned: .below, relativeTo: touch); animate(from.canvas, to.canvas, a) { [weak self] in guard let self, self.now === to else { return }; from.canvas.isHidden = true }; arrived(to) }
    show(); story += "screen #\(i)\n" }
  private func animate(_ old: Canvas, _ new: Canvas, _ a: Link.Action?, _ done: @escaping () -> Void) {
    let kind = a?.move ?? "INSTANT_TRANSITION", time = min(a?.time ?? 0, 3); guard kind != "INSTANT_TRANSITION", time > 0.01, !UI.calm, let x = old.layer, let y = new.layer else { return done() }
    CATransaction.begin(); CATransaction.setCompletionBlock(done); let pace = Pace(a!)
    func run(_ l: CALayer, _ k: String, _ from: CGFloat, _ to: CGFloat) { l.add(pace.animation(k, from, to), forKey: k) }
    let w = area.bounds.width, h = area.bounds.height, out = kind.contains("OUT_TO"), end = String(kind.split(separator: "_").last ?? "")
    if let (k, d) = ["LEFT": ("transform.translation.x", -w), "RIGHT": ("transform.translation.x", w), "TOP": ("transform.translation.y", -h), "BOTTOM": ("transform.translation.y", h)][end] {
      if out { area.addSubview(old, positioned: .below, relativeTo: touch); run(x, k, 0, d) } else { run(y, k, d, 0); if kind.hasPrefix("PUSH") { run(x, k, 0, -d) } else if kind.hasPrefix("SLIDE") { run(x, k, 0, -d * 0.3) } }
    } else { run(y, "opacity", 0, 1) }
    CATransaction.commit() }
  func goBack() { guard let i = past.popLast() else { NSSound.beep(); return }; go(i, remember: false, asLeft: true) }
  func restart(at i: Int? = nil) { moving += 1; motion.settle(); if let i { first = i }; past = []; if now.stage.index == first { now.touched = true; let old = now!; guard let s = try? make(first) else { return }; now = s; settle(s); s.canvas.isHidden = false; drop(old); arrived(s) } else { go(first, remember: false) } }
  private func chooseStart() { MenuList.show([.header("Start from")] + starts.map { s in MenuEntry(s.name, checked: s.screen == first) { [weak self] in self?.restart(at: s.screen) } }, from: title.bounds, in: title) }
  func toggleSize() { actual.toggle(); sizer.title = actual ? "Fit window" : "Actual size"; for s in ready { settle(s) }; hints.opacity = 0 }
  func close() { waits.forEach { $0.invalidate() }; waits = []; moving += 1; for s in ready { drop(s) }; removeFromSuperview(); onClose() }

  // MARK: Doing what a link says
  private func mark(_ n: Node) -> Mark { Mark(key: now.stage.key(n), node: n) }
  private func layer(_ m: Mark) -> Node? { m.key.map { now.stage.copy($0) } ?? m.node }
  @discardableResult private func show(_ m: Node, _ to: Int, _ a: Link.Action? = nil) -> Bool {
    let s = now!, t = Date(); var plan: PlayMotion.Plan?; guard let r = engine.sync({ plan = motion.before(s, m, a); return try? s.stage.show(m, to) }) ?? nil else { return false }
    s.touched = true; s.canvas.only = CGRect(origin: .zero, size: s.stage.size); motion.change(s, r.area, plan); stateTimes.append(Date().timeIntervalSince(t) * 1000)
    // What can be used in the new state, and its timers, such as a turning wheel. The layers it replaced are gone.
    s.spots.removeAll { $0.node.map { !s.stage.holds($0) } ?? true }
    engine.sync { var n = 0; func go(_ k: Node) { n += 1; guard n < 200, k.p.visible != false else { return }; let l = s.stage.links(k); if !l.isEmpty { s.spots.append(Spot(node: k, links: l)) }; if l.contains(where: { $0.event == .wait }) { arm(k, l, s) }; for c in k.children { go(c) } }; go(r.node) }
    return true }
  private func arm(_ n: Node?, _ links: [Link], _ s: Screen) {
    guard let n, s === now else { return }
    for l in links where l.event == .wait { let m = mark(n), state = s.stage.state(n); waits.removeAll { !$0.isValid }; guard waits.count < 200 else { return }
      waits.append(Timer.scheduledTimer(withTimeInterval: max(l.wait, 0.05), repeats: false) { [weak self] _ in guard let self, self.now === s, let k = self.layer(m), s.stage.state(k) == state else { return }; self.run(l, k) }) } }
  /// Does one link. True when something happened.
  @discardableResult private func run(_ l: Link, _ n: Node) -> Bool {
    var did = false
    for a in l.actions {
      switch a.kind {
      case .state: guard let to = a.target, let c = engine.sync({ now.stage.holder(n, to) }), now.stage.state(c) != to else { continue }
        let m = mark(c), was = now.stage.state(c)!; guard show(c, to, a) else { continue }; did = true; story += "state \(l.event)\n"
        if l.event == .hover { hovering.append(Held(mark: m, back: was, to: to, how: a)) } else if l.event == .press { pressing.append(Held(mark: m, back: was, to: to, how: a)) }
      case .go: guard let t = a.target else { continue }; go(engine.sync { engine.scene.screen(of: t) }, a); return true
      case .over, .swap: guard let t = a.target else { continue }; let s = now!; let r: CGRect? = engine.sync { var r = CGRect.null; if case .swap = a.kind, let o = s.stage.over.last { r = s.stage.area(o.node); s.stage.close() }; guard let o = try? s.stage.open(t, view: view(s), from: n, offset: a.offset) else { return nil }; return r.union(s.stage.area(o.node)).union(o.veil.map(s.stage.area) ?? .null) }
        if let r { s.touched = true; if case .over = a.kind, let o = s.stage.over.last { motion.open(s, o, r, a) } else { s.canvas.invalidate(r) }; did = true; story += "over #\(t)\n" }
      case .close: did = closeOver() || did
      case .back: goBack(); return true
      case .scroll: guard let t = a.target else { continue }; did = reveal(t, a) || did
      case .url(let u): if let x = URL(string: u), ["http", "https", "mailto"].contains(x.scheme?.lowercased() ?? "") { NSWorkspace.shared.open(x); did = true } } }
    return did }
  private func closeOver() -> Bool { let s = now!; guard let o = s.stage.over.last else { return false }; let r = engine.sync { let r = s.stage.area(o.node).union(o.veil.map(s.stage.area) ?? .null); s.stage.close(); return r }; motion.shut(s, o, r); story += "closed\n"; return true }
  private func reveal(_ t: Int, _ a: Link.Action) -> Bool {
    let s = now!; guard let n = engine.sync({ () -> Node? in var f: Node?; s.stage.each { if $0.index == t { f = $0 }; return f == nil }; return f }) else { return false }
    if let (box, at) = engine.sync({ () -> (Node, CGPoint)? in var k = n.parent; while let c = k { if s.stage.room(c) != nil { let f = n.pageFrame, g = c.pageFrame, o = s.stage.offset(c); return (c, CGPoint(x: o.x + f.minX - g.minX, y: o.y + f.minY - g.minY)) }; k = c.parent }; return nil }) {
      let o = engine.sync { s.stage.offset(box) }; s.touched = true
      motion.glide(s, a) { [weak self, weak box] v in guard let self, let box, s === self.now else { return false }; if let r = self.engine.sync({ s.stage.scroll(box, to: CGPoint(x: o.x + (at.x - o.x) * v, y: o.y + (at.y - o.y) * v)) }) { s.canvas.invalidate(r) }; return true }
    } else { let o = s.canvas.origin.y, y = n.pageFrame.minY; motion.glide(s, a) { [weak self] v in guard let self, s === self.now else { return false }; self.scroll(s, to: o + (y - o) * v); return true } }
    return true }

  // MARK: The pointer
  private func point(_ p: CGPoint) -> CGPoint { CGPoint(x: now.canvas.origin.x + p.x / now.canvas.zoom, y: now.canvas.origin.y + p.y / now.canvas.zoom) }
  /// Layers under the pointer, inside out: the ones on top that do something, or else simply those on top.
  private func way(_ p: CGPoint, _ on: (Link.Event) -> Bool) -> [(node: Node, links: [Link])] {
    let st = now.stage; var l = st.ways(point(p)); if let o = st.over.last, l.first?.last !== o.node, o.veil != nil || o.closes { return [] } else if let o = st.over.last, l.first?.last === o.node { l = l.filter { $0.last === o.node } }
    let all = l.map { $0.map { (node: $0, links: st.links($0)) } }; return all.first { $0.contains { $0.links.contains { on($0.event) } } } ?? all.first ?? [] }
  func move(_ p: CGPoint) {
    last = p; for round in 0..<4 {
      // Never wait for a drawing just to follow the pointer: the next move comes soon enough.
      guard let w = engine.brief(round == 0 ? 0.01 : 0.03, { way(p) { $0 != .wait && $0 != .key } }) else { DispatchQueue.main.asyncAfter(deadline: .now() + 0.02) { [weak self] in if let self, self.last == p { self.move(p) } }; return }
      let marks = w.map { (mark($0.node), $0.links) }; let turn = moving
      for h in hovering where !marks.contains(where: { $0.0.same(h.mark) }) { hovering.removeAll { $0.mark.same(h.mark) }; if let n = layer(h.mark), now.stage.state(n) == h.to { show(n, h.back, h.how) } }
      for i in inside where !marks.contains(where: { $0.0.same(i.mark) }) { inside.removeAll { $0.mark.same(i.mark) }; if let n = layer(i.mark) { for l in i.links where l.event == .leave || l.event == .mouseOut { run(l, n); if turn != moving { return } } } }
      var changed = false
      for (m, links) in marks.reversed() where !links.isEmpty && !inside.contains(where: { $0.mark.same(m) }) {
        inside.append((m, links)); for l in links { if [.hover, .enter, .mouseIn].contains(l.event), let n = layer(m) { changed = run(l, n) || changed; if turn != moving { return } }
          if l.event == .click { for a in l.actions { if case .go = a.kind, let t = a.target { prepare(t, a) } } } } }
      linked = w.contains { $0.links.contains { [.click, .press, .down, .up, .drag].contains($0.event) } }; (linked ? NSCursor.pointingHand : NSCursor.arrow).set()
      if !changed { return } } }
  private func prepare(_ t: Int, _ a: Link.Action) { let i = engine.sync { engine.scene.screen(of: t) }; if !ready.contains(where: { $0.stage.index == i && !$0.touched && $0 !== now }) { _ = screen(i) }; if let s = ready.last(where: { $0.stage.index == i && !$0.touched && $0 !== now }) { motion.foresee(now, s, a) } }
  func leave() { last = nil; for h in hovering { if let n = layer(h.mark), now.stage.state(n) == h.to { show(n, h.back, h.how) } }; hovering = []; inside = []; NSCursor.arrow.set() }
  func down(_ p: CGPoint) { hints.opacity = 0
    let w = engine.sync { way(p) { [.press, .down, .click, .up].contains($0) } }; pressed = w.map { mark($0.node) }
    for (n, l) in w { for k in l where k.event == .press || k.event == .down { let m = mark(n), turn = moving; if let q = layer(m), run(k, q) { if turn != moving { return }; return } } } }
  func up(_ p: CGPoint) {
    let held = pressing; pressing = []; for h in held { if let n = layer(h.mark), now.stage.state(n) == h.to { show(n, h.back, h.how) } }
    let was = pressed; pressed = []; let st = now.stage
    if let o = st.over.last, o.closes, !engine.sync({ st.ways(point(p)).contains { $0.last === o.node } }) { _ = closeOver(); return }
    let w = engine.sync { way(p) { $0 == .click || $0 == .up } }; var did = !held.isEmpty
    for (n, l) in w { let m = mark(n); guard was.contains(where: { $0.same(m) }) else { continue }; let mine = l.filter { $0.event == .click || $0.event == .up }; guard !mine.isEmpty else { continue }
      let turn = moving; for k in mine { if let q = layer(m) { did = run(k, q) || did }; if turn != moving { return } }; if did { break } }
    if did { last = p; move(p) } else { flash(0.5) } }
  func wheel(_ p: CGPoint, _ d: CGPoint) {
    motion.settle(); motion.moved(); let s = now!, z = s.canvas.zoom, by = CGPoint(x: -d.x / z, y: -d.y / z)
    let r: (CGRect, Bool)? = engine.sync { for w in s.stage.ways(point(p), most: 3) { for n in w { if s.stage.room(n) != nil { let o = s.stage.offset(n); if let r = s.stage.scroll(n, to: CGPoint(x: o.x + by.x, y: o.y + by.y)) { return (r, true) } } } }; return nil }
    if let r { s.touched = true; s.canvas.invalidate(r.0) } else if by.y != 0 { scroll(s, to: s.canvas.origin.y + by.y) }; if hints.opacity > 0 { hints.opacity = 0 } }
  /// Lights up everything that can be clicked.
  func flash(_ t: Double) {
    let s = now!, c = s.canvas, p = CGMutablePath(); engine.sync { for q in s.spots { if let n = q.node, s.stage.holds(n), q.links.contains(where: { [.click, .press, .down, .up, .hover].contains($0.event) }) { let r = c.screen(n.pageFrame).insetBy(dx: 0.5, dy: 0.5); if r.width > 3, r.height > 3, r.width * r.height < area.bounds.width * area.bounds.height * 0.8 { p.addRoundedRect(in: r, cornerWidth: min(4, r.width / 2), cornerHeight: min(4, r.height / 2)) } } } }
    CATransaction.begin(); CATransaction.setDisableActions(true); hints.path = p; hints.opacity = 0; CATransaction.commit()
    let a = CAKeyframeAnimation(keyPath: "opacity"); a.values = [0, 1, 1, 0]; a.keyTimes = [0, 0.15, 0.7, 1]; a.duration = t; hints.add(a, forKey: "flash") }

  // MARK: Keys
  private static let codes: [UInt16: Int] = [36: 13, 76: 13, 53: 27, 49: 32, 48: 9, 51: 8, 117: 46, 123: 37, 126: 38, 124: 39, 125: 40]
  /// The number that the format has for a key.
  static func code(_ e: NSEvent) -> Int? { codes[e.keyCode] ?? e.charactersIgnoringModifiers?.uppercased().unicodeScalars.first.map { Int($0.value) } }
  func key(_ e: NSEvent) -> Bool {
    let code = Self.code(e) ?? -1
    for q in now.spots { if let n = q.node, let l = q.links.first(where: { $0.event == .key && $0.keys.contains(code) }), engine.sync({ now.stage.holds(n) }) { if run(l, n) { return true } } }
    switch e.keyCode {
    case 53: if !closeOver() { close() }
    case 123: goBack()
    case 125, 49, 121: scroll(now, to: now.canvas.origin.y + now.canvas.visiblePage.height * (e.keyCode == 125 ? 0.15 : 0.85))
    case 126, 116: scroll(now, to: now.canvas.origin.y - now.canvas.visiblePage.height * (e.keyCode == 126 ? 0.15 : 0.85))
    default: switch e.charactersIgnoringModifiers?.lowercased() { case "r": restart(); case "f": toggleSize(); case "l": flash(2); default: return false } }
    return true }
  /// Every key pressed in the window while a prototype plays comes here first: nothing may reach the design behind it.
  func takes(_ e: NSEvent) -> Bool {
    let r = window?.firstResponder; if r !== touch, let c = r as? Control, c.isDescendant(of: bar), [36, 48, 49, 76].contains(e.keyCode), !e.modifierFlags.contains(.command) { return false }     // a button in the bar
    if e.modifierFlags.contains(.command) { return PlayTouch.swallows(e) }
    if r !== touch { window?.makeFirstResponder(touch) }; if e.keyCode == 48 { return false }
    _ = key(e); return true }
  var isReady: Bool { now.canvas.idle }
  var kept: [Int] { ready.map(\.stage.index) }
}

/// Takes the pointer and the keys while a prototype plays.
final class PlayTouch: NSView {
  weak var player: Player?
  override var isFlipped: Bool { true }
  override var acceptsFirstResponder: Bool { true }
  override func acceptsFirstMouse(for e: NSEvent?) -> Bool { true }
  override func updateTrackingAreas() { trackingAreas.forEach(removeTrackingArea); addTrackingArea(NSTrackingArea(rect: .zero, options: [.mouseMoved, .mouseEnteredAndExited, .activeInKeyWindow, .inVisibleRect], owner: self)); super.updateTrackingAreas() }
  private func at(_ e: NSEvent) -> CGPoint { convert(e.locationInWindow, from: nil) }
  override func mouseMoved(with e: NSEvent) { player?.move(at(e)) }
  override func mouseDragged(with e: NSEvent) {}
  override func mouseExited(with e: NSEvent) { player?.leave() }
  override func mouseDown(with e: NSEvent) { window?.makeFirstResponder(self); player?.down(at(e)) }
  override func mouseUp(with e: NSEvent) { player?.up(at(e)) }
  override func scrollWheel(with e: NSEvent) { let k: CGFloat = e.hasPreciseScrollingDeltas ? 1 : 12; player?.wheel(at(e), CGPoint(x: e.scrollingDeltaX * k, y: e.scrollingDeltaY * k)) }
  override func keyDown(with e: NSEvent) { if player?.key(e) != true { super.keyDown(with: e) } }
  /// Shortcuts of the editor would change the design behind the prototype. Only those for the app and the window go through.
  override func performKeyEquivalent(with e: NSEvent) -> Bool {
    player != nil && e.modifierFlags.contains(.command) && Self.swallows(e) }
  static func swallows(_ e: NSEvent) -> Bool { !["q", "h", "m", "w", "`", ","].contains(e.charactersIgnoringModifiers?.lowercased() ?? "") }
  override func isAccessibilityElement() -> Bool { true }
  override func accessibilityRole() -> NSAccessibility.Role? { .group }
  override func accessibilityLabel() -> String? { "Prototype" }
}

extension Browser {
  /// Plays from the selected screen, or from where the designer lets the prototype start.
  /// Menu items that leave the design alone.
  static let whilePlaying: Set<Selector> = [#selector(openSettings), #selector(closeTab), #selector(nextTab), #selector(previousTab), #selector(reopenTab), #selector(Editor.browse), #selector(Editor.newDesign), #selector(Editor.light), #selector(Editor.dark), #selector(Editor.system)]
  @objc func play() { start(playing: nil) }
  func start(playing from: Int?) {
    guard player == nil, showing == nil, editor.ready, let g = editor.engine, let r = editor.root, let page = editor.canvas.page, session?.problem == nil else { if player == nil { NSSound.beep() }; return }
    let starts = g.sync { g.scene.flows(editor.pageIndex) }; var i = from
    if i == nil, let n = editor.canvas.selected { var k = n; while let p = k.parent, p.p.type != "CANVAS", p.p.type != "SECTION" { k = p }; if ["FRAME", "SYMBOL", "INSTANCE"].contains(k.p.type ?? "") { i = k.index } }
    if i == nil { i = starts.first?.screen }
    if i == nil { let v = editor.canvas.visiblePage, m = CGPoint(x: v.midX, y: v.midY); let l = g.peek { Self.screens(page, $0) }; if let near = l.min(by: { hypot($0.box.midX - m.x, $0.box.midY - m.y) < hypot($1.box.midX - m.x, $1.box.midY - m.y) }) { i = g.peek { Session.find(near.path, in: page, $0) }?.index } }
    guard let i, let p = try? Player(g, page: editor.pageIndex, screen: i, starts: starts) else { Toast.show("There are no screens on this page to play", .info, in: r); return }
    Popup.current?.close(); Tooltip.hide(); editor.endTrial(); p.frame = r.bounds; p.autoresizingMask = [.width, .height]; r.addSubview(p); player = p; r.layoutSubtreeIfNeeded(); p.begin()
    p.onClose = { [weak self] in guard let self else { return }; self.player = nil; self.editor.window.makeFirstResponder(self.editor.canvas) }
  }
}
