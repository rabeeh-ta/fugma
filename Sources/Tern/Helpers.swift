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
      if found.isEmpty { self.tell(a == .component ? "Select a component copy first" : "This layer has no \(what)"); return }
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
  func flipWires() { let c = editor.canvas; c.wires.toggle(); if c.wires { tell("Outlines only. ⇧O goes back") } }
  /// Also while one screen is shown, or it would be stuck there.
  private var draws: Bool { editor.ready && editor.engine != nil && editor.browser.player == nil }
  @objc func outlines() { if draws { flipWires() } }

  // MARK: Renaming
  @objc func renamePicked() {
    guard open, let g = editor.engine, !editor.picked.isEmpty else { NSSound.beep(); return }; Popup.current?.close(); editor.endTrial()
    let l = g.sync { g.scene.listed(editor.picked.filter { !$0.insideInstance }) }; guard !l.isEmpty else { editor.say(Refusal("Layers in a component copy keep the component's names")); return }
    if editor.picked.count == 1, let f = editor.fields["Name"], !editor.handover.inspecting, let t = f.subviews.compactMap({ $0 as? NSTextField }).first(where: \.isEditable) { editor.window.makeFirstResponder(t); t.currentEditor()?.selectAll(nil); return }
    editor.renaming?.close(); guard let root = editor.root else { return }
    let c = editor.canvas.convert(editor.canvas.bounds, to: root), h = min(520, c.height - 24), v = RenamePanel(editor, l, height: h); editor.renaming = v
    v.frame.origin = NSPoint(x: c.maxX - RenamePanel.wide - 12, y: root.isFlipped ? c.minY + 12 : c.maxY - 12 - h); v.autoresizingMask = root.isFlipped ? [.minXMargin, .maxYMargin] : [.minXMargin, .minYMargin]
    root.addSubview(v); v.begin()
  }

  // MARK: Exporting everything that is set up
  @objc func exportPage() {
    guard open, editor.complete, let page = editor.canvas.page else { NSSound.beep(); return }
    beside("exports", { g, pause in g.scene.exportable(on: page, pause) }) { [weak self] l in
      guard let self else { return }; guard !l.isEmpty else { self.tell("No layer on this page has export settings"); return }
      RunLoop.main.perform { self.editor.shareOut.start(l) } }
  }

  // MARK: The right panel
  /// Called when the rest of the panel is there. What takes longer comes a moment later.
  func panel(_ l: [Node]) { contrast(l); colours.fill(l) }
  private func contrast(_ l: [Node]) {
    _ = turn("contrast"); guard l.count == 1, let n = l.first, n.p.type == "TEXT", let g = editor.extra.arrangedSubviews.first(where: { ($0 as? Group)?.accessibilityLabel() == "Fill" }) as? Group else { return }
    let row = ContrastRow(); g.addArrangedSubview(row); row.widthAnchor.constraint(equalTo: g.widthAnchor, constant: -24).isActive = true
    beside("contrast", after: 0.05, { g, pause in .some(Painter(g.scene, g.archive).contrast(n, pause)) }) { [weak row] c in row?.result = .some(c) }
  }

  // MARK: Menu and keys
  func menus(_ bar: NSMenu) {
    func item(_ t: String, _ a: Selector, _ k: String = "", _ f: NSEvent.ModifierFlags = .command) -> NSMenuItem { let i = NSMenuItem(title: t, action: a, keyEquivalent: k); i.keyEquivalentModifierMask = f; i.target = self; return i }
    func menu(_ t: String) -> NSMenu? { bar.items.first { $0.submenu?.title == t }?.submenu }
    if let m = menu("Edit") {
      let at = m.items.firstIndex { $0.action == #selector(Editor.copyPicture) }.map { $0 + 1 } ?? m.items.count
      let same = NSMenu(title: "Select Same"), h = NSMenuItem(title: "Select Same", action: nil, keyEquivalent: ""); h.submenu = same
      for a in Alike.allCases { let i = item("Same " + a.title, #selector(selectSame(_:))); i.tag = a.rawValue; same.addItem(i) }
      for (k, i) in [item("Copy Look", #selector(copyLook), "c", [.command, .option]), item("Paste Look", #selector(pasteLook), "v", [.command, .option]), item("Rename…", #selector(renamePicked), "r"), h].enumerated() { m.insertItem(i, at: at + k) } }
    if let m = menu("File") { m.insertItem(item("Export All with Settings…", #selector(exportPage)), at: m.items.firstIndex { $0.action == #selector(Editor.exportLayers) }.map { $0 + 1 } ?? m.items.count) }
    menu("View")?.addItem(item("Outlines Only", #selector(outlines)))
  }
  func validateMenuItem(_ i: NSMenuItem) -> Bool {
    if i.action == #selector(outlines) { i.state = editor.canvas.wires ? .on : .off; return draws }
    if i.action == #selector(exportPage) { return open }
    return open && !editor.picked.isEmpty && (i.action != #selector(pasteLook) || Self.copied != nil) }
  /// Keys on the canvas, before the tools get them: O alone draws ellipses.
  func key(_ e: NSEvent) -> Bool {
    guard e.modifierFlags.intersection([.command, .option, .control, .shift]) == .shift, e.charactersIgnoringModifiers?.lowercased() == "o", draws else { return false }; flipWires(); return true }
  /// For a right-click.
  func add(to m: NSMenu) {
    func item(_ t: String, _ a: Selector, _ k: String = "", _ f: NSEvent.ModifierFlags = .command, on: Bool = true) { let i = m.addItem(withTitle: t, action: a, keyEquivalent: k); i.keyEquivalentModifierMask = f; i.target = self; i.isEnabled = on }
    item("Copy Look", #selector(copyLook), "c", [.command, .option]); item("Paste Look", #selector(pasteLook), "v", [.command, .option], on: Self.copied != nil); item("Select Same…", #selector(chooseSame))
    if editor.picked.count > 1 { item("Rename…", #selector(renamePicked), "r", on: editor.picked.contains { !$0.insideInstance }) }; m.addItem(.separator()) }
}

extension Editor {
  private static var help: UInt8 = 0, names: UInt8 = 0
  var helpers: Helpers { if let h = objc_getAssociatedObject(self, &Self.help) as? Helpers { return h }; let h = Helpers(self); objc_setAssociatedObject(self, &Self.help, h, .OBJC_ASSOCIATION_RETAIN); return h }
  var renaming: RenamePanel? { get { objc_getAssociatedObject(self, &Self.names) as? RenamePanel } set { objc_setAssociatedObject(self, &Self.names, newValue, .OBJC_ASSOCIATION_RETAIN) } }
}

/// How well text can be read on what is behind it, under its colour.
final class ContrastRow: Control {
  /// Not known yet, or nothing to measure, such as text filled with a picture.
  var result: Contrast?? { didSet { needsDisplay = true; toolTip = help; setAccessibilityValue(words) } }
  init() { super.init(frame: .zero); setAccessibilityElement(true); setAccessibilityRole(.staticText); setAccessibilityLabel("Contrast"); toolTip = help }
  required init?(coder: NSCoder) { nil }
  override var intrinsicContentSize: NSSize { NSSize(width: 120, height: UI.height) }
  private var words: String { guard case .some(.some(let c)) = result else { return result == nil ? "Measuring" : "Can't be measured" }; return String(format: "%.2f to 1, AA %@, AAA %@", c.shown, c.aa ? "passes" : "fails", c.aaa ? "passes" : "fails") }
  private var help: String {
    guard case .some(.some(let c)) = result else { return "Contrast of the text with what is behind it" }
    return (c.varies ? "Where it is hardest to read. " : "") + (c.large ? "Large text needs 3 for AA and 4.5 for AAA" : "Text of this size needs 4.5 for AA and 7 for AAA") }
  override func draw(_ r: NSRect) {
    write("Contrast", UI.font(), UI.dim, in: NSRect(x: 0, y: 0, width: 60, height: bounds.height))
    guard case .some(.some(let c)) = result else { write(result == nil ? "…" : "Can't tell", UI.font(), UI.dim, in: NSRect(x: 62, y: 0, width: bounds.width - 62, height: bounds.height), .right); return }
    var x = bounds.width
    for (t, ok) in [("AAA", c.aaa), ("AA", c.aa)] {
      let f = UI.font(10.5, .semibold), w = width(t, f) + 24, b = NSRect(x: x - w, y: (bounds.height - 18) / 2, width: w, height: 18); x -= w + 5
      (ok ? UI.tint : UI.raised).setFill(); NSBezierPath(roundedRect: b, xRadius: 5, yRadius: 5).fill()
      symbol(ok ? "checkmark" : "xmark", 8, ok ? UI.accent : UI.danger)?.paint(in: NSRect(x: b.minX + 5, y: b.minY, width: 10, height: b.height)); write(t, f, ok ? UI.accent : UI.dim, in: NSRect(x: b.minX + 18, y: b.minY, width: w - 19, height: b.height)) }
    write((c.varies ? "from " : "") + String(format: "%.2f", c.shown), UI.font(12, .medium), UI.ink, in: NSRect(x: 58, y: 0, width: max(x - 58 - 3, 0), height: bounds.height), .right)
  }
}
