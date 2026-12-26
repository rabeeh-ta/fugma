import AppKit
import FigCodec

/// How a frame arranges its layers: the choice of a flow, and what belongs to it.
final class FlowPanel {
  unowned let editor: Editor; let node: Node
  /// Several grids share the panel for their size and gaps.
  let nodes: [Node]
  /// Above the size of the layer, and below it. Nothing for layers that arrange nothing.
  private(set) var lead: [NSView] = [], rest: [NSView] = []
  init(_ e: Editor, _ n: Node, with l: [Node] = []) {
    editor = e; node = n; nodes = l.isEmpty ? [n] : l; if l.count > 1 { rest = gridRows(); return }
    let frame = ["FRAME", "SYMBOL"].contains(n.p.type ?? ""), m = n.p.stack ?? 0
    if n.insideInstance || n.p.type == "INSTANCE" || m > 3 || m == 3 && (n.gridColumns.isEmpty || n.gridRows.isEmpty) { if m > 0 { rest = (n.insideInstance || n.p.type == "INSTANCE") && e.engine?.scene.canSpace(n) == true ? spacing() : reading() } }
    else if frame, !n.isGroup { lead = [flowRow(m)]; rest = m == 0 ? [] : m == 3 ? gridRows() : rows() }
    let placed = e.engine?.scene.seated(n) == true || n.parent?.arranges == true
    if n.isLoose, !n.isGroup, placed, n.parent?.isGrid == true, e.engine?.scene.hindrance(n) == nil { let c = cell(); e.extra.addArrangedSubview(c); c.widthAnchor.constraint(equalTo: e.extra.widthAnchor).isActive = true }
  }
  /// Freeform, down, across or a grid, and whether layers go onto new lines.
  private func flowRow(_ m: Int) -> NSView {
    let way = Segmented([.init(icon: "tern.flow.free", help: "Freeform"), .init(icon: "tern.flow.down", help: "Vertical"), .init(icon: "tern.flow.right", help: "Horizontal"), .init(icon: "square.grid.2x2", help: "Grid")], index: [0, 2, 1, 3][m], help: "Flow"), wrap = m < 3 && node.p.flow?.wrap == true
    way.pick = { [weak self] i in guard let self else { return }; let to = [0, 2, 1, 3][i]
      if m == 0 { let e = editor, all = e.multi.mates(node); e.act { g in (try g.scene.recorded { for n in all { _ = try g.scene.autoLayout([n]); if to == 3 { _ = try g.scene.change([(n, [.flow(.grid)])]) } else if n.p.stack != to { _ = try g.scene.change([(n, [.flow(.direction(to))])]) } } }, nil) } }
      else if to == 3 { set(.grid) } else if to == 0 { set(.direction(0)) } else { set(.direction(to)) } }
    let line = Button("", icon: "arrow.turn.down.left", .ghost, help: "Wrap") { [weak self] in self?.set(.wrap(!wrap)) }; line.chosen = wrap
    return Captioned("Flow", row: Group.row(way, m == 1 || m == 2 ? line : nil)) }
  func set(_ c: FlowChange...) { let l = nodes; if l.count > 1 { editor.act { g in (try g.scene.change(l.map { ($0, c.map { .flow($0) }) }), nil) } } else { editor.apply(flow: node, c) } }
  func num(_ v: CGFloat) -> String { Field.text(Double(v)) }

  /// Only the values, for layers that can't be changed.
  private func reading() -> [NSView] {
    let p = node.pads; return [ValueRow("Flow", ["", "Horizontal", "Vertical", "Grid"][min(node.p.stack ?? 0, 3)]), ValueRow("Gap", node.spreads ? "Auto" : num(node.p.gap ?? 0))] + (p.contains { $0 != 0 } ? [ValueRow("Padding", p.map(num).joined(separator: ", "))] : []) }

  /// What a copy may have differently: the gap, the padding and where its layers sit.
  private func spacing() -> [NSView] {
    let f = node.p.flow, across = node.p.stack == 1, pad = pad(across)
    let gap = gapField(across), top = Group.pair(pad, gap); top.alignment = .top; pad.heightAnchor.constraint(equalToConstant: UI.height * 2 + 8).isActive = true
    return [ValueRow("Flow", f?.wrap == true ? across ? "Horizontal, wrapped" : "Vertical, wrapped" : across ? "Horizontal" : "Vertical"), Captioned("Alignment", "Gap", row: top)] + pads() }
  /// Where the layers sit, in screen directions whichever way they run.
  private func pad(_ across: Bool) -> AlignPad {
    let f = node.p.flow, main = min(f?.alignMain ?? 0, 2), side = f?.alignCross ?? 0, cross = side < 3 ? side : nil, even = node.spreads
    let pad = AlignPad(lane: across ? 1 : 2, spread: even, x: across ? main : cross, y: across ? cross : main)
    pad.pick = { [weak self] x, y in self?.set(.align(main: even ? nil : across ? x : y, cross: across ? y : x)) }; pad.flip = { [weak self] in self?.set(.between(!even)) }; if across { pad.letters = { [weak self] in self?.set(.align(main: nil, cross: side == 3 ? 0 : 3)) } }; return pad }

  func number(_ icon: String, _ help: String, _ v: CGFloat, low: Double = 0, _ codes: [Int] = [], _ change: @escaping (CGFloat) -> FlowChange) -> Field {
    let f = Field(icon: icon, range: low...100_000, help: help); f.value = num(v); f.codes = codes
    f.commit = { [weak self] in if let v = Double($0) { self?.set(change(CGFloat(v))) } }; f.scrubbed = { [weak self] in self?.set(change(CGFloat($0))) }; return f }
  private func rows() -> [NSView] {
    let f = node.p.flow, across = node.p.stack == 1, wrap = f?.wrap == true
    let pad = pad(across)
    let column = NSStackView(views: [gapField(across)] + (wrap ? [number(across ? "arrow.up.and.down" : "arrow.left.and.right", across ? "Vertical gap between items" : "Horizontal gap between items", node.rowGap, Bound.crossGap) { .crossGap($0) }] : [])); column.orientation = .vertical; column.spacing = 8; column.alignment = .leading
    for v in column.arrangedSubviews { v.widthAnchor.constraint(equalTo: column.widthAnchor).isActive = true }
    let top = Group.pair(pad, column); top.alignment = .top; pad.heightAnchor.constraint(equalToConstant: UI.height * 2 + 8).isActive = true; let row = Group.row(top, extras()); row.alignment = .top
    return [Captioned("Alignment", "Gap", row: row)] + pads()
  }
}

extension Editor {
  func apply(flow n: Node, _ c: [FlowChange]) { act { g in (try g.scene.change(multi.mates(n).map { ($0, c.map { .flow($0) }) }), nil) } }
  /// Gives the selected frame auto layout, or puts the selected layers in a new frame that has it.
  @objc func autoLayout() {
    actHomes { [self] g in guard !picked.isEmpty else { throw Refusal("Select a frame, or the layers to put in one") }; let was = picked; return try numbered("Frame", { try g.scene.autoLayout(was) }) } }
  /// Arrow keys move a layer past its neighbours when the frame around it decides where it goes. False if it doesn't.
  func stepSeated(_ dx: CGFloat, _ dy: CGFloat) -> Bool {
    guard let g = engine else { return false }; if multi.step(dx, dy) { return true }; let l = g.sync { g.scene.tops(picked) }
    guard let p = l.first?.parent, l.allSatisfy({ $0.parent === p && g.scene.seated($0) }) else { return false }
    if p.isGrid { act { g in (try g.scene.nudge(l, Int(dx.sign == .minus ? -1 : dx == 0 ? 0 : 1), Int(dy.sign == .minus ? -1 : dy == 0 ? 0 : 1)), nil) }; return true }
    let d = p.p.stack == 2 ? dy : dx; if d != 0 { act { g in (try g.scene.reorder(l, up: d > 0, all: false), nil) } }
    return true
  }
  func dropPicked(_ d: Arranger.Drop, copy: Bool) { if multi.drop(d, copy: copy) { return }; let f = canvas.selectionFrame, was = engine?.scene.tops(picked).map(CopyTrail.Place.init) ?? []; var made = false; let still = canvas.space; act { g in var l: [Node] = []; let s = try g.scene.recorded { l = try g.scene.drop(picked, into: d.into, at: d.at, by: d.by, copy: copy, free: d.free).1; if !still { try g.scene.settleSections(l, keys: false) } }; made = true; return (s, l) }
    if copy, made, !d.seated, let f { hands.copied(from: f, by: d.by, chosen: true, was: was) } }
  /// Says so when text kept its lines although the space for it changed.
  func warn(_ s: Step) { if let n = s.kept.first, let v = root { Toast.show(s.kept.count == 1 ? "“\((n.p.name ?? "Text").prefix(30))” kept its size, because its font isn't on this Mac" : "\(s.kept.count) texts kept their size, because their fonts aren't on this Mac", .info, in: v) } }
}

extension Arranger {
  /// Where dragged layers would go: a place among the layers of a frame that arranges them, or by hand in another frame.
  struct Drop { let into: Node, at: Int; var by: CGPoint; let line: (CGPoint, CGPoint)?, free: Bool; var seated: Bool { line != nil } }
  /// Looks for the frame under the pointer. nil keeps the layers in the frames they are in.
  func aim(_ p: CGPoint, _ moving: [Node], by d: CGPoint, free: Bool, keep: Bool, any: Bool) -> Drop? {
    guard let g = canvas.engine, let page = canvas.page else { return nil }
    return g.sync { g.scene.destination(p, moving, in: page, free: free, keep: keep, any: any) { k in
      if let v = self.vetted[ObjectIdentifier(k)] { return v }; let v = g.scene.welcomes(moving, in: k); self.vetted[ObjectIdentifier(k)] = v; return v } }.map { Drop(into: $0.into, at: $0.at, by: d, line: $0.line, free: $0.free) } }
}
