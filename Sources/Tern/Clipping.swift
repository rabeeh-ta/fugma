import AppKit
import FigCodec

/// Copying layers for other apps, and pasting what other apps copy: drawings as SVG, and words.
extension Editor {
  @objc func copySVG() {
    copyOut("SVG") { p, l, _ in try p.export(together: l, ExportSpec(.svg, .times(1))) } }
  /// Copies everything that is selected as one picture or one drawing, and says so.
  func copyOut(_ name: String, _ make: @escaping (Painter, [Node], Int) throws -> Exported) {
    guard let g = engine, !picked.isEmpty else { NSSound.beep(); return }; let l = picked, r = root, dots = canvas.dots, b = Share.board
    // What was copied before goes at once: a paste right after this one must not bring that. A large screen can take a while to draw, so it is done beside the window.
    b.clearContents(); let mark = b.changeCount
    let slow = DispatchWorkItem { if b.changeCount == mark, let r { Toast.show("Copying as \(name)…", .info, in: r) } }; DispatchQueue.main.asyncAfter(deadline: .now() + 0.4, execute: slow)
    DispatchQueue.global(qos: .userInitiated).async { let d = Result { try g.sync { try make(g.painter, l, dots) } }
      DispatchQueue.main.async { slow.cancel()
        // Something else was copied in the meantime.
        guard b.changeCount == mark else { return }
        switch d { case .success(let d): if name == "SVG", let t = String(data: d.data, encoding: .utf8) { Share.copy(t) } else { b.setData(d.data, forType: .png) }; if let r { Toast.show("Copied as \(name)", .done, in: r) }
          case .failure(let e): if let r { Toast.show((e as? ExportProblem)?.message ?? "This can’t be copied as \(name)", .problem, in: r) } else { NSSound.beep() } } } } }
  @objc func copyCSS() { copy(code: .css, "CSS") }
  @objc func copyIOS() { copy(code: Handover.language == .uiKit ? .uiKit : .swiftUI, "iOS code") }
  @objc func copyAndroid() { copy(code: Handover.language == .xml ? .xml : .compose, "Android code") }
  private func copy(code: Specs.Code, _ name: String) {
    guard let e = engine, !picked.isEmpty else { NSSound.beep(); return }; let (g, l) = focusBoard.tried(picked, e), t = g.sync { l.compactMap { try? g.scene.specs($0).code(code, in: Handover.unit(code)) } }.joined(separator: "\n\n")
    if t.isEmpty { NSSound.beep() } else { Share.copy(t); if let r = root { Toast.show("Copied as \(name)", .done, in: r) } } }
  var hasWords: Bool { Share.board.availableType(from: [.string]) != nil }
  /// Words from elsewhere become a text layer, and SVG code becomes shapes. False when there is nothing to use.
  func pasteWords(svg only: Bool = false, at spot: CGPoint? = nil) -> Bool {
    guard let page = canvas.page, let g = engine, let t = Share.board.string(forType: .string), t.contains(where: { !$0.isWhitespace }) else { return false }; let svg = SVGDrawing.isLikely(t); if only, !svg { return false }
    var into = page, c = spot ?? { let v = canvas.visiblePage; return CGPoint(x: v.midX, y: v.midY) }()
    if spot == nil, let p = placeChosen() { into = p.home; c = p.at } else if let n = canvas.taker(c) { into = n } else { return true }
    if svg { place([.data(Data(t.utf8))], at: c, in: into, follows: spot == nil); return true }
    guard t.utf8.count < 200_000 else { say(Refusal("That text is too long for one layer")); return true }
    var m = TextModel(); m.base = TextPanel.lastStyle; m.replace(0..<0, with: t.replacingOccurrences(of: "\r\n", with: "\n").trimmingCharacters(in: .newlines), style: 0)
    // Long lines wrap at a width that can be read.
    let long = t.split(whereSeparator: \.isNewline).map(\.count).max() ?? 0; if long > 80 { m.autoSize = 2; m.box = CGSize(width: 480, height: m.base.size * 1.2) } else { m.autoSize = 1 }
    let was = Self.refusals
    land(in: into, at: c) { g in var n: Node!; let s = try g.scene.recorded { n = try g.scene.createText(m, in: into, at: c.applying(into.toPage.inverted())); let z = n.p.size ?? .zero, o = n.p.transform ?? .identity
        if !g.scene.seated(n) { try g.scene.edit(n, .move(CGPoint(x: (o.tx - z.width / 2).rounded(), y: (o.ty - z.height / 2).rounded()))) } }; return (s, [n]) }
    if spot == nil, Self.refusals == was { follow() }; return true }

  /// The same layers into every selected frame, where they were in the frame they came from. False when that isn't what is selected.
  /// From several frames each gets those of one, over again where there are more, and the last one all that are left: https://help.figma.com/hc/en-us/articles/4409078832791
  func pasteIntoEach(_ c: Clip) -> Bool {
    let l = picked; guard let g = engine, l.count > 1, l.allSatisfy({ g.scene.holds($0) && !$0.isGroup && $0.p.type != "SECTION" && g.scene.obstacle(into: $0) == nil }) else { return false }; let here = c.engine === g
    guard !here || !l.contains(where: c.copied.isFrom) else { return false }
    act { g in var made: [Node] = []; let s = try g.scene.recorded { let from = c.parts.isEmpty ? [c] : c.parts
        for (i, n) in g.scene.tops(l).enumerated() { for c in i == l.count - 1 && from.count > l.count ? Array(from[i...]) : [from[i % from.count]] { let f = n.pageFrame, d = PastePlace.shift(c.box, from: c.home, into: f), t = CGAffineTransform(translationX: d.x, y: d.y)
          made += try c.paste(g, into: n, above: nil) { $0.concatenating(t) }.1 } } }
      return (s, made) }; offerVariables(c); return true }

  // MARK: Locking

  /// "Unlock all objects" in Actions: every locked layer of this page, also those a click can't reach.
  @objc func unlockAll() {
    guard ready, complete, let page = canvas.page else { NSSound.beep(); return }
    helpers.beside("unlock", { g, pause -> [Node]? in g.scene.lockedLayers(on: page, pause) }) { [weak self] l in guard let self, let r = self.root else { return }
      if l.isEmpty { Toast.show("Nothing is locked on this page", .info, in: r); return }; self.act { g in (try g.scene.change(l.map { ($0, [.look(.pinned(false))]) }), nil) }; Toast.show(l.count == 1 ? "1 layer unlocked" : "\(l.count.formatted()) layers unlocked", .done, in: r) } }
  @objc func toggleLocked() { let on = picked.contains { $0.p.pinned != true }; if !picked.isEmpty { change { n in [.look(.pinned(on))] } } }
  /// Shows, hides, locks or unlocks several rows of the list as one step.
  func sweep(_ l: [Node], locks: Bool, to on: Bool) { let l = l.flatMap(multi.mates); act(on: l) { g in (try g.scene.change(l.map { ($0, [locks ? .look(.pinned(on)) : .visible(on)]) }), nil) } }

  // MARK: Zoom

  /// The choices behind the zoom in the bar, with a field for any other.
  @objc func zoomMenu() { zoomMenu(from: browser.slim && !slimHead.right.isHidden ? slimHead.zoom : status) }
  func zoomMenu(from b: NSView) { guard let v = b.superview else { return }; Popup.show(ZoomSheet(self), from: b.frame, in: v) }
}

private final class ZoomSheet: NSView {
  override var isFlipped: Bool { true }
  init(_ e: Editor) {
    super.init(frame: NSRect(x: 0, y: 0, width: 208, height: 0)); let f = Field(suffix: "%", range: 0.3...6400, help: "Zoom"); f.value = Field.text((Double(e.front.zoom) * 100).rounded()); var y: CGFloat = 8
    func put(_ v: NSView, _ h: CGFloat) { v.translatesAutoresizingMaskIntoConstraints = true; v.frame = NSRect(x: 8, y: y, width: 192, height: h); addSubview(v); y += h + 4 }
    let zoom = { [weak e] (z: CGFloat) in guard let c = e?.front else { return }; c.setZoom(z, at: CGPoint(x: c.bounds.midX, y: c.bounds.midY)) }
    f.commit = { t in if let v = Double(t) { zoom(CGFloat(v) / 100) }; Popup.current?.close() }; put(f, 28)
    let rows: [(String, String, () -> Void)] = [("Zoom in", "+", { [weak e] in e?.zoomIn() }), ("Zoom out", "−", { [weak e] in e?.zoomOut() }), ("Zoom to fit", "⇧1", { [weak e] in e?.fitPage() }), ("Zoom to selection", "⇧2", { [weak e] in e?.zoomToSelection() }), ("50%", "", { zoom(0.5) }), ("100%", "⇧0", { zoom(1) }), ("200%", "", { zoom(2) })]
    let list = MenuRows(), view: [(String, String, Bool, () -> Void)] = [("Pixel grid", "⇧'", Prefs.pixelGrid, { [weak e] in e?.helpers.flipPixels() }), ("Snap to pixel grid", "⇧⌘'", Prefs.whole, { [weak e] in e?.flipWhole() }), ("Layout guides", "⇧G", e.extras.grids, { [weak e] in e?.extras.flipGrids() }), ("Rulers", "⇧R", e.extras.rulers, { [weak e] in e?.extras.flipRulers() }), ("Annotations", "⌃N", e.extras.notes, { [weak e] in e?.extras.flipNotes() }), ("Property labels", "", Prefs.labels, { [weak e] in e?.flipLabels() })]
    var notes = MenuEntry("Annotations by category"); if e.handover.inspecting { notes.more = e.extras.sieveMenu().map { m in var m = m; let f = m.run; m.run = { Popup.current?.close(); f() }; return m } }
    let icons = MenuEntry("Automatically detect icons", checked: Prefs.icons) { [weak e] in Popup.current?.close(); e?.flipIcons() }
    var dots = MenuEntry("Pixel preview"); dots.more = [("1x", 1), ("2x", 2), ("Disabled", 0)].map { (t: String, n: Int) in MenuEntry(t, checked: e.canvas.dots == n) { [weak e] in Popup.current?.close(); e?.helpers.pixels(n) } }
    var wires = MenuEntry("Outlines"); wires.more = [("Show outlines", Helpers.outlineKeys, e.canvas.wires, { [weak e] in e?.helpers.outlines() }), ("Include hidden layers", "", Prefs.wiresHidden, { [weak e] in e?.helpers.flipWiresHidden() }), ("Include object bounds", "", Prefs.wiresBoxes, { [weak e] in e?.helpers.flipWiresBoxes() })].map { (t: String, k: String, on: Bool, run: @escaping () -> Void) in MenuEntry(t, shortcut: k, checked: on) { Popup.current?.close(); run() } }
    // In steps: in one sum it is too much for the older Swift.
    var entries: [MenuEntry] = rows.map { t, k, run in MenuEntry(t, shortcut: k) { Popup.current?.close(); run() } }; entries.append(.separator)
    entries += view.map { t, k, on, run in MenuEntry(t, shortcut: k, checked: on) { Popup.current?.close(); run() } }; entries += [dots, wires]; if e.handover.inspecting { entries += [notes, icons] }
    entries.append(.separator); entries.append(MenuEntry("Hide panels", shortcut: "⌘\\") { [weak e] in Popup.current?.close(); e?.browser.togglePanels() })
    list.entries = entries; put(list, list.total); setFrameSize(NSSize(width: 208, height: y + 4)) }
  required init?(coder: NSCoder) { nil }
}

extension Editor {
  /// The number a layer has in one of the main fields.
  func amount(of k: String, _ n: Node) -> Double {
    switch k { case "X": return Double(n.framed.tx); case "Y": return Double(n.framed.ty); case "Width": return Double(n.p.size?.width ?? 0); case "Height": return Double(n.p.size?.height ?? 0)
    case "Rotation": return angle(n.framed); case "Opacity": return Double(n.p.opacity ?? 1) * 100; default: return Double(n.p.radii?.max() ?? 0) } }
  func wireSums() {
    for (k, f) in fields where f.numeric { let r = f.range; f.each = { [weak self] g in self?.change { [weak self] n in guard let self else { return [] }; return edits(k, CGFloat(min(max(g(amount(of: k, n)), r.lowerBound), r.upperBound)), n) } } }
    // Corners that differ each get their own result.
    fields["Radius"]?.each = sums(.radius)
    status.run = { [weak self] in self?.zoomMenu() } }
  @objc func flipWhole() { Prefs.whole.toggle(); if let r = root { Toast.show(Prefs.whole ? "Snap to pixel grid is on" : "Snap to pixel grid is off", .info, in: r) } }
  /// The commands of this file and `Hands` in the menu bar.
  func handMenus(_ bar: NSMenu) {
    func menu(_ t: String) -> NSMenu? { bar.items.first { $0.submenu?.title == t }?.submenu }
    func item(_ m: NSMenu?, _ t: String, _ a: Selector, _ k: String = "", _ f: NSEvent.ModifierFlags = .command) { let i = NSMenuItem(title: t, action: a, keyEquivalent: k); i.keyEquivalentModifierMask = f; i.target = self; m?.addItem(i) }
    let e = menu("Edit"), r = menu("Arrange"); e?.addItem(.separator()); item(e, "Paste over selection", #selector(pasteOnTop), "v", [.command, .shift]); item(e, "Paste to replace", #selector(pasteInstead), "r", [.command, .shift]); item(e, "Copy as SVG", #selector(copySVG)); item(e, "CSS", #selector(copyCSS)); item(e, "iOS", #selector(copyIOS)); item(e, "Android", #selector(copyAndroid)); item(e, "Copy link to selection", #selector(copyLink), "l"); item(e, "Swap fill and stroke", #selector(swapPaints)); item(e, "Select inverse", #selector(selectOthers), "a", [.command, .shift])
    item(r, "Tidy up", #selector(tidyPicked)); item(r, "Lock/Unlock selection", #selector(toggleLocked), "l", [.command, .shift]); item(r, "Unlock all objects", #selector(unlockAll)); item(menu("View"), "Snap to pixel grid", #selector(flipWhole), "'", [.command, .shift]); item(menu("View"), "Collapse layers", #selector(foldAll))
    item(menu("View"), "Automatically detect icons", #selector(flipIcons))
    let go = menu("Go"); go?.addItem(.separator()); item(go, "Back to the Last View", #selector(viewBack), "\u{F702}", [.command, .control]); item(go, "Forward Again", #selector(viewForward), "\u{F703}", [.command, .control]) }
}
