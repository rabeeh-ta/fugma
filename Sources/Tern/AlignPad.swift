import AppKit
import FigCodec

/// Nine places to put the layers of a frame. Arrow keys move through them, X spreads the layers out or packs them, and so does a double click.
final class AlignPad: Control {
  /// 1 across, 2 down. `x` and `y` are 0 start, 1 middle, 2 end; nil is a value this can't show, such as lined up by letters.
  let lane: Int, spread: Bool, x: Int?, y: Int?; var pick: (Int?, Int?) -> Void = { _, _ in }, flip: () -> Void = {}
  /// Lines the layers up by their letters, or no longer. Only for frames that run across.
  var letters: (() -> Void)?
  private var hot: Int? { didSet { if hot != oldValue { needsDisplay = true } } }
  init(lane: Int, spread: Bool, x: Int?, y: Int?) {
    self.lane = lane; self.spread = spread; self.x = x; self.y = y; super.init(frame: .zero)
    toolTip = "Alignment. Arrow keys move, W A S D go to an edge, B lines up text, X switches the gap to Auto"; setAccessibilityElement(true); setAccessibilityRole(.group); setAccessibilityLabel("Auto layout alignment"); setAccessibilityValue(name) }
  required init?(coder: NSCoder) { nil }
  private static let names = [["Align top left", "Align top center", "Align top right"], ["Align left", "Align center", "Align right"], ["Align bottom left", "Align bottom center", "Align bottom right"]]
  private var name: String { spread ? "Spread out" : x.flatMap { x in y.map { Self.names[$0][x] } } ?? "Other" }
  override var intrinsicContentSize: NSSize { NSSize(width: NSView.noIntrinsicMetric, height: 64) }
  override var acceptsFirstResponder: Bool { isEnabled }
  private func cell(_ i: Int) -> NSRect { let w = (bounds.width - 8) / 3, h = (bounds.height - 8) / 3; return NSRect(x: 4 + CGFloat(i % 3) * w, y: 4 + CGFloat(i / 3) * h, width: w, height: h) }
  private func at(_ e: NSEvent) -> Int? { let p = convert(e.locationInWindow, from: nil); return bounds.contains(p) ? (0..<9).first { cell($0).contains(p) } : nil }
  /// Whether a place is part of what is set. Spread out layers take a whole row or column.
  private func on(_ i: Int) -> Bool { spread ? lane == 1 ? y == i / 3 : x == i % 3 : x == i % 3 && y == i / 3 }
  override func draw(_ r: NSRect) {
    box(UI.field, hovering ? UI.line : nil, focus: focused)
    for i in 0..<9 { let c = cell(i), m = NSPoint(x: c.midX, y: c.midY)
      if on(i) || hot == i, !(spread && !on(i) && hot != nil && on(hot!)) { bars(m, i, on(i) ? UI.accent : UI.faint) } else { UI.faint.setFill(); NSBezierPath(ovalIn: NSRect(x: m.x - 1.25, y: m.y - 1.25, width: 2.5, height: 2.5)).fill() } }
  }
  /// Three small layers, lying the way the frame runs and lined up on the side they would be.
  private func bars(_ m: NSPoint, _ i: Int, _ c: NSColor) {
    c.setFill(); func bar(_ r: NSRect) { NSBezierPath(roundedRect: r, xRadius: 1, yRadius: 1).fill() }
    if spread { bar(lane == 1 ? NSRect(x: m.x - 1.25, y: m.y - 5, width: 2.5, height: 10) : NSRect(x: m.x - 6, y: m.y - 1.25, width: 12, height: 2.5)); return }
    for (k, long) in [CGFloat(7), 11, 5].enumerated() { let o = CGFloat(k - 1) * 4.5, side = lane == 1 ? i / 3 : i % 3, lean = side == 0 ? -5.5 : side == 1 ? -long / 2 : 5.5 - long
      bar(lane == 1 ? NSRect(x: m.x + o - 1.25, y: m.y + lean, width: 2.5, height: long) : NSRect(x: m.x + lean, y: m.y + o - 1.25, width: long, height: 2.5)) } }
  private func choose(_ i: Int) { guard !(on(i) && x != nil && y != nil) else { return }; pick(i % 3, i / 3) }
  override func mouseMoved(with e: NSEvent) { hot = isEnabled ? at(e) : nil }
  override func mouseExited(with e: NSEvent) { hot = nil; super.mouseExited(with: e) }
  override func mouseDown(with e: NSEvent) { guard isEnabled else { return }; settle(); window?.makeFirstResponder(self); if e.clickCount == 2 { flip(); return }; if let i = at(e), press(in: cell(i), { pressed = $0 }) { choose(i) } }
  override func keyDown(with e: NSEvent) {
    let p = x ?? 0, q = y ?? 0, plain = e.modifierFlags.intersection([.command, .control, .option]).isEmpty
    switch e.keyCode {
    case 123 where plain: choose(q * 3 + max(p - 1, 0)); case 124 where plain: choose(q * 3 + min(p + 1, 2)); case 126 where plain: choose(max(q - 1, 0) * 3 + p); case 125 where plain: choose(min(q + 1, 2) * 3 + p)
    case 53: if let c = Field.returnFocus { window?.makeFirstResponder(c) }
    default: let k = plain ? e.charactersIgnoringModifiers?.lowercased() ?? "" : ""
      // To an edge, whatever the other direction is set to.
      if k == "w" || k == "s" { let to = k == "w" ? 0 : 2; if y != to { pick(nil, to) } } else if k == "a" || k == "d" { let to = k == "a" ? 0 : 2; if x != to { pick(to, nil) } }
      else if k == "b" { letters?() } else if k == "x" { flip() } else if e.keyCode == 48 { super.keyDown(with: e) } else { Field.returnFocus?.keyDown(with: e) } } }
  override func accessibilityChildren() -> [Any]? { kept((0..<9).map { i in Part(self, .radioButton, Self.names[i / 3][i % 3], value: on(i) ? 1 : 0, on: isEnabled, { [weak self] in self?.cell(i) ?? .zero }) { [weak self] in self?.choose(i) } }) }
}

extension Field {
  /// "8, 16" or "8 16 8 16" as numbers. nil when it is no list.
  static func several(_ s: String) -> [CGFloat]? {
    let l = s.split(whereSeparator: { ",; ".contains($0) }); guard l.count > 1, l.count < 5 else { return nil }
    let v = l.compactMap { Double($0.lowercased().replacingOccurrences(of: "px", with: "")) }; return v.count == l.count && v.allSatisfy { $0 >= 0 && $0 < 1e5 } ? v.map { CGFloat($0) } : nil }
}

extension FlowPanel {
  /// All four sides stay in view once someone asked for them.
  private static var four = false
  /// Two fields for the room inside a frame, or four. One number sets both sides, "8, 16" each its own, and four numbers go round from the top.
  func pads() -> [NSView] {
    let p = node.pads, links = editor.engine.map { g in g.sync { g.scene.bindings(node) } } ?? [:]
    func apart(_ a: Int, _ b: Int) -> Bool { links[Bound.pads[a][0]] != links[Bound.pads[b][0]] }
    let force = apart(0, 2) || apart(1, 3), open = Self.four || force
    func all(_ v: [CGFloat]) -> FlowChange { .pads(v.count == 4 ? [v[3], v[0], v[1], v[2]] : v.count == 3 ? [v[1], v[0], v[1], v[2]] : [v[1], v[0], v[1], v[0]]) }
    let more = Button("", icon: "tern.sides", .ghost, help: "Individual padding") { [weak self] in guard let self else { return }; Self.four.toggle(); editor.fill(node) }
    more.chosen = open; more.isEnabled = !force
    func row(_ a: NSView, _ b: NSView, _ end: NSView) -> NSStackView { let s = NSStackView(views: [Group.pair(a, b), end]); s.spacing = 8; end.setContentHuggingPriority(.required, for: .horizontal); s.distribution = .fill; end.widthAnchor.constraint(equalToConstant: UI.height).isActive = true; return s }
    if open {
      func side(_ i: Int, _ icon: String, _ help: String) -> Field { let f = number(icon, help, p[i], Bound.pads[i]) { v in .pads((0..<4).map { $0 == i ? v : nil }) }
        f.special = { [weak self] t in guard let v = Field.several(t) else { return false }; self?.set(all(v)); return true }; return f }
      return [Captioned("Padding", row: row(side(0, "arrow.left.to.line", "Padding left"), side(2, "arrow.right.to.line", "Padding right"), more)), row(side(1, "arrow.up.to.line", "Padding top"), side(3, "arrow.down.to.line", "Padding bottom"), IconSlot())] }
    func both(_ a: Int, _ b: Int, _ icon: String, _ help: String) -> Field {
      let f = number(icon, help, p[a], Bound.pads[a] + Bound.pads[b]) { v in .pads((0..<4).map { $0 == a || $0 == b ? v : nil }) }; if p[a] != p[b] { f.value = num(p[a]) + ", " + num(p[b]) }
      f.special = { [weak self] t in guard let v = Field.several(t) else { return false }; self?.set(v.count > 2 ? all(v) : .pads((0..<4).map { $0 == a ? v[0] : $0 == b ? v[1] : nil })); return true }; return f }
    return [Captioned("Padding", row: row(both(0, 2, "arrow.left.and.right.square", "Horizontal padding. Two numbers set each side"), both(1, 3, "arrow.up.and.down.square", "Vertical padding. Two numbers set each side"), more))]
  }
  /// The gap between layers. "Auto" shares out the free space.
  func gapField(_ across: Bool) -> Field {
    let f = number(across ? "arrow.left.and.right" : "arrow.up.and.down", across ? "Horizontal gap between items" : "Vertical gap between items", node.p.gap ?? 0, low: -10_000, node.spreads ? [] : Bound.gap) { .gap($0) }, on = node.spreads, now = node.p.gap ?? 0
    if on { f.value = "Auto"; f.commit = { [weak self] in if let v = Double($0) { self?.set(.between(false), .gap(CGFloat(v))) } } }
    f.special = { [weak self] t in guard t.trimmingCharacters(in: .whitespaces).lowercased() == "auto" else { return false }; if !on { self?.set(.between(true)) }; return true }
    f.options = { [weak self] in [MenuEntry(self?.num(now) ?? "", checked: !on) { if on { self?.set(.between(false)) } }, MenuEntry("Auto", checked: on) { if !on { self?.set(.between(true)) } }] }
    return f }
  /// What is seldom changed, behind one button.
  func extras() -> Button {
    var b: Button!; let top = node.p.flow?.reversed == true, line = node.p.flow?.borders == true, across = node.p.stack == 1, base = node.p.flow?.alignCross == 3, apart = node.p.flow?.spread == 1
    b = Button("", icon: "slider.horizontal.3", .ghost, help: "Auto layout settings") { [weak self] in
      let auto = self?.node.autoGap; MenuList.show((auto == nil ? [] : [.header("Auto spacing")] + AutoGap.allCases.map { g in MenuEntry(g.title, checked: g == auto) { if g != auto { self?.set(.auto(g)) } } }) + (across ? [.header("Text baseline alignment"), MenuEntry("Off", checked: !base) { if base { self?.set(.align(main: nil, cross: 0)) } }, MenuEntry("On", checked: base) { self?.set(.align(main: nil, cross: 3)) }] : []) + (self?.node.p.flow?.wrap == true ? [.header("Wrapped lines"), MenuEntry("Packed", checked: !apart) { self?.set(.lines(spread: false)) }, MenuEntry("Space between", checked: apart) { self?.set(.lines(spread: true)) }] : []) + [.header("Canvas stacking"), MenuEntry("Last on top", checked: !top) { self?.set(.reversed(false)) }, MenuEntry("First on top", checked: top) { self?.set(.reversed(true)) }, .header("Strokes"), MenuEntry("Excluded", checked: !line) { self?.set(.borders(false)) }, MenuEntry("Included", checked: line) { self?.set(.borders(true)) }] + (self?.versions() ?? []), from: b.bounds, in: b) }
    return b }
}

/// Fixed, Hug and Fill in the width and height fields themselves, smallest and largest sizes under them, and a button for layers their frame should not arrange.
extension Editor {
  /// Two presses on a side of the box: the layer takes the size of its contents that way, or with Option all the room there is.
  func sizeByEdge(_ n: Node, _ d: Int, _ fill: Bool) {
    let how = fill ? Sizing.fill : .hug; guard n.sizings(d).contains(how), n.sizing(d) != how else { return }
    act { g in (try g.scene.change([(n, [.flow(.size(d, how))])]), nil) } }
  static let sizing: [Sizing: String] = [.fixed: "Fixed", .hug: "Hug", .fill: "Fill"]
  /// Limits someone asked for, before they have a number: 24 and 25 for the width, 26 and 27 for the height.
  private static var asked: (layer: Int, codes: Set<Int>) = (-1, [])
  private func limits(_ n: Node) -> [CGFloat] { let a = n.p.flow?.least ?? .zero, b = n.p.flow?.most ?? .zero; return [a.width, b.width, a.height, b.height].map { $0.isFinite && $0 > 0 ? $0 : 0 } }
  func wireSizes(_ l: [Node]) {
    // Layers in a copy can get their size another way too. Everything else about their place stays the component's.
    let g = engine, inside = !l.isEmpty && l.count <= 40 && l.allSatisfy { !$0.isLoose } && g.map { g in g.sync { l.allSatisfy(g.scene.canSize) } } == true
    if inside { for k in ["Width", "Height"] { fields[k]?.isEnabled = true }; note.stringValue = "Part of an instance. Its position comes from the main component." }
    let own = inside || !l.isEmpty && l.count <= 200 && l.allSatisfy { $0.isLoose }
    // The fields of the limits stay only as long as the layer is selected. A press on the W or H brings them back.
    if l.count != 1 || l[0].index != Self.asked.layer { Self.asked = (l.count == 1 ? l[0].index : -1, []) }; markLimits(l)
    for (d, k) in ["Width", "Height"].enumerated() { guard let f = fields[k] else { continue }
      let ways = own ? [Sizing.fixed, .hug, .fill].filter { w in l.allSatisfy { $0.sizings(d).contains(w) } } : [], loose = inside || own && l.allSatisfy { g?.scene.hindrance($0) == nil }
      guard loose, f.isEnabled, ways.count > 1 || l.allSatisfy({ $0.arranges }) else { f.options = nil; f.aside = nil; continue }
      let now = Set(l.map { $0.sizing(d) }), one = now.count == 1 ? now.first : nil; f.aside = one.flatMap { $0 == .fixed ? nil : Self.sizing[$0] }
      let say: [Sizing: (String, String)] = [.fixed: (d == 0 ? "Fixed width" : "Fixed height", "ruler"), .hug: ("Hug contents", "arrow.down.right.and.arrow.up.left"), .fill: ("Fill container", "arrow.up.left.and.arrow.down.right")]
      f.options = { [weak self] in
        var out = ways.map { w in MenuEntry(say[w]!.0, icon: say[w]!.1, checked: w == one) { self?.change { _ in [.flow(.size(d, w))] } } }
        guard let self, l.count == 1, !inside else { return out }; let has = limits(l[0]), word = d == 0 ? "width" : "height"
        out.append(.separator)
        for (t, name) in ["min", "max"].enumerated() { let c = 24 + 2 * d + t; out.append(has[2 * d + t] > 0 ? MenuEntry("Remove \(name) \(word)") { [weak self] in Self.asked.codes.remove(c); self?.limit(c, 0) } : MenuEntry("Add \(name) \(word)…") { [weak self] in self?.ask(l[0], c) }) }
        return out } }
    let n = l.count == 1 && own && !inside ? l[0] : nil, seat = n != nil && n?.parent?.arranges == true && g?.scene.hindrance(n!) == nil
    inspector.limit([]); placed.isHidden = !seat; placed.chosen = n?.p.absolute == true; guard let n else { return }
    let has = limits(n), show = (0..<4).filter { Self.asked.codes.contains(24 + $0) }; guard !show.isEmpty, n.arranges || seat else { return }
    let f = show.map { k -> Field in let c = 24 + k, f = Field(["Min W", "Max W", "Min H", "Max H"][k], range: 0...1e6, help: ["Min width", "Max width", "Min height", "Max height"][k] + ". Empty is no limit"); f.value = has[k] > 0 ? Field.text(Double(has[k])) : ""; f.placeholder = "None"; f.codes = [c]
      f.commit = { [weak self] in if let v = Double($0) { self?.limit(c, CGFloat(v)) } }; f.scrubbed = { [weak self] in self?.limit(c, CGFloat($0)) }
      f.special = { [weak self] t in guard t.trimmingCharacters(in: .whitespaces).isEmpty else { return false }; Self.asked.codes.remove(c); self?.limit(c, 0); return true }
      LimitMark.put(on: f, hands, has[k] > 0 ? LimitLines.Preview(layers: [n], axis: k / 2, least: k % 2 == 0, most: k % 2 == 1) : nil, wide: 44, lined: false); return f }
    let rows: [NSView] = stride(from: 0, to: f.count, by: 2).map { Group.pair(f[$0], $0 + 1 < f.count ? f[$0 + 1] : NSView()) }
    inspector.limit(rows) }
  /// A press on the W or H of a layer with limits shows their fields.
  func revealLimits(_ n: Node, _ d: Int) { let l = n.limits(d); if l.least != nil { Self.asked.codes.insert(24 + 2 * d) }; if l.most != nil { Self.asked.codes.insert(25 + 2 * d) }; wireSizes([n]) }
  /// Shows an empty field for a limit. It starts at the size the layer has.
  private func ask(_ n: Node, _ c: Int) { if Self.asked.layer != n.index { Self.asked = (n.index, []) }; Self.asked.codes.insert(c); if n.proportions != nil { Self.asked.codes.insert(c < 26 ? c + 2 : c - 2) }; let z = n.p.size ?? .zero; limit(c, (c < 26 ? z.width : z.height).rounded()) }
  private func limit(_ c: Int, _ v: CGFloat) {
    func one(_ d: Int, _ v: CGFloat) -> Edit { .flow(.limits(d, least: c % 2 == 0 ? v : nil, most: c % 2 == 0 ? nil : v)) }; let d = (c - 24) / 2
    // With a locked aspect ratio the other side gets the limit that goes with it.
    change { n in [one(d, v)] + (n.proportions.map { r in [one(1 - d, v > 0 ? (d == 0 ? v * r.height / r.width : v * r.width / r.height).rounded() : 0)] } ?? []) } }
  func place(byHand on: Bool) { change { _ in [.flow(.absolute(on))] } }
}
