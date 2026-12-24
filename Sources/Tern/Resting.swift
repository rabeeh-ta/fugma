import AppKit
import FigCodec

/// When a page has been left alone for a while, memory that can be filled again quickly goes back to the Mac. See `Folding`.
final class Resting {
  static let after = 8.0, squares = 60
  private unowned let browser: Browser; private var last = Date(), waiting = false, turn = 0, done = false
  init(_ b: Browser) { browser = b
    listening = NotificationCenter.default.addObserver(forName: NSOutlineView.itemDidExpandNotification, object: b.editor.layers, queue: .main) { [weak self] n in if let k = n.userInfo?["NSObject"] as? Node { self?.opened(k) } } }
  private var editor: Editor { browser.editor }

  /// The view or the design has just changed.
  func moved() { last = Date(); turn += 1; done = false; guard !waiting else { return }; waiting = true; look(Self.after) }
  private func look(_ s: Double) { DispatchQueue.main.asyncAfter(deadline: .now() + s) { [weak self] in guard let self else { return }
    let left = Self.after - Date().timeIntervalSince(self.last); if left > 0.05 { self.look(left) } else if !self.free { self.look(Self.after) } else { self.waiting = false; self.rest() } } }
  /// Nothing is being done that may know layers inside a copy.
  private var free: Bool { let e = editor; return e.complete && e.canvas.idle && !e.modes.working && !e.linker.on && !e.handover.inspecting && e.texting == nil && e.points == nil && e.found == nil && e.trial == nil && e.trials.isEmpty && Popup.current == nil && Comparison.current == nil && browser.player == nil && NSEvent.pressedMouseButtons == 0 }
  /// Layers whose rows were opened in the list. It may still know the rows below them after they are closed.
  private var opened: [Node] = [], page: ObjectIdentifier?, listening: NSObjectProtocol?
  /// The Mac is short of memory: at once, and less stays.
  func short() { if free { done = false; rest(squares: 0, room: 4_000) } }
  private func rest(squares: Int = Resting.squares, room: Int = Folding.near) {
    guard !done, let g = editor.engine, let p = editor.canvas.page else { return }; done = true; let e = editor, c = e.canvas, l = e.layers; c.ease(leaving: squares)
    let rows = (0..<l.numberOfRows).compactMap { l.item(atRow: $0) as? Node }
    fold(g, p, c.visiblePage, room: room, whole: e.picked + opened.filter { var k = $0; while let q = k.parent { k = q }; return k === p } + rows.filter { l.isItemExpanded($0) && $0.p.type == "INSTANCE" }, keep: rows + c.names.layers + (c.hovered.map { [$0] } ?? [])) }
  /// The list has opened a row.
  func opened(_ n: Node) { let now = editor.canvas.page.map(ObjectIdentifier.init); if now != page { page = now; opened = [] }; if !opened.contains(where: { $0 === n }) { opened.append(n) } }
  /// A design in another tab that can't be put to sleep, because it has steps to undo or isn't saved.
  func away(_ s: Session) { guard let g = s.engine, let p = s.page, s.complete, !s.reading, s.exporting == 0 else { return }
    fold(g, p, nil, going: { [weak self, weak s] in s != nil && self?.browser.session !== s }, whole: s.selected, keep: []); g.run(urgent: false, keep: true) { g.painter.ease() } }

  private func fold(_ g: Engine, _ p: Node, _ v: CGRect?, room: Int = Folding.near, going: (() -> Bool)? = nil, whole: [Node], keep: [Node]) {
    let f = g.sync { Folding(g.scene, g.painter, p, view: v, room: room, whole: whole, keep: keep) }, now = turn, same = going ?? { [weak self] in self?.turn == now }
    // A few thousandths of a second at a time. Whatever the person does next ends it.
    func on() { guard same() else { return }; if g.sync({ f.step(until: Date().addingTimeInterval(0.004)) }) { DispatchQueue.main.asyncAfter(deadline: .now() + 0.008) { on() } }
      else { DispatchQueue.global(qos: .utility).asyncAfter(deadline: .now() + 0.5) { malloc_zone_pressure_relief(nil, 0) } } }
    on() }
}
