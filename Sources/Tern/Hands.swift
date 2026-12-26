import AppKit
import FigCodec

/// What the canvas remembers between one press and the next: the last copy, a digit just typed, a change that is only being tried.
final class Hands {
  unowned let editor: Editor; private(set) lazy var handles = HandleView(self)
  /// Red lines where a layer is as small or as large as it may be.
  private(set) lazy var limits = LimitLines(self)
  private var trail = CopyTrail(), digits = DigitTyping(), typed: Int?; private weak var trailOf: Engine?
  init(_ e: Editor) { editor = e }
  /// Going back to an earlier view, which is not a new jump.
  var travelling = false
  /// The kind of layer the list is narrowed to.
  var kind: LayerKind? { didSet { sieve.chosen = kind != nil; if kind == nil { sifting += 1 } } }
  var sifting = 0; private(set) lazy var sieve = makeSieve()
  /// Where the pointer was when a menu opened, on the canvas.
  private(set) var pressed: NSPoint?
  func press() { pressed = editor.canvas.window.map { editor.canvas.convert(Driver.hidden ? Driver.last ?? $0.mouseLocationOutsideOfEventStream : $0.mouseLocationOutsideOfEventStream, from: nil) } }

  // MARK: Trying something out

  private var held: (step: Step, around: [Node], all: Bool)?, waiting: (() -> Void)?
  var isTrying: Bool { held != nil || waiting != nil }
  private var rest = 0.0
  /// Shows a change while something is dragged. It is taken back before the next one, and before anything is recorded.
  func attempt(_ around: [Node], all: Bool = false, tuning k: String? = nil, _ f: @escaping (Engine) throws -> Step) {
    if editor.onlyLooks { return }
    guard let g = editor.engine else { return }; let c = editor.canvas
    // One drawing at a time. While it is busy only the newest is kept, so the pointer never waits.
    // A change that takes long gets a pause after it, so the pointer goes on.
    let now = CACurrentMediaTime(); if !c.idle || now < rest { waiting = { [weak self] in self?.attempt(around, all: all, tuning: k, f) }; if c.idle { DispatchQueue.main.asyncAfter(deadline: .now() + rest - now) { [weak self] in self?.again() } }; return }; waiting = nil
    defer { let end = CACurrentMediaTime(); rest = end - now > 0.012 ? end + min((end - now) * 2, 0.25) : 0 }
    let was = all ? [] : editor.areas(around); var back: Step?; let view = c.visiblePage.insetBy(dx: -c.visiblePage.width / 2, dy: -c.visiblePage.height / 2); ready = view; g.sync { g.scene.forgetLetters(); g.scene.glance = view; defer { g.scene.glance = nil }; if let h = held { back = g.scene.revert(h.step, g.archive) }; held = (try? f(g)).map { ($0, around, all) } }
    // Others may have moved with it, and back again.
    let moved = all ? [] : [back, held?.step].compactMap { $0 }.filter { $0.changed.count < 500 }.flatMap { editor.left($0) + editor.areas($0.changed) }
    c.invalidate((all ? [.infinite] : was + editor.areas(around) + moved) + editor.fresher()); c.drawSelection(); editor.numbers(except: k); handles.tried() }
  /// How far around the view texts have their new letters.
  private var ready = CGRect.null
  /// The view was moved or zoomed while something is only tried. What comes into view looks as it will when it is done.
  func viewMoved() {
    guard let h = held, let g = editor.engine, case let now = editor.canvas.visiblePage, !ready.contains(now) else { return }; ready = now.insetBy(dx: -now.width / 2, dy: -now.height / 2)
    let l = g.sync { (try? g.scene.letters(in: ready, of: h.step)) ?? [] }; if !l.isEmpty { editor.canvas.invalidate(editor.areas(l)) } }
  /// The drawing is done, so what waited gets its turn. It may be taken back before that turn comes.
  func again() { guard waiting != nil else { return }; DispatchQueue.main.async { [weak self] in guard let self, let w = waiting else { return }; waiting = nil; w() } }
  /// Takes back what was only tried.
  func stop() {
    waiting = nil; guard let h = held, let g = editor.engine else { held = nil; return }; held = nil
    let was = h.all ? [] : editor.areas(h.around), back = g.sync { g.scene.forgetLetters(); return g.scene.revert(h.step, g.archive) }; editor.canvas.invalidate((h.all ? [.infinite] : was + editor.areas(h.around) + editor.left(back) + editor.areas(back.changed)) + editor.fresher()); editor.numbers(); editor.safety.settled(editor) }

  // MARK: Copies

  /// How far ⌘D puts the next copy: as far as the last one was moved, or nil when there is nothing to repeat.
  func distance() -> CGPoint? {
    guard trailOf != nil, trailOf === editor.engine, let f = editor.canvas.selectionFrame, let s = editor.engine?.scene, !editor.picked.contains(where: { s.seated($0) }) else { return nil }
    return trail.next(editor.picked, at: f) }
  func copied(from f: CGRect, by d: CGPoint, chosen: Bool, was: [CopyTrail.Place]) { trail.made(from: f, editor.picked, by: d, chosen: chosen, was: was); trailOf = editor.engine }
  /// How much ⌘D turns the next copy against the last one, when that was turned after copying.
  func turning() -> (angle: CGFloat, about: CGPoint)? { trailOf === editor.engine && !editor.picked.contains { editor.engine?.scene.seated($0) == true } ? trail.turn(editor.picked) : nil }

  // MARK: Keys

  func key(_ e: NSEvent) -> Bool {
    let f = e.modifierFlags.intersection([.command, .option, .control, .shift]), c = e.charactersIgnoringModifiers?.lowercased() ?? "", any = !editor.picked.isEmpty
    if e.keyCode == 53, editor.tracks.view.stop() { return true }
    if e.keyCode == 53, handles.stop() { return true }
    switch (f, Int(e.keyCode)) {
    case (.shift, 29): editor.actual(); return true
    case ([], 24), (.shift, 24), ([], 69): editor.zoomIn(); return true
    case ([], 27), (.shift, 27), ([], 78): editor.zoomOut(); return true
    case ([], 6): editor.canvas.arranger.zooming = true; return true
    case (.option, 37): editor.foldAll(); return true
    case ([.control, .shift], 1): editor.tool(shape: "SLICE"); return true
    case ([.command, .shift], 0): editor.selectOthers(); return true
    case (.command, 37): editor.copyLink(); return true
    default: break }
    guard any else { return false }
    if f.isEmpty, c.count == 1, let d = Int(c) { opacity(d, e.timestamp); return true }
    switch (f, Int(e.keyCode)) {
    case ([], 30): editor.toFront(); return true
    case ([], 33): editor.toBack(); return true
    case ([], 42): return up()
    case ([], 36) where editor.canvas.selected.map { $0.hasChildren && !editor.hasPoints($0) } == true: return into()
    case ([.command, .shift], 37): editor.toggleLocked(); return true
    case ([.command, .shift], 15): editor.pasteOver(instead: true); return true
    case ([.command, .shift], 9): editor.pasteOver(instead: false); return true
    case (.command, 51) where editor.picked.contains { (["FRAME", "SECTION"].contains($0.p.type ?? "") || $0.isCombined) && $0.hasChildren }: editor.ungroupLayers(); return true
    case ([.control, .option], 17): editor.tidyPicked(); return true
    case (.shift, 7): editor.swapPaints(); return true
    case (.shift, 44): editor.change { n in (n.p.strokes ?? []).indices.reversed().map { .paint(.strokes, .remove($0)) } }; return true
    case (.option, 15): if !editor.canvas.arranger.pivot.flip() { NSSound.beep() }; return true
    case (.option, 44): editor.change { n in (n.p.fills ?? []).indices.reversed().map { .paint(.fills, .remove($0)) } }; return true
    case ([.control, .shift], 0): editor.suggestLayout(); return true
    case ([.option, .shift], 0): if editor.picked.contains(where: \.arranges) { editor.removeLayout() }; return true
    case ([.command, .shift], 1) where editor.canvas.selected.map { n in editor.engine.map { g in g.sync { g.scene.canBeSlot(n) } } == true } == true: editor.convertToSlot(); return true
    case (.command, 123...126), ([.command, .shift], 123...126):
      let s = f.contains(.shift) ? Prefs.step : Prefs.small, k = Int(e.keyCode), w = k == 123 ? -s : k == 124 ? s : 0, h = k == 126 ? -s : k == 125 ? s : 0
      guard editor.picked.allSatisfy(editor.canvas.canResize) else { NSSound.beep(); return true }
      editor.change { n in let z = n.p.size ?? .zero; return [.resize(CGSize(width: max(1, z.width + w), height: max(1, z.height + h)))] }; return true
    case ([.command, .option], 125), ([.command, .option], 126), ([.command, .option, .shift], 125), ([.command, .option, .shift], 126): editor.turn(by: (e.keyCode == 126 ? 1 : -1) * (f.contains(.shift) ? 15 : 1)); return true
    case ([.command, .option], 123), ([.command, .option], 124), ([.command, .option, .shift], 123), ([.command, .option, .shift], 124): return true
    default: return false } }
  /// 5 is 50%, 0 is 100%, and two digits in quick succession are one number. Both together are one step to undo.
  private func opacity(_ d: Int, _ at: Double) {
    let (v, again) = digits.type(d, at: at); if again, typed == editor.revision, editor.undo.canUndo { editor.undo.undo() }
    let was = editor.revision; editor.change { _ in [.opacity(CGFloat(v) / 100)] }; typed = editor.revision != was ? editor.revision : nil }
  private func up() -> Bool { var l: [Node] = []; for n in editor.picked { if let p = n.parent, p.p.type != "CANVAS", !l.contains(where: { $0 === p }) { l.append(p) } }; guard !l.isEmpty else { return false }; editor.pick(l); return true }
  private func into() -> Bool { let l = editor.picked.flatMap { editor.kids($0) }.filter { $0.p.visible != false }; guard !l.isEmpty else { return false }; editor.pick(l); return true }

  // MARK: The panel

  private lazy var gapX = gap(true)
  private lazy var gapY = gap(false)
  private lazy var gaps = Group.pair(gapX, gapY)
  private(set) lazy var gapRow: NSStackView = { let v = NSStackView(views: [Captioned("Spacing", row: gaps)]); v.orientation = .vertical; v.alignment = .leading; for k in v.arrangedSubviews { k.widthAnchor.constraint(equalTo: v.widthAnchor).isActive = true }; v.isHidden = true; return v }()
  private func gap(_ across: Bool) -> Field {
    let f = Field(icon: across ? "arrow.left.and.right" : "arrow.up.and.down", range: -100_000...100_000, help: across ? "Horizontal spacing" : "Vertical spacing")
    f.commit = { [weak self] t in if let v = Double(t) { self?.editor.space(CGFloat(v), across: across) } }; f.scrubbing = { [weak self] v in self?.editor.space(CGFloat(v), across: across, live: true) }; f.scrubbed = { [weak self] v in self?.editor.space(CGFloat(v), across: across) }
    f.each = { [weak self] g in self?.editor.space(each: g, across: across) }; return f }
  /// The gaps between the selected layers, as numbers. Called with every new selection.
  func showGaps(_ loose: Bool) {
    guard loose, editor.led.count > 1, let g = editor.engine else { gapRow.isHidden = true; return }
    let q = g.scene.spacing(editor.led)?.spacing; gapRow.isHidden = q == nil; guard let q else { return }
    for (f, across, on) in [(gapX, true, q.across), (gapY, false, q.down)] { f.isHidden = !on; if on { if let v = q.gap(across: across) { f.value = Field.text(Double(v)) } else { f.value = ""; f.isMixed = true } } } }

  /// The colour behind the page, when nothing is selected.
  private lazy var ground: ColorField = {
    let f = ColorField(); f.setContentHuggingPriority(.init(1), for: .horizontal)
    f.pick = { [weak self] c in self?.paintPage(c, nil) }; f.alpha.commit = { [weak self] t in if let v = Double(t) { self?.paintPage(nil, CGFloat(v) / 100) } }
    f.commit = { [weak self] c in self?.paintPage(c, c.alphaComponent) }; f.preview = { [weak self] c in self?.paintPage(c, c.alphaComponent, live: true) }; return f }()
  private lazy var groundEye = Button("", icon: "eye", .ghost, help: "Show or hide the page color") { [weak self] in guard let self, let p = editor.canvas.page, let g = editor.engine else { return }; let c = g.sync { g.scene.pageColor(p) }; paintPage(nil, nil, shown: !c.shown) }
  private(set) lazy var pageRow: NSStackView = { let row = NSStackView(views: [ground, groundEye]); row.spacing = 4; row.distribution = .fill; ground.setContentHuggingPriority(.init(1), for: .horizontal); groundEye.widthAnchor.constraint(equalToConstant: 24).isActive = true; return row }()
  func showPage() {
    guard editor.canvas.selected == nil, let p = editor.canvas.page, let g = editor.engine else { pageRow.isHidden = true; return }
    // While something is drawn the document may be busy; the colour that shows is right already then.
    guard let c = g.brief(0.004, { g.scene.pageColor(p) }) else { return }; pageRow.isHidden = false
    ground.set(NSColor(srgbRed: c.rgb[0], green: c.rgb[1], blue: c.rgb[2], alpha: 1), enabled: true); ground.alpha.value = Field.text(Double(c.opacity) * 100); groundEye.icon = c.shown ? "eye" : "eye.slash" }
  private func paintPage(_ c: NSColor?, _ a: CGFloat?, shown: Bool? = nil, live: Bool = false) {
    guard let p = editor.canvas.page else { return }; let v = c.map { Array($0.parts.prefix(3)) }
    let go = { (g: Engine) throws -> Step in let now = g.scene.pageColor(p); return try g.scene.recorded { try g.scene.setPageColor(p, v ?? now.rgb, opacity: a ?? now.opacity, shown: shown ?? now.shown) } }
    if live { attempt([], all: true, go) } else { editor.act { g in (try go(g), nil) } } }
}

extension Editor {
  /// Selects layers from anywhere, and shows them in the list and the panel.
  func pick(_ l: [Node]) { canvas.select(l); reveal(canvas.selected); fill(canvas.selected) }
  func space(_ v: CGFloat, across: Bool, live: Bool = false) {
    if multi.space(v, across: across, live: live) { return }
    let l = picked, go = { (g: Engine) throws -> Step in guard let q = g.scene.spacing(l) else { throw Refusal("These layers don't stand in rows or columns. Tidy up first") }
      return try g.scene.settle(q.layers, from: q.spacing.boxes, to: q.spacing.spaced(across: across ? v : nil, down: across ? nil : v)) }
    if live { hands.attempt(l, go) } else { act { g in (try go(g), nil) } } }
  @objc func tidyPicked() {
    actEach { [self] g in let l = g.scene.tops(picked); guard l.count > 1 else { throw Refusal("Select two or more layers to tidy up") }
      if let o = l.lazy.compactMap({ g.scene.hindrance($0) }).first { throw o }; guard !l.contains(where: { g.scene.seated($0) }) else { throw Refusal("The frame around these layers sets their places") }
      let b = l.map(\.pageFrame); return (try g.scene.settle(l, from: b, to: Spacing.tidied(b)), nil) } }
  /// Everything beside the selected layers that isn't selected.
  @objc func selectOthers() {
    guard let p = canvas.selected?.parent ?? canvas.page else { return }; let now = Set(picked.map(ObjectIdentifier.init)); pick(kids(p).filter { $0.p.visible != false && $0.p.size != nil && !now.contains(ObjectIdentifier($0)) }) }
  /// Folds the whole list, and shows the row that is selected.
  /// "Collapse all layers in the Layers panel, except for your selection": https://help.figma.com/hc/en-us/articles/360040449873
  @objc func foldAll() { quiet = true; layers.collapseItem(nil, collapseChildren: true); quiet = false; if canvas.selected != nil { reveal(canvas.selected) } }
  /// Pastes where the selected layers are, in front of them or in their place.
  func pasteOver(instead: Bool) {
    guard let g = engine else { return }; if picked.isEmpty { if instead { say(Refusal("Select the layer to replace first")) } else { paste(nil) }; return }
    guard let c = Clip.ready else { if FigmaBoard.trouble == nil, pastePictures(over: instead) { return }; say(FigmaBoard.trouble ?? Refusal("Copy a layer first, then paste it here")); return }; let here = c.engine === g
    actEach { [self] g in let l = g.scene.tops(picked); guard let n = l.last, let p = n.parent else { throw Refusal("Select a layer first") }
      if instead { return try g.scene.replace(l, box: c.box) { p, n, d in let t = CGAffineTransform(translationX: d.x, y: d.y); return try c.paste(g, into: p, above: n) { $0.concatenating(t) }.1 } }
      if let o = g.scene.obstacle(into: p) { throw o }
      let b = l.reduce(CGRect.null) { $0.union($1.pageFrame) }, t = CGAffineTransform(translationX: b.minX - c.box.minX, y: b.minY - c.box.minY); return try c.paste(g, into: p, above: n) { $0.concatenating(t) } }; offerVariables(c) }
  @objc func pasteInstead() { pasteOver(instead: true) }
  @objc func pasteOnTop() { pasteOver(instead: false) }
  /// Fills become strokes and the other way round, whatever kind of paint they are.
  @objc func swapPaints() { act { g in (try g.scene.swapPaints(picked), nil) } }
  /// What lies under the pointer, to choose from.
  @objc func chooseUnder() {
    guard let p = canvas.page, let w = canvas.window, let g = engine else { return }; let q = hands.pressed ?? canvas.convert(w.mouseLocationOutsideOfEventStream, from: nil), at = CGPoint(x: canvas.origin.x + q.x / canvas.zoom, y: canvas.origin.y + q.y / canvas.zoom)
    let l = g.peek { Scene.under(at, p, $0) }; guard !l.isEmpty else { NSSound.beep(); return }
    MenuList.show(l.map { n in MenuEntry(String((n.p.name ?? "Layer").prefix(60)), icon: Self.icon(n), checked: picked.contains { $0 === n }) { [weak self] in self?.pick([n]) } }, from: NSRect(x: q.x, y: q.y, width: 1, height: 1), in: canvas) }
}
