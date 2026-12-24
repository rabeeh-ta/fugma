import AppKit
import FigCodec

/// How a frame arranges its layers, and how a layer gets its size.
final class FlowPanel: NSStackView {
  unowned let editor: Editor; let node: Node
  /// Limits stay in view once someone asked for them.
  private static var limits = false

  /// Nothing to show for this layer gives an empty panel.
  init(_ e: Editor, _ n: Node) {
    editor = e; node = n; super.init(frame: .zero); orientation = .vertical; alignment = .leading; spacing = 0
    let frame = ["FRAME", "SYMBOL"].contains(n.p.type ?? ""), m = n.p.stack ?? 0
    if n.insideInstance || n.p.type == "INSTANCE" || m > 3 || m == 3 && (n.gridColumns.isEmpty || n.gridRows.isEmpty) { if m > 0 { put(Group("Auto layout", reading())) } }
    else if m > 0 { put(Group("Auto layout", m == 3 ? gridRows() : rows(), accessory: Button("", icon: "minus", .ghost, help: "Turn off auto layout") { [weak self] in self?.set(.direction(0)) })) }
    else if frame, !n.isGroup { put(Group("Auto layout", [], accessory: Button("", icon: "plus", .ghost, help: "Line up the layers in this frame") { [weak e] in e?.autoLayout() })) }
    let placed = e.engine?.scene.seated(n) == true || n.parent?.arranges == true
    if !n.insideInstance, !n.isGroup, m > 0 || placed, e.engine?.scene.obstacle(n) == nil { put(sizes(placed)); if placed, n.parent?.isGrid == true { put(cell()) } }
  }
  required init?(coder: NSCoder) { nil }
  private func put(_ g: NSView) { addArrangedSubview(g); g.widthAnchor.constraint(equalTo: widthAnchor).isActive = true }
  func set(_ c: FlowChange...) { editor.apply(flow: node, c) }
  func num(_ v: CGFloat) -> String { Field.text(Double(v)) }

  /// Only the values, for layers that can't be changed.
  private func reading() -> [NSView] {
    let p = node.pads; return [ValueRow("Direction", ["", "Across", "Down", "Grid"][min(node.p.stack ?? 0, 3)]), ValueRow("Gap", node.spreads ? "Spread out" : num(node.p.gap ?? 0))] + (p.contains { $0 != 0 } ? [ValueRow("Padding", p.map(num).joined(separator: ", "))] : []) }

  func number(_ icon: String, _ help: String, _ v: CGFloat, low: Double = 0, _ codes: [Int] = [], _ change: @escaping (CGFloat) -> FlowChange) -> Field {
    let f = Field(icon: icon, range: low...100_000, help: help); f.value = num(v); f.codes = codes
    f.commit = { [weak self] in if let v = Double($0) { self?.set(change(CGFloat(v))) } }; f.scrubbed = { [weak self] in self?.set(change(CGFloat($0))) }; return f }
  private func rows() -> [NSView] {
    let f = node.p.flow, across = node.p.stack == 1, wrap = across && f?.wrap == true, pad = node.pads
    let way = Segmented([.init(icon: "arrow.right", help: "Side by side"), .init(icon: "arrow.down", help: "One below the other"), .init(icon: "arrow.turn.down.left", help: "Side by side, onto new lines")], index: wrap ? 2 : across ? 0 : 1, help: "Direction")
    way.pick = { [weak self] i in guard let self else { return }
      if i == 3 { self.set(.grid) } else if i == 2 { self.set(.direction(1), .wrap(true)) } else { self.set(.direction(i + 1), .wrap(false)) } }
    let gap = number(across ? "arrow.left.and.right" : "arrow.up.and.down", "Gap between layers", node.p.gap ?? 0, low: -10_000, node.spreads ? [] : Bound.gap) { .gap($0) }
    if node.spreads { gap.value = ""; gap.placeholder = "Even"; gap.isEnabled = false }
    let even = Toggle("Spread out", isOn: node.spreads, help: "Share the free space between the layers"); even.changed = { [weak self] in self?.set(.between($0)) }
    var out: [NSView] = [way, Group.pair(gap, even)]
    if wrap { out.append(Group.pair(number("arrow.up.and.down", "Gap between lines", node.rowGap) { .crossGap($0) }, NSView())) }
    // Where the layers sit, in screen directions whichever way they run.
    let main = min(f?.alignMain ?? 0, 2), cross = f?.alignCross ?? 0
    let x = Segmented([.init(icon: "align.horizontal.left", help: "Left"), .init(icon: "align.horizontal.center", help: "Centre"), .init(icon: "align.horizontal.right", help: "Right")], index: across ? (node.spreads ? nil : main) : cross < 3 ? cross : nil, help: "Position across")
    let y = Segmented([.init(icon: "align.vertical.top", help: "Top"), .init(icon: "align.vertical.center", help: "Middle"), .init(icon: "align.vertical.bottom", help: "Bottom")], index: across ? (cross < 3 ? cross : nil) : node.spreads ? nil : main, help: "Position down")
    x.pick = { [weak self] in self?.set(across ? .align(main: $0, cross: nil) : .align(main: nil, cross: $0)) }; y.pick = { [weak self] in self?.set(across ? .align(main: nil, cross: $0) : .align(main: $0, cross: nil)) }
    (across ? x : y).isEnabled = !node.spreads
    out.append(Group.pair(x, y))
    out += pads() + [Group.pair(stacking(), borders())]
    return out
  }
  func pads() -> [NSView] { let pad = node.pads
    func side(_ i: Int, _ icon: String, _ help: String) -> Field { number(icon, help, pad[i], Bound.pads[i]) { v in .pads((0..<4).map { $0 == i ? v : nil }) } }
    return [Group.pair(side(0, "arrow.left.to.line", "Padding left"), side(2, "arrow.right.to.line", "Padding right")), Group.pair(side(1, "arrow.up.to.line", "Padding top"), side(3, "arrow.down.to.line", "Padding bottom"))]
  }

  private func sizes(_ placed: Bool) -> Group {
    let names: [Sizing: String] = [.fixed: "Fixed", .hug: "Fit", .fill: "Fill"]
    func menu(_ d: Int) -> Dropdown {
      let l = node.sizings(d), m = Dropdown(help: d == 0 ? "Width: fixed, fit its contents, or fill the space" : "Height: fixed, fit its contents, or fill the space"); m.icon = d == 0 ? "arrow.left.and.right" : "arrow.up.and.down"; m.items = l.map { names[$0]! }; m.index = l.firstIndex(of: node.sizing(d)) ?? 0
      m.pick = { [weak self] in self?.set(.size(d, l[$0])) }; return m }
    var out: [NSView] = [Group.pair(menu(0), menu(1))]
    let lo = node.p.flow?.least ?? .zero, hi = node.p.flow?.most ?? .zero, any = [lo.width, lo.height].contains { $0 > 0 } || [hi.width, hi.height].contains { $0 > 0 && $0.isFinite }
    if Self.limits || any {
      func limit(_ d: Int, _ top: Bool, _ v: CGFloat) -> Field {
        let f = Field(top ? "Max" : "Min", numeric: false, help: (top ? "Largest " : "Smallest ") + (d == 0 ? "width" : "height")); f.value = v > 0 && v.isFinite ? num(v) : ""; f.placeholder = "None"
        f.commit = { [weak self] t in guard let v = t.isEmpty ? 0 : Field.evaluate(t), v >= 0 else { if let s = self { s.editor.fill(s.node) }; return }; self?.set(.limits(d, least: top ? nil : CGFloat(v), most: top ? CGFloat(v) : nil)) }; return f }
      out += [Group.pair(limit(0, false, lo.width), limit(1, false, lo.height)), Group.pair(limit(0, true, hi.width), limit(1, true, hi.height))] }
    if placed { let free = Toggle("Place by hand", isOn: node.p.absolute == true, help: "Takes no room among the other layers"); free.changed = { [weak self] in self?.set(.absolute($0)) }; out.append(free) }
    let more = any ? nil : Button("", icon: Self.limits ? "minus" : "plus", .ghost, help: Self.limits ? "Hide smallest and largest size" : "Set a smallest or largest size") { [weak self] in guard let self else { return }; Self.limits.toggle(); self.editor.fill(self.node) }
    return Group("Size", out, accessory: more)
  }
}

extension Editor {
  func apply(flow n: Node, _ c: [FlowChange]) { act { g in (try g.scene.change([(n, c.map { .flow($0) })]), nil) } }
  /// Gives the selected frame auto layout, or puts the selected layers in a new frame that has it.
  @objc func autoLayout() {
    act { g in guard !picked.isEmpty else { throw Refusal("Select a frame, or the layers to put in one") }; let r = try g.scene.autoLayout(picked); return (r.0, [r.1]) } }
  func showFlow(_ n: Node) { let v = FlowPanel(self, n); guard !v.arrangedSubviews.isEmpty else { return }; extra.addArrangedSubview(v); v.widthAnchor.constraint(equalTo: extra.widthAnchor).isActive = true }
  /// Arrow keys move a layer past its neighbours when the frame around it decides where it goes. False if it doesn't.
  func stepSeated(_ dx: CGFloat, _ dy: CGFloat) -> Bool {
    guard let g = engine else { return false }; let l = g.sync { g.scene.tops(picked) }
    guard let p = l.first?.parent, l.allSatisfy({ $0.parent === p && g.scene.seated($0) }) else { return false }
    if p.isGrid { act { g in (try g.scene.nudge(l, Int(dx.sign == .minus ? -1 : dx == 0 ? 0 : 1), Int(dy.sign == .minus ? -1 : dy == 0 ? 0 : 1)), nil) }; return true }
    let d = p.p.stack == 2 ? dy : dx; if d != 0 { act { g in (try g.scene.reorder(l, up: d > 0, all: false), nil) } }
    return true
  }
  func dropPicked(_ d: Arranger.Drop, copy: Bool) { act { g in let r = try g.scene.drop(picked, into: d.into, at: d.at, by: d.by, copy: copy); return (r.0, r.1) } }
  /// Says so when text kept its lines although the space for it changed.
  func warn(_ s: Step) { if let n = s.kept.first, let v = root { Toast.show(s.kept.count == 1 ? "“\((n.p.name ?? "Text").prefix(30))” kept its size, because its font isn't on this Mac" : "\(s.kept.count) texts kept their size, because their fonts aren't on this Mac", .info, in: v) } }
}

extension Arranger {
  /// Where dragged layers would go: a place among the layers of a frame that arranges them, or by hand in another frame.
  struct Drop { let into: Node, at: Int, by: CGPoint; var line: (CGPoint, CGPoint)?; var seated: Bool { line != nil } }
  /// Looks for the frame under the pointer. nil keeps the layers in the frame they are in.
  func aim(_ p: CGPoint, _ moving: [Node], by d: CGPoint, free: Bool) -> Drop? {
    guard let g = canvas.engine, let page = canvas.page, let first = moving.first, let home = first.parent, !g.scene.isGone(first.index) else { return nil }
    return g.sync {
      let seated = moving.contains { g.scene.seated($0) }; if free, !seated { return nil }
      let z = moving.reduce(CGSize.zero) { CGSize(width: max($0.width, $1.p.size?.width ?? 0), height: max($0.height, $1.p.size?.height ?? 0)) }, mine = Set(moving.map(ObjectIdentifier.init))
      var best = page
      func go(_ n: Node, _ p: CGPoint) { for k in n.stacked(n.children).reversed() where k.p.visible != false && ["FRAME", "SECTION", "SYMBOL"].contains(k.p.type ?? "") && !mine.contains(ObjectIdentifier(k)) {
        guard let t = k.p.transform, let s = k.p.size, abs(t.a * t.d - t.b * t.c) > 1e-9 else { continue }; let q = p.applying(t.inverted()); guard CGRect(origin: .zero, size: s).contains(q) else { continue }
        // A neighbour of the same size is something to move past, not to go into.
        if k === home || !k.isGroup && s.width >= z.width && s.height >= z.height && s.width * s.height > z.width * z.height * 1.2 { best = k }
        go(k, q); return } }
      go(page, p)
      if best.arranges { guard g.scene.obstacle(into: best) == nil, let s = g.scene.spot(in: best, at: p, moving: moving) else { return nil }; return Drop(into: best, at: s.index, by: d, line: s.line) }
      // Sections and the page pass layers to each other as they are dragged over the edge. A frame only takes what a frame let go.
      if !seated { let to = g.scene.ground(best); guard ["CANVAS", "SECTION"].contains(home.p.type ?? ""), to !== home, moving.allSatisfy({ $0.parent === home }) else { return nil }; return Drop(into: to, at: to.children.count, by: d, line: nil) }
      return g.scene.obstacle(into: best) == nil ? Drop(into: best, at: best.children.count, by: d, line: nil) : nil
    }
  }
}
