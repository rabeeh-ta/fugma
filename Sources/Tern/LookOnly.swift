import AppKit
import FigCodec

/// Dev Mode is for looking at a design: nothing a person presses, drags, pastes or types there changes a layer.
/// https://help.figma.com/hc/en-us/articles/15023124644247
///
/// What developers write about a design goes on: statuses, annotations, links and export settings, see `FocusBoard.writes`.
/// `act`, `turn`, `attempt` and `tryOut` ask `looksOnly` before they do anything, so what a menu or a window forgets is still refused.
extension Editor {
  /// Whether nothing may change the design now.
  var onlyLooks: Bool { focusBoard.refuses }
  /// True when nothing may change the design now. `tell` says so.
  @discardableResult func looksOnly(_ tell: Bool = true) -> Bool { guard focusBoard.refuses else { return false }; Self.refusals += 1; if tell { say(Refusal(focusBoard.why)) }; return true }

  // MARK: Going into it
  /// Before the panel changes what it is for: what is being typed, dragged or drawn is finished while it still can be.
  func putDown(for mode: Int) {
    guard ready, engine != nil else { return }
    texting?.finish(); if window.firstResponder is NSText { window.makeFirstResponder(canvas) }; nameTyping.end(); if points != nil { leavePoints() }; if cropping != nil { leaveCrop() }; endTrial(); if mode == 2, extras.tool != nil || scaler.on || canvas.shape != nil { tool(hand: canvas.hand) }; guard mode == 1 else { return }
    if multi.isOn { multi.end() }; renaming?.close(); PaintWindow.current?.close(); SideWindow.current?.close(); Dropper.current?.stop(nil); extras.view?.drop(); pages.chosen = []; canvas.ties.show([]); tool(hand: canvas.hand) }
  /// The rows, the pages and the selection lose what changes them, and get it back.
  func showLooking() {
    layers.enumerateAvailableRowViews { v, _ in if let r = v as? LayerRow { r.forced = r.forced } }; pages.showStill(); dock.looks = handover.inspecting; handover.steps.follow(); canvas.drawSelection() }
  /// Names, points, edges and menus on the canvas, once the canvas knows what to do with them.
  func wireLooking() {
    let points = canvas.onPoints, edge = canvas.onEdge, menu = canvas.menuFor, empty = canvas.emptyMenu, covered = canvas.covered, overlay = canvas.onOverlay
    canvas.covered = { [weak self] p in covered(p) || self?.handover.steps.covers(p) == true }; canvas.onOverlay = { [weak self] in overlay(); self?.handover.steps.check() }
    canvas.onPoints = { [weak self] n in self?.onlyLooks == false && points(n) }; canvas.onEdge = { [weak self] n, d, fill in if self?.onlyLooks == false { edge(n, d, fill) } }
    canvas.menuFor = { [weak self] n in let m = menu(n); return self?.handover.inspecting == true ? m.map { self!.lookMenu($0) } : m }; canvas.emptyMenu = { [weak self] in let m = empty(); return self?.handover.inspecting == true ? m.map { self!.lookMenu($0) } : m }
    pages.still = { [weak self] in self?.handover.inspecting == true }; showLooking() }

  // MARK: Keys
  /// A frame on the page itself, or in a section there: the ones the arrows go through.
  var chosenScreen: Node? { guard canvas.selection.count == 1, let n = canvas.selected, n.p.type == "FRAME", !n.isGroup, ["CANVAS", "SECTION"].contains(n.parent?.p.type ?? "") else { return nil }; return n }
  /// The keys of Dev Mode: those that go through the design and those that show something. All others do nothing, so a design isn't changed unseen.
  func lookKey(_ e: NSEvent) -> Bool {
    let f = e.modifierFlags.intersection([.command, .option, .control, .shift]), c = e.charactersIgnoringModifiers?.lowercased() ?? "", k = Int(e.keyCode), any = !canvas.selection.isEmpty
    if f.isEmpty, c == "m" { return true }; if browser.key(e) || extras.key(e) || helpers.key(e) { return true }
    // ← and → lead to the frame before and after. Without a selection the arrows move the view.
    if (123...126).contains(k) { guard any, !canvas.hand else { return false }; if f.isEmpty, k < 125, chosenScreen != nil { browser.screen(k == 124 ? 1 : -1) }; return true }
    switch (f, k) {
    case (.shift, 29), ([], 24), (.shift, 24), ([], 69), ([], 27), (.shift, 27), ([], 78), ([], 6), (.option, 37), ([.command, .shift], 0), (.command, 37), ([], 42), ([], 36): _ = hands.key(e); return true
    case (.shift, 36): if let n = canvas.selected?.parent, n.p.type != "CANVAS" { pick([n]) }; return true
    case ([], 48), (.shift, 48): if let n = canvas.selected, let s = n.parent.map({ kids($0) }), let i = s.firstIndex(where: { $0 === n }) { pick([s[(i + (f == .shift ? 1 : s.count - 1)) % s.count]]) }; return true
    case ([], 49), ([], 53), (.shift, 18), (.shift, 19): return false     // the canvas: Space, Escape, ⇧1 and ⇧2
    default: break }
    switch (f, c) {
    case (.shift, "d"): handover.toggle(); return true
    case (.shift, "e"): handover.choose(2); return true
    case ([], "i"), (.control, "c"), (.shift, "g"), (.shift, "t"): return menuKey(e)
    case ([], "v"), ([], "h"): return false
    default: return !f.contains(.command) } }

  // MARK: Undo
  /// In Dev Mode only what was written there can be taken back, never a change to the layers from before.
  func mayTakeBack(again: Bool) -> Bool {
    guard onlyLooks else { return true }; guard #available(macOS 15, *) else { return true }
    return (again ? undo.redoActionUserInfoValue(forKey: FileUndo.beside) : undo.undoActionUserInfoValue(forKey: FileUndo.beside)) as? Bool == true }
  /// Marks the step that was just put on the list. `aside`: it is about the design, not a change to it.
  func note(aside: Bool) { if #available(macOS 15, *) { undo.setActionUserInfoValue(aside, forKey: FileUndo.beside) } }

  // MARK: Menus
  /// What stays on in the menus: getting things out, selecting, looking, files and the window.
  static let looking: Set<String> = Set(["copyText", "copy:", "copyPicture", "copySVG", "copyCSS", "copyIOS", "copyAndroid", "copyLink", "exportLayers", "exportPage", "export", "zoomToSelection", "fitPage", "zoomIn", "zoomOut", "actual", "selectAll:", "none", "selectOthers", "selectMatching", "selectSame:", "chooseSame", "chooseUnder", "pickUnder:",
    "goToMain", "backToCopy", "markReady", "commandPanel", "light", "dark", "system", "flipMemory", "flipLabels", "flipIcons", "largerInterface", "smallerInterface", "usualInterface", "newDesign", "newFromSketch", "browse", "save", "saveAs", "undoEdit", "redoEdit", "foldAll", "lookForUpdates", "profileSettings", "filterLayers", "showFonts", "pickColour",
    "flipPixelLook", "pixelsOnce", "pixelsTwice", "pixelsOff", "flipPixels", "outlines", "flipWires", "flipWiresHidden", "flipWiresBoxes", "flipMaskLines", "variables", "copyLook"])
  /// Whether an item would change the design.
  static func changes(_ i: NSMenuItem) -> Bool {
    guard let a = i.action, i.target == nil || i.target is Editor || i.target is MenuDeeds || i.target is Helpers || i.target is ModeBoard else { return false }; return !looking.contains(NSStringFromSelector(a)) }
  /// A menu with only what changes nothing. A line stays between what is left of two groups.
  func lookMenu(_ m: NSMenu) -> NSMenu {
    for i in m.items { if let s = i.submenu { _ = lookMenu(s); if s.items.isEmpty { m.removeItem(i) } } else if !i.isSeparatorItem, !(i.target is Browser), i.action.map({ Self.looking.contains(NSStringFromSelector($0)) }) != true { m.removeItem(i) } }
    for (k, i) in m.items.enumerated().reversed() where i.isSeparatorItem && (k == 0 || k == m.items.count - 1 || m.items[k - 1].isSeparatorItem) { m.removeItem(i) }; return m }
  /// A list of the panels at the left with only what changes nothing.
  static func lookEntries(_ e: Editor?, _ l: [MenuEntry]) -> [MenuEntry] { e?.onlyLooks == true ? l.filter { ["Go to main component", "Show Unused Only", "Count Uses"].contains($0.title) } : l }
  /// Actions that don't come from a menu, and stay.
  private static let own: Set<String> = ["own Move Tool", "own Hand Tool", "own Annotation Tool", "own Layers Panel", "own Assets Panel", "own Styles Panel", "own Find a Layer…", "own Find a Page…", "own Duplicate file", "own Rename file"]
  func lookCommands(_ l: [Command]) -> [Command] { l.filter { c in guard case .run = c.kind, let id = c.id, id.hasPrefix("own ") else { return true }; return c.place == "Preferences" || Self.own.contains(id) } }
}

extension FileUndo { @available(macOS 15, *) static let beside = UndoManager.UserInfoKey(rawValue: "fugma.beside") }

extension FocusBoard {
  /// Why nothing changes now.
  var why: String { view != nil ? "A design can’t be changed in the focus view" : "A design can’t be changed in Dev Mode. ⇧D leaves it" }
}

extension PageList {
  /// The button for a new page is away while pages can't be changed.
  func showStill() { func find(_ v: NSView) -> Button? { (v as? Button).flatMap { $0.toolTip == "Add new page" ? $0 : nil } ?? v.subviews.lazy.compactMap(find).first }; find(self)?.isHidden = still() }
}
