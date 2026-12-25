import AppKit
import FigCodec

/// What belongs to a file itself. Two tabs of the same file share it, while each has its own page, view and selection.
final class OpenFile {
  private static var made = 0
  let id: Int
  var url: URL, engine: Engine?, undo = FileUndo(), unsaved = false, exported = false, exporting = 0, stamp: Date?
  /// Started in this app, so saving replaces the file. And the version on disk, once it is newer than the one that was opened.
  var own = false, savedAs: String?
  /// Counts the changes. A tab that was away meanwhile reads its page again.
  var turn = 0
  /// It has been in two tabs at some time.
  var twinned = false
  init(_ u: URL) { url = u; Self.made += 1; id = Self.made }
}

extension Session {
  /// Whether the file is open in another tab too.
  var isShared: Bool { Desk.sessions.contains { $0.session !== self && $0.session.file === file } }
}

/// The same file in both halves of a window: each has its own layers, and what is changed in one is read again by the other from what was written down.
/// https://help.figma.com/hc/en-us/articles/5601429983767
extension Editor {
  /// Editors that show the same file at this moment.
  var twins: [Editor] { guard let g = engine else { return [] }; return Desk.editors.filter { $0 !== self && $0.engine === g } }
  /// Changes made from now on follow the page this editor shows. Call with the document to yourself.
  func watch(_ g: Engine) {
    let c = g.scene; c.shown = canvas.page; guard c.held == nil else { return }
    func all(_ g: Engine?) -> [Editor] { Desk.editors.filter { $0.engine === g } }
    c.held = { [weak g] h in all(g).contains { e in e.layers.isItemExpanded(h) || e.picked.contains { $0.outer === h } } }
    c.near = { [weak g] in all(g).first { $0.canvas.page === g?.scene.shown }?.canvas.visiblePage.insetBy(dx: -200, dy: -200) ?? .infinite } }

  /// After any change here: the same file in another tab changes with it.
  func echo(_ s: Step) {
    guard let f = browser.session?.file, f.twinned else { return }; f.turn += 1; let l = twins; guard !l.isEmpty, let g = engine else { return }
    let mine = g.sync { () -> [Scene.Renewed] in defer { g.scene.renewed = [] }; return g.scene.renewed }; for t in l { t.follow(s, g) }
    g.sync { g.scene.renewed = mine; watch(g) } }

  private func follow(_ s: Step, _ g: Engine) {
    guard let ses = browser.session, let page = canvas.page else { return }; g.sync { watch(g) }
    let r = g.sync { g.scene.reach(s) }, all = g.scene.pages; if r.listed { listPages(ses, g) }; styleStep(s); defer { showStatus() }
    // Its page is gone: the one that took its place, as in the tab where it was deleted.
    guard let at = all.firstIndex(of: page.index) else { let i = min(pageIndex, all.count - 1), real = all.indices.filter { !PageList.isDivider(g.scene.title(all[$0])) }; open(page: real.first { $0 >= i } ?? real.last ?? i, g, nil); return }
    highlight(nil); agents.edits.forget(); if canvas.shape != nil, points == nil { canvas.shape = nil }; leaveCrop(); ses.search = nil; ses.searchAt = -1
    // Still being read: start again, now that the file says something else.
    guard complete else { load(at, LastView(page: at, x: canvas.origin.x, y: canvas.origin.y, zoom: canvas.zoom)); return }
    let paths = picked.map(\.path), was = page.p
    // Which rows are open is asked before anything changes: asking the list for its rows afterwards would make it look for layers that are gone.
    var unfolded: [(top: ObjectIdentifier, path: [Int])] = []; func gather(_ n: Node, _ top: ObjectIdentifier) { guard layers.isItemExpanded(n) else { return }; unfolded.append((top, Session.path(n))); n.ready?.forEach { gather($0, top) } }
    if found == nil { page.ready?.forEach { gather($0, ObjectIdentifier($0)) } }
    func box(_ n: Node) -> CGRect { g.painter.affected(n.extent.applying(n.p.transform ?? .identity)) }
    guard let d = try? g.sync({ () -> (gone: [Node], old: [CGRect], new: [CGRect], order: Bool) in
      let before = page.children, boxes = Dictionary(before.map { ($0.index, box($0)) }, uniquingKeysWith: { a, _ in a }); g.scene.loosenSteps(on: page); let r = try g.scene.renew(page, after: s)
      return (r.old, r.old.compactMap { boxes[$0.index] }, r.new.map(box), !before.elementsEqual(page.children, by: ===)) }) else { load(at); return }
    let more = fresher(), ground = !page.p.looksLike(was)
    if d.order || !d.gone.isEmpty {
      // Rows that were open stay open, also in layers that were read again.
      let gone = Set(d.gone.map(ObjectIdentifier.init)), open = unfolded.filter { gone.contains($0.top) }.map(\.path)
      let v = layers.enclosingScrollView?.contentView.bounds.origin; found = nil; search.value = ""; quiet = true; layers.reloadData()
      for p in open.prefix(400) { if let n = g.peek({ Session.find(p, in: page, $0) }), Session.path(n) == p { layers.expandItem(n) } }
      quiet = false; if let v, let c = layers.enclosingScrollView { c.contentView.scroll(to: v); c.reflectScrolledClipView(c.contentView) } }
    dropPoints(); let l = g.sync { paths.compactMap { p in Session.find(p, in: page).flatMap { $0.path == p ? $0 : nil } } }
    if !d.gone.isEmpty || l.count != paths.count || !more.isEmpty { canvas.select(l); if let n = canvas.selected, layers.item(atRow: layers.selectedRow) as? Node !== n { reveal(n) }; fill(canvas.selected) }
    let dirty = d.old + d.new + more; if ground || !dirty.isEmpty { canvas.invalidate(ground ? [.infinite] : dirty) }; if d.order { showCount() }; if linker.on { linker.arrows.place() }; modes.followed(s) }

  /// Whether the file is saved, and what it is called, is the same in all its tabs.
  func alike() { guard !told, engine != nil, let s = browser.session, s.file.twinned else { return }; s.file.unsaved = unsaved; s.file.exported = exported
    for t in twins { t.told = true; t.exported = exported; t.unsaved = unsaved; t.told = false; t.titled() } }
}

extension Browser {
  /// The menu of a tab: the same file once more, beside this one.
  @objc func splitTab() { let b = editor.top.browser; if let s = b.session, b.split == nil { Desk.twin(s, in: b.editor) } else { NSSound.beep() } }
}

extension Desk {
  /// Shows a file a second time, in the other half of its window, at the same place.
  static func twin(_ m: Session, in h: Editor, left: Bool = false, share: CGFloat = 0.5, used: Bool = true) {
    guard h.host == nil, h.browser.sessions.contains(where: { $0 === m }), h.browser.split(m) == nil, m.problem == nil else { return }; if h.browser.session !== m { h.browser.activate(m) }
    // It is being read: as soon as that is done.
    guard h.engine != nil, let page = h.canvas.page else { m.then = { [weak h, weak m] in if let h, let m, h.browser.session === m { twin(m, in: h, left: left, share: share, used: used) } }; return }
    h.endTrial(); let c = h.canvas, wide = c.bounds.size, t = Session(beside: m); t.pages = m.pages; t.pageIndex = h.pageIndex; t.pageMark = page.index; t.origin = c.origin; t.zoom = c.zoom; t.frameSize = c.frameSize; t.seen = true
    let l = h.layers; if h.found == nil, h.complete { t.open = (0..<l.numberOfRows).compactMap { l.item(atRow: $0) as? Node }.filter { l.isItemExpanded($0) }.map(Session.path) }; t.listTop = l.enclosingScrollView?.contentView.bounds.minY ?? 0
    seat(t, beside: m, in: h, left: left, share: share, was: wide); if !used { h.browser.face(m) } }
}
