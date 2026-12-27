import AppKit
import FigCodec

/// How a frame arranges its layers: the choice of a flow, and what belongs to it.
final class FlowPanel {
  unowned let editor: Editor; let node: Node
  /// Everything that shares the panel. What differs says "Mixed", a new value goes to all of them, and a sum to each.
  let nodes: [Node]
  /// Above the size of the layer, and below it. Nothing for layers that arrange nothing.
  private(set) var lead: [NSView] = [], rest: [NSView] = []
  init(_ e: Editor, _ n: Node, with l: [Node] = []) {
    editor = e; node = n; nodes = l.isEmpty ? [n] : l; if nodes.count > 1 { several(); return }
    let frame = ["FRAME", "SYMBOL"].contains(n.p.type ?? ""), m = n.p.stack ?? 0
    if n.insideInstance || n.p.type == "INSTANCE" || m > 3 || m == 3 && (n.gridColumns.isEmpty || n.gridRows.isEmpty) { if m > 0 { rest = (n.insideInstance || n.p.type == "INSTANCE") && e.engine?.scene.canSpace(n) == true ? spacing() : reading() } }
    else if frame, !n.isGroup { lead = [flowRow(m)]; rest = m == 0 ? [] : m == 3 ? gridRows() : rows() }
  }
  /// The most layers that share a panel.
  static let most = 200
  /// Whether these can share one: frames and components, and copies whose gaps and padding can change.
  static func shares(_ l: [Node]) -> Bool { l.count > 1 && l.count <= most && l.allSatisfy { ["FRAME", "SYMBOL", "INSTANCE"].contains($0.p.type ?? "") && !$0.isGroup } }
  /// For several layers: what they have in common to set. Frames with and without auto layout only share the choice of a flow, and copies have no such choice.
  private func several() {
    let ways = Set(nodes.map { $0.p.stack ?? 0 }); guard ways.allSatisfy({ $0 <= 3 }) else { return }
    if nodes.contains(where: { $0.insideInstance || $0.p.type == "INSTANCE" }) { if nodes.count <= 40, let g = editor.engine, g.sync({ nodes.allSatisfy(g.scene.canSpace) }) { rest = spacing() }; return }
    lead = [flowRow(ways.count == 1 ? ways.first : nil)]; let grids = nodes.filter(\.isGrid)
    if ways.contains(0) || grids.contains(where: { $0.gridColumns.isEmpty || $0.gridRows.isEmpty }) { return }
    rest = grids.count == nodes.count ? gridRows() : grids.isEmpty ? rows() : pads() }
  /// What all of them have, or nil when they differ.
  func shared<T: Equatable>(_ f: (Node) -> T) -> T? { let v = f(node); return nodes.dropFirst().allSatisfy { f($0) == v } ? v : nil }
  /// Freeform, down, across or a grid, and whether layers go onto new lines. nil where frames differ.
  private func flowRow(_ m: Int?) -> NSView {
    let way = Segmented([.init(icon: "tern.flow.free", help: "Freeform"), .init(icon: "tern.flow.down", help: "Vertical"), .init(icon: "tern.flow.right", help: "Horizontal"), .init(icon: "square.grid.2x2", help: "Grid")], index: m.map { [0, 2, 1, 3][$0] }, help: "Flow"), wrap = shared { $0.p.flow?.wrap == true && !$0.isGrid } == true
    way.pick = { [weak self] i in guard let self else { return }; let to = [0, 2, 1, 3][i]
      if m == 0 || m == nil { let all = targets; editor.act { g in (try g.scene.recorded { for n in all where n.p.stack ?? 0 != to {
        if to > 0, n.p.stack ?? 0 == 0 { _ = try g.scene.autoLayout([n]) }; if n.p.stack ?? 0 != to { _ = try g.scene.change([(n, [.flow(to == 3 ? .grid : .direction(to))])]) } } }, nil) } }
      else if to == 3 { set(.grid) } else if to == 0 { set(.direction(0)) } else { set(.direction(to)) } }
    let line = Button("", icon: "arrow.turn.down.left", .ghost, help: "Wrap") { [weak self] in self?.set(.wrap(!wrap)) }; line.chosen = wrap     // "Wrap is available for horizontal and vertical auto-layout flows" (31289464393751)
    return Captioned("Flow", row: Group.row(way, nodes.allSatisfy { $0.p.stack == 1 || $0.p.stack == 2 } ? line : nil)) }
  /// The layers a change goes to.
  private var targets: [Node] { nodes.count > 1 ? nodes : editor.multi.mates(node) }
  func set(_ c: FlowChange...) { set(each: { _ in c }) }
  /// Each layer its own change, in one step.
  func set(each f: (Node) -> [FlowChange]) {
    let l = targets.map { n in (n, f(n).map { Edit.flow($0) }) }.filter { !$0.1.isEmpty }; guard !l.isEmpty else { return }
    editor.act { g in (try g.scene.change(l), nil) } }
  func num(_ v: CGFloat) -> String { Field.text(Double(v)) }

  /// Only the values, for layers that can't be changed.
  private func reading() -> [NSView] {
    let p = node.pads; return [ValueRow("Flow", ["", "Horizontal", "Vertical", "Grid"][min(node.p.stack ?? 0, 3)]), ValueRow("Gap", node.spreads ? "Auto" : num(node.p.gap ?? 0))] + (p.contains { $0 != 0 } ? [ValueRow("Padding", p.map(num).joined(separator: ", "))] : []) }

  /// What a copy may have differently: the gap, the padding and where its layers sit.
  private func spacing() -> [NSView] {
    let pad = pad(), gap = gapField(), top = Group.pair(pad, gap); top.alignment = .top; pad.heightAnchor.constraint(equalToConstant: UI.height * 2 + 8).isActive = true
    return [ValueRow("Flow", shared { ($0.p.stack == 1 ? "Horizontal" : "Vertical") + ($0.p.flow?.wrap == true ? ", wrapped" : "") } ?? "Mixed"), Captioned("Alignment", "Gap", row: top)] + pads() }
  /// Where the layers sit, in screen directions whichever way they run. Each frame takes a place its own way round.
  private func pad() -> AlignPad {
    /// 0 start, 1 middle, 2 end across (0) and down (1). Along a frame that spreads its layers out there is no such place.
    func at(_ n: Node, _ d: Int) -> Int? { if (d == 0) == (n.p.stack == 1) { return n.spreads && nodes.count > 1 ? nil : min(n.p.flow?.alignMain ?? 0, 2) }; let side = n.p.flow?.alignCross ?? 0; return side < 3 ? side : nil }
    let lane = shared(\.p.stack).flatMap { $0 }, even = shared(\.spreads), x = shared { at($0, 0) }.flatMap { $0 }, y = shared { at($0, 1) }.flatMap { $0 }, all = nodes.allSatisfy { $0.p.stack == 1 }, letters = shared { $0.p.flow?.alignCross == 3 } == true
    let one = shared { "\($0.spreads ? $0.p.stack ?? 0 : 0) \(at($0, 0) ?? 3) \(at($0, 1) ?? 3)" } != nil, pad = AlignPad(lane: lane ?? 1, spread: even == true && lane != nil, x: x, y: y, mixed: !one)
    pad.pick = { [weak self] x, y in self?.set(each: { n in let across = n.p.stack == 1, main = n.spreads ? nil : across ? x : y, cross = across ? y : x; return main == nil && cross == nil ? [] : [.align(main: main, cross: cross)] }) }
    pad.flip = { [weak self] in self?.set(.between(even != true)) }; if all { pad.letters = { [weak self] in self?.set(.align(main: nil, cross: letters ? 0 : 3)) } }; return pad }

  /// A number of all the layers. Where they differ it says "Mixed", and a sum such as +10 goes for each of them.
  func number(_ icon: String, _ help: String, low: Double = 0, _ codes: [Int] = [], of get: @escaping (Node) -> CGFloat, _ change: @escaping (CGFloat) -> FlowChange) -> Field {
    let f = Field(icon: icon, range: low...100_000, help: help); f.codes = codes; if let v = shared({ num(get($0)) }) { f.value = v } else { f.isMixed = true }; tell(f) { [weak self] in self.flatMap { s in s.shared { s.num(get($0)) } } }
    f.commit = { [weak self] in if let v = Double($0) { self?.set(change(CGFloat(v))) } }; f.scrubbed = { [weak self] in self?.set(change(CGFloat($0))) }
    f.each = { [weak self] g in self?.set(each: { [change(Self.fit(g(Double(get($0))), low))] }) }; return f }
  /// What the fields say while a gap or a padding is dragged on the canvas.
  private var told: [(field: Field, says: () -> String?)] = []
  func tell(_ f: Field, _ says: (() -> String?)?) { told.removeAll { $0.field === f }; if let says { told.append((f, says)) } }
  func follow() { for (f, says) in told { if let v = says() { if f.isMixed || f.value != v { f.isMixed = false; f.value = v } } else if !f.isMixed { f.value = ""; f.isMixed = true } } }
  static func fit(_ v: Double, _ low: Double = 0) -> CGFloat { CGFloat(min(max(v, low), 100_000)) }
  private func rows() -> [NSView] {
    let wrap = nodes.allSatisfy { $0.p.flow?.wrap == true }
    let pad = pad()
    let column = NSStackView(views: [gapField()] + (wrap ? [gapField(side: true)] : [])); column.orientation = .vertical; column.spacing = 8; column.alignment = .leading
    for v in column.arrangedSubviews { v.widthAnchor.constraint(equalTo: column.widthAnchor).isActive = true }
    let top = Group.pair(pad, column); top.alignment = .top; pad.heightAnchor.constraint(equalToConstant: UI.height * 2 + 8).isActive = true; let row = Group.row(top, extras()); row.alignment = .top
    return [Captioned("Alignment", "Gap", row: row)] + pads()
  }
}

extension Editor {
  func apply(flow n: Node, _ c: [FlowChange]) { act { g in (try g.scene.change(multi.mates(n).map { ($0, c.map { .flow($0) }) }), nil) } }
  /// Gives the selected frame auto layout, or puts the selected layers in a new frame that has it.
  @objc func autoLayout() {
    actHomes { [self] g in guard !picked.isEmpty else { throw Refusal("Select a frame, or the layers to put in one") }; let was = picked; return try numbered("Frame", { try g.scene.autoLayout(was, room: CGFloat(Prefs.step)) }) } }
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
  func aim(_ p: CGPoint, _ moving: [Node], by d: CGPoint, free: Bool, keep: Bool, any: Bool, copy: Bool) -> Drop? {
    guard let g = canvas.engine, let page = canvas.page else { return nil }; if vettedCopies != copy { vettedCopies = copy; vetted = [:] }
    return g.sync { g.scene.destination(p, moving, in: page, free: free, keep: keep, any: any, copy: copy) { k in
      if let v = self.vetted[ObjectIdentifier(k)] { return v }; let v = g.scene.welcomes(moving, in: k, copy: copy); self.vetted[ObjectIdentifier(k)] = v; return v } }.map { Drop(into: $0.into, at: $0.at, by: d, line: $0.line, free: $0.free) } }
}
