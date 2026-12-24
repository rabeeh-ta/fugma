import AppKit
import FigCodec

/// Changing pages, and undo that follows a change to the page it was made on.
extension Editor {
  func wirePages() {
    pages.add = { [weak self] in self?.newPage() }; pages.rename = { [weak self] in self?.renamePage($0, $1) }
    pages.copy = { [weak self] in self?.copyPage($0) }; pages.divide = { [weak self] in self?.divide($0) }; pages.remove = { [weak self] in self?.removePage($0) }; pages.move = { [weak self] in self?.movePage($0, $1) }
  }
  private func record(_ i: Int) -> Int? { engine.flatMap { $0.scene.pages.indices.contains(i) ? $0.scene.pages[i] : nil } }
  /// One change to the pages, as one undo step.
  @discardableResult private func turn(_ name: String, _ f: (Engine) throws -> Step) -> Bool {
    endTrial(); guard let g = engine else { return false }
    do { let s = try g.sync { try f(g) }; guard !s.isEmpty else { return false }; g.sync { g.scene.loosen(s) }; remember(s, name); land(s); return true }
    catch let r as Refusal { say(r) } catch { NSAlert(error: error).ask() }
    return false
  }
  @objc func newPage() {
    guard ready, engine != nil else { return }
    if turn("Add Page", { [pageIndex] in try $0.scene.addPage("", at: pageIndex + 1).0 }) { pages.edit(pageIndex) } }
  /// A line in the list, to keep groups of pages apart.
  @objc func newDivider() { divide(pageIndex + 1) }
  func divide(_ at: Int) { guard ready, engine != nil else { return }; turn("Add Divider") { try $0.scene.addDivider(at: at) } }
  @objc func renameThisPage() { if ready, engine != nil { pages.edit(pageIndex) } }
  @objc func copyThisPage() { if ready { copyPage(pageIndex) } }
  @objc func removeThisPage() { if ready { removePage(pageIndex) } }
  func renamePage(_ i: Int, _ name: String) { guard let p = record(i) else { return }; turn("Rename Page") { try $0.scene.renamePage(p, name) } }
  func movePage(_ i: Int, _ to: Int) { guard let p = record(i) else { return }; turn("Move Page") { try $0.scene.movePage(p, to: to) } }
  /// A page can hold thousands of layers, so the copy is made aside and only put in place here.
  func copyPage(_ i: Int) {
    guard let p = record(i), let g = engine, let s = browser.session else { return }; endTrial()
    DispatchQueue.global(qos: .userInitiated).async { let r = Result { () -> PageCopy in let c = try g.sync { try PageCopy(g.scene, p) }; try c.make(); return c }
      DispatchQueue.main.async { [self] in
        guard browser.session === s, engine === g else { return }
        switch r { case .success(let c): turn("Duplicate Page") { try $0.scene.add(c).0 }
        case .failure(let e): if let r = e as? Refusal { say(r) } else { NSAlert(error: e).ask() } } } }
  }
  func removePage(_ i: Int) {
    guard let p = record(i), let g = engine, let s = browser.session else { return }; endTrial()
    guard g.scene.pages.count > 1 else { say(Refusal("A file needs at least one page")); return }
    let name = pages.items.indices.contains(i) ? pages.items[i] : ""
    // Other pages may show components that live here.
    DispatchQueue.global(qos: .userInitiated).async { let users = g.sync { PageUse(g.scene, p) }.run()
      DispatchQueue.main.async { [self] in
        guard browser.session === s, engine === g else { return }
        if let u = users.first { say(Refusal(users.count == 1 ? "“\(u)” uses components from this page, so it can't be deleted" : "\(users.count) other pages use components from this page, so it can't be deleted")); return }
        guard turn("Delete Page", { try $0.scene.deletePage(p) }), let root else { return }; let at = revision
        Toast.show("Deleted “\(name)”", .done, in: root, action: ("Undo", { [weak self] in if let self, self.revision == at { self.undoEdit() } })) } }
  }

  /// Takes a step that no longer knows the layers on screen back or forward again, then shows where it happened.
  func replay(_ s: Step) -> Step? {
    endTrial(); guard let g = engine else { return nil }
    let back = g.sync { g.scene.revert(s, g.archive) }; agents.edits.forget(); land(back); modes.followed(back); return back
  }
  /// Shows what a step did: goes to its page if that is another one, and brings the layers on screen up to date if it is this one.
  func land(_ s: Step) {
    guard let g = engine, let ses = browser.session else { return }
    let (touched, back, listed) = g.sync { g.scene.reach(s) }, all = g.scene.pages, here = canvas.page?.index
    unsaved = exported || g.scene.doc.hasChanges; window.isDocumentEdited = unsaved
    if listed { listPages(ses, g) }; showStatus()
    guard let here, let at = all.firstIndex(of: here) else { open(page: min(pageIndex, all.count - 1), g, s, nil); return }
    if let b = back.first(where: { !PageList.isDivider(g.scene.title($0)) }), let i = all.firstIndex(of: b) { if i != at { open(page: i, g, s, nil) }; return }
    if touched.contains(here) || touched.isEmpty { refresh(s, g, at, touched.isEmpty); return }
    if let t = touched.compactMap({ all.firstIndex(of: $0) }).min() { open(page: t, g, s, g.sync { g.scene.trail(s, on: all[t]) }) }
  }
  /// Brings the window up to date after pages changed without anything on screen changing.
  func pagesChanged() { guard let g = engine, let s = browser.session else { return }; unsaved = exported || g.scene.doc.hasChanges; window.isDocumentEdited = unsaved; listPages(s, g); showStatus() }
  /// The page list, the search and the library say the same as the file.
  /// Shows a design whose saved changes were just put back, on the same page if it is still there.
  func showRestored(_ s: Session, _ g: Engine) {
    let c = canvas, was = c.page?.index; listPages(s, g)
    if let i = was.flatMap(g.scene.pages.firstIndex(of:)) { load(i, LastView(page: i, x: c.origin.x, y: c.origin.y, zoom: c.zoom)) } else { load(min(pageIndex, g.scene.pages.count - 1)) } }
  private func listPages(_ s: Session, _ g: Engine) {
    let names = g.sync { g.scene.pages.map(g.scene.title) }, here = canvas.page?.index
    agents.edits.forget(); s.pages = names; pages.items = names; s.search = nil; s.searchAt = -1
    if let i = here.flatMap(g.scene.pages.firstIndex(of:)) { pageIndex = i; s.pageIndex = i; pages.index = i }
    browser.pagesChanged()
  }
  private func open(page i: Int, _ g: Engine, _ s: Step, _ path: [Int]?) {
    guard let ses = browser.session else { return }; var view: LastView?
    if let path, let first = path.first { ses.goal = path; ses.goalFits = true
      // Go straight to the place, so its layers are read first.
      if let r = try? g.sync({ try g.scene.frame(first) }), !r.isNull, r.width > 0, r.height > 0 { let c = canvas.bounds, z = min(max(min((c.width - 80) / r.width, (c.height - 80) / r.height), 0.003), 1); view = LastView(page: i, x: r.midX - c.width / 2 / z, y: r.midY - c.height / 2 / z, zoom: z) } }
    pages.index = i; changePage(i, view)
  }
  private func refresh(_ s: Step, _ g: Engine, _ at: Int, _ onlyPage: Bool) {
    guard let page = canvas.page else { return }
    if onlyPage { try? g.sync { page.p.name = g.scene.title(page.index) }; return }
    let paths = s.paths.after.isEmpty ? picked.map(\.path) : s.paths.after
    // Still being read: start again, now that the file says something else.
    guard complete else { load(at, LastView(page: at, x: canvas.origin.x, y: canvas.origin.y, zoom: canvas.zoom)); return }
    // The top layers it touched are new ones now, so no older step can speak of the layers that were there.
    let r = try? g.sync { () -> (old: [CGRect], new: [CGRect]) in g.scene.loosenSteps(); let r = try g.scene.renew(page, after: s)
      func box(_ n: Node) -> CGRect { g.painter.affected(n.extent.applying(n.p.transform ?? .identity)) }; return (r.old.map(box), r.new.map(box)) }
    guard let r else { load(at); return }
    found = nil; search.value = ""; quiet = true; layers.reloadData(); quiet = false
    let l = g.sync { paths.compactMap { p in Session.find(p, in: page).flatMap { $0.path == p ? $0 : nil } } }
    canvas.select(l); reveal(canvas.selected); fill(canvas.selected); canvas.invalidate(r.old + r.new + fresher()); showStatus(); showCount()
  }
}
extension Browser {
  /// The library groups its lists by page.
  func pagesChanged() { library.pages = session?.pages ?? []; refreshLibrary() }
}

/// Page rows: a click opens, a second one renames, and a drag moves the page.
extension PageList {
  func menu(_ e: NSEvent, _ p: Int?) {
    if let p, Self.isDivider(items[p]) { ContextMenu.show([MenuEntry("Move Up", icon: "arrow.up", enabled: p > 0) { [weak self] in self?.move(p, p - 1) }, MenuEntry("Move Down", icon: "arrow.down", enabled: p < items.count - 1) { [weak self] in self?.move(p, p + 1) }, .separator, MenuEntry("Remove Divider", icon: "trash", destructive: true) { [weak self] in self?.remove(p) }], at: e, in: self); return }
    guard let p else { ContextMenu.show([MenuEntry("New Page", icon: "plus") { [weak self] in self?.add() }], at: e, in: self); return }
    ContextMenu.show([MenuEntry("New Page", icon: "plus") { [weak self] in self?.add() }, MenuEntry("Add Divider Below", icon: "minus") { [weak self] in self?.divide(p + 1) }, .separator, MenuEntry("Rename", icon: "pencil") { [weak self] in self?.edit(p) }, MenuEntry("Duplicate", icon: "plus.square.on.square") { [weak self] in self?.copy(p) },
      MenuEntry("Move Up", icon: "arrow.up", enabled: p > 0) { [weak self] in self?.move(p, p - 1) }, MenuEntry("Move Down", icon: "arrow.down", enabled: p < items.count - 1) { [weak self] in self?.move(p, p + 1) },
      .separator, MenuEntry("Delete", icon: "trash", enabled: items.count > 1, destructive: true) { [weak self] in self?.remove(p) }], at: e, in: self)
  }
  /// Follows the pointer from a press on a row until it is let go.
  func press(_ e: NSEvent, _ row: Int, _ list: QuickList, _ shown: [Int], filtered: Bool) {
    guard let w = window else { return }; let p = shown[row], from = e.locationInWindow, mark = PageMark(); var at = from, dragging = false, to = p
    defer { NSEvent.stopPeriodicEvents(); mark.removeFromSuperview() }
    while let q = w.nextEvent(matching: [.leftMouseDragged, .leftMouseUp, .periodic, .keyDown]) {
      if q.type == .keyDown { if q.keyCode == 53, dragging { return }; continue }
      if q.type == .leftMouseDragged || q.type == .leftMouseUp { at = q.locationInWindow }
      if q.type == .leftMouseUp { if dragging { if to != p { move(p, to) } } else if e.clickCount == 2 { edit(p) } else if list.kinds[row] == .item { list.act(row) }; return }
      if !dragging { guard hypot(at.x - from.x, at.y - from.y) > 4, !filtered, shown.count > 1 else { continue }; dragging = true; list.hot = nil; Tooltip.hide(); NSEvent.startPeriodicEvents(afterDelay: 0.2, withPeriod: 0.05); list.addSubview(mark) }
      let y = list.convert(at, from: nil).y
      if q.type == .periodic { let v = list.visibleRect, d: CGFloat = y < v.minY + 16 ? -8 : y > v.maxY - 16 ? 8 : 0; if d != 0 { list.scrollToVisible(NSRect(x: 0, y: d < 0 ? v.minY + d : v.maxY + d, width: 1, height: 1)) } }
      // Rows are marked by the gap nearest to the pointer.
      let r = list.row(at: max(0, y)) ?? shown.count - 1, box = list.rect(r), gap = y > box.midY ? r + 1 : r
      to = gap > p ? gap - 1 : gap; let line = gap < shown.count ? list.rect(gap).minY : box.maxY
      mark.frame = NSRect(x: 8, y: line - 4, width: list.bounds.width - 16, height: 8)
    }
  }
}
/// Where a dragged page will land.
private final class PageMark: NSView {
  override func hitTest(_ p: NSPoint) -> NSView? { nil }
  override func draw(_ r: NSRect) {
    UI.accent.setStroke(); UI.accent.setFill(); let o = NSBezierPath(ovalIn: NSRect(x: 1, y: bounds.midY - 2.5, width: 5, height: 5)); o.lineWidth = 1.5; o.stroke()
    NSRect(x: 6.5, y: bounds.midY - 0.75, width: bounds.width - 10, height: 1.5).fill() }
}
