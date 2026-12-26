import AppKit
import FigCodec

/// Opens and closes the focus view: one design alone in the middle, with its layers and Inspect. Knows where the way back leads.
final class FocusBoard {
  /// Where it was opened: on the canvas, in the list of designs with a status, or while designing.
  enum From { case canvas, list, design }
  /// How it closes: back to where it was opened, to the list of designs, to the design on its page, or only out of the way.
  enum Leave { case back, list, page, aside }
  /// What a tab keeps of it while another one is in front.
  struct Stay { let design: Int, page: Int, from: From, back: (page: Int, origin: CGPoint, zoom: CGFloat); var tries = FocusDesign.Tries(), picked: [[Int]] = [], sight: (middle: CGPoint, zoom: CGFloat)? }
  private unowned let editor: Editor; private(set) var view: FocusView? { didSet { editor.dock.isHidden = view != nil } }; private var stay: Stay?
  init(_ e: Editor) { editor = e }

  /// Shows a design by its record. One on another page brings that page along, under the view.
  func open(_ i: Int, page: Int, from: From) {
    guard editor.ready, let g = editor.engine, editor.browser.showing == nil, editor.browser.player == nil, view?.design != i else { return }
    close(); let c = editor.canvas, s = Stay(design: i, page: page, from: from, back: (editor.pageIndex, c.origin, c.zoom)); editor.texting?.finish(); if editor.points != nil { editor.leavePoints() }; editor.endTrial(); editor.modes.closeList(); Comparison.current?.close(); if editor.extras.list != nil { editor.extras.toggleList() }; Popup.current?.close(); Tooltip.hide()
    if from == .design { editor.handover.choose(1) }; editor.readyBoard.close(); editor.browser.wide(); show(s, g)
    if page != editor.pageIndex { editor.browser.go(along: g.sync { g.scene.way(to: i) }, page: page) } else { arrive() } }
  private func show(_ s: Stay, _ g: Engine) {
    guard let root = editor.root else { return }; let v = FocusView(self, editor, s, g), c = editor.canvas; stay = s; view = v; v.translatesAutoresizingMaskIntoConstraints = false; root.addSubview(v)
    NSLayoutConstraint.activate([v.leadingAnchor.constraint(equalTo: root.leadingAnchor), v.trailingAnchor.constraint(equalTo: c.trailingAnchor), v.topAnchor.constraint(equalTo: c.topAnchor), v.bottomAnchor.constraint(equalTo: c.bottomAnchor)])
    root.layoutSubtreeIfNeeded(); v.start(); Field.returnFocus = v.canvas; editor.window.makeFirstResponder(v.canvas); editor.showStatus() }
  /// The page is there: what is picked in the view is selected for the panel too.
  private func arrive() { if let v = view, v.real([]) != nil { v.tell() } }

  /// Runs with every selection, change and page.
  func follow(_ n: Node?) {
    guard let v = view, let s = stay else { return }
    guard editor.handover.inspecting, editor.engine === v.home, editor.pageIndex == s.page else { close(); return }; if editor.window.firstResponder === editor.canvas { editor.window.makeFirstResponder(v.canvas) }; v.renew()
    // Until the page is there nothing can be selected, and this view stays.
    guard v.real([]) != nil else { return }; guard n != nil else { DispatchQueue.main.async { [weak self, weak v] in if let v, self?.view === v, self?.editor.canvas.selected == nil { v.pick([]) } }; return }
    let l = editor.picked.map(v.way(of:)); if l.contains(where: { $0 == nil }) { close(); return }; v.follow(l.compactMap { $0 }) }

  func close(_ how: Leave = .aside) {
    guard let v = view, let s = stay else { return }; view = nil; stay = nil; Popup.current?.close(); Tooltip.hide(); let r = editor.window.firstResponder as? NSView, had = r?.isDescendant(of: v) == true || (r as? NSTextView)?.isFieldEditor == true && ((r as? NSTextView)?.delegate as? NSView)?.isDescendant(of: v) == true
    let box = v.look?.box, tried = !v.tries.isEmpty; v.stop(); v.removeFromSuperview(); Field.returnFocus = editor.canvas; if had { editor.window.makeFirstResponder(editor.canvas) }; editor.showStatus()
    // Inspect says what the design is, no longer what was tried.
    if tried, editor.engine === v.home { _ = editor.handover.fill(editor.canvas.selected) }
    guard editor.engine === v.home, how != .aside else { if editor.engine === v.home { editor.reveal(editor.canvas.selected) }; return }
    if how == .page { if let f = v.real([])?.pageFrame ?? box { editor.canvas.fit(f) }; editor.reveal(editor.canvas.selected); return }
    // Another page was only brought along for this design.
    if s.back.page != editor.pageIndex { editor.pages.index = s.back.page; editor.changePage(s.back.page, LastView(page: s.back.page, x: s.back.origin.x, y: s.back.origin.y, zoom: s.back.zoom)) }
    if s.from == .list || how == .list { editor.readyBoard.open() } else { editor.reveal(editor.canvas.selected); if s.from == .design { editor.handover.choose(0) } } }

  // MARK: Tabs
  /// Another tab comes to the front. What was tried and where it was looked at stays with this one.
  func leave() -> Stay? { guard let v = view, var s = stay else { return nil }; s.tries = v.tries; s.picked = v.picked; s.sight = v.sight; view = nil; stay = nil; v.stop(); v.removeFromSuperview(); Field.returnFocus = editor.canvas; return s }
  /// The tab is in front again. A page that has to be read first is waited for.
  func back(_ s: Session) {
    guard let f = s.focus, view == nil else { return }; guard editor.handover.inspecting else { s.focus = nil; return }; guard let g = editor.engine, editor.canvas.page != nil, editor.pageIndex == f.page else { return }; s.focus = nil; show(f, g); arrive() }

  // MARK: What may be written
  /// Whether a menu item is off while the view is open.
  func bars(_ i: NSMenuItem) -> Bool { view != nil ? i.action.map { Editor.making.contains(NSStringFromSelector($0)) } == true : editor.handover.inspecting && Editor.changes(i) }
  /// Everything that would change the design is refused in Dev Mode, and so while the view is open. What developers write about it, and how it is exported, goes through `writes`.
  var refuses: Bool { (view != nil || editor.handover.inspecting) && !writing }
  private(set) var writing = false
  func writes(_ f: () -> Void) { let was = writing; writing = true; f(); writing = was }

  // MARK: For the panel
  /// The layers as they are with what is tried, and where to read them. The same ones when nothing is.
  func tried(_ l: [Node], _ g: Engine) -> (Engine, [Node]) { view?.tried(l) ?? (g, l) }
}

extension Editor {
  /// The canvas that is looked at.
  var front: Canvas { focusBoard.view?.canvas ?? canvas }
  /// Shows a design with a status alone. `n` is on the open page, or one of the list.
  func showFocus(_ n: Node) {
    let l = readyBoard.view == nil ? nil : readyBoard.list.first { $0.index == n.index }; focusBoard.open(n.index, page: l?.page ?? pageIndex, from: l != nil ? .list : handover.inspecting ? .canvas : .design) }
  /// What a right click in the focus view offers: everything that only reads.
  func readingMenu(_ n: Node) -> NSMenu {
    let m = menu(n); func sift(_ m: NSMenu) { for i in m.items { if let s = i.submenu { sift(s); if s.items.isEmpty { m.removeItem(i) } } else if !i.isSeparatorItem, i.action.map(Self.reading.contains) != true { m.removeItem(i) } }
      for (k, i) in m.items.enumerated().reversed() where i.isSeparatorItem && (k == 0 || k == m.items.count - 1 || m.items[k - 1].isSeparatorItem) { m.removeItem(i) } }
    sift(m); m.addItem(.separator()); let i = m.addItem(withTitle: "Inspect on page", action: #selector(inspectOnPage), keyEquivalent: ""); i.target = self; return m }
  @objc func inspectOnPage() { focusBoard.close(.page) }
  /// What makes or changes layers and isn't in the list of what needs a selection.
  static let making: Set<String> = ["paste:", "pasteHere", "pasteLook", "selectAll:", "flip", "autoLayout", "flipAcross", "flipDown", "wrapInSection", "fitFrames", "renamePicked", "resetSlot", "deleteContents", "linkBox", "placeImages",
    "combineUnion", "combineSubtract", "combineIntersect", "combineExclude", "flattenShapes", "outlineBorders", "useAsMask", "editPicked", "simplifyVector", "offsetVector", "splitVector", "stretchBrush", "scatterBrush", "repeatAround", "applyRepeats", "repeatAcross", "repeatDown",
    "suggestLayout", "newLayoutPicked", "newLayoutPage", "checkDesigns", "newPage", "newDivider", "renameThisPage", "copyThisPage", "removeThisPage"]
  static let reading: Set<Selector> = [#selector(copyText), #selector(copy(_:)), #selector(copyPicture), #selector(copySVG), #selector(copyCSS), #selector(copyIOS), #selector(copyAndroid), #selector(copyLink), #selector(exportLayers), #selector(zoomToSelection)]
}
