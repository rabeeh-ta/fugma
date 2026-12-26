import AppKit
import FigCodec

/// An interaction that was clicked. Copies share the ids of their component, so the layer always belongs to it.
struct LinkPick: Equatable { weak var node: Node?; let id: Data
  static func == (a: LinkPick, b: LinkPick) -> Bool { a.id == b.id && a.node === b.node && a.node != nil } }

/// Several interactions at once: which ones are chosen, how they change together, and their list in the panel.
/// https://help.figma.com/hc/en-us/articles/360040315773
extension LinkMode {
  static let windowKey = "link picks"

  // MARK: Choosing
  /// The layers they start from, each once.
  func nodes(_ l: [LinkPick]) -> [Node] { var seen = Set<ObjectIdentifier>(); return l.compactMap(\.node).filter { seen.insert(ObjectIdentifier($0)).inserted } }
  func isPicked(_ n: Node, _ id: Data) -> Bool { picks.contains { $0.id == id && $0.node === n } }
  func choose(_ n: Node, _ id: Data) { choose([LinkPick(node: n, id: id)]) }
  /// Their layers are selected with them. The window with their settings opens as soon as the panel shows them.
  func choose(_ l: [LinkPick], open: Bool = true) {
    picks = l; let e = editor, to = nodes(l); if open, !l.isEmpty { e.wantsAside = Self.windowKey }
    if to.count != e.picked.count || !to.allSatisfy({ n in e.picked.contains { $0 === n } }) { e.canvas.select(to); if to.count == 1 { e.reveal(to[0]) } }
    e.fill(e.canvas.selected); arrows.place() }
  /// Takes one more, or lets go of it.
  func toggle(_ p: LinkPick) { choose(picks.contains(p) ? picks.filter { $0 != p } : picks + [p]) }
  /// They stay chosen while the same layers are selected.
  func follow(_ l: [Node]) { if signed != nil, l.count != 1 || l[0].index != signed { signed = nil }; guard !picks.isEmpty else { return }; let mine = nodes(picks); if mine.count != l.count || !mine.allSatisfy({ n in l.contains { $0 === n } }) { picks = [] } }
  /// A press on the canvas beside every connection means layers again.
  func letGo() { if signed != nil { signed = nil; arrows.place() }; guard !picks.isEmpty else { return }; picks = []; arrows.place(); refill() }

  // MARK: Changing
  /// Runs a change of one link, or a new one, as one undo step and shows it at once.
  func change(_ n: Node, _ id: Data?, _ c: LinkChange) { change([LinkSeat(n, id)]) { _, _ in [c] } }
  func change(_ l: [LinkPick], _ c: @escaping (Node, LinkItem?) throws -> [LinkChange]) { change(l.compactMap { p in p.node.map { LinkSeat($0, p.id) } }, c) }
  func change(_ l: [LinkSeat], _ c: @escaping (Node, LinkItem?) throws -> [LinkChange]) { change(on: l.map(\.node), new: l.contains { $0.id == nil }) { try $0.changeLinks(l, c) } }
  /// `new`: what comes out of it is chosen, and with `open` its settings are shown.
  func change(on l: [Node], new: Bool, open: Bool = true, _ f: @escaping (Scene) throws -> Scene.LinksChanged) {
    let had = picks; var got: Scene.LinksChanged?, seen = Set<ObjectIdentifier>(); let nodes = l.filter { seen.insert(ObjectIdentifier($0)).inserted }
    editor.act { g in let r = try f(g.scene); got = r; return (r.step, new ? nodes : nil) }
    guard let r = got else { arrows.place(); refill(); return }
    if !new { picks = had } else if on { picks = zip(r.nodes, r.ids).compactMap { n, i in i.map { LinkPick(node: n, id: $0) } }; if open, !picks.isEmpty { editor.wantsAside = Self.windowKey } }
    again(nodes); editor.fill(editor.canvas.selected); stayed(r.refused, new) }
  /// Says that some of several stayed as they were, and why.
  private func stayed(_ l: [Refusal], _ new: Bool) { guard let r = l.first else { return }; editor.say(Refusal((new ? "\(l.count == 1 ? "1 interaction wasn’t" : "\(l.count) interactions weren’t") added: " : "\(l.count == 1 ? "1 interaction" : "\(l.count) interactions") stayed: ") + r.message.prefix(1).lowercased() + r.message.dropFirst())) }
  /// The delete key, while links are what was clicked last.
  func removeChosen() -> Bool { if on, let s = signed, editor.browser.player == nil { remove(overlay: s); return true }; guard on, !picks.isEmpty, editor.browser.player == nil else { return false }; let l = picks; change(l) { _, _ in [.remove] }; return true }

  /// How a new action moves: like the last one of its kind.
  func styled(_ kind: Link.Kind, _ to: Int) -> Link.Action {
    var a = Link.Action(kind: kind, target: to)
    switch kind { case .state: a.move = "SMART_ANIMATE"; a.time = 0.3; a.bezier = Pace.curves["OUT_CUBIC"]!; if PlayMotion.smart.contains(last.move) { a.time = last.time; a.curve = last.curve; a.bezier = last.bezier }
    case .scroll: a.move = lastScroll.move; a.time = lastScroll.time; a.curve = lastScroll.curve; a.bezier = lastScroll.bezier
    default: a.move = last.move; if case .over = kind, PlayMotion.smart.contains(a.move) { a.move = "DISSOLVE" }; a.time = last.time; a.curve = last.curve; a.bezier = last.bezier }
    return a }
  func remember(_ a: Link.Action) { switch a.kind { case .scroll: lastScroll = a; case .go, .over, .swap, .state: if a.move != "SCROLL_ANIMATE" { last = a }; default: break } }

  // MARK: Dragging
  /// New links from layers to where a drag ended. Each leads to what is there for its own layer.
  func connect(_ l: [Node], to p: CGPoint) {
    let to = l.map { aim($0, p).map { styled($0.1, $0.0.index) } }; guard to.contains(where: { $0 != nil }) else { return }; let by = Dictionary(zip(l.map(ObjectIdentifier.init), to), uniquingKeysWith: { a, _ in a })
    add(l) { by[ObjectIdentifier($0)] ?? nil }; LinkArrows.tap() }
  /// `nil` for a layer that can't have it.
  private func add(_ l: [Node], _ a: @escaping (Node) -> Link.Action?) {
    guard let g = editor.engine else { return }
    change(l.map { LinkSeat($0, nil) }) { n, _ in guard let a = a(n) else { throw Refusal("There is nothing here it can lead to") }; let e = g.scene.freeTrigger(n); return [.add(a)] + (e == .click ? [] : [.when(e, wait: 0, keys: [])]) } }
  /// The end of a connection, and the layer it leads to now.
  struct End { let node: Node, id: Data, to: Int }
  /// What goes along when an arrow is dragged: that one, and the others that are chosen with it.
  func ends(_ a: LinkArrows.Arrow) -> [End] {
    guard let t = a.goal else { return [] }; let first = End(node: a.node, id: a.id, to: t); guard isPicked(a.node, a.id) else { return [first] }; guard let g = editor.engine else { return [] }
    return [first] + g.sync { picks.compactMap { p in guard let n = p.node, !(n === a.node && p.id == a.id), let i = g.scene.linkItems(n).first(where: { $0.id == p.id }), let t = i.goals.first?.target else { return nil }; return End(node: n, id: p.id, to: t) } } }
  /// Nothing of the page is at this place.
  func isEmpty(_ p: CGPoint) -> Bool { frame(at: p) == nil && !(editor.canvas.page?.ready ?? []).contains { $0.p.visible != false && $0.pageFrame.contains(p) } }
  /// A drag of connections ended: on a frame they lead there now, on empty canvas they are gone, and anywhere else they stay.
  func redirect(_ l: [End], to p: CGPoint) {
    let picks = l.map { LinkPick(node: $0.node, id: $0.id) }, was = Dictionary(l.map { (Data("\(ObjectIdentifier($0.node))".utf8) + $0.id, $0.to) }, uniquingKeysWith: { a, _ in a }); func key(_ n: Node, _ i: LinkItem) -> Data { Data("\(ObjectIdentifier(n))".utf8) + i.id }
    if isEmpty(p) {
      change(picks) { n, i in guard let i, let t = was[key(n, i)] else { return [] }; let k = i.steps(to: t); return k.count == i.steps.count ? [.remove] : k.reversed().map { .removeStep($0) } }; LinkArrows.tap(); return }
    let to = l.map { e in aim(e.node, p).map { ($0.0.index, $0.1, self.styled($0.1, $0.0.index)) } }; guard to.contains(where: { $0 != nil }) else { arrows.place(); return }
    let by = Dictionary(zip(l.map { ObjectIdentifier($0.node) }, to), uniquingKeysWith: { a, _ in a })
    change(picks) { n, i in
      guard let i, let t = was[key(n, i)] else { return [] }; guard let (new, kind, fresh) = by[ObjectIdentifier(n)] ?? nil else { throw Refusal("There is nothing here it can lead to") }
      return i.steps(to: t).compactMap { k in guard case .does(var a) = i.steps[k] else { return nil }
        // Every setting stays, unless it has to do something else now.
        switch (a.kind, kind) { case (.go, .go), (.over, .go), (.swap, .go), (.state, .state), (.scroll, .scroll): a.target = new; default: a = fresh }; return .step(k, a) } }; LinkArrows.tap() }

  // MARK: The list in the panel
  /// An interaction as the panel lists it. With several layers selected, the same one of each of them is one entry.
  struct Bunch { var members: [LinkPick]; let node: Node, item: LinkItem }
  private func bunches(_ l: [Node], _ g: Engine) -> [Bunch] {
    var out: [Bunch] = [], at: [String: Int] = [:]; let memory = Scene.LinkMemory()
    for n in l.prefix(500) { for i in g.scene.linkItems(n, memory) { let p = LinkPick(node: n, id: i.id); if l.count > 1, let k = at[i.look] { out[k].members.append(p) } else { at[i.look] = out.count; out.append(Bunch(members: [p], node: n, item: i)) } } }
    return out }
  /// False when none of the layers can have interactions of its own.
  func interactions(_ l: [Node], _ g: Engine) -> Bool {
    let (all, closed) = g.sync { (bunches(l, g), l.prefix(500).map { g.scene.closed($0, text: false) }) }, open = closed.contains { $0 == nil }
    // What is gone isn't chosen any more, such as after undo.
    picks.removeAll { p in !all.contains { $0.members.contains(p) } }
    let plus = Button("", icon: "plus", .ghost, help: "Add interaction") { [weak self] in self?.offer(l) }; plus.isEnabled = open; var from: NSView?
    // Those of the variant an instance shows are listed apart.
    let its = l.count == 1 ? g.sync { g.scene.variantItems(l[0]) } : []
    func line(_ b: Bunch) -> NSView {
      let some = l.count > 1 ? nodes(b.members).count : 1, row = LinkRow(Self.when(b.item.link), goal(b.item, g), icon: Self.icon(b.item), note: some < l.count ? "On \(some) of \(l.count) layers" : nil); guard open else { return row }; row.members = b.members
      if from == nil, b.members.contains(where: picks.contains) { from = row }
      row.run = { [weak self, weak row] in if let row { self?.press(b.members, row) } }
      return Group.row(row, Button("", icon: "minus", .ghost, help: "Remove interaction") { [weak self] in self?.change(b.members) { _, _ in [.remove] } }) }
    let shown = all.prefix(40), theirs = shown.filter { its.contains($0.item.id) }; var rows: [NSView] = shown.filter { !its.contains($0.item.id) }.map(line)
    if all.count > 40 { rows.append(words("And \(all.count - 40) more")) }; if !open, let c = closed.first ?? nil { rows.append(words(c)) }
    let more = theirs.map(line); add(Group("Interactions", rows, accessory: plus)); if !more.isEmpty { add(Group("Variant interactions", more)) }; if let from { editor.offer(window(from)) }; light(); seekAlike(); DispatchQueue.main.async { [weak self] in self?.light() }; return open }     // again once the window is open
  /// While their settings are open, the rows of everything that is chosen show it.
  func light() {
    let open = SideWindow.current?.aside.key == Self.windowKey; func look(_ v: NSView) { for k in v.subviews { if let r = k as? LinkRow { r.glows = open && r.members.contains(where: picks.contains) } else { look(k) } } }; look(editor.handover.panel) }
  /// A row of the panel opens the settings of what it stands for, or closes them.
  private func press(_ l: [LinkPick], _ row: LinkRow) {
    let open = SideWindow.current?.aside.key == Self.windowKey; if open, picks == l { SideWindow.current?.close(); return }
    picks = l; arrows.place(); let a = window(row); editor.asides[Self.windowKey] = a; if open { editor.settle() } else { SideWindow.open(a, editor) }; light() }
  /// The plus: the nearest frame, or a state of the component, or back. What they share is set in the window that opens.
  private func offer(_ l: [Node]) {
    guard let g = editor.engine else { return }; let mine = Set(l.map { top($0).index }), near = l.first.map { screens($0, g, own: mine.count > 1) } ?? [], one = near.first { !mine.contains($0) }, others = g.sync { l.map { g.scene.otherState($0) } }
    let to = Dictionary(zip(l, others).map { n, s -> (ObjectIdentifier, Link.Action) in let own = top(n).index; return (ObjectIdentifier(n), (one ?? near.first { $0 != own }).map { styled(.go, $0) } ?? s.map { styled(.state, $0) } ?? .init(kind: .back)) }, uniquingKeysWith: { a, _ in a })
    add(l) { to[ObjectIdentifier($0)] } }
}
