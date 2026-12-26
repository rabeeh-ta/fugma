import AppKit
import FigCodec

/// "Adapt content for screen readers": the screen of a prototype as links, buttons, texts, pictures and sections, and Tab to go through what can be used. For as long as the prototype plays, as in Figma.
/// https://help.figma.com/hc/en-us/articles/7810391964695
final class PlayVoice {
  final class Element: NSAccessibilityElement {
    fileprivate weak var voice: PlayVoice?; weak var node: Node?; fileprivate(set) var role = NSAccessibility.Role.group, words = "", inner: [Element] = []; fileprivate weak var up: Element?
    /// It does something when it is clicked.
    var acts: Bool { role == .link || role == .button }
    override func accessibilityRole() -> NSAccessibility.Role? { role }
    override func accessibilityLabel() -> String? { role == .staticText ? nil : words }
    override func accessibilityValue() -> Any? { role == .staticText ? words : nil }
    override func accessibilityChildren() -> [Any]? { inner }
    override func accessibilityParent() -> Any? { up ?? voice?.player.touch }
    override func accessibilityFrame() -> NSRect { guard let v = voice, let n = node, let w = v.player.touch.window else { return .zero }; return w.convertToScreen(v.player.touch.convert(v.rect(n), to: nil)) }
    override func accessibilityPerformPress() -> Bool { guard acts, let n = node, let v = voice else { return false }; v.player.use(n); return true }
    override func isAccessibilityFocused() -> Bool { voice?.there.map { $0 === node } ?? false }
    override func setAccessibilityFocused(_ on: Bool) { if on, acts { voice?.go(self) } }
    override func isAccessibilityEnabled() -> Bool { true }
    override func accessibilityWindow() -> Any? { voice?.player.window }
    override func accessibilityTopLevelUIElement() -> Any? { voice?.player.window }
  }
  fileprivate unowned let player: Player; private let ring = CAShapeLayer(); private var tops: [Element]?, known: [ObjectIdentifier: Element] = [:]
  /// What Tab stands on. It is told when the screen is made again.
  private(set) var focus: Player.Mark?
  /// The layer there now. A copy that shows another state is another layer.
  private var there: Node? { focus.flatMap(player.layer) }
  init(_ p: Player) { player = p; ring.fillColor = nil; ring.lineWidth = 2; ring.isHidden = true }
  private(set) var on = false
  func turn(_ v: Bool) {
    guard v != on else { return }; on = v; focus = nil; wishes = []; tops = nil; changed(); let t = v ? "Now adapting content for screen readers" : "No longer adapting content for screen readers"; player.say(t)
    NSAccessibility.post(element: player.window ?? player, notification: .announcementRequested, userInfo: [.announcement: t, .priority: NSAccessibilityPriorityLevel.high.rawValue]); if v { player.window?.makeFirstResponder(player.touch) } }

  // MARK: What there is
  /// What was found last. It is looked for beside the window, so this never waits.
  var children: [Element]? { on ? tops ?? [] : nil }
  /// Whether what was found is what shows now.
  var isReady: Bool { tops != nil && !old }
  private var old = true, looking = false, wishes: [Bool] = []
  /// A layer as it was found, before it becomes an element.
  private struct Found { weak var node: Node?; let role: NSAccessibility.Role, words: String, inner: [Found]; var acts: Bool { role == .button || role == .link } }
  private func look() {
    guard on, !looking, let s = player.now else { return }; looking = true; old = false; let st = s.stage, seen = st.changes, e = player.engine
    // Which layers do something is known once the player has looked through the screen.
    let known = s.walked ? Set(s.spots.compactMap { $0.node.map(ObjectIdentifier.init) }) : nil
    e.aside { [weak self, weak s] in let l = Self.find(st, known) { e.breathe() }
      DispatchQueue.main.async { guard let self else { return }; self.looking = false; guard self.on else { return }
        // Something changed while it was read: again. What was read is still better than nothing.
        let right = !self.old && s === self.player.now && st === self.player.now.stage && seen == st.changes; if right || self.tops == nil { self.tops = l.compactMap(self.element) }; guard right else { self.old = true; self.look(); return }
        if self.known.count > 6000 { self.known = self.known.filter { $0.value.node != nil } }; self.follow(); NSAccessibility.post(element: self.player.touch, notification: .layoutChanged); if self.focus != nil, let e = self.focused { NSAccessibility.post(element: e, notification: .focusedUIElementChanged) }
        // Keys that came before it was ready.
        let w = self.wishes; self.wishes = []; for back in w { if !self.step(back) { self.player.pass(from: nil, back: back); break } } } } }
  /// Something else shows now.
  func changed() { old = true; guard on || !ring.isHidden else { return }; follow(); look() }
  private func element(_ f: Found) -> Element? {
    guard let n = f.node else { return nil }; let l = f.inner.compactMap(element), k = ObjectIdentifier(n), e: Element; if let o = known[k], o.node === n { e = o } else { e = Element(); e.voice = self; e.node = n; known[k] = e }; e.role = f.role; e.words = f.words; e.inner = l; e.up = nil; for c in l { c.up = e }; return e }
  /// `known`: the layers that do something, as far as the screen itself goes. What is open over it may not be looked through yet.
  private static func find(_ st: Stage, _ known: Set<ObjectIdentifier>?, _ rest: () -> Void) -> [Found] {
    var left = 3000
    func element(_ n: Node, _ r: NSAccessibility.Role, _ w: String, _ l: [Found] = []) -> Found { Found(node: n, role: r, words: w, inner: l) }
    // From the top down as in the list of layers, and with auto layout from the first one on.
    func kids(_ n: Node) -> [Node] { n.hasChildren && n.p.type != "BOOLEAN_OPERATION" ? n.arranges ? n.children : n.children.reversed() : [] }
    func words(_ n: Node, _ deep: Int = 0) -> [String] { guard n.p.visible != false, deep < 12 else { return [] }; if n.p.type == "TEXT" { return [n.p.text ?? ""] }; return kids(n).flatMap { words($0, deep + 1) } }
    func acting(_ l: [Found]) -> [Found] { l.flatMap { $0.acts ? [$0] : acting($0.inner) } }
    func go(_ n: Node, top: Bool, open: Bool = false) -> [Found] {
      rest(); left -= 1; guard left > 0, n.p.visible != false else { return [] }; let l = !open && known?.contains(ObjectIdentifier(n)) == false ? [] : st.links(n).filter { $0.event == .click }, inner = kids(n).flatMap { go($0, top: false, open: open) }, name = n.p.name ?? ""
      if !l.isEmpty { let far = l.contains { $0.every.contains { switch $0.kind { case .go, .url: return true; default: return false } } }, t = words(n).map { $0.trimmingCharacters(in: .whitespacesAndNewlines) }.filter { !$0.isEmpty }.joined(separator: ", "); return [element(n, far ? .link : .button, t.isEmpty ? name : t, acting(inner))] }
      if n.p.type == "TEXT" { return (n.p.text ?? "").isEmpty ? [] : [element(n, .staticText, n.p.text ?? "")] }
      if !n.hasChildren, (n.p.fills ?? []).contains(where: { $0.visible && ($0.type == 5 || $0.type == 7) }) { return [element(n, .image, name)] }
      return top || n.p.type == "INSTANCE" ? inner.isEmpty && !top ? [] : [element(n, .group, name, inner)] : inner }
    // What is open over the screen covers the rest.
    if let o = st.over.last, o.veil != nil || o.closes { return go(o.node, top: true, open: true) }; return st.over.reversed().flatMap { go($0.node, top: true, open: true) } + go(st.screen, top: true) }
  /// Everything that can be used, in the order of reading.
  var stops: [Element] { func all(_ l: [Element]) -> [Element] { l.flatMap { ($0.acts ? [$0] : []) + all($0.inner) } }; return all(children ?? []) }
  /// nil when the document is busy: it isn't worth waiting for.
  private func place(_ n: Node) -> NSRect? { let s = player.now!; return player.engine.brief(0.003) { let f = n.pageFrame.intersection(s.stage.area(n)); return f.isNull ? .zero : s.canvas.screen(f) } }
  fileprivate func rect(_ n: Node) -> NSRect { place(n) ?? player.now.canvas.screen(n.pageFrame) }

  // MARK: Tab
  /// False when there is nothing further in that direction: then Tab goes on to the bar.
  func tab(back: Bool) -> Bool { guard on else { return false }; if !isReady { wishes.append(back); look(); return true }; return step(back) }
  private func step(_ back: Bool) -> Bool {
    let l = stops; guard !l.isEmpty else { return false }; let i = there.flatMap { n in l.firstIndex { $0.node === n } }, k = i.map { back ? $0 - 1 : $0 + 1 } ?? (back ? l.count - 1 : 0)
    guard l.indices.contains(k) else { focus = nil; follow(); return false }; go(l[k]); return true }
  fileprivate func go(_ e: Element) { guard let n = e.node else { return }; focus = player.mark(n); player.reveal(n); follow(); NSAccessibility.post(element: e, notification: .focusedUIElementChanged) }
  /// Tab went elsewhere.
  func leave() { focus = nil; follow() }
  /// Return or the space bar on what Tab stands on.
  func press() -> Bool { guard on, let n = there else { return false }; player.use(n); return true }
  var focused: Element? { there.flatMap { n in known[ObjectIdentifier(n)] } }
  /// The line around it, where it is now.
  func follow() {
    if ring.superlayer == nil { player.touch.layer?.addSublayer(ring) }; CATransaction.begin(); CATransaction.setDisableActions(true); defer { CATransaction.commit() }
    guard on, let n = there else { ring.isHidden = true; return }; guard let q = place(n) else { DispatchQueue.main.asyncAfter(deadline: .now() + 0.01) { [weak self] in self?.follow() }; return }; let r = q.insetBy(dx: -3, dy: -3); ring.isHidden = r.width < 7; ring.strokeColor = UI.brand.cgColor; ring.path = CGPath(roundedRect: r, cornerWidth: 4, cornerHeight: 4, transform: nil) }
}

extension Player {
  /// Under "Accessibility settings" in the options.
  func readerOptions() -> MenuEntry { var e = MenuEntry("Accessibility settings"); e.more = [MenuEntry("Adapt content for screen readers", checked: voice.on) { [weak self] in guard let self else { return }; voice.turn(!voice.on) }]; return e }
  /// Tab goes round in the player: the prototype, the bar, the list of flows, and the prototype again. The design behind it is never reached.
  func pass(from v: NSView?, back: Bool) {
    guard let w = window else { return }; let l = w.stops().compactMap { $0 as? Control }.filter(inBar), i = v.flatMap { v in l.firstIndex { $0 === v } }
    if v === skip, back { w.makeFirstResponder(touch); return }
    // The small window is one of many places: its bar, the prototype, and on to what comes after it.
    if inline { switch (i, back) { case (nil, true): if let b = l.last { w.makeFirstResponder(b) }; case (nil, false): voice.leave(); w.walk(1, from: l.last)
        case (let i?, true): if i > 0 { w.makeFirstResponder(l[i - 1]) } else { w.walk(-1, from: l[0]) }; case (let i?, false): w.makeFirstResponder(i + 1 < l.count ? l[i + 1] : touch); if i + 1 == l.count, voice.on { _ = voice.tab(back: false) } }; return }
    let k = i.map { back ? $0 - 1 : $0 + 1 } ?? (back ? l.count - 1 : 0); if l.indices.contains(k) { w.makeFirstResponder(l[k]); return }
    w.makeFirstResponder(touch); if voice.on { _ = voice.tab(back: back) } }
  /// Tab from the prototype: first to "Skip to content", which only shows then, as in Figma.
  func tabbed(back: Bool) -> Bool {
    if voice.on { return voice.tab(back: back) }; guard !back, let w = window else { return false }; if skip.superview == nil { addSubview(skip) }
    let z = skip.fittingSize; skip.frame = NSRect(x: yard.frame.minX + 12, y: (isFlipped ? yard.frame.minY + 12 : yard.frame.maxY - 12 - UI.height), width: max(z.width, 120), height: UI.height); skip.isHidden = false; w.makeFirstResponder(skip)
    skipWatch = w.observe(\.firstResponder) { [weak self] w, _ in guard let self, w.firstResponder !== self.skip else { return }; self.skip.isHidden = true; self.skipWatch = nil }; return true }
}
