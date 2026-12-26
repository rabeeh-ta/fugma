import AppKit
import FigCodec

/// The inline preview: the prototype in a small window over the canvas, while the design is there to be worked on. What is changed there shows here at once.
/// https://help.figma.com/hc/en-us/articles/360040318013 (Preview a prototype)
final class Preview: FloatingCard {
  static let bar: CGFloat = 40, least = NSSize(width: 240, height: 200), gap: CGFloat = 12, reach: CGFloat = 5
  /// Around a device there is a little room.
  static let air: CGFloat = 12
  /// How it was last, while the app runs: its size, how far it is from the upper right corner of the canvas, and what the menu says.
  private static var size: NSSize?, off = CGSize(width: gap, height: gap), follows = false, shaped = true, framed = true, way = PlayScale.width
  private(set) var player: Player!; private unowned let editor: Editor; private let engine: Engine; private weak var canvas: Canvas?
  private let clip = NSView(), head = PreviewHead(), name = NSTextField(labelWithString: ""); private var back: Button!, on: Button!, more: Button!, turn = -1, leading = false, clock: Timer?, watch: NSObjectProtocol?
  /// Buttons at the top, from the left to the right.
  private(set) var buttons: [Button] = []

  init?(_ e: Editor, from i: Int, in root: NSView) {
    guard let g = e.engine else { return nil }; editor = e; engine = g; canvas = e.canvas; super.init(); setAccessibilityElement(true); setAccessibilityRole(.group); setAccessibilityLabel("Preview")
    back = Button("", icon: "chevron.left", .ghost, help: "Back (←)") { [weak self] in self?.player.goBack() }; on = Button("", icon: "chevron.right", .ghost, help: "Forward (→)") { [weak self] in self?.player.goOn() }
    let again = Button("", icon: "arrow.counterclockwise", .ghost, help: "Restart (R)") { [weak self] in self?.player.restart() }, full = Button("", icon: "arrow.up.right", .ghost, help: "Open in presentation view") { [weak self] in self?.present() }, shut = Button("", icon: "xmark", .ghost, help: "Close") { [weak self] in self?.close() }
    more = Button("", icon: "ellipsis", .ghost, help: "More options") { [weak self] in guard let self else { return }; MenuList.show(self.menuEntries(), from: self.more.bounds, in: self.more) }
    buttons = [back, on, again, more, full, shut]; name.font = UI.font(11, .medium); name.textColor = UI.ink; name.lineBreakMode = .byTruncatingMiddle; name.alignment = .center; name.setContentCompressionResistancePriority(.init(1), for: .horizontal); name.setContentHuggingPriority(.init(1), for: .horizontal)
    let left = NSStackView(views: [back, on, again]), right = NSStackView(views: [more, full, shut]); left.spacing = 4; right.spacing = 4; for s in [left, right] { s.setHuggingPriority(.required, for: .horizontal) }; head.card = self; clip.wantsLayer = true; clip.layer?.cornerRadius = 13; clip.layer?.cornerCurve = .continuous; clip.layer?.masksToBounds = true; addSubview(clip); addSubview(head)
    for v in [left, name, right] as [NSView] { v.translatesAutoresizingMaskIntoConstraints = false; head.addSubview(v); v.centerYAnchor.constraint(equalTo: head.centerYAnchor).isActive = true }
    NSLayoutConstraint.activate([left.leadingAnchor.constraint(equalTo: head.leadingAnchor, constant: 8), right.trailingAnchor.constraint(equalTo: head.trailingAnchor, constant: -8), name.leadingAnchor.constraint(equalTo: left.trailingAnchor, constant: 8), name.trailingAnchor.constraint(equalTo: right.leadingAnchor, constant: -8)])
    guard let p = make(i) else { return nil }; player = p; root.addSubview(self); seat(Self.size ?? usual); lay(); start(p)
    // Another window with this file, or an agent, changes the design too.
    turn = g.scene.doc.turn; let t = Timer(timeInterval: 0.25, repeats: true) { [weak self] _ in self?.look() }; RunLoop.main.add(t, forMode: .common); clock = t
    watch = NotificationCenter.default.addObserver(forName: NSView.frameDidChangeNotification, object: e.canvas, queue: .main) { [weak self] _ in guard let self else { return }; seat(Self.size ?? frame.size) } }

  // MARK: The prototype
  private func make(_ i: Int) -> Player? {
    guard let k = engine.sync({ engine.scene.climb(i)?.page }), let p = try? Player(engine, page: k, screen: i, starts: engine.sync { engine.scene.flows(k) }, inline: true) else { return nil }
    p.chrome = head; p.framed = Self.framed; if p.device == nil || Self.way == .responsive { p.scale = Self.way }; p.onArrive = { [weak self] in self?.arrived() }; p.onClose = { [weak self] in self?.gone() }; p.blocks = { [weak self] e in guard let self else { return false }; return pull != nil || edges(convert(e.locationInWindow, from: nil)) != nil }; return p }
  required init?(coder: NSCoder) { nil }
  private func start(_ p: Player) { p.layoutSubtreeIfNeeded(); p.begin(); arrived() }
  private func arrived() {
    guard let p = player, let s = p.now else { return }; name.stringValue = engine.sync { engine.scene.title(s.stage.index) }; name.toolTip = name.stringValue; back.isEnabled = p.canGoBack || p.starts.isEmpty; if shapes { seat(frame.size) }
    if Self.follows { lead() } }
  /// The canvas goes along with the prototype. What is selected by that isn't a frame somebody clicked.
  private func lead() { guard editor.ready, !leading, let i = player?.now.stage.index, editor.canvas.selected.map({ editor.linker.top($0).index }) != i else { return }; leading = true; defer { leading = false }; _ = editor.seek(i) }
  /// A frame was clicked on the canvas, or something in it: the prototype goes there, and starts again from there. In the frame that plays it goes on as it was.
  func chosen(_ n: Node?) {
    guard let n, !leading else { return }; let t = editor.linker.top(n); guard ["FRAME", "SYMBOL", "INSTANCE"].contains(t.p.type ?? ""), engine.sync({ engine.scene.playable(t.index) }) else { return }; show(t.index) }
  /// Plays from there, on whatever page that is.
  func show(_ i: Int) {
    guard let page = engine.sync({ engine.scene.climb(i)?.page }) else { return }; if engine.scene.pages[page] == player.ground { player.begin(at: i); if player.now.stage.index != i { player.restart(at: i) }; return }
    guard let p = make(i) else { return }; let old = player; old?.onClose = {}; player = p; old?.close(); lay(); start(p) }
  /// Something was changed. The editor is still in the middle of showing that, so the prototype follows right after it.
  func changed() { guard !due else { return }; due = true; DispatchQueue.main.async { [weak self] in guard let self else { return }; due = false; if superview != nil { edited() } } }
  private var due = false
  /// The design is another one now.
  func edited() {
    guard turn != engine.scene.doc.turn, player != nil else { return }; turn = engine.scene.doc.turn; if player.edited() { arrivedQuietly(); return }
    // The frame that played was deleted: another start, or nothing to play any more.
    guard let k = engine.scene.pages.firstIndex(of: player.ground), let i = engine.sync({ engine.scene.flows(k).first?.screen ?? engine.scene.screens(player.ground).first { engine.scene.stands($0) } }) else { close(); return }; player.restart(at: i) }
  private func arrivedQuietly() { let t = engine.sync { engine.scene.title(player.now.stage.index) }; if name.stringValue != t { name.stringValue = t; name.toolTip = t }; if player.device == nil, shapes { seat(frame.size) } }
  private func look() { if editor.engine !== engine { close() } else { edited() } }

  // MARK: Keys
  /// Only when it was used last. Then nothing reaches the design, except the shortcuts of the app.
  var hasKeys: Bool { (window?.firstResponder as? NSView)?.isDescendant(of: self) == true }
  func takes(_ e: NSEvent) -> Bool { player.takes(e) }
  func close() { player.close() }
  private func gone() { let had = hasKeys || window?.firstResponder === window; clock?.invalidate(); clock = nil; if let w = watch { NotificationCenter.default.removeObserver(w) }; watch = nil; removeFromSuperview(); editor.browser.preview = nil; if had { editor.window.makeFirstResponder(editor.canvas) } }
  private func present() { let i = player.now.stage.index; close(); editor.browser.start(playing: i) }

  // MARK: The menu
  func menuEntries() -> [MenuEntry] {
    let p = player!, d = p.device != nil; func way(_ s: PlayScale) -> MenuEntry { MenuEntry(s.name, checked: p.scale == s) { [weak self] in self?.pick(s) } }
    var l = d ? [MenuEntry(PlayScale.responsive.name, checked: p.scale == .responsive) { [weak self] in self?.pick(p.scale == .responsive ? .actual : .responsive) }] : [way(.width), way(.responsive)]
    l += [.separator, MenuEntry("Follow prototype", checked: Self.follows) { [weak self] in Self.follows.toggle(); if Self.follows { self?.lead() } }, .separator, MenuEntry(d ? "Resize device to 100%" : "Resize window to 100%") { [weak self] in self?.whole() }]
    if d { l.append(MenuEntry("Show device frame", checked: p.framed) { [weak self] in guard let self else { return }; Self.framed.toggle(); player.change { self.player.framed = Self.framed } }) } else { l.append(MenuEntry("Respect aspect ratio", checked: Self.shaped) { [weak self] in Self.shaped.toggle(); if let self { self.seat(self.frame.size) } }) }
    return l }
  private func pick(_ s: PlayScale) { Self.way = s == .actual ? .width : s; player.pick(s); if shapes { seat(frame.size) } }

  // MARK: Size and place
  /// Whether the window has the shape of the frame that plays. A frame that follows the window has none of its own.
  private var shapes: Bool { Self.shaped && player.device == nil && player.scale != .responsive }
  /// What is shown at its own size: the frame, or the device with some room around it.
  private var own: CGSize { if let d = player.device { let rim = player.framed ? d.rim : 0; return CGSize(width: d.size.width + 2 * (rim + Self.air), height: d.size.height + 2 * (rim + Self.air)) }
    let n = player.now.stage; return n.room != nil ? engine.sync { engine.scene.screenSize(n.index) } : n.size }
  private var usual: NSSize { let z = own, k = min(1, 400 / z.width, 560 / z.height); return NSSize(width: z.width * k, height: z.height * k + Self.bar) }
  private func whole() { let z = own; seat(NSSize(width: z.width, height: z.height + Self.bar), exact: true); Self.size = frame.size }
  private var room: NSRect { guard let c = canvas, let r = superview else { return .zero }; return c.convert(c.bounds, to: r).insetBy(dx: Self.gap, dy: Self.gap) }
  private var down: Bool { superview?.isFlipped == true }
  /// Gives it this size, as far as the canvas has room, and keeps it where it is from the upper right corner.
  private func seat(_ want: NSSize, exact: Bool = false) {
    let r = room; guard r.width > 100, r.height > 100 else { return }; let z = shaped(want, in: r.size, exact); let x = min(max(r.maxX + Self.gap - Self.off.width - z.width, r.minX), r.maxX - z.width), top = min(max(Self.off.height - Self.gap, 0), r.height - z.height)
    put(NSRect(x: x.rounded(), y: (down ? r.minY + top : r.maxY - top - z.height).rounded(), width: z.width, height: z.height)) }
  private func shaped(_ want: NSSize, in r: CGSize, _ exact: Bool = false) -> NSSize {
    var z = NSSize(width: min(max(want.width, Self.least.width), r.width), height: want.height); let s = own; if shapes || exact && player.device == nil, s.width > 0 { z.height = z.width * s.height / s.width + Self.bar }
    z.height = min(max(z.height, Self.least.height), r.height); return NSSize(width: z.width.rounded(), height: z.height.rounded()) }
  private func put(_ f: NSRect) { guard f != frame else { return }; frame = f; lay() }
  private func lay() { head.frame = NSRect(x: 0, y: 0, width: bounds.width, height: Self.bar); clip.frame = bounds; player.frame = NSRect(x: 0, y: clip.isFlipped ? Self.bar : 0, width: bounds.width, height: max(bounds.height - Self.bar, 1)); if player.superview !== clip { clip.addSubview(player) }; needsDisplay = true; window?.invalidateCursorRects(for: self) }
  func covers(_ p: NSPoint) -> Bool { superview != nil && bounds.contains(convert(p, from: nil)) }

  /// Which edges are under a point: -1 left or top, 1 right or bottom.
  private func edges(_ p: NSPoint) -> (x: Int, y: Int)? { guard bounds.contains(p) else { return nil }; let r = Self.reach, c = r * 2.5, x = p.x < r ? -1 : p.x > bounds.width - r ? 1 : 0, y = p.y < r ? -1 : p.y > bounds.height - r ? 1 : 0; guard x != 0 || y != 0 else { return nil }
    // Near a corner both.
    return (x != 0 ? x : p.x < c ? -1 : p.x > bounds.width - c ? 1 : 0, y != 0 ? y : p.y < c ? -1 : p.y > bounds.height - c ? 1 : 0) }
  override func hitTest(_ p: NSPoint) -> NSView? { let q = superview.map { convert(p, from: $0) } ?? p; return edges(q) != nil ? self : super.hitTest(p) }
  override func resetCursorRects() {
    super.resetCursorRects(); let r = Self.reach, c = r * 2.5, w = bounds.width, h = bounds.height
    // 0 to 2 from the left and from the top, as for the corners of a selection.
    func add(_ x: Int, _ y: Int, _ f: NSRect) { addCursorRect(f, cursor: Arranger.cursor(1 + x + y * 3)) }
    add(0, 1, NSRect(x: 0, y: c, width: r, height: h - 2 * c)); add(2, 1, NSRect(x: w - r, y: c, width: r, height: h - 2 * c)); add(1, 0, NSRect(x: c, y: 0, width: w - 2 * c, height: r)); add(1, 2, NSRect(x: c, y: h - r, width: w - 2 * c, height: r))
    for (x, y) in [(0, 0), (2, 0), (0, 2), (2, 2)] { add(x, y, NSRect(x: x == 0 ? 0 : w - c, y: y == 0 ? 0 : h - r, width: c, height: r)); add(x, y, NSRect(x: x == 0 ? 0 : w - r, y: y == 0 ? 0 : h - c, width: r, height: c)) } }
  private var pull: (x: Int, y: Int, from: NSPoint, was: NSRect)?
  override func mouseDown(with e: NSEvent) { guard let k = edges(convert(e.locationInWindow, from: nil)) else { return }; pull = (k.x, k.y, e.locationInWindow, frame) }
  override func mouseDragged(with e: NSEvent) { guard let q = pull else { return }; stretch(q.x, q.y, CGSize(width: (e.locationInWindow.x - q.from.x) / UI.scale, height: (q.from.y - e.locationInWindow.y) / UI.scale), from: q.was, even: e.modifierFlags.contains(.shift)) }
  override func mouseUp(with e: NSEvent) { pull = nil }
  /// `by`: how far the pointer went to the right and down. The edges on the other side stay where they are.
  func stretch(_ x: Int, _ y: Int, _ by: CGSize, from was: NSRect, even: Bool) {
    let r = room, top = down ? was.minY - r.minY : r.maxY - was.maxY; var z = NSSize(width: was.width + by.width * CGFloat(x), height: was.height + by.height * CGFloat(y)); let shape = shapes
    // As far as there is room on that side.
    let wide = x < 0 ? was.maxX - r.minX : r.maxX - was.minX, tall = y < 0 ? top + was.height : r.height - top, k = shape ? own.width / max(own.height, 1) : was.width / max(was.height - Self.bar, 1)
    if shape || even { if x == 0 { z.width = (z.height - Self.bar) * k } else if y != 0, !shape, abs(by.height) * k > abs(by.width) { z.width = (z.height - Self.bar) * k } }
    z.width = min(max(z.width, Self.least.width), wide); if shape || even { z.height = z.width / max(k, 0.01) + Self.bar }; z.height = min(max(z.height, Self.least.height), tall); z = NSSize(width: z.width.rounded(), height: z.height.rounded())
    let left = x < 0 ? was.maxX - z.width : was.minX, t = y < 0 ? top + was.height - z.height : top; Self.size = z; put(NSRect(x: left, y: down ? r.minY + t : r.maxY - t - z.height, width: z.width, height: z.height)); note() }
  /// Its top was pulled: it goes along, within the canvas.
  func carry(_ by: CGSize, from was: NSRect) { let r = room; put(NSRect(x: min(max(was.minX + by.width, r.minX), r.maxX - was.width).rounded(), y: min(max(was.minY + (down ? by.height : -by.height), r.minY), r.maxY - was.height).rounded(), width: was.width, height: was.height)); note() }
  private func note() { let r = room; Self.off = CGSize(width: r.maxX + Self.gap - frame.maxX, height: (down ? frame.minY - r.minY : r.maxY - frame.maxY) + Self.gap) }
}

/// The top of the preview. It is pulled by it.
final class PreviewHead: NSView {
  weak var card: Preview?; private var from: (at: NSPoint, was: NSRect)?
  override var isFlipped: Bool { true }
  override func draw(_ r: NSRect) { UI.line.setFill(); NSRect(x: 0, y: bounds.height - 1, width: bounds.width, height: 1).fill() }
  override func mouseDown(with e: NSEvent) { if let c = card { from = (e.locationInWindow, c.frame) } }
  override func mouseDragged(with e: NSEvent) { if let f = from { card?.carry(CGSize(width: (e.locationInWindow.x - f.at.x) / UI.scale, height: (f.at.y - e.locationInWindow.y) / UI.scale), from: f.was) } }
  override func mouseUp(with e: NSEvent) { from = nil }
}

extension Browser {
  /// Opens the small window, or closes it. It starts at the selected frame, or where the designer lets the prototype start.
  @objc func previewPrototype() { if let p = preview { p.close() } else { preview(from: nil) } }
  func preview(from i: Int?) {
    guard player == nil, showing == nil, editor.ready, let r = editor.root, session?.problem == nil, let i = i ?? startScreen() else { if player == nil, showing == nil, editor.ready, let r = editor.root { Toast.show("There are no screens on this page to play", .info, in: r) } else if player == nil { NSSound.beep() }; return }
    if let p = preview { p.show(i); return }; Popup.current?.close(); Tooltip.hide(); editor.endTrial(); preview = Preview(editor, from: i, in: r) }
}
