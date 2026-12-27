import AppKit
import FigCodec

/// Nine places to put the layers of a frame. Arrow keys move through them, X spreads the layers out or packs them, and so does a double click.
final class AlignPad: Control {
  /// 1 across, 2 down. `x` and `y` are 0 start, 1 middle, 2 end; nil is a value this can't show, such as lined up by letters.
  let lane: Int, spread: Bool, x: Int?, y: Int?, mixed: Bool; var pick: (Int?, Int?) -> Void = { _, _ in }, flip: () -> Void = {}
  /// Lines the layers up by their letters, or no longer. Only for frames that run across.
  var letters: (() -> Void)?
  private var hot: Int? { didSet { if hot != oldValue { needsDisplay = true } } }
  /// `mixed`: several frames that differ.
  init(lane: Int, spread: Bool, x: Int?, y: Int?, mixed: Bool = false) {
    self.lane = lane; self.spread = spread; self.x = x; self.y = y; self.mixed = mixed; super.init(frame: .zero)
    toolTip = "Alignment. Arrow keys move, W A S D go to an edge, B lines up text, X switches the gap to Auto"; setAccessibilityElement(true); setAccessibilityRole(.group); setAccessibilityLabel("Auto layout alignment"); setAccessibilityValue(name) }
  required init?(coder: NSCoder) { nil }
  private static let names = [["Align top left", "Align top center", "Align top right"], ["Align left", "Align center", "Align right"], ["Align bottom left", "Align bottom center", "Align bottom right"]]
  private var name: String { mixed ? "Mixed" : spread ? "Spread out" : x.flatMap { x in y.map { Self.names[$0][x] } } ?? "Other" }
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
  /// One field for all four sides, after a press with ⌘ on any of them and as long as it has the keyboard.
  private static var whole = false, eager = false
  /// Two fields for the room inside a frame, or four. One number sets both sides, "8, 16" each its own.
  func pads() -> [NSView] {
    let links = nodes.count > 40 ? [] : editor.engine.map { g in g.sync { nodes.map { g.scene.bindings($0) } } } ?? []
    func apart(_ a: Int, _ b: Int) -> Bool { links.contains { $0[Bound.pads[a][0]] != $0[Bound.pads[b][0]] } }
    let force = apart(0, 2) || apart(1, 3), open = Self.four || force
    /// Like in CSS: all sides; top and bottom, left and right; top, both sides, bottom; or round from the top.
    func all(_ v: [CGFloat]) -> FlowChange { .pads(v.count == 4 ? [v[3], v[0], v[1], v[2]] : v.count == 3 ? [v[1], v[0], v[1], v[2]] : [v[1], v[0], v[1], v[0]]) }
    let more = Button("", icon: "tern.sides", .ghost, help: "Individual padding") { [weak self] in guard let self else { return }; Self.four.toggle(); editor.fill(node) }
    more.chosen = open; more.isEnabled = !force
    func row(_ a: NSView, _ b: NSView, _ end: NSView) -> NSStackView { let s = NSStackView(views: [Group.pair(a, b), end]); s.spacing = 8; end.setContentHuggingPriority(.required, for: .horizontal); s.distribution = .fill; end.widthAnchor.constraint(equalToConstant: UI.height).isActive = true; return s }
    // https://help.figma.com/hc/en-us/articles/31289464393751
    if Self.whole {
      func css(_ p: [CGFloat]) -> String { (p[0] == p[2] ? p[1] == p[3] ? p[0] == p[1] ? [p[0]] : [p[1], p[0]] : [p[1], p[0], p[3]] : [p[1], p[2], p[3], p[0]]).map(num).joined(separator: ", ") }
      let f = number("tern.pad.all", "Padding on all sides. 1, 2 is top and bottom, left and right. 1, 2, 3, 4 goes round from the top", Bound.pads.flatMap { $0 }, of: { $0.pads[0] }) { v in .pads([v, v, v, v]) }
      if let t = shared({ css($0.pads) }) { f.value = t } else { f.value = ""; f.isMixed = true }; tell(f) { [weak self] in self.flatMap { $0.shared { css($0.pads) } } }
      f.each = { [weak self] g in self?.set(each: { n in [.pads(n.pads.map { Self.fit(g(Double($0))) })] }) }
      f.special = { [weak self] t in guard let v = Field.several(t) else { return false }; self?.set(all(v)); return true }
      f.ended = { [weak self] in DispatchQueue.main.async { guard Self.whole else { return }; Self.whole = false; if let e = self?.editor { e.fill(e.canvas.selected) } } }; if Self.eager { Self.eager = false; DispatchQueue.main.async { [weak f] in f?.type() } }
      let s = NSStackView(views: [f, more]); s.spacing = 8; more.isEnabled = false; more.widthAnchor.constraint(equalToConstant: UI.height).isActive = true; return [Captioned("Padding", row: s)] }
    func join(_ f: Field) -> Field { f.commanded = { [weak self] in Self.whole = true; Self.eager = true; if let self { editor.fill(node) } }; return f }
    if open {
      func side(_ i: Int, _ icon: String, _ help: String) -> Field { let f = number(icon, help, Bound.pads[i], of: { $0.pads[i] }) { v in .pads((0..<4).map { $0 == i ? v : nil }) }
        f.special = { [weak self] t in guard let v = Field.several(t) else { return false }; self?.set(all(v)); return true }; return join(f) }
      return [Captioned("Padding", row: row(side(0, "arrow.left.to.line", "Padding left"), side(2, "arrow.right.to.line", "Padding right"), more)), row(side(1, "arrow.up.to.line", "Padding top"), side(3, "arrow.down.to.line", "Padding bottom"), IconSlot())] }
    func both(_ a: Int, _ b: Int, _ icon: String, _ help: String) -> Field {
      let f = number(icon, help, Bound.pads[a] + Bound.pads[b], of: { $0.pads[a] }) { v in .pads((0..<4).map { $0 == a || $0 == b ? v : nil }) }
      func pair(_ n: Node) -> String { let p = n.pads; return p[a] == p[b] ? num(p[a]) : num(p[a]) + ", " + num(p[b]) }
      if let t = shared(pair) { f.value = t } else { f.value = ""; f.isMixed = true }; tell(f) { [weak self] in self.flatMap { $0.shared(pair) } }
      f.each = { [weak self] g in self?.set(each: { n in let p = n.pads; return [.pads((0..<4).map { $0 == a || $0 == b ? Self.fit(g(Double(p[$0]))) : nil })] }) }
      f.special = { [weak self] t in guard let v = Field.several(t) else { return false }; self?.set(v.count > 2 ? all(v) : .pads((0..<4).map { $0 == a ? v[0] : $0 == b ? v[1] : nil })); return true }; return join(f) }
    return [Captioned("Padding", row: row(both(0, 2, "arrow.left.and.right.square", "Horizontal padding"), both(1, 3, "arrow.up.and.down.square", "Vertical padding"), more))]
  }
  /// The gap between layers, or with `side` the one between wrapped lines. "Auto" shares out the free space.
  func gapField(side: Bool = false) -> Field {
    // nil: some have a number, some "Auto". A sum then only goes for the numbers.
    func apart(_ n: Node) -> Bool { side ? n.p.flow?.spread == 1 : n.spreads }; func size(_ n: Node) -> CGFloat { side ? n.rowGap : n.p.gap ?? 0 }
    func turn(_ on: Bool) -> FlowChange { side ? .lines(spread: on) : .between(on) }; func to(_ v: CGFloat) -> FlowChange { side ? .crossGap(v) : .gap(v) }; let low: Double = side ? 0 : -10_000
    let lane = shared(\.p.stack).flatMap { $0 }, on = shared(apart), now = shared { num(size($0)) } ?? "Mixed"
    let f = number(Self.gapIcon(lane, side: side), Self.gapHelp(lane, side: side), low: low, on == false ? side ? Bound.crossGap : Bound.gap : [], of: size, to)
    if on != false { tell(f, nil); f.value = on == true ? "Auto" : ""; f.isMixed = on == nil; f.commit = { [weak self] in if let v = Double($0) { self?.set(turn(false), to(CGFloat(v))) } }; f.scrubbed = { _ in }
      f.each = { [weak self] g in self?.set(each: { apart($0) ? [] : [to(Self.fit(g(Double(size($0))), low))] }) } }
    f.special = { [weak self] t in guard t.trimmingCharacters(in: .whitespaces).lowercased() == "auto" else { return false }; if on != true { self?.set(turn(true)) }; return true }
    f.options = { [weak self] in [MenuEntry(now, checked: on == false) { if on != false { self?.set(turn(false)) } }, MenuEntry("Auto", checked: on == true) { if on != true { self?.set(turn(true)) } }] }
    return f }
  /// The picture and the words of a gap between layers that run across (1), down (2), or in both ways. `side`: the one between wrapped lines.
  static func gapIcon(_ lane: Int?, side: Bool = false) -> String { lane == nil ? side ? "tern.gap.down" : "tern.gap.across" : (lane == 1) != side ? "arrow.left.and.right" : "arrow.up.and.down" }
  static func gapHelp(_ lane: Int?, side: Bool = false) -> String { lane == nil ? side ? "Gap between lines" : "Gap between items" : (lane == 1) != side ? "Horizontal gap between items" : "Vertical gap between items" }
  /// What is seldom changed, behind one button.
  func extras() -> Button {
    var b: Button!; let top = shared { $0.p.flow?.reversed == true }, line = shared { $0.p.flow?.borders == true }, across = nodes.allSatisfy { $0.p.stack == 1 }, base = shared { $0.p.flow?.alignCross == 3 }
    let even = nodes.allSatisfy(\.spreads), auto = shared(\.autoGap).flatMap { $0 }
    b = Button("", icon: "slider.horizontal.3", .ghost, help: "Auto layout settings") { [weak self] in
      func two(_ title: String, _ no: String, _ yes: String, _ now: Bool?, _ c: @escaping (Bool) -> FlowChange) -> [MenuEntry] { [.header(title)] + [(no, false), (yes, true)].map { t, v in MenuEntry(t, checked: now == v) { if now != v { self?.set(c(v)) } } } }
      let spacing: [MenuEntry] = even ? [.header("Auto spacing")] + AutoGap.allCases.map { g in MenuEntry(g.title, checked: g == auto) { if g != auto { self?.set(.auto(g)) } } } : []
      let letters = across ? two("Text baseline alignment", "Off", "On", base) { .align(main: nil, cross: $0 ? 3 : 0) } : []
      MenuList.show(spacing + letters + two("Canvas stacking", "Last on top", "First on top", top) { .reversed($0) } + two("Inside stroke", "Excluded", "Included", line) { .borders($0) } + (self?.versions() ?? []), from: b.bounds, in: b) }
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
  private static var asked: (layers: [Int], codes: Set<Int>) = ([], [])
  private func limits(_ n: Node) -> [CGFloat] { let a = n.p.flow?.least ?? .zero, b = n.p.flow?.most ?? .zero; return [a.width, b.width, a.height, b.height].map { $0.isFinite && $0 > 0 ? $0 : 0 } }
  func wireSizes(_ l: [Node]) {
    // Layers in a copy can get their size another way too. Everything else about their place stays the component's.
    let g = engine, inside = !l.isEmpty && l.count <= 40 && l.allSatisfy { !$0.isLoose } && g.map { g in g.sync { l.allSatisfy(g.scene.canSize) } } == true
    if inside { for k in ["Width", "Height"] { fields[k]?.isEnabled = true }; note.stringValue = "Part of an instance. Its position comes from the main component." }
    let own = inside || !l.isEmpty && l.count <= 200 && l.allSatisfy { $0.isLoose }
    // The fields of the limits stay only as long as the layer is selected. A press on the W or H brings them back.
    let me = l.count <= 200 ? l.map(\.index) : []; if me != Self.asked.layers { Self.asked = (me, []) }; markLimits(l)
    for (d, k) in ["Width", "Height"].enumerated() { guard let f = fields[k] else { continue }
      let ways = own ? [Sizing.fixed, .hug, .fill].filter { w in l.allSatisfy { $0.sizings(d).contains(w) } } : [], loose = inside || own && l.allSatisfy { g?.scene.hindrance($0) == nil }
      guard loose, f.isEnabled, ways.count > 1 || l.allSatisfy({ $0.arranges }) else { f.options = nil; f.unlisted = nil; f.aside = nil; continue }
      let now = Set(l.map { $0.sizing(d) }), one = now.count == 1 ? now.first : nil; f.aside = one.flatMap { $0 == .fixed ? nil : Self.sizing[$0] }
      let say: [Sizing: (String, String)] = [.fixed: (d == 0 ? "Fixed width" : "Fixed height", "ruler"), .hug: ("Hug contents", "arrow.down.right.and.arrow.up.left"), .fill: ("Fill container", "arrow.up.left.and.arrow.down.right")]
      f.unlisted = { [weak self] in self?.hands.limits.sizes = [] }
      f.options = { [weak self] in
        var out = ways.map { w in var m = MenuEntry(say[w]!.0, icon: say[w]!.1, checked: w == one) { self?.change { _ in [.flow(.size(d, w))] } }; m.tries = { self?.foresee(l, d, w) }; return m }
        guard let self, !inside, l.allSatisfy(\.takesLimits) else { return out }; let all = l.map(limits), has = (0..<4).map { k in all.map { $0[k] }.max()! }, word = d == 0 ? "width" : "height"
        out.append(.separator)
        for (t, name) in ["min", "max"].enumerated() where all.contains(where: { $0[2 * d + t] == 0 }) { out.append(MenuEntry("Add \(name) \(word)…") { [weak self] in self?.ask(l, 24 + 2 * d + t) }) }
        if has[2 * d] > 0 || has[2 * d + 1] > 0 { out.append(MenuEntry("Remove min and max") { [weak self] in self?.unlimit(l, d) }) }
        return out } }
    let some = own && !inside, seat = some && l.allSatisfy { $0.parent?.arranges == true && g?.scene.hindrance($0) == nil }
    inspector.limit([]); placed.isHidden = !seat; placed.chosen = seat && l.allSatisfy { $0.p.absolute == true }; guard some else { return }
    let show = (0..<4).filter { Self.asked.codes.contains(24 + $0) }; guard !show.isEmpty, l.allSatisfy(\.takesLimits) else { return }; let all = l.map(limits)
    let f = show.map { k -> Field in let c = 24 + k, f = Field(["Min W", "Max W", "Min H", "Max H"][k], range: 0...1e6, help: ["Min width", "Max width", "Min height", "Max height"][k] + ". Empty is no limit"); if Self.fresh == c { DispatchQueue.main.async { [weak f] in guard let f, f.window != nil else { return }; Self.fresh = nil; f.type() } }; let v = Set(all.map { $0[k] > 0 ? Field.text(Double($0[k])) : "" }); f.placeholder = "None"; if v.count == 1 { f.value = v.first! } else { f.isMixed = true }; f.codes = [c]
      f.each = { [weak self] g in self?.limit(c) { n in let v = self?.limits(n)[k] ?? 0; return v > 0 ? CGFloat(max(g(Double(v)), 0)) : 0 } }
      f.commit = { [weak self] in if let v = Double($0) { self?.limit(c, CGFloat(v)) } }; f.scrubbed = { [weak self] in self?.limit(c, CGFloat($0)) }
      f.special = { [weak self] t in guard t.trimmingCharacters(in: .whitespaces).isEmpty else { return false }; Self.asked.codes.remove(c); self?.limit(c, 0); return true }
      LimitMark.put(on: f, hands, all.contains { $0[k] > 0 } ? LimitLines.Preview(layers: l, axis: k / 2, least: k % 2 == 0, most: k % 2 == 1) : nil, wide: 44, lined: false); return f }
    let rows: [NSView] = stride(from: 0, to: f.count, by: 2).map { Group.pair(f[$0], $0 + 1 < f.count ? f[$0 + 1] : NSView()) }
    inspector.limit(rows) }
  /// A press on the W or H of a layer with limits shows their fields.
  func revealLimits(_ l: [Node], _ d: Int) { for n in l { let v = n.limits(d); if v.least != nil { Self.asked.codes.insert(24 + 2 * d) }; if v.most != nil { Self.asked.codes.insert(25 + 2 * d) } }; wireVariables(l) }
  /// Shows a field for a limit. It starts at the size each layer has.
  /// "From the new field that appears, enter a value": https://help.figma.com/hc/en-us/articles/360040451373. It is ready for typing, or the digits would go to the canvas and change the opacity.
  private static var fresh: Int?
  private func ask(_ l: [Node], _ c: Int) { Self.fresh = c; DispatchQueue.main.asyncAfter(deadline: .now() + 0.5) { Self.fresh = nil }; Self.asked.layers = l.map(\.index); Self.asked.codes.insert(c); if l.contains(where: { $0.proportions != nil }) { Self.asked.codes.insert(c < 26 ? c + 2 : c - 2) }; limit(c) { n in let z = n.p.size ?? .zero; return (c < 26 ? z.width : z.height).rounded() } }
  private func limit(_ c: Int, _ v: CGFloat) { limit(c) { _ in v } }
  /// Takes both limits of a side away. With a locked aspect ratio those of the other side go too, which came with them.
  private func unlimit(_ l: [Node], _ d: Int) {
    let both = l.contains { $0.proportions != nil }; for c in 24...27 where both || (c - 24) / 2 == d { Self.asked.codes.remove(c) }
    change { n in (n.proportions == nil ? [d] : [0, 1]).map { .flow(.limits($0, least: 0, most: 0)) } } }
  /// Nothing is selected any more: the fields are away until somebody asks for them again. https://help.figma.com/hc/en-us/articles/360040451373
  static func forgetLimits() { asked = ([], []) }
  /// Each layer its own limit.
  private func limit(_ c: Int, _ v: @escaping (Node) -> CGFloat) {
    func one(_ d: Int, _ v: CGFloat) -> Edit { .flow(.limits(d, least: c % 2 == 0 ? v : nil, most: c % 2 == 0 ? nil : v)) }; let d = (c - 24) / 2
    // With a locked aspect ratio the other side gets the limit that goes with it.
    change { n in let v = v(n); return [one(d, v)] + (n.proportions.map { r in [one(1 - d, v > 0 ? (d == 0 ? v * r.height / r.width : v * r.width / r.height).rounded() : 0)] } ?? []) } }
  /// Lines where the sides of these layers would be with another way to get their size. Worked out and taken back at once, so nothing moves. https://help.figma.com/hc/en-us/articles/360040451373
  func foresee(_ l: [Node], _ d: Int, _ w: Sizing) {
    guard let g = engine else { return }
    hands.limits.sizes = g.sync { guard let s = try? g.scene.change(l.map { ($0, [.flow(.size(d, w))]) }) else { return [] }; defer { _ = g.scene.revert(s, g.archive) }; return l.map { LimitLines.Side(at: $0.toPage, size: $0.p.size ?? .zero, axis: d) } } }
  func place(byHand on: Bool) { change { _ in [.flow(.absolute(on))] } }
}
