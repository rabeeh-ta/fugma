import AppKit
import FigCodec

/// The window about a component that a click in Assets opens: a large picture, what is written about it, and its properties and modes to try before an instance is put in.
final class PartDesk {
  static let wide: CGFloat = 320, picture = NSSize(width: 256, height: 168)
  private weak var editor: Editor?; private let engine: Engine, part: Int
  private(set) var trial: PartTrial, look: PartLook?, about: PartAbout?, sets: [Modes.Group] = []
  private var turn = 0, seen = -1, page: Node?, watch: NSObjectProtocol?
  let stage = PartStage()
  private var drawn = false
  /// For tests: how long the main thread was needed for the last look.
  private(set) static var took = 0.0

  init(_ e: Editor, _ g: Engine, _ i: Int) {
    editor = e; engine = g; part = i; trial = PartTrial(i); stage.drag = { [weak self] in self?.pull($0) }
    watch = NotificationCenter.default.addObserver(forName: NSWindow.didUpdateNotification, object: e.window, queue: .main) { [weak self] _ in self?.follow() } }
  deinit { if let watch { NotificationCenter.default.removeObserver(watch) } }
  var isOpen: Bool { SideWindow.current?.aside.key == Self.key(part) }
  static func key(_ i: Int) -> String { "part \(i)" }

  /// Reads it, and says whether it is still there. Nothing of it stays in the file.
  func read() -> Bool {
    guard let e = editor, e.engine === engine else { return false }; let t = Date(), was = look; seen = e.revision; page = e.canvas.page
    engine.sync { about = engine.scene.about(part: part); look = about == nil ? nil : try? engine.scene.look(trial, on: page, engine.archive, sets: sets); if let was, !drawn { engine.scene.forget(was) } }; Self.took = Date().timeIntervalSince(t)
    guard let look, let about else { return false }; stage.name = about.name; drawn = false; turn += 1; let mine = turn
    engine.draw(look, most: Self.picture, scale: e.window.backingScaleFactor, live: { [weak self] in self?.turn == mine }) { [weak self, engine] im in
      DispatchQueue.main.async { guard let self, self.turn == mine else { return }; if !self.drawn { self.drawn = true; engine.sync { engine.scene.forget(look) } }; if let im { self.stage.image = im } } }
    return true }
  /// Which modes it can be in takes reading all of it, so the rows for them come a moment later.
  func findModes() {
    engine.run(urgent: true) { [weak self, engine, part] in let l = engine.scene.modeSets(of: part); guard !l.isEmpty else { return }
      DispatchQueue.main.async { guard let self, self.isOpen else { return }; self.sets = l; self.renew() } } }
  private func renew() { if read() { SideWindow.current?.again() } else { SideWindow.current?.close() } }
  private func set(_ t: PartTrial.Turn) { trial.turn(t); DispatchQueue.main.async { [weak self] in if let self, self.isOpen { self.renew() } } }     // after the control that was used is done
  /// The file was changed, or another page is shown.
  private func follow() { guard isOpen, let e = editor, e.engine === engine, e.revision != seen || e.canvas.page !== page, e.ready else { return }; DispatchQueue.main.async { [weak self] in guard let self, self.isOpen, e.revision != self.seen || e.canvas.page !== self.page else { return }; self.renew() } }

  func rows() -> [NSView] {
    guard let e = editor, let look, let about else { return [] }; var out: [NSView] = [stage]
    out.append(Button("Insert instance", .primary, help: "Put it in the middle of the view. Or drag the picture onto the page") { [weak self] in self?.insert() })
    func words(_ s: String, _ c: NSColor) -> NSTextField { let t = NSTextField(wrappingLabelWithString: s); t.font = UI.font(11); t.textColor = c; t.isSelectable = true; t.preferredMaxLayoutWidth = Self.wide - 32; return t }
    let place = [about.isLibrary ? "From a library" : "In this file", about.page, about.variants > 0 ? "\(about.variants) \(about.variants == 1 ? "variant" : "variants")" : ""].filter { !$0.isEmpty }.joined(separator: " · ")
    if !about.note.isEmpty { out.append(words(about.note, UI.ink)) }
    if let u = URL(string: about.link), ["http", "https", "mailto"].contains(u.scheme?.lowercased() ?? "") { let b = Button(u.host ?? about.link, icon: "link", .ghost, help: "Open \(about.link)") { if Driver.hidden { Driver.opened.append(u.absoluteString) } else { NSWorkspace.shared.open(u) } }; b.setContentCompressionResistancePriority(.init(1), for: .horizontal); let line = NSStackView(views: [b, NSView()]); line.distribution = .fill; out.append(line) }
    out.append(words(place, UI.dim)); var mine = false
    for g in look.groups { let l = e.settings(g.axes, g.properties, g.path.isEmpty ? part : nil, engine, turn: { [weak self] a, v in self?.set(.variant(g.path, a, v)) }) { [weak self] id, v in self?.set(.property(g.path, id, v)) }
      guard !l.isEmpty else { continue }; if !mine { out.append(SideLine()); mine = true }; let t = Setting.head(g.path.isEmpty ? "Properties" : g.name); if !g.path.isEmpty { t.textColor = UI.part; t.lineBreakMode = .byTruncatingTail }; out.append(t); out += l }
    if !look.modes.isEmpty { out += [SideLine(), Setting.head("Variable modes")]
      for (s, now) in look.modes { let d = Dropdown(help: s.name); d.items = s.modes.indices.map { e.modes.title(s, $0) }; d.index = s.modes.firstIndex { $0.id == now } ?? 0; d.pick = { [weak self] in self?.set(.mode(s.id, s.modes[$0].id)) }; out.append(Setting(s.name, d, wide: 200)) } }
    return out }

  // MARK: Putting it in
  private func insert(at p: CGPoint? = nil) { guard let e = editor else { return }; let t = trial; SideWindow.current?.close(); e.browser.library.used(part); e.place(t, at: p) }
  /// Follows the picture from the window to the page. Escape puts it back.
  private func pull(_ from: NSEvent) {
    guard let e = editor, let w = from.window, let host = e.window.contentView, let first = Optional(w.convertPoint(toScreen: from.locationInWindow)) else { return }; var held: NSImageView?; Tooltip.hide(); defer { held?.removeFromSuperview(); stage.held = false }
    while let q = w.nextEvent(matching: [.leftMouseDragged, .leftMouseUp, .keyDown]) {
      if q.type == .keyDown { if q.keyCode == 53 { return }; continue }
      let s = (q.window ?? w).convertPoint(toScreen: q.locationInWindow), p = e.window.convertPoint(fromScreen: s)
      if held == nil, q.type == .leftMouseDragged, hypot(s.x - first.x, s.y - first.y) > 4 { let v = NSImageView(frame: NSRect(x: 0, y: 0, width: 96, height: 96)); v.imageScaling = .scaleProportionallyUpOrDown; v.alphaValue = 0.85; v.image = stage.image.map { NSImage(cgImage: $0, size: NSSize(width: $0.width, height: $0.height)) }; host.addSubview(v); held = v; stage.held = true }
      if let v = held { let o = host.convert(p, from: nil); v.setFrameOrigin(NSPoint(x: o.x - 48, y: o.y - 48)) }
      if q.type == .leftMouseUp { guard held != nil else { return }; held?.removeFromSuperview(); let c = e.canvas, at = c.convert(p, from: nil)
        guard c.bounds.contains(at), !w.frame.contains(s), host.hitTest(host.superview?.convert(p, from: nil) ?? p).map({ $0 === c || $0.isDescendant(of: c) }) != false else { return }; insert(at: CGPoint(x: c.origin.x + at.x / c.zoom, y: c.origin.y + at.y / c.zoom)); return } } }
}

/// The large picture. It can be dragged onto the page.
final class PartStage: NSView {
  var image: CGImage? { didSet { needsDisplay = true } }
  var name = "" { didSet { setAccessibilityLabel("Preview of \(name)") } }
  var held = false { didSet { needsDisplay = true } }
  var drag: (NSEvent) -> Void = { _ in }
  init() { super.init(frame: .zero); setAccessibilityElement(true); setAccessibilityRole(.image); toolTip = "Drag it onto the page" }
  required init?(coder: NSCoder) { nil }
  override var intrinsicContentSize: NSSize { NSSize(width: NSView.noIntrinsicMetric, height: 200) }
  override func resetCursorRects() { addCursorRect(bounds, cursor: .openHand) }
  override func acceptsFirstMouse(for e: NSEvent?) -> Bool { true }
  override func mouseDown(with e: NSEvent) { drag(e) }
  override func viewDidChangeEffectiveAppearance() { super.viewDidChangeEffectiveAppearance(); needsDisplay = true }
  override func draw(_ r: NSRect) {
    NSBezierPath(roundedRect: bounds, xRadius: UI.radius, yRadius: UI.radius).addClip(); UI.ground.setFill(); bounds.fill(); guard let image, let c = NSGraphicsContext.current else { return }
    let k = window?.backingScaleFactor ?? 2, z = NSSize(width: CGFloat(image.width) / k, height: CGFloat(image.height) / k); c.imageInterpolation = .high
    c.cgContext.setAlpha(held ? 0.4 : 1); c.cgContext.draw(image, in: NSRect(x: (bounds.midX - z.width / 2).rounded(), y: (bounds.midY - z.height / 2).rounded(), width: z.width, height: z.height)) }
}

extension Editor {
  /// Opens the window about a component beside its row, or closes it when it is that one that is open.
  func tell(part c: Library.Component, from v: NSView, spot: NSRect) {
    guard let g = engine, ready else { return }; let key = PartDesk.key(c.node); if let w = SideWindow.current, w.aside.key == key { w.close(); return }
    let d = PartDesk(self, g, c.node); guard d.read(), let name = d.about?.name else { say(Refusal("This component isn't there any more")); return }
    var a = Aside(key, name, from: v) { d.rows() }; a.spot = spot; a.wide = PartDesk.wide; a.beside = browser.library
    a.more = { [weak self] in Button("", icon: "scope", .ghost, help: "Go to main component") { SideWindow.current?.close(); self?.browser.library.go(c.node) } }
    SideWindow.open(a, self); d.findModes() }
}
