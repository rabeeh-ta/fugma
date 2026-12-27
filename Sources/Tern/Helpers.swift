import AppKit
import FigCodec

/// Time-savers over the selection: copying a look, selecting what is alike, colours of a selection, contrast, outlines.
/// Longer work runs beside the window, one piece at a time, and stops when it is no longer wanted.
final class Helpers: NSObject, NSMenuItemValidation {
  unowned let editor: Editor
  let queue = DispatchQueue(label: "fugma.helpers", qos: .userInitiated)
  /// The copied look. It isn't on the clipboard, so copying layers or words in between doesn't lose it.
  static var copied: LayerLook?
  private let lock = NSLock(); private var tickets: [String: Int] = [:]
  /// For the checks: how long the last piece of each kind of work took, in milliseconds.
  var times: [String: Double] = [:]
  lazy var colours = ColourList(self)
  init(_ e: Editor) { editor = e; super.init() }

  /// Starts a piece of work of one kind; an older one of that kind ends.
  func turn(_ kind: String) -> Int { lock.lock(); defer { lock.unlock() }; tickets[kind, default: 0] += 1; return tickets[kind]! }
  func isLive(_ kind: String, _ t: Int) -> Bool { lock.lock(); defer { lock.unlock() }; return tickets[kind] == t }
  /// Runs `f` with the document beside the window, then `then` on the main thread if it is still wanted and the design hasn't changed.
  func beside<T>(_ kind: String, after wait: Double = 0, _ f: @escaping (Engine, @escaping () -> Bool) -> T?, then: @escaping (T) -> Void) {
    guard let g = editor.engine, let page = editor.canvas.page else { return }; let t = turn(kind), at = editor.revision
    queue.asyncAfter(deadline: .now() + wait) { [weak self] in
      guard let self, self.isLive(kind, t) else { return }; let from = CACurrentMediaTime(); var n = 0
      guard let r = g.shared({ pause in f(g) { n += 1; return pause() && (n % 8 != 0 || self.isLive(kind, t)) } }) else { return }
      let took = (CACurrentMediaTime() - from) * 1000
      // What was read of a whole page on the way isn't kept.
      if kind != "contrast" { g.shared { _ in g.scene.trim() } }
      DispatchQueue.main.async { guard self.isLive(kind, t), self.editor.engine === g, self.editor.canvas.page === page, self.editor.revision == at else { return }; self.times[kind] = took; then(r) } }
  }
  private var open: Bool { editor.ready && editor.engine != nil && editor.browser.player == nil && editor.browser.showing == nil }
  private func tell(_ s: String, _ k: Toast.Kind = .info) { if let v = editor.root { Toast.show(s, k, in: v) } }
  /// "3 layers stayed as they were", with the first reason.
  func stayed(_ l: [Refusal]) { guard let r = l.first else { return }; tell("\(l.count.formatted()) \(l.count == 1 ? "layer" : "layers") stayed: " + r.message.prefix(1).lowercased() + r.message.dropFirst()) }

  // MARK: The look of a layer
  @objc func copyLook() {
    guard open, let g = editor.engine, let n = editor.canvas.selected else { NSSound.beep(); return }
    do { let k = try g.sync { try g.scene.look(copied: n) }; Self.copied = k; tell("Look copied", .done)
      // For another file its styles become plain values. Done now, as this file may be closed by then.
      queue.async { g.sync { try? k.pack(g.archive) } }
    } catch let r as Refusal { editor.say(r) } catch { NSSound.beep() }
  }
  @objc func pasteLook() {
    if open, let t = editor.texting, let g = editor.engine {     // onto letters
      guard let k = Self.copied else { editor.say(Refusal("Copy the look of a layer first, with ⌥⌘C")); return }; if !k.isFrom(g.scene) { queue.sync {} }; t.wear(k); return }
    guard open, let g = editor.engine, !editor.picked.isEmpty else { NSSound.beep(); return }
    guard let k = Self.copied else { editor.say(Refusal("Copy the look of a layer first, with ⌥⌘C")); return }
    var no: [Refusal] = []; let l = editor.picked; if !k.isFrom(g.scene) { queue.sync {} }     // it may just be getting ready
    editor.act { g in let r = try g.scene.wear(k, on: l, g.archive); no = r.refused; return (r.step, nil) }; stayed(no)
  }

  // MARK: Selecting what is alike
  @objc func selectSame(_ i: NSMenuItem) { if let a = Alike(rawValue: i.tag) { select(same: a) } }
  func select(same a: Alike) {
    guard open, editor.complete, !editor.picked.isEmpty, let page = editor.canvas.page else { NSSound.beep(); return }; let l = editor.picked, most = 20_000
    beside("same", { g, pause in g.scene.alike(l, a, on: page, most: most, pause) }) { [weak self] found in
      guard let self, self.editor.picked.elementsEqual(l, by: ===) else { return }; let what = a.title.lowercased()
      if found.isEmpty { self.tell(a == .component ? "Select an instance first" : a == .variant ? "Select an instance of a variant first" : a == .all ? "This layer has nothing to compare" : "This layer has no \(what)"); return }
      if found.count <= l.count { self.tell("Nothing else on this page has the same \(what)"); return }
      self.pick(found); self.tell(found.count >= most ? "The first \(most.formatted()) layers with the same \(what)" : "\(found.count.formatted()) layers with the same \(what)", .done) }
  }
  func pick(_ l: [Node]) { editor.canvas.select(l); editor.reveal(editor.canvas.selected); editor.fill(editor.canvas.selected) }
  /// The short list for a right-click.
  @objc func chooseSame() {
    guard open, let g = editor.engine, let f = editor.canvas.selectionFrame else { NSSound.beep(); return }; let c = editor.canvas, l = editor.picked
    let kinds = g.sync { g.scene.likenesses(l) }; guard !kinds.isEmpty else { tell("There is nothing to compare here"); return }
    let r = c.screen(f).intersection(c.bounds), at = r.isNull ? CGPoint(x: c.bounds.midX, y: c.bounds.midY) : CGPoint(x: r.midX, y: r.midY)
    MenuList.show([.header("Select all with the same")] + kinds.map { a in MenuEntry(a.title) { [weak self] in self?.select(same: a) } }, from: NSRect(x: at.x, y: at.y, width: 1, height: 1), in: c)
  }

  // MARK: Outlines
  func flipWires() { let c = editor.canvas; c.wires.toggle(); if c.wires { tell("Outlines only. \(Self.outlineKeys) goes back") } }
  static var outlineKeys: String { Prefs.oldOutlines ? "⇧O" : "⇧⌘O" }
  /// What outlines show besides what can be seen. Choosing one doesn't switch outlines on.
  @objc func flipWiresHidden() { Prefs.wiresHidden.toggle(); if editor.canvas.wires { editor.canvas.invalidate(.infinite) } }
  @objc func flipWiresBoxes() { Prefs.wiresBoxes.toggle(); if editor.canvas.wires { editor.canvas.invalidate(.infinite) } }
  @objc func flipMaskLines() { guard draws else { return }; Prefs.maskLines.toggle(); for e in Desk.editors { e.canvas.invalidate(.infinite) } }
  @objc func flipPixels() { guard draws else { return }; Prefs.pixelGrid.toggle(); editor.canvas.refresh() }
  /// Also while one screen is shown, or it would be stuck there.
  private var draws: Bool { editor.ready && editor.engine != nil && editor.browser.player == nil }
  @objc func outlines() { if draws { flipWires() } }
  /// Pixel preview at 1x or 2x, or 0 for off.
  func pixels(_ n: Int) { guard draws else { return }; if n > 0 { Prefs.pixelLook = n }; guard editor.canvas.dots != n else { return }; editor.canvas.dots = n; tell(n == 0 ? "Pixel preview is off" : "Pixel preview is on at \(n)x") }
  @objc func flipPixelLook() { pixels(editor.canvas.dots == 0 ? Prefs.pixelLook : 0) }
  @objc func pixelsOnce() { pixels(1) }
  @objc func pixelsTwice() { pixels(2) }
  @objc func pixelsOff() { pixels(0) }

  // MARK: Renaming
  @objc func renamePicked() {
    if editor.looksOnly() { return }
    if editor.picked.isEmpty, !editor.pages.chosen.isEmpty { editor.renamePages(editor.pages.chosen.sorted()); return }
    guard open, let g = editor.engine, !editor.picked.isEmpty else { NSSound.beep(); return }; Popup.current?.close(); editor.endTrial()
    let l = g.sync { g.scene.listed(editor.picked.filter(g.scene.canRename)) }; guard !l.isEmpty else { editor.say(Refusal("These layers can't have other names")); return }
    if editor.picked.count == 1, (editor.browser.mode.index ?? 0) != 0 { editor.browser.look(0); editor.root?.layoutSubtreeIfNeeded() }     // the name is typed in the list of layers
    if editor.picked.count == 1, let n = editor.picked.first, editor.layers.drags?.rename(n) == true { return }
    show(RenamePanel(editor, l)) }
  /// Puts the window for new names in the middle of the canvas.
  func show(_ v: RenamePanel) {
    editor.renaming?.close(); guard let root = editor.root else { return }
    let c = editor.canvas.convert(editor.canvas.bounds, to: root), z = RenamePanel.size; editor.renaming = v
    v.frame.origin = NSPoint(x: max((c.midX - z.width / 2).rounded(), 0), y: (c.midY - z.height / 2).rounded()); v.autoresizingMask = [.minXMargin, .maxXMargin, .minYMargin, .maxYMargin]
    root.addSubview(v); v.begin()
  }

  // MARK: Exporting everything that is set up
  @objc func exportPage() { guard open else { NSSound.beep(); return }; editor.showExports() }

  // MARK: The right panel
  /// Called when the rest of the panel is there. What takes longer comes a moment later.
  func panel(_ l: [Node]) { colours.fill(l) }

  // MARK: Menu and keys
  func menus(_ bar: NSMenu) {
    func item(_ t: String, _ a: Selector, _ k: String = "", _ f: NSEvent.ModifierFlags = .command) -> NSMenuItem { let i = NSMenuItem(title: t, action: a, keyEquivalent: k); i.keyEquivalentModifierMask = f; i.target = self; return i }
    func menu(_ t: String) -> NSMenu? { bar.items.first { $0.submenu?.title == t }?.submenu }
    if let m = menu("Edit") {
      let at = m.items.firstIndex { $0.action == #selector(Editor.copyPicture) }.map { $0 + 1 } ?? m.items.count
      let same = NSMenu(title: "Select all with"), h = NSMenuItem(title: "Select all with", action: nil, keyEquivalent: ""); h.submenu = same
      for a in Alike.allCases { let i = item("Select all with same " + a.title.lowercased(), #selector(selectSame(_:))); i.tag = a.rawValue; same.addItem(i) }
      for (k, i) in [item("Copy properties", #selector(copyLook), "c", [.command, .option]), item("Paste properties", #selector(pasteLook), "v", [.command, .option]), item("Rename…", #selector(renamePicked), "r"), h].enumerated() { m.insertItem(i, at: at + k) } }
    if let m = menu("File") { m.insertItem(item("Export…", #selector(exportPage), "e", [.command, .shift]), at: m.items.firstIndex { $0.action == #selector(Editor.exportLayers) }.map { $0 + 1 } ?? m.items.count) }
    if let m = menu("View") { for i in [item("Show pixel preview", #selector(flipPixelLook)), item("Pixel preview at 1x", #selector(pixelsOnce)), item("Pixel preview at 2x", #selector(pixelsTwice)), item("Pixel grid", #selector(flipPixels)), item("Show outlines", #selector(outlines)), item("Include hidden layers", #selector(flipWiresHidden)), item("Include object bounds", #selector(flipWiresBoxes)), item("Mask outlines", #selector(flipMaskLines))] { m.addItem(i) } }
  }
  func validateMenuItem(_ i: NSMenuItem) -> Bool {
    if editor.focusBoard.bars(i) { return false }
    if i.action == #selector(outlines) { i.state = editor.canvas.wires ? .on : .off; return draws }
    if i.action == #selector(flipMaskLines) { i.state = Prefs.maskLines ? .on : .off; return draws }
    if i.action == #selector(flipPixels) { i.state = Prefs.pixelGrid ? .on : .off; return draws }
    if let on = [#selector(flipPixelLook): editor.canvas.dots > 0, #selector(pixelsOnce): editor.canvas.dots == 1, #selector(pixelsTwice): editor.canvas.dots == 2][i.action ?? #selector(outlines)] { i.state = on ? .on : .off; return draws }
    if i.action == #selector(flipWiresHidden) { i.state = Prefs.wiresHidden ? .on : .off; return draws }; if i.action == #selector(flipWiresBoxes) { i.state = Prefs.wiresBoxes ? .on : .off; return draws }
    if i.action == #selector(exportPage) { return open }
    if i.action == #selector(pasteLook), editor.texting != nil { return open && Self.copied != nil }
    return open && !editor.picked.isEmpty && (i.action != #selector(pasteLook) || Self.copied != nil) }
  /// Keys on the canvas, before the tools get them: O alone draws ellipses.
  func key(_ e: NSEvent) -> Bool {
    let f = e.modifierFlags.intersection([.command, .option, .control, .shift]), c = e.charactersIgnoringModifiers?.lowercased() ?? ""; guard draws else { return false }
    if c == "p", f == .control || f == [.command, .shift] { flipPixelLook(); return true }
    if e.keyCode == 39 || c == "'" || c == "\"", f == .shift || f == .command { flipPixels(); return true }
    guard c == "o", f == (Prefs.oldOutlines ? .shift : [.command, .shift]) else { return false }; flipWires(); return true }
  /// For a right-click.
  func add(to m: NSMenu) {
    func item(_ t: String, _ a: Selector, _ k: String = "", _ f: NSEvent.ModifierFlags = .command, on: Bool = true) { let i = m.addItem(withTitle: t, action: a, keyEquivalent: k); i.keyEquivalentModifierMask = f; i.target = self; i.isEnabled = on }
    item("Copy properties", #selector(copyLook), "c", [.command, .option]); item("Paste properties", #selector(pasteLook), "v", [.command, .option], on: Self.copied != nil); item("Select matching…", #selector(chooseSame))
    item(editor.picked.count > 1 ? "Rename layers" : "Rename", #selector(renamePicked), "r", on: editor.picked.contains(where: editor.canRename)); m.addItem(.separator()) }
}

extension Editor {
  private static var help: UInt8 = 0, names: UInt8 = 0
  var helpers: Helpers { if let h = objc_getAssociatedObject(self, &Self.help) as? Helpers { return h }; let h = Helpers(self); objc_setAssociatedObject(self, &Self.help, h, .OBJC_ASSOCIATION_RETAIN); return h }
  var renaming: RenamePanel? { get { objc_getAssociatedObject(self, &Self.names) as? RenamePanel } set { objc_setAssociatedObject(self, &Self.names, newValue, .OBJC_ASSOCIATION_RETAIN) } }
}
