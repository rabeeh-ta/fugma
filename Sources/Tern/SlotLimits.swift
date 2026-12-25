import AppKit
import FigCodec

/// What the maker of a component wants a slot to be used for: the limits beside an instance, the warning when they are passed, and the settings of the property.
extension Editor {
  // MARK: On instances
  /// "Limits" for the slot that is selected, or for the slots of an instance. Nothing where there are none.
  func limitRows(_ n: Node) -> [NSView] {
    guard let g = engine, case let l = g.sync({ g.scene.slotReports(n) }), !l.isEmpty else { return [] }
    var b: LimitsLabel!; b = LimitsLabel(met: l.allSatisfy(\.met)) { [weak self] in guard let self, let a = asides["limits"] else { return }; SideWindow.toggle(a, self) }; b.lies = SideWindow.current?.aside.key == "limits"
    offer(Aside("limits", "Limits", from: b) { [weak self] in l.enumerated().flatMap { i, r in (i > 0 ? [SideLine()] : []) + (l.count > 1 || !n.isSlot ? [Setting.head(r.name)] : []) + r.limits.flatMap { x in [LimitRow(x)] + (x.kind == .preferred && !x.met ? [Button("View layers", .secondary, help: "Select the layers that aren’t preferred") { [weak self] in self?.view(n, i) }] : []) } } })
    return [b] }
  /// Looked up when it is asked for: what is in an instance may have been built anew since the panel was made.
  private func view(_ n: Node, _ i: Int) {
    guard let g = engine, case let r = g.sync({ g.scene.slotReports(n) }), r.indices.contains(i), !r[i].strangers.isEmpty else { return }
    canvas.select(r[i].strangers); reveal(canvas.selected); fill(canvas.selected); if let f = canvas.selectionFrame { canvas.bring(f) } }
  /// Tells about a slot that doesn't keep to its limits after layers came or went. Nothing is held back.
  func slotWarning(_ s: Step) {
    guard let g = engine, let v = root, let r = g.sync({ g.scene.slotTrouble(s) }).first, let x = r.limits.first(where: { !$0.met }) else { return }
    switch x.kind { case .least(let n): Toast.show("“\(r.name.prefix(40))” needs at least \(n) \(n == 1 ? "layer" : "layers")", .problem, in: v); case .most(let n): Toast.show("“\(r.name.prefix(40))” can have up to \(n) \(n == 1 ? "layer" : "layers")", .problem, in: v)
    case .preferred: Toast.show("“\(r.name.prefix(40))” is meant for preferred instances only", .problem, in: v) } }

  /// Puts an instance in the slot. The components its maker prefers come first.
  func addInstances(to n: Node) -> Button {
    var b: Button!; b = Button("Add instances", icon: "plus", .secondary, help: "Put an instance in this slot") { [weak self] in self?.offerInstances(for: n, from: b.bounds, in: b) { _ in } }
    return b }
  /// The list opens under `b`. `then` hears when it is open, and with nil when it has closed.
  func offerInstances(for n: Node, from r: NSRect, in b: NSView, _ then: @escaping (MenuList?) -> Void) {
      guard let g = engine else { return }; let at = g.sync { g.scene.slotSource(n) }
      browser.parts(for: at) { [weak self, weak b] l, first in guard let self, let b, b.window != nil, engine === g else { return }
        guard !l.isEmpty else { say(Refusal("There are no components in this file yet")); return }
        func one(_ c: Library.Component) -> MenuEntry { MenuEntry(c.name) { [weak self] in self?.put(c.variants > 0 ? c.picture : c.node, into: n) } }
        let few = first.compactMap { i -> MenuEntry? in if let c = l.first(where: { $0.node == i }) { return one(c) }; let name = g.sync { g.scene.title(i) }; return MenuEntry(name) { [weak self] in self?.put(i, into: n) } }
        then(MenuList.show(few.isEmpty ? l.map(one) : [.header("Preferred")] + few + [.header("All components")] + l.map(one), from: r, in: b, search: true) { then(nil) }) } }
  /// The slot stays selected, so that more can follow.
  private func put(_ c: Int, into n: Node) { act(on: n.children) { g in (try g.scene.placeCopy(of: c, in: n, at: .zero).0, [n]) } }

  // MARK: On main components
  /// The button that opens the settings of a slot property.
  func slotOpener(_ n: Node, _ p: MainProperty) -> Button {
    let key = "slot \(Scene.name(p.id))"; var b: Button!; b = Button("", icon: "slider.horizontal.3", .ghost, help: "Edit property") { [weak self] in guard let self, let a = asides[key] else { return }; SideWindow.toggle(a, self) }; b.chosen = SideWindow.current?.aside.key == key
    var a = Aside(key, "Edit property", from: b) { [weak self] in self?.slotSheet(n, p) ?? [] }; a.wide = 296; offer(a); return b }     // wide enough for the longest of its lines
  private func slotSheet(_ n: Node, _ p: MainProperty) -> [NSView] {
    guard let g = engine else { return [] }; let s = g.sync { g.scene.slotSettings(n, p.id) }, r = s.rules
    let name = Field(numeric: false, help: "Name of this property"); name.value = p.name; name.commit = { [weak self] t in if t != p.name { self?.act { g in (try g.scene.renameProperty(n, p.id, to: t), nil) } } }
    let note = NoteField(s.note, blank: "What’s it for?"); note.setAccessibilityLabel("What this slot is for"); note.commit = { [weak self] t in if t != s.note { self?.act { g in (try g.scene.describeProperty(n, p.id, t), nil) } } }
    var out: [NSView] = [Setting("Name", name, wide: 144), Setting("Description", note, wide: 144)]; guard r != SlotRules() || s.preferred > 0 else { return out }
    // Set in Figma. They are kept and obeyed, and can only be read here.
    func fixed(_ v: Control) -> Control { v.isEnabled = false; v.toolTip = "Set in Figma. It can’t be changed here yet"; return v }
    func number(_ t: String, _ v: Int?) -> Setting { let f = Field(help: t); f.value = v.map(String.init) ?? ""; f.placeholder = "None"; return Setting(t, fixed(f), wide: 72) }
    out += [SideLine(), number("Minimum layers", r.least), number("Maximum layers", r.most)]; if s.preferred > 0 { let f = Field(help: "Preferred instances"); f.value = "\(s.preferred)"; out.append(Setting("Preferred instances", fixed(f), wide: 72)) }
    out.append(SideLine()); for (t, on) in [("Only allow preferred instances", r.onlyPreferred), ("By default, display empty slots", r.showsEmpty), ("By default, fill items on slot’s counter-axis", r.fills)] { out.append(fixed(Toggle(t, isOn: on))) }
    return out }
}

/// Whether a slot keeps to its limits: a green check, or an orange sign.
enum LimitSign {
  static let good = pair(NSColor(srgbRed: 0, green: 0.6, blue: 0.32, alpha: 1), NSColor(srgbRed: 0.47, green: 0.82, blue: 0.6, alpha: 1)), off = pair(NSColor(srgbRed: 0.8, green: 0.33, blue: 0.02, alpha: 1), NSColor(srgbRed: 1, green: 0.58, blue: 0.36, alpha: 1))
  private static func pair(_ a: NSColor, _ b: NSColor) -> NSColor { NSColor(name: nil) { $0.bestMatch(from: [.aqua, .darkAqua]) == .darkAqua ? b : a } }
  static func color(_ met: Bool) -> NSColor { met ? good : off }
  static func icon(_ met: Bool) -> String { met ? "checkmark.circle" : "exclamationmark.triangle" }
}
/// The word "Limits" with a sign. Opens the list of them.
final class LimitsLabel: Control {
  private let met: Bool, run: () -> Void
  /// Its window is open.
  var lies = false { didSet { needsDisplay = true } }
  init(met: Bool, run: @escaping () -> Void) { self.met = met; self.run = run; super.init(frame: .zero); toolTip = met ? "This slot keeps to its limits" : "This slot doesn’t keep to its limits"; setAccessibilityElement(true); setAccessibilityRole(.button); setAccessibilityLabel(met ? "Limits, all met" : "Limits, not all met"); setContentHuggingPriority(.defaultHigh, for: .horizontal) }
  required init?(coder: NSCoder) { nil }
  override var acceptsFirstResponder: Bool { takesFocus }
  override var clipsToBounds: Bool { get { false } set {} }
  override var intrinsicContentSize: NSSize { NSSize(width: 24 + ceil(NSAttributedString(string: "Limits", attributes: [.font: UI.font(11, .medium)]).size().width) + 8, height: 24) }
  override func draw(_ r: NSRect) {
    let q = NSBezierPath(roundedRect: NSRect(x: -3.5, y: 0.5, width: intrinsicContentSize.width + 3, height: 23), xRadius: UI.radius, yRadius: UI.radius)
    if hovering || pressed || lies { (pressed ? UI.fieldDown : UI.field).setFill(); q.fill() }; if focused { UI.brand.setStroke(); q.stroke() }; let c = LimitSign.color(met)
    symbol(LimitSign.icon(met), 12, c)?.paint(in: NSRect(x: -4, y: 0, width: 24, height: 24)); write("Limits", UI.font(11, .medium), met ? UI.ink : c, in: NSRect(x: 22, y: 0, width: bounds.width - 22, height: 24)) }
  override func mouseDown(with e: NSEvent) { settle(); if press(in: bounds, { pressed = $0 }) { run() } }
  override func keyDown(with e: NSEvent) { if [36, 49, 76].contains(e.keyCode) { run() } else { super.keyDown(with: e) } }
  override func accessibilityPerformPress() -> Bool { run(); return true }
}
/// One limit and whether it is met.
final class LimitRow: NSView {
  private let words: String, met: Bool
  init(_ l: SlotLimit) {
    switch l.kind { case .least(let n): words = "Minimum layers: \(n)"; case .most(let n): words = "Maximum layers: \(n)"; case .preferred: words = "Only preferred instances" }; met = l.met
    super.init(frame: .zero); heightAnchor.constraint(equalToConstant: 24).isActive = true; setAccessibilityElement(true); setAccessibilityRole(.staticText); setAccessibilityLabel(words + (met ? ", met" : ", not met")) }
  required init?(coder: NSCoder) { nil }
  override var isFlipped: Bool { true }
  override func draw(_ r: NSRect) {
    UI.symbol(LimitSign.icon(met), 12, LimitSign.color(met))?.paint(in: NSRect(x: -4, y: 0, width: 24, height: 24)); let s = NSAttributedString(string: words, attributes: [.font: UI.font(11), .foregroundColor: UI.ink]); s.draw(at: NSPoint(x: 24, y: (24 - s.size().height) / 2)) }
}

/// Pink lines around slots: those of the component or instance under the pointer or selected, and empty ones whose maker wants them always seen.
final class SlotMarks {
  private unowned let editor: Editor; private var canvas: Canvas { editor.canvas }; private let line = CAShapeLayer(), queue = DispatchQueue(label: "fugma.slots", qos: .utility)
  static let tint = NSColor(srgbRed: 0.93, green: 0.2, blue: 0.65, alpha: 1)
  private var near: [SlotBox] = [], chosen: [SlotBox] = [], held: (node: ObjectIdentifier, revision: Int, place: CGAffineTransform)?, always: [SlotBox] = [], ids: Set<GUID>?, stamp = -1, turn = 0; private weak var engine: Engine?, page: Node?, over: Node?
  /// How many are drawn. For test scripts.
  var count: (near: Int, always: Int, chosen: Int) { (near.count, always.count, chosen.count) }
  init(_ e: Editor) {
    editor = e; line.fillColor = nil; line.strokeColor = Self.tint.cgColor; line.lineWidth = 1; line.actions = ["path": NSNull(), "hidden": NSNull()]; canvas.layer?.addSublayer(line)
    let was = canvas.onOverlay, seen = canvas.onHover; canvas.onOverlay = { [weak self] in was(); self?.read(); self?.pick(); self?.draw() }; canvas.onHover = { [weak self] in seen(); self?.look(); self?.draw() } }
  /// The slots of what the pointer is on. A drawing in progress isn't waited for.
  private func look() { guard let n = canvas.hovered, let g = editor.engine else { near = []; return }; if let l = g.brief(0.002, { g.scene.slotBoxes(around: n) }) { near = l } }
  /// "A pink border will appear around a slot when you select or hover over its top level component." While it is dragged there is none.
  private func pick() {
    guard let g = editor.engine, !canvas.arranger.isDragging, canvas.selection.count == 1, let n = canvas.selected, n.p.type == "INSTANCE" || n.p.type == "SYMBOL" else { chosen = []; held = nil; return }
    if let h = held, h.node == ObjectIdentifier(n), h.revision == editor.revision, h.place == n.toPage { return }
    guard let l = g.brief(0.002, { g.scene.slotBoxes(around: n) }) else { return }; held = (ObjectIdentifier(n), editor.revision, n.toPage); chosen = l }
  /// Looks aside for empty slots that are always shown, after the page or something on it changed. Most files have none.
  private func read() {
    guard let g = editor.engine, let p = canvas.page else { always = []; near = []; return }; if engine !== g { engine = g; ids = nil; always = []; near = []; stamp = -1 }
    guard page !== p || stamp != editor.revision, ids?.isEmpty != true else { if ids?.isEmpty == true { page = p }; return }; if page !== p { always = [] }; page = p; stamp = editor.revision; turn += 1; let at = turn, known = ids, i = p.index
    queue.async { [weak self] in let l = g.shared { pause -> (Set<GUID>, [SlotBox]) in let k = known ?? g.scene.slotsAlwaysShown { _ = pause() }; return (k, g.scene.emptySlots(on: i, k) { _ = pause() }) }
      DispatchQueue.main.async { guard let self, self.turn == at, self.engine === g else { return }; self.ids = l.0; self.always = l.1; self.draw() } } }
  private func draw() {
    guard !near.isEmpty || !always.isEmpty || !chosen.isEmpty, canvas.engine != nil else { if line.path != nil { line.path = nil }; return }; let p = CGMutablePath(), seen = canvas.bounds.insetBy(dx: -2, dy: -2)
    func spot(_ q: CGPoint, _ b: SlotBox) -> CGPoint { canvas.screen(CGRect(origin: q.applying(b.toPage), size: .zero)).origin }
    for b in near + chosen.filter({ !near.contains($0) }) + always { let l = [CGPoint.zero, CGPoint(x: b.size.width, y: 0), CGPoint(x: b.size.width, y: b.size.height), CGPoint(x: 0, y: b.size.height)].map { spot($0, b) }; let r = CGRect(x: l.map(\.x).min()!, y: l.map(\.y).min()!, width: l.map(\.x).max()! - l.map(\.x).min()!, height: l.map(\.y).max()! - l.map(\.y).min()!); guard r.intersects(seen) else { continue }; p.addLines(between: l); p.closeSubpath() }
    CATransaction.begin(); CATransaction.setDisableActions(true); line.path = p; CATransaction.commit() }
}
