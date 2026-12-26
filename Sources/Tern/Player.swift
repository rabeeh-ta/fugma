import AppKit
import FigCodec

/// Plays the prototype that the designer made: links between screens, buttons that react, frames that scroll.
///
/// Every screen is a canvas of its own on layers of its own. The next screen is drawn as soon as the pointer is on a link to it and
/// the last ones are kept, so that a click only has to show what is there already.
final class Player: NSView {
  /// One screen that is ready to be shown.
  final class Screen { fileprivate(set) var stage: Stage; let canvas: Canvas; var used = 0, spots: [Spot] = [], looked = false, walked = false, start = Date()
    /// States that were only shown while the pointer was there, when the screen was left.
    fileprivate var held: [Held] = []
    /// Its layers were made again on the way to it, so what was drawn before is out of date.
    fileprivate var late = false
    /// How far the layers that stay in place were carried along.
    var carried = CGPoint.zero
    /// How often its layers were made again. The stage before is kept until the next time: something may still move that belongs to it.
    fileprivate var turn = 0, former: Stage?
    /// Which state of the design it shows, see `edited`.
    fileprivate(set) var design = 0
    /// The work that makes its layers again beside the window, see `Remaking.swift`, how long that took last, how often it was out of date when it was done, and what waits for it.
    var job: Remaking?, cost: Double?, misses = 0, then: [() -> Void] = []
    /// Actions that need its layers and go on once they are made, in their order, see `hold`. `stuck`: they can't be made as they should be.
    var rest: [() -> Void] = [], resting = false, stuck = false
    init(_ s: Stage, _ c: Canvas) { stage = s; canvas = c } }
  struct Spot { weak var node: Node?; let links: [Link], lost: Link.Lost? }
  /// A layer the pointer is on or a timer belongs to. Copies are known by their key, since another state means other layers.
  /// All of them are told when a screen is made again, so there is one object for as long as anybody remembers it.
  final class Mark { let key: Stage.Key?; weak var node: Node?; init(key k: Stage.Key?, node n: Node?) { key = k; node = n }; func same(_ o: Mark) -> Bool { key != nil ? key == o.key : node != nil && node === o.node } }
  fileprivate struct Held { let mark: Mark, back: Int, to: Int, how: Link.Action }
  private(set) lazy var motion = PlayMotion(engine); private(set) lazy var gifs = GifShow(self)
  /// What variables are worth while this plays, and the modes of the page. nil is the design. It ends with a restart.
  private(set) var values: PlayValues?
  private var plays = false; private let marks = NSHashTable<Mark>.weakObjects(); private(set) var renewTimes: [Double] = []; var putTimes: [Double] = [], failed = 0
  /// For screen readers and for Tab, see `PlayVoice.swift`.
  private(set) lazy var voice = PlayVoice(self); private(set) lazy var skip: Button = { let b = Button("Skip to content", .primary, help: "Adapt content for screen readers") { [weak self] in self?.voice.turn(true) }; b.translatesAutoresizingMaskIntoConstraints = true; b.isHidden = true; return b }(); var skipWatch: NSKeyValueObservation?
  /// What was done since the start, for screens that are shown again and for those that match them.
  let memory = PlayMemory()

  let engine: Engine, ground: Int; private(set) var now: Screen!
  /// Around the screens, where the page has no color for that.
  static let dark = UI.c(20, 20, 22)
  /// The color around the screens: the one the page has for prototypes, or dark.
  private(set) var around = Player.dark
  /// One that is partly clear lets the dark through.
  static func mixed(_ c: [CGFloat]?) -> NSColor { guard let c, c.count > 3 else { return dark }; let own = NSColor(srgbRed: c[0], green: c[1], blue: c[2], alpha: 1); return c[3] >= 1 ? own : dark.usingColorSpace(.sRGB)?.blended(withFraction: max(c[3], 0), of: own) ?? own }
  /// A color of the design, so it looks as the profile of its file says.
  private func surround(_ c: NSColor) { let c = c == Self.dark ? c : c.seen(in: Desk.profile(of: self)); around = c; for v in [self, yard] { v.layer?.backgroundColor = c.cgColor }; dim() }
  /// Around a screen that is smaller than the glass of a device it is dark, whatever is behind the device.
  private var glass: NSColor { device != nil && framed ? .black : around }
  func dim() { area.layer?.backgroundColor = glass.cgColor; for s in ready { s.canvas.surround(glass) } }
  /// All the room there is, the body of a device in it, and the part that shows the screens: the glass of the device, or everything.
  let yard = PlayArea(), shell = DeviceView(), area = PlayArea()
  /// See `DeviceView.swift`.
  var device: PlayDevice?, deviceScale = DeviceScale.fit, framed = true, deviceZoom: CGFloat = 1
  /// The arrows and Restart stand below the prototype, as in Figma. https://help.figma.com/hc/en-us/articles/360040318013 (Presentation view layout)
  private let foot = NSView(), forth: Button
  private let bar = NSView(), back: Button, again: Button, lister: Button, side: PlaySide, hints = CALayer(), leading = CAShapeLayer(), looks = CAShapeLayer(), dead = CAShapeLayer(), name = NSTextField(labelWithString: "")
  private var ready: [Screen] = [], clock = 0, past: [Int] = [], ahead: [Int] = [], order: [Int]?, first: Int, waits: [Timer] = [], moving = 0
  /// Which layers the pointer is on, see `Pointing.swift`.
  private(set) lazy var pointing = Pointing(self)
  private var hovering: [Held] = [], pressing: [Held] = [], last: CGPoint?, linked = false
  /// See `Dragging.swift`. `late`: what waits until a screen that is pulled in has arrived.
  var dragging: Dragging?, late: (() -> Void)?, ending: (() -> Void)?, dragged = false, downAt = CGPoint.zero
  private var asked = false, greeted = false, rests = 0
  let touch = PlayTouch()
  /// What the options say, see `options`.
  var uiHidden = false, keysOff = false, hintsOff = false, sideShown = false
  /// Where the prototype begins: under the bar or at the top, beside the list of flows or at the left edge.
  private var edges: (under: NSLayoutConstraint, top: NSLayoutConstraint, beside: NSLayoutConstraint, left: NSLayoutConstraint, over: NSLayoutConstraint, down: NSLayoutConstraint)!
  /// How large the screens are shown, and which ways are recommended. See `PlayScale.swift`.
  var scale = PlayScale.actual, good: [PlayScale] = [], ways = PlayScale.allCases; private let full: Button
  var onClose: () -> Void = {}, starts: [Start]
  /// What happened, for tests.
  private(set) var story = "", stateTimes: [Double] = [], switchTimes: [Double] = []

  /// In the small window over the canvas, see `Preview.swift`: without the bar and the list, and with fewer keys.
  let inline: Bool
  /// What stands around it there and belongs to it.
  weak var chrome: NSView?
  /// Another screen came.
  var onArrive: () -> Void = {}
  /// Whether the pointer belongs to the edge of that window.
  var blocks: (NSEvent) -> Bool = { _ in false }
  init(_ g: Engine, page p: Int, screen i: Int, starts s: [Start], inline small: Bool = false) throws {
    inline = small; engine = g; ground = g.scene.pages[p]; first = i; starts = s; var go: () -> Void = {}, next: () -> Void = {}, restart: () -> Void = {}, list: () -> Void = {}, whole: () -> Void = {}, pick: (Int) -> Void = { _ in }
    back = Button("", icon: "chevron.left", .ghost, help: "Back (←)") { go() }; forth = Button("", icon: "chevron.right", .ghost, help: "Forward (→)") { next() }; again = Button("", icon: "arrow.counterclockwise", .ghost, help: "Restart (R)") { restart() }; lister = Button("", icon: "sidebar.squares.leading", .ghost, help: "Show sidebar") { list() }; side = PlaySide(s) { pick($0) }; full = Button("", icon: "arrow.up.left.and.arrow.down.right", .ghost, help: "Full screen (F)") { whole() }
    super.init(frame: .zero); go = { [weak self] in self?.previous() }; next = { [weak self] in self?.goOn() }; restart = { [weak self] in self?.startOver() }; list = { [weak self] in self?.toggleSide() }; whole = { [weak self] in self?.fullScreen() }; pick = { [weak self] in self?.restart(at: $0) }
    for v in [self, yard] { v.wantsLayer = true; v.themed { [weak self] in $0.layer?.backgroundColor = self?.around.cgColor } }; area.wantsLayer = true; area.themed { [weak self] in $0.layer?.backgroundColor = self?.glass.cgColor }; bar.fill(UI.panel); foot.fill(UI.panel); area.layer?.masksToBounds = true; yard.layer?.masksToBounds = true; area.layer?.cornerCurve = .continuous; shell.isHidden = true; yard.addSubview(shell); yard.addSubview(area)
    for v in [yard, side, bar, foot] as [NSView] { v.translatesAutoresizingMaskIntoConstraints = false; addSubview(v) }
    var more: Button!; more = Button("", icon: "slider.horizontal.3", .ghost, help: "Options") { [weak self] in guard let self else { return }
      options(from: more) }
    let left = NSStackView(views: [lister]), low = NSStackView(views: [back, forth, again]), right = NSStackView(views: [more, full, Button("", icon: "xmark", .ghost, help: "Close (Esc)") { [weak self] in self?.close() }])
    name.font = UI.font(11, .medium); name.textColor = UI.ink; name.lineBreakMode = .byTruncatingMiddle; name.alignment = .center; name.setContentCompressionResistancePriority(.init(1), for: .horizontal)
    for v in [left, name, right] as [NSView] { v.translatesAutoresizingMaskIntoConstraints = false; bar.addSubview(v); v.centerYAnchor.constraint(equalTo: bar.centerYAnchor).isActive = true }; left.spacing = 4; right.spacing = 4; low.spacing = 4; low.translatesAutoresizingMaskIntoConstraints = false; foot.addSubview(low)
    NSLayoutConstraint.activate([bar.topAnchor.constraint(equalTo: topAnchor), bar.leadingAnchor.constraint(equalTo: leadingAnchor), bar.trailingAnchor.constraint(equalTo: trailingAnchor), bar.heightAnchor.constraint(equalToConstant: 48),
      side.topAnchor.constraint(equalTo: bar.bottomAnchor), side.leadingAnchor.constraint(equalTo: leadingAnchor), side.bottomAnchor.constraint(equalTo: yard.bottomAnchor), yard.trailingAnchor.constraint(equalTo: trailingAnchor),
      foot.leadingAnchor.constraint(equalTo: leadingAnchor), foot.trailingAnchor.constraint(equalTo: trailingAnchor), foot.bottomAnchor.constraint(equalTo: bottomAnchor), foot.heightAnchor.constraint(equalToConstant: 40), low.centerXAnchor.constraint(equalTo: foot.centerXAnchor), low.centerYAnchor.constraint(equalTo: foot.centerYAnchor),
      left.leadingAnchor.constraint(equalTo: bar.leadingAnchor, constant: 12), right.trailingAnchor.constraint(equalTo: bar.trailingAnchor, constant: -12), name.centerXAnchor.constraint(equalTo: bar.centerXAnchor),
      name.leadingAnchor.constraint(greaterThanOrEqualTo: left.trailingAnchor, constant: 12), name.trailingAnchor.constraint(lessThanOrEqualTo: right.leadingAnchor, constant: -12)])
    edges = (yard.topAnchor.constraint(equalTo: bar.bottomAnchor), yard.topAnchor.constraint(equalTo: topAnchor), yard.leadingAnchor.constraint(equalTo: side.trailingAnchor), yard.leadingAnchor.constraint(equalTo: leadingAnchor), yard.bottomAnchor.constraint(equalTo: foot.topAnchor), yard.bottomAnchor.constraint(equalTo: bottomAnchor))
    // With one flow there is nothing to choose, so the list waits behind its button.
    lister.isHidden = starts.isEmpty; lister.toggles = true; sideShown = starts.count > 1 && !inline; uiHidden = inline; greeted = inline; side.now = i; frame()
    touch.player = self; touch.autoresizingMask = [.width, .height]; touch.wantsLayer = true; area.addSubview(touch)
    for l in [looks, dead, leading] { l.fillColor = nil; l.strokeColor = UI.accent.cgColor; l.lineWidth = 1; hints.addSublayer(l) }
    leading.fillColor = UI.accent.withAlphaComponent(0.22).cgColor; dead.strokeColor = UI.danger.cgColor; dead.lineDashPattern = [4, 3]; hints.opacity = 0; touch.layer?.addSublayer(hints)
    now = try make(i); let d = g.sync { g.scene.playSetting(p) }; surround(Self.mixed(d.ground)); (scale, good) = PlayScale.first(d, screen: now.stage.size); ways = PlayScale.all(d); device = d.shown; if inline { scale = .width }; if device != nil { scale = .actual; dim() }
  }
  required init?(coder: NSCoder) { nil }
  /// Called once it is in the window and has its size.
  func begin() { place(); touch.frame = area.bounds; for s in ready { s.canvas.frame = area.bounds }; let s = now!; settle(s); begun = true; if !inline { window?.makeFirstResponder(touch) }
    func show() { guard now === s else { return }; s.canvas.isHidden = false; arrived(s) }; if remake(s) { show() } else { s.then.append(show) } }
  private var begun = false
  override func setFrameSize(_ n: NSSize) { super.setFrameSize(n); layoutSubtreeIfNeeded(); guard now != nil else { return }; place(); guard area.bounds.width > 10 else { return }; refit() }
  private func frame() {
    let s = sideShown && !uiHidden && !starts.isEmpty; bar.isHidden = uiHidden; foot.isHidden = uiHidden; side.isHidden = !s; lister.chosen = s; lister.toolTip = s ? "Hide sidebar" : "Show sidebar"
    NSLayoutConstraint.deactivate([edges.under, edges.top, edges.beside, edges.left, edges.over, edges.down]); NSLayoutConstraint.activate([uiHidden ? edges.top : edges.under, s ? edges.beside : edges.left, uiHidden ? edges.down : edges.over]) }
  /// The bar or the list came or went.
  func arrange() { hurry(); motion.settle(); frame(); layoutSubtreeIfNeeded(); place(); if window?.firstResponder.map({ ($0 as? NSView)?.isHiddenOrHasHiddenAncestor == true }) ?? false { window?.makeFirstResponder(touch) }; refit() }
  func toggleKeys() { keysOff.toggle(); back.toolTip = keysOff ? "Back" : "Back (←)"; forth.toolTip = keysOff ? "Forward" : "Forward (→)"; again.toolTip = keysOff ? "Restart" : "Restart (R)"; full.toolTip = keysOff ? "Full screen" : "Full screen (F)" }
  /// Another size of the window or the screen: what was at the top stays there.
  func refit() { for s in ready { settle(s, at: s.canvas.origin); spread(s) }; unlight(); if begun { remakeNow() } }
  /// What is open over a screen stands in the middle or at the edge of the window as it is now, and what covers the screen is as large as that.
  func spread(_ s: Screen) { guard !s.stage.over.isEmpty else { return }; let v = view(s), l = engine.sync { engine.painter.affected(s.stage.place(in: v)) }; if !l.isEmpty { s.canvas.invalidate(l) } }

  // MARK: Screens
  /// It is as in the design at first. What variables are worth, and the window it is laid out for, come beside the window, see `remake`.
  private func make(_ i: Int) throws -> Screen {
    clock += 1
    let st = try engine.sync { guard engine.scene.pages.contains(ground) else { throw FigError.truncated }; return try Stage(engine.scene, screen: i, ground: ground) }, c = Canvas(frame: area.bounds)
    c.autoresizingMask = [.width, .height]; c.budget = 48; c.names.hidden = true; c.isHidden = true; c.engine = engine; c.page = st.page; c.only = CGRect(origin: .zero, size: st.size); c.surround(glass); area.addSubview(c, positioned: .below, relativeTo: touch)
    let s = Screen(st, c); s.used = clock; s.design = design; ready.append(s); if area.bounds.width > 10 { settle(s) }
    while ready.count > 4, let k = ready.indices.filter({ ready[$0] !== now && ready[$0] !== s }).min(by: { ready[$0].used < ready[$1].used }) { drop(ready[k]) }
    return s
  }
  private func drop(_ s: Screen) { s.job?.stop(); s.job = nil; s.then = []; s.rest = []; s.canvas.reset(); s.canvas.engine = nil; s.canvas.page = nil; s.canvas.removeFromSuperview(); ready.removeAll { $0 === s } }
  /// A screen from the ones that are ready if possible. How it should look by now is up to `dress`.
  private func screen(_ i: Int) -> Screen? {
    if let s = ready.filter({ $0.stage.index == i && $0 !== now }).max(by: { $0.used < $1.used }) { clock += 1; s.used = clock; return s }
    return try? make(i) }
  /// Brings a screen to what it shows when somebody gets there now: what is remembered of it and of its matches, or what the design has. Nothing is open over it.
  /// https://help.figma.com/hc/en-us/articles/360039818254 (Back leads to the screen before, not to an overlay)
  private func dress(_ s: Screen, _ t: PlayMemory.Takes, ahead: Bool = false) {
    s.late = isOld(s); if s.late { engine.sync { s.stage.close(s.stage.over.count) }; if !ahead { remake(s) }; s.looked = false; s.walked = false; s.spots = [] }
    let from = now.stage.index, r = engine.sync { () -> PlayMemory.Arrived in let st = s.stage; var box = CGRect.null
      if !st.over.isEmpty { box = st.over.reduce(box) { $0.union(st.area($1.node)).union($1.veil.map(st.area) ?? .null) }; st.close(st.over.count) }
      var r = memory.arrive(st, t, from: from); r.area = r.area.union(box); if r.at.y > 0 || !st.moved.isEmpty { st.learn(in: st.screen, within: 0.004); r.area = r.area.union(st.stick()) }; return r }
    if r.remade { s.looked = false; s.walked = false; s.spots = []; s.canvas.only = CGRect(origin: .zero, size: s.stage.size) }
    if !r.area.isNull { motion.moved(); s.canvas.invalidate(r.area) }; settle(s, at: r.at); if ahead { remake(s, wait: false) } }
  /// Puts it in the window at its scale, scrolled as far as `p` says or there is room for.
  func settle(_ s: Screen, at p: CGPoint = .zero) {
    let b = area.bounds.size, z = s.stage.size, c = s.canvas; guard z.width > 0, z.height > 0 else { return }
    let k = device == nil ? scale.zoom(z, in: b) : deviceZoom; c.zoom = k; let v = CGSize(width: b.width / k, height: b.height / k)
    c.origin = CGPoint(x: z.width <= v.width + 0.5 ? z.width / 2 - v.width / 2 : min(max(p.x, 0), z.width - v.width), y: z.height <= v.height + 0.5 ? z.height / 2 - v.height / 2 : min(max(p.y, 0), z.height - v.height)); let stay = carry(s); if !stay.isEmpty { c.invalidate(stay) }; c.arrange() }
  private func tall(_ s: Screen) -> Bool { s.stage.size.height * s.canvas.zoom > area.bounds.height + 0.5 }
  private func view(_ s: Screen) -> CGRect { s.canvas.visiblePage.intersection(CGRect(origin: .zero, size: s.stage.size)) }
  /// Moves the whole screen. What the designer pinned, and what is open over it, stays where it is in the window.
  private func scroll(_ s: Screen, to y: CGFloat, x: CGFloat? = nil) {
    let c = s.canvas, v = c.visiblePage, z = s.stage.size; var to = c.origin
    if tall(s) { to.y = min(max(y, 0), max(z.height - v.height, 0)) }; if let x, z.width > v.width + 0.5 { to.x = min(max(x, 0), z.width - v.width) }
    guard abs(to.x - c.origin.x) + abs(to.y - c.origin.y) > 0.01 else { return }; c.origin = to; let stay = carry(s); if stay.isEmpty { c.arrange() } else { c.invalidate(stay); c.arrange() }; voice.follow() }

  /// Takes what stays in place along to where the window is now. Returns what has to be drawn again.
  private func carry(_ s: Screen) -> [CGRect] {
    let o = s.canvas.origin, to = CGPoint(x: max(o.x, 0), y: max(o.y, 0)), d = CGPoint(x: to.x - s.carried.x, y: to.y - s.carried.y); guard abs(d.x) + abs(d.y) > 0.001 else { return [] }; s.carried = to
    return engine.sync { let st = s.stage; st.window = to; let l = st.pinned() + st.over.flatMap { [$0.veil, $0.node].compactMap { $0 } }; return (l.map { n in let a = st.area(n); st.move(n, by: d); return a.union(st.area(n)) } + [st.stick(top: to.y)]).filter { !$0.isNull } } }

  /// The new screen is on show: look for what can be used on it, a little at a time, and get ready for where it leads.
  private func arrived(_ s: Screen) {
    seen.removeAll { $0 == s.stage.index }; seen.append(s.stage.index); s.start = Date(); name.stringValue = engine.sync { engine.scene.title(s.stage.index) }; back.isEnabled = canGoBack; back.isOn = canGoBack
    waits.forEach { $0.invalidate() }; waits = []; armed = []; if s.looked { for q in s.spots { arm(q.node, q.links, s) } } else { look(s) }
    // Coming back to a screen, nothing is lit up by a pointer that has long gone.
    let old = s.held; s.held = []; for h in old.reversed() { undo(h, still: true) }
    gifs.arrive(s); voice.changed(); onArrive(); if let p = last { move(p) }; NSAccessibility.post(element: self, notification: .layoutChanged) }
  /// `inside` is something that was opened over the screen; else everything on it.
  private func look(_ s: Screen, _ inside: Node? = nil) {
    s.looked = true; var todo = inside.map { [$0] }, left = 40_000; let turn = s.turn
    func some() { engine.run(urgent: false, keep: true) { [weak self, weak s] in
      guard let self, let s else { return }; var out: [Spot] = [], stuck = false
      var l = todo ?? s.stage.page.children.reversed()
      let end = Date().addingTimeInterval(0.006); var first = true; while first || Date() < end && !self.engine.isWanted, left > 0, let n = l.popLast() { first = false; left -= 1; guard n.p.visible != false, s.stage.holds(n) else { continue }; if let q = self.spot(n, s) { out.append(q) }; stuck = s.stage.learn(n) || stuck; if n.hasChildren, n.p.type != "BOOLEAN_OPERATION" { l += n.children.reversed() } }
      todo = l; let more = !l.isEmpty && left > 0, late = stuck ? s.stage.stick() : .null
      DispatchQueue.main.async { guard self.window != nil, s.turn == turn else { return }; if !late.isNull { s.canvas.invalidate(late) }; out.removeAll { q in s.spots.contains { $0.node === q.node } }; s.spots += out; if s === self.now { for q in out { self.arm(q.node, q.links, s) } }
        if more { if s === self.now { some() } else { s.looked = false; s.walked = false; s.spots = [] } } else if s === self.now { if inside == nil { s.walked = true; self.greet(s) }; self.foresee(s) } } } }
    some() }
  private func spot(_ n: Node, _ s: Screen) -> Spot? { let l = s.stage.links(n), x = s.stage.lost(n); return l.isEmpty && x == nil ? nil : Spot(node: n, links: l, lost: x) }
  /// All links of the screen are known now. Whoever starts on one that leads nowhere should know why nothing happens.
  private func greet(_ s: Screen) {
    if asked { asked = false; showKinds() } else if !greeted, s.spots.contains(where: { $0.lost != nil }), !s.spots.contains(where: { $0.links.contains { $0.leads || $0.sets } }) { say("The links on this screen lead to screens that aren't in this file") }
    greeted = true }
  func tell(_ s: String) { story += s + "\n" }
  /// A few words at the bottom of the prototype.
  func say(_ t: String) { story += "said \(t)\n"; Toast.show(t, .info, in: self) }
  private func say(_ l: Link.Lost) { say(l == .gone ? "The screen this led to isn't in this file" : "This link has no screen to go to") }
  /// Draws the screens that most links lead to, once this one is done.
  private func foresee(_ s: Screen) {
    guard s === now, s.canvas.idle else { if s === now { DispatchQueue.main.asyncAfter(deadline: .now() + 0.1) { [weak self] in self?.foresee(s) } }; return }
    var n: [Int: Int] = [:], how: [Int: Link.Action] = [:]; for q in s.spots { for l in q.links where l.event == .click { for a in l.every { if case .go = a.kind, let t = a.target { if let i = landing(t) { n[i, default: 0] += 1; if how[i] == nil { how[i] = a } } } } } }
    for (i, _) in n.sorted(by: { ($0.value, $1.key) > ($1.value, $0.key) }).prefix(2) where !ready.contains(where: { $0.stage.index == i }) { if let q = screen(i) { note(s); dress(q, how[i].map(PlayMemory.Takes.init) ?? .init(), ahead: true) } } }
  /// How far things are scrolled on it now.
  private func note(_ s: Screen) { engine.sync { memory.leave(s.stage, at: s.canvas.origin) } }

  // MARK: Going somewhere
  /// The screens that were shown since the start, for links to a section.
  private var seen: [Int] = []
  /// The screen that a link to this opens.
  private func landing(_ t: Int) -> Int? { engine.sync { engine.scene.opens(t, seen: seen) } }
  /// `fresh`: nothing is remembered from before.
  private func go(_ i: Int, _ a: Link.Action? = nil, remember: Bool = true, fresh: Bool = false, brief: Bool = false) {
    hurry(); guard let to = screen(i) else { return }; let from = now!, t = Date(), takes = a.map(PlayMemory.Takes.init) ?? .init(); guard to !== from else { return }; if !brief { visits = [] }
    note(from); if fresh { memory.clear() }
    // Cleared here and not on arrival: the pointer may light something up on the new screen before that is shown.
    from.held = hovering + pressing; hovering = []; pressing = []; pointing.forget()
    if !stepping { ahead = [] }; if remember { past.append(from.stage.index); if past.count > 200 { past.removeFirst() } }
    dress(to, takes); engine.sync { memory.forget(to.stage, in: to.stage.screen, places: takes.resetsPlaces, states: takes.resetsStates) }
    now = to; moving += 1; let turn = moving; unlight(); Toast.clear(); motion.settle(); var smart: PlayMotion.Turn?
    func show() {
      guard turn == moving else { return }
      // Whatever is there already is shown at once. Otherwise the old screen stays for a moment, never a blank one.
      if to.canvas.coverage.any < 0.99 && Date().timeIntervalSince(t) < 0.4 || to.late && !to.canvas.idle && Date().timeIntervalSince(t) < 0.15 || smart?.waiting == true && Date().timeIntervalSince(t) < 0.18 { DispatchQueue.main.asyncAfter(deadline: .now() + 0.004) { show() }; return }
      switchTimes.append(Date().timeIntervalSince(t) * 1000); to.canvas.isHidden = false; for s in ready where s !== to && s !== from { s.canvas.isHidden = true; s.canvas.layer?.removeAllAnimations() }
      smart?.going = false; if let m = smart?.motion { from.canvas.isHidden = true; area.addSubview(to.canvas, positioned: .below, relativeTo: touch); motion.play(m, on: to, a!); if dragging != nil { late = { [weak self] in self?.arrived(to) } } else { arrived(to) }; return }
      // Pulled along by the pointer.
      if let d = dragging { area.addSubview(to.canvas, positioned: .below, relativeTo: touch); let room = window(of: from).union(window(of: to)); d.pull.reach(room.size); d.slide = hold(from, to, a, room); d.slide?(d.pull.share); late = { [weak self] in from.canvas.isHidden = true; self?.arrived(to) }; return }
      area.addSubview(to.canvas, positioned: .below, relativeTo: touch); animate(from.canvas, to.canvas, a) { [weak self] in guard let self, self.now === to else { return }; from.canvas.isHidden = true }; arrived(to) }
    // One that has to be laid out first is shown when that is done. The old one stays until then.
    func start() { guard turn == moving else { return }; smart = motion.turn(from, to, a); show() }
    if remake(to) { to.then = []; start() } else { to.then = [start] }; story += "screen #\(i)\n" }
  /// The screen that somebody is on the way to isn't there yet, so nothing on it can be used.
  var isWaiting: Bool { !now.then.isEmpty }
  /// The same movement, standing still at the share it is told. Less than 0 ends it.
  private func hold(_ from: Screen, _ to: Screen, _ a: Link.Action?, _ room: CGRect) -> ((Double) -> Void)? {
    let old = from.canvas, new = to.canvas; guard let x = old.layer, let y = new.layer, let time = a?.time else { return nil }; for l in [x, y] { l.speed = 0; l.timeOffset = 0 }; CATransaction.flush(); animate(old, new, a, within: (room, engine.sync { [from, to].map { $0.canvas.screen(CGRect(origin: .zero, size: $0.stage.size)) } })) {}; CATransaction.flush()
    return { k in CATransaction.begin(); CATransaction.setDisableActions(true); for l in [x, y] { if k < 0 { l.removeAllAnimations(); l.mask = nil; l.speed = 1; l.timeOffset = 0 } else { l.timeOffset = min(time, 10) * min(k, 0.9999) } }; CATransaction.commit() } }
  /// What can be seen of a screen in the window.
  private func window(of s: Screen) -> CGRect { engine.sync { s.canvas.screen(CGRect(origin: .zero, size: s.stage.size)) }.intersection(area.bounds) }
  /// `within`: the movement goes over this part of the window, and only there, with where the two screens are in it.
  private func animate(_ old: Canvas, _ new: Canvas, _ a: Link.Action?, within: (room: CGRect, screens: [CGRect])? = nil, _ done: @escaping () -> Void) {
    let kind = a?.move ?? "INSTANT_TRANSITION", time = min(a?.time ?? 0, 10); guard kind != "INSTANT_TRANSITION", time > 0.01, !UI.calm, let x = old.layer, let y = new.layer else { return done() }
    CATransaction.begin(); CATransaction.setCompletionBlock(done); let pace = Pace(a!)
    func run(_ l: CALayer, _ k: String, _ from: CGFloat, _ to: CGFloat) { l.add(pace.animation(k, from, to), forKey: k)
      // The part that can be seen stays where it is while the screen moves in it. Nothing around the screen covers the other one.
      if let within, k != "opacity" { let r = within.room, f = within.screens[l === x ? 0 : 1].offsetBy(dx: -r.minX, dy: -r.minY), m = CALayer(), s = CALayer(), q = String(k.suffix(1)), at = q == "x" ? r.midX : r.midY, mid = q == "x" ? f.midX : f.midY
        m.masksToBounds = true; m.frame = r; s.backgroundColor = .black; s.frame = f; m.addSublayer(s); l.mask = m; m.add(pace.animation("position." + q, at - from, at - to), forKey: "stay"); s.add(pace.animation("position." + q, mid + from, mid + to), forKey: "go") } }
    let w = within?.room.width ?? area.bounds.width, h = within?.room.height ?? area.bounds.height, out = kind.contains("OUT_TO"), end = String(kind.split(separator: "_").last ?? "")
    if let (k, d) = ["LEFT": ("transform.translation.x", -w), "RIGHT": ("transform.translation.x", w), "TOP": ("transform.translation.y", -h), "BOTTOM": ("transform.translation.y", h)][end] {
      if out { area.addSubview(old, positioned: .below, relativeTo: touch); run(x, k, 0, d); if kind.hasPrefix("SLIDE") { run(y, k, -d * 0.3, 0); run(y, "opacity", 0, 1) } } else { run(y, k, d, 0); if kind.hasPrefix("PUSH") { run(x, k, 0, -d) } else if kind.hasPrefix("SLIDE") { run(x, k, 0, -d * 0.3); run(x, "opacity", 1, 0) } }
    } else { run(y, "opacity", 0, 1) }
    CATransaction.commit() }
  /// The arrow to the left: with a flow the screen that was seen before, without one the one before it in the order of the canvas.
  func previous() { if starts.isEmpty { ordered { [weak self] l in self?.step(l, -1) } } else { goBack() } }
  /// Back to the screen that was seen before, as an action says it.
  func goBack() {
    stepping = true; defer { stepping = false }; let was = now.stage.index
    while let i = past.popLast() { if stands(i) { ahead.append(was); go(i, remember: false); return } } }
  /// Whether forward or back is done just now: only then what was gone back from stays known.
  private var stepping = false
  /// The arrow to the right. With a flow the screen that was gone back from, else the next one in the order of the canvas that wasn't seen yet. Without a flow simply the next in that order.
  /// https://help.figma.com/hc/en-us/articles/360040318013 (Frame ordering and navigation)
  func goOn() {
    stepping = true; defer { stepping = false }; if !starts.isEmpty { while let i = ahead.popLast() { if stands(i) { go(i); return } } }; ordered { [weak self] l in self?.step(l, 1) } }
  private func step(_ l: [Int], _ d: Int) {
    let me = now.stage.index, at = l.firstIndex(of: me), rest = d > 0 ? Array(l[(at.map { $0 + 1 } ?? 0)...]) : Array(l[..<(at ?? 0)].reversed())
    guard let i = rest.first(where: { stands($0) && (starts.isEmpty || !seen.contains($0)) }) else { return }; stepping = true; go(i); stepping = false }
  /// The screens in their order, which takes reading all links of the page once, beside the window.
  private func ordered(_ f: @escaping ([Int]) -> Void) {
    if let order { f(order); return }; let e = engine, p = ground, d = design
    e.aside { [weak self] in let l = e.scene.playOrder(p) { e.breathe() }; DispatchQueue.main.async { guard let self, self.window != nil, self.design == d else { return }; self.order = l; f(l) } } }
  /// Whether this screen is still there.
  func stands(_ i: Int) -> Bool { engine.sync { engine.scene.stands(i) } }
  var canGoBack: Bool { !past.isEmpty || starts.isEmpty }
  /// While actions that waited are done, see `goOn(_:)`.
  var going = false
  /// From the first screen, as the design has it. The old one stays until the new one can be seen.
  /// Where it starts again from now on.
  func begin(at i: Int) { first = i }
  /// Back to where the flow starts that this screen is in, or to the first frame on the canvas. The small window goes to the frame it is for.
  /// https://help.figma.com/hc/en-us/articles/360040318013 (Restart)
  func startOver() {
    guard !inline, !starts.contains(where: { $0.screen == first }) else { restart(); return }; let e = engine, p = ground, from = first, l = starts.map(\.screen), d = design
    e.aside { [weak self] in let i = e.scene.flowStart(p, around: from, l) { e.breathe() }; DispatchQueue.main.async { guard let self, self.window != nil, self.design == d else { return }; self.restart(at: i) } } }
  func restart(at i: Int? = nil) { hurry(); values = nil; queued.forEach { $0.invalidate() }; queued = []; motion.settle(); if let i { first = i; side.now = i }; past = []; ahead = []; seen = []; surround(Self.mixed(engine.sync { engine.scene.pages.firstIndex(of: ground).flatMap { engine.scene.playSetting($0).ground } })); go(first, remember: false, fresh: true) }
  func close() { dragging = nil; ending = nil; late = nil; motion.loose(); for s in ready { s.job?.stop() }; if plays { plays = false; engine.sync { engine.scene.modes.play(false) } }; gifs.stop(); (waits + queued).forEach { $0.invalidate() }; waits = []; queued = []; moving += 1; for s in ready { drop(s) }; removeFromSuperview(); onClose() }

  // MARK: Doing what a link says
  func mark(_ n: Node) -> Mark { let m = Mark(key: now.stage.key(n), node: n); if m.key == nil { marks.add(m) }; return m }
  func layer(_ m: Mark) -> Node? { if let k = m.key { return now.stage.copy(k) }; return m.node.flatMap { now.stage.holds($0) ? $0 : nil } }
  @discardableResult private func show(_ m: Node, _ to: Int, _ a: Link.Action? = nil) -> Bool {
    let s = now!, t = Date(); var plan: PlayMotion.Plan?; let done: (node: Node, area: CGRect)? = engine.sync { plan = motion.before(s, m, a, showing: to); guard var r = (try? s.stage.change(m, to, a)) ?? nil else { return nil }; if a?.resetsStates != true { r.area = r.area.union(memory.inside(s.stage, r.node)) }; if !r.area.isNull { r.area = engine.painter.affected(r.area) }; return r }; guard let r = done else { return false }
    s.canvas.only = CGRect(origin: .zero, size: s.stage.size); motion.change(s, r.area, plan); stateTimes.append(Date().timeIntervalSince(t) * 1000)
    gifs.changed()
    // What can be used in the new state, and its timers, such as a turning wheel. The layers it replaced are gone.
    s.spots.removeAll { $0.node.map { !s.stage.holds($0) } ?? true }
    let late: CGRect = engine.sync { var n = 0, stuck = false; func go(_ k: Node) { n += 1; guard n < 200, k.p.visible != false else { return }; stuck = s.stage.learn(k) || stuck; let l = s.stage.links(k); if let q = spot(k, s) { s.spots.append(q) }; if l.contains(where: { $0.event == .wait }) { arm(k, l, s, again: true) }; for c in k.children { go(c) } }; go(r.node); return stuck ? s.stage.stick() : .null }
    voice.changed(); redraw(s, [late]); return true }
  /// Those that wait since this screen came, so that none is started twice when the screen is looked through again.
  private var armed: [(mark: Mark, state: Int?)] = []
  private func arm(_ n: Node?, _ links: [Link], _ s: Screen, again: Bool = false) {
    guard let n, s === now else { return }; if !again, links.contains(where: { $0.event == .wait }) { let m = mark(n), state = s.stage.state(n); if armed.contains(where: { $0.mark.same(m) && $0.state == state }) { return }; armed.append((m, state)) }
    for l in links where l.event == .wait { let m = mark(n), state = s.stage.state(n); waits.removeAll { !$0.isValid }; guard waits.count < 200 else { return }
      waits.append(Timer.scheduledTimer(withTimeInterval: max(l.wait, 0.05), repeats: false) { [weak self] _ in guard let self, self.now === s, let k = self.layer(m), s.stage.state(k) == state else { return }; self.run(l, k) }) } }
  /// Draws these places again, with whatever blurs what is under it.
  private func redraw(_ s: Screen, _ l: [CGRect]) { let l = l.filter { !$0.isNull }; if !l.isEmpty { s.canvas.invalidate(engine.sync { engine.painter.affected(l) }) } }

  // MARK: Variables
  /// Said once: neither the If nor the Else is done, since either could be the wrong one. A moment later, so that it is still there after a change of screens.
  private var wondered = false
  private func puzzled() { story += "unknown\n"; guard !wondered else { return }; wondered = true; DispatchQueue.main.async { [weak self] in self?.say("This prototype has a condition \(appName) can't play yet") } }
  /// Other values from now on. The screen follows with the next step that needs its layers, or at the end of the list.
  private func take(_ v: PlayValues) { values = v; if !plays { plays = true; engine.sync { engine.scene.modes.play(true) } } }
  /// A copy shows another state: variables that decide its properties follow.
  private func tell(_ m: Mark, _ was: Int) { if let n = layer(m), let v = engine.sync({ now.stage.tell(n, was: was, values) }) { take(v); remakeNow() } }
  /// The window that screens are laid out for, when they follow it.
  var room: CGSize? { scale == .responsive && area.bounds.width > 10 ? device?.size ?? area.bounds.size : nil }
  /// Other values or another window since it was made.
  func isOld(_ s: Screen) -> Bool { s.stage.values !== values || s.stage.room != room || s.design != design }
  /// Makes the layers of a screen again for what the variables are worth now. States, scrolled frames, what is open over it, the pointer and the timers stay as they are.
  func renew(_ s: Screen) {
    guard isOld(s) else { return }; s.job?.stop(); s.job = nil; let t = CACurrentMediaTime(); let fresh = s.design != design; guard let r = engine.sync({ (try? s.stage.remade(values, room: room, fresh: fresh, keep: fresh ? remembered : [])).map { engine.painter.widened($0, from: s.stage) } }) else { return }
    s.cost = (CACurrentMediaTime() - t) * 1000; put(r, on: s, design); renewTimes.append((CACurrentMediaTime() - t) * 1000); let l = s.then; s.then = []; l.forEach { $0() }; goOn(s) }
  /// The layers that were made again come on show. In another size everything is drawn anew, else only what looks different.
  func put(_ r: Stage.Remade, on s: Screen, _ d: Int) {
    engine.sync { r.stage.take(s.stage) }; let edited = d != s.design; s.design = d
    let large = s.stage.size; s.former = s.stage; s.stage = r.stage; s.turn += 1; motion.moved(); s.canvas.only = CGRect(origin: .zero, size: r.stage.size)
    if r.stage.size != large { settle(s, at: s.canvas.origin); spread(s); s.canvas.invalidate([.infinite]) } else { spread(s); if edited { s.canvas.invalidate([.infinite]) } }
    for m in marks.allObjects { if let n = m.node, let h = r.heirs[ObjectIdentifier(n)] { m.node = h } }
    if edited { s.walked = false; if s !== now { s.looked = false; s.spots = [] } }
    if s === now { if s.walked { engine.sync { s.spots = s.spots.compactMap { q in q.node.flatMap { r.heirs[ObjectIdentifier($0)] }.flatMap { spot($0, s) } }; var n = 0, known = Set(s.spots.compactMap { $0.node.map(ObjectIdentifier.init) })
        // What wasn't there before can be used too, and its timers begin.
        func go(_ k: Node) { n += 1; guard n < 2000, k.p.visible != false else { return }; if let q = spot(k, s) { if known.insert(ObjectIdentifier(k)).inserted { s.spots.append(q) }; if q.links.contains(where: { $0.event == .wait }) { arm(k, q.links, s, again: true) } }; for c in k.children { go(c) } }; r.new.forEach(go) } } else if s.looked { s.spots = []; look(s) } }
    if !r.areas.isEmpty, !edited { s.canvas.invalidate(r.areas) }; if s === now { gifs.changed(); voice.changed(); story += "values\n" } }
  /// The layers that the pointer or a timer belongs to.
  var remembered: [Node] { marks.allObjects.compactMap(\.node) }
  /// Goes up with every change of the design while that is worked on beside the prototype.
  private(set) var design = 0
  /// Something in the design is different. What is on show is made again beside the window, as soon as nobody waits for something else. False when its screen isn't there any more.
  func edited() -> Bool {
    design += 1; order = nil; let on = engine.sync { () -> Bool in guard engine.scene.stands(now.stage.index) else { return false }
      if now.stage.over.contains(where: { !engine.scene.stands($0.index) }) { now.stage.close(now.stage.over.count) }; return true }; guard on else { return false }
    for s in ready where s !== now && !stands(s.stage.index) { drop(s) }
    if let p = engine.scene.pages.firstIndex(of: ground) { let d = engine.sync { engine.scene.playSetting(p) }; surround(Self.mixed(d.ground)); if d.shown != device { let had = device != nil; device = d.shown; if (device != nil) != had { scale = device != nil ? .actual : inline ? .width : .actual }; dim(); place(); refit() } }
    if begun { remakeNow(wait: false) }; return true }
  /// The pointer left what it had changed. `still`: without a movement.
  private func undo(_ h: Held, still: Bool = false) {
    guard let n = layer(h.mark), let was = now.stage.state(n), let to = engine.sync({ now.stage.returning(was, from: h.to, to: h.back) }), show(n, to, still ? nil : h.how) else { return }; tell(h.mark, was) }
  /// Whether what started this still holds: the pointer is there, or still pressed. The other triggers are over at once.
  private func lasts(_ l: Link, _ m: Mark, _ home: Screen) -> Bool { switch l.event { case .hover: return now !== home || pointing.isOn(m); case .press: return now !== home || pointing.isPressed(m); default: return true } }

  // MARK: Back from what only lasts a while
  private var visits: [Visit<Mark>] = []
  private func visit(_ l: Link, _ n: Node, _ back: Visit<Mark>.Back) -> Visit<Mark>? { guard l.event == .hover || l.event == .press else { return nil }; let s = now!; return Visit(event: l.event, mark: mark(n), spot: engine.sync { s.canvas.screen(n.pageFrame.intersection(s.stage.area(n))) }, back: back) }
  /// Goes back from those that are over. True when that led to another screen.
  @discardableResult private func end(_ over: (Visit<Mark>) -> Bool) -> Bool {
    for v in Visit.due(&visits, over) { switch v.back {
      case .screen(let i, let a): pointing.forget(); go(i, a.reversed, remember: false, brief: true); return true
      case .over(let t): if now.stage.over.last?.index == t { _ = closeOver() }
      case .swap(let was, let t, let a): if now.stage.over.last?.index == t, let r = replace(now, was, a.reversed, nil) { look(now, r) }
      case .place(let at, let boxes): let s = now!; for (m, o) in boxes { if let n = layer(m), let r = engine.sync({ s.stage.scroll(n, to: o).map(engine.painter.affected) }) { s.canvas.invalidate(r) } }; scroll(s, to: at.y, x: at.x) } }; return false }
  /// How far everything is scrolled.
  private var places: Visit<Mark>.Back { .place(now.canvas.origin, engine.sync { now.stage.moved.map { ($0.node, $0.at) } }.map { (mark($0.0), $0.1) }) }

  // For `Dragging.swift`.
  /// What is remembered, with how far this screen is scrolled now.
  func recalled() -> PlayMemory.Moment { note(now); return memory.moment }
  func recall(_ m: PlayMemory.Moment) { memory.moment = m }
  var trail: ([Int], [Int]) { (past, ahead) }
  func one(_ l: Link, _ a: Link.Action, _ n: Node) { _ = run(l, n, [a][...]) }
  func carryOn(_ l: Link, _ n: Node, _ rest: ArraySlice<Link.Action>) { _ = run(l, n, rest) }
  func back(_ c: Node, to state: Int) { let m = mark(c), was = now.stage.state(c); if show(c, state), let was { tell(m, was) } }
  /// Back on a screen that was only left for a moment, as if nothing had been.
  func returned(to s: Screen, _ history: ([Int], [Int])) { go(s.stage.index, remember: false); (past, ahead) = history }
  func far(_ o: Stage.Over, _ a: Link.Action) -> CGVector? {
    let v = view(now), f = engine.sync { o.node.pageFrame }, z = now.canvas.zoom, out = a.move.contains("_OUT_TO_") ? -1.0 : 1; guard !v.isNull, let w = ["LEFT": CGVector(dx: f.maxX - v.minX, dy: 0), "RIGHT": CGVector(dx: f.minX - v.maxX, dy: 0), "TOP": CGVector(dx: 0, dy: f.maxY - v.minY), "BOTTOM": CGVector(dx: 0, dy: f.minY - v.maxY)][String(a.move.split(separator: "_").last ?? "")] else { return nil }
    return hypot(w.dx, w.dy) * z > 8 ? CGVector(dx: w.dx * z * out, dy: w.dy * z * out) : nil }
  func shutQuietly() { if let o = now.stage.over.last { motion.forget(o); _ = closeOver() } }

  /// Does one link. True when something happened.
  @discardableResult func run(_ l: Link, _ n: Node) -> Bool {
    // Nothing overtakes a list that waits for its screen.
    guard !now.rest.isEmpty, !going else { return run(l, n, l.actions[...]) }; let m = mark(n), turn = moving, home = now!
    now.rest.append { [weak self] in if let self, self.moving == turn, self.lasts(l, m, home), let k = self.layer(m) { _ = self.run(l, k, l.actions[...]) } }; return true }
  /// Its steps one after the other, the whole list, also after one that leads to another screen. A step that moves something is over before the next one begins, as in Figma.
  /// `from`: the screen and the layer it began on, when these are the actions of a condition in it.
  private func run(_ l: Link, _ n: Node, _ list: ArraySlice<Link.Action>, from: (screen: Screen, mark: Mark)? = nil) -> Bool {
    var did = false; let home = from?.screen ?? now!, me = from?.mark ?? mark(n); defer { remakeNow() }
    // The layer as it is now: a step before may have made the screen again.
    var here: Node { now === home ? layer(me) ?? n : me.node ?? n }
    // From this step on once the layers are there. Not when the person went somewhere else meanwhile, or let go of what only lasts as long as the pointer is there or pressed.
    func wait(_ i: Int) -> Bool { let turn = moving, left = list[i...]; hold { [weak self] in
      guard let self, self.window != nil, self.moving == turn, self.lasts(l, me, home) else { return }; _ = self.run(l, self.now === home ? self.layer(me) ?? n : n, left, from: from) }; return true }
    // One press never holds the window up for the time of all its steps: what is left after a few milliseconds comes in the next turn, before anything else that is asked for.
    let start = CACurrentMediaTime(); func late(_ i: Int) -> Bool { guard i > list.startIndex, CACurrentMediaTime() - start > Self.turnTime else { return false }; let s = now!; _ = wait(i); DispatchQueue.main.async { [weak self] in self?.goOn(s) }; return true }
    for (i, a) in Swift.zip(list.indices, list) {
      switch a.kind { case .state, .over, .swap, .scroll: guard isUpToDate() else { return wait(i) }; if late(i) { return true }; case .go: if late(i) { return true }; default: break }
      switch a.kind {
      case .set(let g, let v): did = true; guard engine.sync({ home.stage.works(v, at: here, values) }) else { puzzled(); continue }; if let x = engine.sync({ home.stage.set(g, to: v, at: here, values) }) { take(x) }; continue
      case .mode(let g, let m): did = true; if let x = engine.sync({ home.stage.choose(m, for: g, values) }) { take(x) }; continue
      case .when(let l2): guard let l1 = engine.sync({ home.stage.chosen(l2, at: here, values) }) else { puzzled(); did = true; continue }; story += "condition: \(l1.count) of \(l2.map(\.actions.count))\n"; guard !l1.isEmpty else { did = true; continue }; _ = run(l, here, (l1 + list[(i + 1)...])[...], from: (home, me)); return true
      case .state: guard isUpToDate() else { return wait(i) }; guard now === home, let to = a.target, let c = engine.sync({ self.holder(here, to) }), now.stage.state(c) != to else { continue }
        let m = mark(c), was = now.stage.state(c)!; guard show(c, to, a) else { continue }; story += "state \(l.event)\n"; tell(m, was)
        if l.event == .hover { hovering.append(Held(mark: m, back: was, to: to, how: a)) } else if l.event == .press { pressing.append(Held(mark: m, back: was, to: to, how: a)) } else if let c = layer(m) { engine.sync { memory.forget(now.stage, in: c, places: a.resetsPlaces, states: a.resetsStates); memory.note(now.stage, c, to, byHand: l.event != .wait) } }
      case .go: guard let t = a.target else { continue }; guard let i = landing(t) else { say("There are no frames in this section"); continue }; let was = now!, v = visit(l, here, .screen(was.stage.index, a)); go(i, a, remember: v == nil, brief: v != nil); if let v, now !== was { visits.append(v) }
      case .over, .swap: guard let t = a.target else { continue }; guard isUpToDate() else { return wait(i) }; let s = now!
        // With nothing open there is only the screen itself to swap.
        if case .swap = a.kind, s.stage.over.isEmpty { if let i = landing(t) { go(i, a, remember: false) }; break }
        let from = s === home ? here : nil, v = from.flatMap { visit(l, $0, .over(t)) }, old = s.stage.over.last?.index; if case .swap = a.kind, let r = replace(s, t, a, from) { look(s, r); gifs.changed(); voice.changed(); story += "swap #\(t)\n"; if let old, old != t, let v = from.flatMap({ visit(l, $0, .swap(old, t, a)) }) { visits.append(v) }; break }
        let takes = PlayMemory.Takes(a), r: CGRect? = engine.sync { let modes = s.stage.modes(at: from); var r = CGRect.null; memory.leave(s.stage); guard let o = try? s.stage.open(t, view: view(s), from: from, offset: a.offset, modes: modes) else { return nil }; r = r.union(memory.arrive(s.stage, over: t, takes).area); if let n = s.stage.over.last?.node { memory.forget(s.stage, in: n, places: takes.resetsPlaces, states: takes.resetsStates) }; return r.union(s.stage.area(s.stage.over.last?.node ?? o.node)).union(o.veil.map(s.stage.area) ?? .null) }
        guard let r else { continue }; if case .over = a.kind, let o = s.stage.over.last { motion.open(s, o, r, a) } else { redraw(s, [r]) }; if let o = s.stage.over.last { look(s, o.node) }; gifs.changed(); voice.changed(); story += "over #\(t)\n"; if let v { visits.append(v) }
      case .close: guard closeOver() else { continue }
      case .back: goBack()
      case .scroll: guard isUpToDate() else { return wait(i) }; guard let t = a.target else { continue }; let v = visit(l, here, places); guard reveal(t, a) else { continue }; if let v { visits.append(v) }
      case .url(let u): guard let x = URL(string: u), ["http", "https", "mailto"].contains(x.scheme?.lowercased() ?? "") else { continue }; story += "link \(u)\n"; DispatchQueue.main.async { guard Prefs.mayLeave(to: x) else { return }; if Driver.hidden { Driver.opened.append(x.absoluteString) } else { NSWorkspace.shared.open(x) } } }
      did = true
      if i + 1 < list.endIndex, moves(a) { let turn = moving, rest = list[(i + 1)...]
        queued.removeAll { !$0.isValid }; queued.append(Timer.scheduledTimer(withTimeInterval: min(a.time, 10), repeats: false) { [weak self] _ in
          // Not when the person went somewhere else meanwhile, or let go of what only lasts as long as the pointer is there.
          guard let self, self.window != nil, self.moving == turn, self.lasts(l, me, home) else { return }; _ = self.run(l, self.now === home ? self.layer(me) ?? n : n, rest) }); return true } }
    return did }
  private var queued: [Timer] = []
  /// In seconds. Tests set it to 0, and every step that builds something comes in a turn of its own.
  nonisolated(unsafe) static var turnTime = 0.004
  /// The keys that are down, see `answer`.
  var keysDown = KeysDown()
  private func moves(_ a: Link.Action) -> Bool { switch a.kind { case .back, .close, .url, .set, .mode, .when: return false; default: return a.move != "INSTANT_TRANSITION" && a.time > 0.01 && !UI.calm } }
  /// The copy that shows another state for this layer. A step before may have made it anew, and the layer with it.
  private func holder(_ n: Node, _ to: Int) -> Node? { let s = now.stage; return s.holder(n, to).flatMap { c in s.holds(c) ? c : s.key(c).flatMap(s.copy) } }
  /// `Swap overlay`: another frame in the place of the one that is open, with its settings. nil when that can't be shown.
  private func replace(_ s: Screen, _ t: Int, _ a: Link.Action, _ from: Node?) -> Node? {
    guard let old = s.stage.over.last else { return nil }; let takes = PlayMemory.Takes(a); var plan: PlayMotion.Plan?
    guard let r: CGRect = engine.sync({ let modes = s.stage.modes(at: from), was = s.stage.area(old.node); memory.leave(s.stage); plan = motion.before(s, old.node, a); guard (try? s.stage.open(t, view: view(s), from: from, offset: nil, modes: modes, instead: old)) != nil else { return nil }
      let r = was.union(memory.arrive(s.stage, over: t, takes).area); if let n = s.stage.over.last?.node { memory.forget(s.stage, in: n, places: takes.resetsPlaces, states: takes.resetsStates) }; return r.union(s.stage.over.last.map { s.stage.area($0.node) } ?? .null) }), let o = s.stage.over.last else { return nil }
    for i in visits.indices { if case .over(old.index) = visits[i].back { visits[i] = Visit(event: visits[i].event, mark: visits[i].mark, spot: visits[i].spot, back: .over(t)) } }; motion.swap(s, old, o, r, plan, a); return o.node }
  private func closeOver() -> Bool { hurry(); let s = now!; guard let o = s.stage.over.last else { return false }; let r = engine.sync { memory.leave(s.stage); let r = s.stage.area(o.node).union(o.veil.map(s.stage.area) ?? .null); s.stage.close(); return r }; motion.shut(s, o, r); voice.changed(); story += "closed\n"; return true }
  private func reveal(_ t: Int, _ a: Link.Action) -> Bool {
    let s = now!; guard let n = engine.sync({ () -> Node? in var f: Node?; s.stage.each { if $0.index == t { f = $0 }; return f == nil }; return f }) else { return false }
    if let (box, at) = engine.sync({ () -> (Node, CGPoint)? in var k = n.parent; while let c = k { if s.stage.room(c) != nil { let f = n.pageFrame, g = c.pageFrame, o = s.stage.offset(c); return (c, CGPoint(x: o.x + f.minX - g.minX, y: o.y + f.minY - g.minY)) }; k = c.parent }; return nil }) {
      let o = engine.sync { s.stage.offset(box) }
      motion.glide(s, a) { [weak self, weak box] v in guard let self, let box, s === self.now else { return false }; if let r = self.engine.sync({ s.stage.scroll(box, to: CGPoint(x: o.x + (at.x - o.x) * v, y: o.y + (at.y - o.y) * v)).map(self.engine.painter.affected) }) { s.canvas.invalidate(r) }; return true }
    } else { let o = s.canvas.origin.y, y = n.pageFrame.minY; motion.glide(s, a) { [weak self] v in guard let self, s === self.now else { return false }; self.scroll(s, to: o + (y - o) * v); return true } }
    return true }

  /// Does what a click on a layer does, for those who don't use a pointer.
  func use(_ n: Node) {
    let m = mark(n), turn = moving; for l in engine.sync({ now.stage.links(n) }) where l.event == .click || l.event == .down || l.event == .up { if let q = layer(m) { run(l, q) }; if turn != moving { return } } }
  /// Scrolls until a layer is in view.
  func reveal(_ n: Node) {
    let s = now!; var k = n.parent; while let c = k { if let r = engine.sync({ () -> CGRect? in guard s.stage.room(c) != nil else { return nil }; let f = n.pageFrame, g = c.pageFrame, o = s.stage.offset(c); if g.contains(f) { return nil }
        return s.stage.scroll(c, to: CGPoint(x: o.x + (f.maxX > g.maxX ? f.maxX - g.maxX : min(f.minX - g.minX, 0)), y: o.y + (f.maxY > g.maxY ? f.maxY - g.maxY : min(f.minY - g.minY, 0)))) }) { redraw(s, [r]) }; k = c.parent }
    let v = s.canvas.visiblePage, f = n.pageFrame; if f.maxY > v.maxY { scroll(s, to: s.canvas.origin.y + min(f.maxY - v.maxY + 16, f.minY - v.minY)) } else if f.minY < v.minY { scroll(s, to: f.minY - 16) } }

  // MARK: The pointer
  private func point(_ p: CGPoint) -> CGPoint { CGPoint(x: now.canvas.origin.x + p.x / now.canvas.zoom, y: now.canvas.origin.y + p.y / now.canvas.zoom) }
  /// Everything under the pointer that can be reached: what is open over the screen covers the rest.
  private func stack(_ p: CGPoint) -> [[Node]] {
    let st = now.stage, l = st.ways(point(p)); guard let o = st.over.last else { return l }
    return l.first?.last === o.node ? l.filter { $0.last === o.node } : o.veil != nil || o.closes ? [] : l }
  /// Layers under the pointer, inside out: the ones on top that do something, or else simply those on top.
  private func way(_ p: CGPoint, _ on: (Link.Event) -> Bool) -> [(node: Node, links: [Link])] {
    let st = now.stage, all = stack(p).map { $0.map { (node: $0, links: st.links($0)) } }; return all.first { $0.contains { $0.links.contains { on($0.event) } } } ?? all.first ?? [] }
  /// `real`: the pointer itself moved, instead of something under it.
  func move(_ p: CGPoint, real: Bool = false) {
    last = p; if isWaiting { return }; if end({ $0.event == .hover && !$0.spot.contains(p) }) { return }; for round in 0..<4 {
      // Never wait for a drawing just to follow the pointer: the next move comes soon enough.
      guard let w = engine.brief(round == 0 ? 0.01 : 0.03, { way(p) { $0 != .wait && $0 != .key } }) else { DispatchQueue.main.asyncAfter(deadline: .now() + 0.02) { [weak self] in if let self, self.last == p { self.move(p) } }; return }
      let marks = w.map { (mark: mark($0.node), links: $0.links) }, turn = moving
      // What a layer under the pointer opened may cover it: the pointer is still there.
      guard leave(allBut: marks.map(\.mark) + visits.filter { $0.event == .hover }.map(\.mark)), var changed = pointing.enter(marks, new: { l in if l.event == .click { for a in l.every.prefix(6) { if case .go = a.kind, let t = a.target { self.prepare(t, a) } } } }) else { return }
      linked = w.contains { $0.links.contains { [.click, .press, .down, .up, .drag].contains($0.event) } }; (linked ? NSCursor.pointingHand : NSCursor.arrow).set()
      // From before 16 November 2023: again and again while the pointer moves inside, or outside.
      if round == 0, real { for (m, links) in marks { for l in links where l.event == .mouseIn { if let n = layer(m) { changed = run(l, n) || changed; if turn != moving { return } } } }
        for q in now.spots where q.links.contains(where: { $0.event == .mouseOut }) { guard let n = q.node, engine.sync({ now.stage.holds(n) && !now.canvas.screen(n.pageFrame.intersection(now.stage.area(n))).contains(p) }) else { continue }; for l in q.links where l.event == .mouseOut { changed = run(l, n) || changed; if turn != moving { return } } } }
      if !changed { return } } }
  /// The pointer isn't on any layer now except these. False when that led to another screen.
  private func leave(allBut there: [Mark]) -> Bool { pointing.leave(allBut: there) { for h in hovering where !there.contains(where: { $0.same(h.mark) }) { hovering.removeAll { $0.mark.same(h.mark) }; undo(h) } } }
  /// The pointer is on a link: the screen it leads to is made ready, unless that is still leaving.
  private func prepare(_ t: Int, _ a: Link.Action) { guard let i = landing(t), i != now.stage.index, let s = screen(i), s.canvas.isHidden else { return }; note(now); dress(s, .init(a), ahead: true); if !isOld(s) { motion.foresee(now, s, a) } }
  func leave() { last = nil; NSCursor.arrow.set(); let l = pressing; pressing = []; l.forEach { undo($0) }; if end({ _ in true }) { return }; _ = leave(allBut: []) }
  func down(_ p: CGPoint) { hurry(); if isWaiting { pointing.pressed = []; return }; unlight(); downAt = p; dragged = false; let before = moving
    // Some pointers, and a screen that was scrolled, get here without a move before it.
    move(p); guard before == moving else { pointing.pressed = []; return }
    pointing.down(engine.sync { way(p) { [.press, .down, .click, .up].contains($0) } }.map { (mark: mark($0.node), links: $0.links) }) }
  func drag(_ p: CGPoint) { if dragging != nil { last = p; _ = pull(p); return }; let before = moving; move(p, real: true); if before == moving { _ = pull(p) } }
  func up(_ p: CGPoint) {
    last = p; if release() { pointing.pressed = []; return }; let held = pressing; pressing = []; held.forEach { undo($0) }; if end({ $0.event == .press }) || isWaiting { pointing.pressed = []; return }
    let st = now.stage
    if let o = st.over.last, o.closes, !engine.sync({ st.ways(point(p)).contains { $0.last === o.node } }) { pointing.pressed = []; _ = closeOver(); move(p); return }
    let (w, lost, under) = engine.sync { let w = way(p) { $0 == .click || $0 == .up }; return (w, w.map { st.lost($0.node) }, stack(p).lazy.compactMap { $0.lazy.compactMap { st.lost($0) }.first }.first) }
    var dead = hypot(p.x - downAt.x, p.y - downAt.y) < 12 && !pointing.pressed.isEmpty ? under : nil
    // The marks are made before any of them does something, which may make all layers anew.
    let r = pointing.up(w.map { (mark: mark($0.node), links: $0.links) }); guard r.stays else { return }; let did = r.did
    // A layer that did something and also has a link to a missing screen is told about; one further out is not what was meant.
    if let i = r.last { dead = r.leads ? nil : lost[...i].lazy.compactMap { $0 }.first }
    if let dead { say(dead) } else if !did, held.isEmpty, !dragged, !hintsOff { hint() }
    move(p) }
  func wheel(_ p: CGPoint, _ d: CGPoint) {
    motion.settle(); motion.moved(); unlight(); last = p; let s = now!, z = s.canvas.zoom, by = CGPoint(x: -d.x / z, y: -d.y / z)
    let r: (CGRect, Bool)? = engine.sync { for w in s.stage.ways(point(p), most: 3) { for n in w { if s.stage.room(n) != nil { let o = s.stage.offset(n); if let r = s.stage.scroll(n, to: CGPoint(x: o.x + by.x, y: o.y + by.y)) { return (engine.painter.affected(r), true) } } } }; return nil }
    if let r { s.canvas.invalidate(r.0); voice.follow() } else { scroll(s, to: s.canvas.origin.y + by.y, x: s.canvas.origin.x + by.x) }
    // Something else is under the pointer once it rests.
    rests += 1; let n = rests; DispatchQueue.main.asyncAfter(deadline: .now() + 0.08) { [weak self] in if let self, self.rests == n, self.now === s, self.last == p, self.pointing.pressed.isEmpty { self.move(p) } } }
  private func unlight() { asked = false; hints.removeAnimation(forKey: "flash") }
  /// A click beside everything: a blue box around whatever can be clicked, as in Figma. https://help.figma.com/hc/en-us/articles/360040318013 (Show hints on click)
  func hint() { light(0.5) { q in q.links.contains(where: \.pushed) ? 0 : nil } }
  /// Only in Fugma, from Actions and the menu bar: filled leads somewhere, an outline only changes how it looks, dashed leads to a screen that is missing.
  func showKinds() {
    guard now.walked else { asked = true; return }
    let n = light(2) { q in let use = q.links.filter { $0.pushed || $0.event == .hover }; return use.contains { $0.pushed && $0.leads } ? 0 : q.lost != nil ? 2 : use.isEmpty ? nil : 1 }
    if n[2] > 0 { say(n[0] + n[1] > 0 ? "Dashed links lead to screens that aren't in this file" : "The links here lead to screens that aren't in this file") } }
  /// Boxes around these layers for so many seconds. Returns how many of each kind are in view.
  @discardableResult private func light(_ t: Double, _ kind: (Spot) -> Int?) -> [Int] {
    let s = now!, c = s.canvas; var paths = [CGMutablePath(), CGMutablePath(), CGMutablePath()], n = [0, 0, 0], away = 0; let room = area.bounds; guard s.walked else { return n }
    engine.sync { let st = s.stage, o = st.over.last, only = o.flatMap { $0.veil != nil || $0.closes ? $0.node : nil }
      for q in s.spots { guard let k = q.node, st.holds(k), let kind = kind(q) else { continue }
        if let only { var up: Node? = k; while let u = up, u !== only { up = u.parent }; if up == nil { continue } }
        let f = c.screen(k.pageFrame.intersection(st.area(k))); guard !f.isNull, f.width > 3, f.height > 3 else { continue }; guard f.intersects(room) else { away += 1; continue }
        let r = f.insetBy(dx: 0.5, dy: 0.5); n[kind] += 1; paths[kind].addRoundedRect(in: r, cornerWidth: min(4, r.width / 2), cornerHeight: min(4, r.height / 2)) } }
    CATransaction.begin(); CATransaction.setDisableActions(true); leading.path = paths[0]; looks.path = paths[1]; dead.path = paths[2]; CATransaction.commit()
    let a = CAKeyframeAnimation(keyPath: "opacity"); a.values = [0, 1, 1, 0]; a.keyTimes = [0, 0.15, 0.7, 1]; a.duration = t; hints.add(a, forKey: "flash")
    story += "lit \(n[0]) leading, \(n[1]) looks, \(n[2]) dead, \(away) out of view\n"; return n }

  // MARK: Keys
  func key(_ e: NSEvent) -> Bool {
    if struck(e) { return true }
    // Without shortcuts only Esc is left, and the keys of the prototype itself.
    if keysOff, e.keyCode != 53 { return true }
    switch e.keyCode {
    case 53: if !closeOver() { close() }
    case 123: previous()
    case 124: goOn()
    // ⇧Space is for the small window itself, see `takes`.
    case 49: if !e.modifierFlags.contains(.shift) { goOn() }
    case 125, 121: scroll(now, to: now.canvas.origin.y + now.canvas.visiblePage.height * (e.keyCode == 125 ? 0.15 : 0.85))
    case 126, 116: scroll(now, to: now.canvas.origin.y - now.canvas.visiblePage.height * (e.keyCode == 126 ? 0.15 : 0.85))
    // The letters are ours only by themselves, so that Cmd+Z is no Z.
    default: guard e.modifierFlags.intersection([.command, .control, .option]).isEmpty else { return false }; switch e.charactersIgnoringModifiers?.lowercased() { case "r": startOver(); case "n": goOn(); case _ where inline: return false; case "f": fullScreen(); case "z": nextScale(); default: return false } }
    return true }
  func inBar(_ c: NSView) -> Bool { c.isDescendant(of: bar) || c.isDescendant(of: side) || c.isDescendant(of: foot) || chrome.map(c.isDescendant) == true }
  /// Every key pressed in the window while a prototype plays comes here first: nothing may reach the design behind it.
  func takes(_ e: NSEvent) -> Bool {
    let r = window?.firstResponder; if r === skip, !skip.isHidden, [36, 49, 76].contains(e.keyCode) { return false }; if e.keyCode == 48, let c = r as? Control, c === skip || inBar(c) { pass(from: c, back: e.modifierFlags.contains(.shift)); return true }; if r !== touch, let c = r as? Control, inBar(c), [36, 49, 76].contains(e.keyCode) || c is SideFlow && [125, 126].contains(e.keyCode), !e.modifierFlags.contains(.command) { return false }     // a button in the bar, or a flow
    if e.modifierFlags.contains(.command) { if inline { return struck(e) }; guard PlayTouch.swallows(e) else { return e.charactersIgnoringModifiers?.lowercased() == "k" && struck(e) }; if !struck(e), e.charactersIgnoringModifiers == "\\", uiHidden || !keysOff { toggleUI() }; return true }
    if r !== touch { window?.makeFirstResponder(touch) }; // The prototype may have a use for Tab itself. If not, it goes through what can be used, and then on to the bar.
    if e.keyCode == 48 { let back = e.modifierFlags.contains(.shift); if !struck(e), !tabbed(back: back) { pass(from: nil, back: back) }; return true }
    // The keys that open the small window close it again.
    if inline, e.keyCode == 49, e.modifierFlags.intersection([.command, .option, .control, .shift]) == .shift { if !struck(e) { close() }; return true }
    if [36, 49, 76].contains(e.keyCode), voice.press() { return true }
    _ = key(e); return true }
  var isReady: Bool { now.canvas.idle }
  var kept: [Int] { ready.map(\.stage.index) }
  func kept(_ s: Screen) -> Bool { ready.contains { $0 === s } }
}

/// Takes the pointer and the keys while a prototype plays.
final class PlayTouch: NSView {
  weak var player: Player?
  override var isFlipped: Bool { true }
  override var acceptsFirstResponder: Bool { true }
  override func acceptsFirstMouse(for e: NSEvent?) -> Bool { true }
  override func updateTrackingAreas() { trackingAreas.forEach(removeTrackingArea); addTrackingArea(NSTrackingArea(rect: .zero, options: [.mouseMoved, .mouseEnteredAndExited, .activeInKeyWindow, .inVisibleRect], owner: self)); super.updateTrackingAreas() }
  private func at(_ e: NSEvent) -> CGPoint { convert(e.locationInWindow, from: nil) }
  override func mouseMoved(with e: NSEvent) { if player?.blocks(e) != true { player?.move(at(e), real: true) } }
  override func mouseDragged(with e: NSEvent) { player?.drag(at(e)) }
  override func mouseExited(with e: NSEvent) { player?.leave() }
  override func mouseDown(with e: NSEvent) { window?.makeFirstResponder(self); player?.down(at(e)) }
  override func mouseUp(with e: NSEvent) { player?.up(at(e)) }
  override func scrollWheel(with e: NSEvent) { let k: CGFloat = (e.hasPreciseScrollingDeltas ? 1 : 12) / UI.scale; player?.wheel(at(e), CGPoint(x: e.scrollingDeltaX * k, y: e.scrollingDeltaY * k)) }
  override func keyDown(with e: NSEvent) { if player?.key(e) != true { super.keyDown(with: e) } }
  override func keyUp(with e: NSEvent) { player?.keysDown.release(e.keyCode); super.keyUp(with: e) }
  override func flagsChanged(with e: NSEvent) { player?.turned(e); super.flagsChanged(with: e) }
  // Nobody tells about keys that are let go while something else has the keyboard.
  @objc private func away() { player?.keysDown.letGo() }
  override func resignFirstResponder() -> Bool { away(); return super.resignFirstResponder() }
  override func viewDidMoveToWindow() { super.viewDidMoveToWindow(); let c = NotificationCenter.default; c.removeObserver(self); guard let w = window else { return }
    c.addObserver(self, selector: #selector(away), name: NSWindow.didResignKeyNotification, object: w); c.addObserver(self, selector: #selector(away), name: NSApplication.didResignActiveNotification, object: nil) }
  /// Shortcuts of the editor would change the design behind the prototype. Only those for the app and the window go through.
  override func performKeyEquivalent(with e: NSEvent) -> Bool {
    player?.inline == false && e.modifierFlags.contains(.command) && Self.swallows(e) }
  static func swallows(_ e: NSEvent) -> Bool { !["q", "h", "m", "w", "`", ",", "k"].contains(e.charactersIgnoringModifiers?.lowercased() ?? "") }
  override func isAccessibilityElement() -> Bool { true }
  override func accessibilityRole() -> NSAccessibility.Role? { .group }
  override func accessibilityLabel() -> String? { "Prototype" }
  override func accessibilityChildren() -> [Any]? { player?.voice.children ?? super.accessibilityChildren() }
  override var accessibilityFocusedUIElement: Any? { player?.voice.focused ?? super.accessibilityFocusedUIElement }
}

extension Browser {
  /// Plays from the selected screen, or from where the designer lets the prototype start.
  /// Menu items that leave the design alone.
  static let whilePlaying: Set<Selector> = [#selector(hotspotHints), #selector(flipTabs), #selector(Editor.commandPanel), #selector(togglePanels), #selector(openSettings), #selector(closeTab), #selector(nextTab), #selector(previousTab), #selector(reopenTab), #selector(Editor.browse), #selector(Editor.newDesign), #selector(Editor.newFromSketch), #selector(Editor.light), #selector(Editor.dark), #selector(Editor.system)]
  /// The frame that is selected, or something in it, else where the first flow starts, else a screen near by.
  func startScreen() -> Int? {
    guard let g = editor.engine, let page = editor.canvas.page else { return nil }
    let starts = g.sync { g.scene.flows(editor.pageIndex) }; var i: Int?
    if i == nil, let n = editor.canvas.selected { var k = n; while let p = k.parent, p.p.type != "CANVAS", p.p.type != "SECTION" { k = p }; if ["FRAME", "SYMBOL", "INSTANCE"].contains(k.p.type ?? "") { i = k.index } }
    if i == nil { i = starts.first?.screen }
    // The nearest screen that leads somewhere, as far as that is quickly found, else simply the nearest.
    if i == nil { let v = editor.canvas.visiblePage, m = CGPoint(x: v.midX, y: v.midY); func far(_ b: CGRect) -> CGFloat { hypot(b.midX - m.x, b.midY - m.y) }
      let l = g.peek { kids in Self.screens(page, kids).sorted { far($0.box) < far($1.box) }.prefix(200).compactMap { Session.find($0.path, in: page, kids)?.index } }, end = Date().addingTimeInterval(0.08)
      i = g.sync { l.first { Date() < end && g.scene.leadsOn($0) } } ?? l.first }
    return i }
  /// Shows what can be used in the prototype, by what it does.
  @objc func hotspotHints() { (player ?? preview?.player)?.showKinds() }
  @objc func play() { start(playing: nil) }
  func start(playing from: Int?) {
    guard player == nil, showing == nil, editor.ready, let g = editor.engine, let r = editor.root, editor.canvas.page != nil, session?.problem == nil else { if player == nil { NSSound.beep() }; return }
    guard let i = from ?? startScreen(), let k = g.sync({ g.scene.climb(i)?.page }), let p = try? Player(g, page: k, screen: i, starts: g.sync { g.scene.flows(k) }) else { Toast.show("There are no screens on this page to play", .info, in: r); return }
    preview?.close(); Popup.current?.close(); Tooltip.hide(); editor.endTrial(); p.frame = r.bounds; p.autoresizingMask = [.width, .height]; r.addSubview(p); player = p; r.layoutSubtreeIfNeeded(); p.begin(); stripAgain()
    p.onClose = { [weak self] in guard let self else { return }; self.player = nil; self.stripAgain(); self.editor.window.makeFirstResponder(self.editor.canvas) }
  }
}

extension Player: PointerHost {
  func same(_ a: Mark, _ b: Mark) -> Bool { a.same(b) }
  func links(of m: Mark) -> [Link] { layer(m).map { n in engine.sync { now.stage.links(n) } } ?? [] }
  func state(of m: Mark) -> Int? { layer(m).flatMap { n in engine.sync { now.stage.state(n) } } }
  func does(_ l: Link, _ m: Mark) -> Bool { layer(m).map { run(l, $0) } ?? false }
  var turn: Int { moving }
}
