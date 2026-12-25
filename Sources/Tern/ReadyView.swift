import AppKit
import FigCodec

/// All designs with a status, over all pages, in place of the canvas: to filter, to sort, and to go to.
final class ReadyView: NSView {
  private unowned let board: ReadyBoard, editor: Editor; private let scroll = PanelScroll(), doc = TopView(), filter = Segmented([.init("All"), .init("Ready"), .init("Completed")], index: 0, help: "Which designs to list"), order = Dropdown(help: "Sort by"), none = label("", 11, UI.dim)
  private(set) var shown: [Scene.Marked] = []; private var cards: [Int: ReadyCard] = [:], across = 1, wide: CGFloat = 240, watch: NSObjectProtocol?; private let photos: DesignPhotos
  /// Milliseconds the slowest picture took, for the test driver.
  var drawn: Double { photos.slowest }
  static let tall: CGFloat = 236, gap: CGFloat = 16, edge: CGFloat = 24, head: CGFloat = 88, photo: CGFloat = 164
  override var isFlipped: Bool { true }
  override var acceptsFirstResponder: Bool { true }
  init(_ b: ReadyBoard, _ e: Editor) {
    board = b; editor = e; photos = DesignPhotos(e.engine); super.init(frame: .zero); fill(UI.panel); setAccessibilityElement(true); setAccessibilityRole(.group); setAccessibilityLabel("Ready for dev")
    let title = label("Ready for dev", 15, UI.ink, .semibold), quit = Button("", icon: "xmark", .ghost, help: "Close (Esc)") { [weak b] in b?.close() }
    filter.tabs = true; order.items = ["Recent activity", "Pages", "Name (A-Z)"]; filter.index = min(max(Share.store.integer(forKey: "readyFilter"), 0), 2); order.index = min(max(Share.store.integer(forKey: "readyOrder"), 0), 2)
    filter.pick = { [weak self] i in self?.filter.index = i; Share.store.set(i, forKey: "readyFilter"); self?.fill(); self?.doc.scroll(.zero) }; order.pick = { [weak self] i in Share.store.set(i, forKey: "readyOrder"); self?.fill(); self?.doc.scroll(.zero) }
    scroll.documentView = doc; scroll.hasVerticalScroller = true; scroll.verticalScroller = SlimScroller(); scroll.scrollerStyle = .overlay; scroll.drawsBackground = false; scroll.automaticallyAdjustsContentInsets = false
    for v in [title, quit, filter, order, scroll, none] as [NSView] { v.translatesAutoresizingMaskIntoConstraints = false; addSubview(v) }
    NSLayoutConstraint.activate([title.leadingAnchor.constraint(equalTo: leadingAnchor, constant: Self.edge), title.topAnchor.constraint(equalTo: topAnchor, constant: 16), quit.centerYAnchor.constraint(equalTo: title.centerYAnchor), quit.trailingAnchor.constraint(equalTo: trailingAnchor, constant: -16), quit.widthAnchor.constraint(equalToConstant: 24),
      filter.leadingAnchor.constraint(equalTo: leadingAnchor, constant: Self.edge - 8), filter.topAnchor.constraint(equalTo: topAnchor, constant: 48), order.centerYAnchor.constraint(equalTo: filter.centerYAnchor), order.trailingAnchor.constraint(equalTo: trailingAnchor, constant: -Self.edge), order.widthAnchor.constraint(equalToConstant: 136),
      scroll.topAnchor.constraint(equalTo: topAnchor, constant: Self.head), scroll.leadingAnchor.constraint(equalTo: leadingAnchor), scroll.trailingAnchor.constraint(equalTo: trailingAnchor), scroll.bottomAnchor.constraint(equalTo: bottomAnchor), none.centerXAnchor.constraint(equalTo: centerXAnchor), none.topAnchor.constraint(equalTo: scroll.topAnchor, constant: 64)])
    photos.arrived = { [weak self] i, im in self?.cards[i]?.face.picture = im }
    scroll.contentView.postsBoundsChangedNotifications = true; watch = NotificationCenter.default.addObserver(forName: NSView.boundsDidChangeNotification, object: scroll.contentView, queue: .main) { [weak self] _ in self?.arrange() } }
  required init?(coder: NSCoder) { nil }
  func stop() { watch.map(NotificationCenter.default.removeObserver); watch = nil; photos.stop() }
  deinit { stop() }

  /// Lists what the filter lets through, in the chosen order. What was drawn already stays.
  func fill() {
    let l = board.list.enumerated().filter { [true, $0.element.mark.status == .ready, $0.element.mark.status == .done][filter.index ?? 0] }
    // What says nothing of when it happened comes last.
    shown = (order.index == 1 ? l : l.sorted { a, b in if order.index == 0 { let x = a.element.mark.time ?? .distantPast, y = b.element.mark.time ?? .distantPast; return x == y ? a.offset < b.offset : x > y }; let c = a.element.name.localizedStandardCompare(b.element.name); return c == .orderedSame ? a.offset < b.offset : c == .orderedAscending }).map(\.element)
    none.isHidden = !shown.isEmpty; none.stringValue = filter.index == 2 ? "Nothing is completed yet" : "Nothing is ready for dev"; let at = focusedCard; photos.renew(editor.revision)
    let stay = Dictionary(shown.map { ($0.index, $0) }) { a, _ in a }; for (k, c) in cards { if let m = stay[k] { c.show(m, page(m)) } else { c.removeFromSuperview(); cards[k] = nil } }; place(); if let at, cards[at] == nil { window?.makeFirstResponder(self) } }
  private func page(_ m: Scene.Marked) -> String { editor.pages.items.indices.contains(m.page) ? editor.pages.items[m.page] : "" }
  override func layout() { super.layout(); place() }
  private func place() {
    let w = scroll.contentView.bounds.width; guard w > 0 else { return }; across = max(1, Int((w - Self.edge * 2 + Self.gap) / (240 + Self.gap))); wide = ((w - Self.edge * 2 + Self.gap) / CGFloat(across) - Self.gap).rounded(.down)
    let rows = (shown.count + across - 1) / across, z = NSSize(width: w, height: max(CGFloat(rows) * (Self.tall + Self.gap) + Self.edge, scroll.contentView.bounds.height)); if doc.frame.size != z { doc.setFrameSize(z) }; arrange() }
  private func spot(_ i: Int) -> NSRect { NSRect(x: Self.edge + CGFloat(i % across) * (wide + Self.gap), y: 4 + CGFloat(i / across) * (Self.tall + Self.gap), width: wide, height: Self.tall) }
  /// Only the cards in view exist, and the one with the keyboard. The page being drawn first is the one that is seen.
  private func arrange() {
    let r = scroll.contentView.bounds.insetBy(dx: 0, dy: -Self.tall), at = focusedCard; var keep = Set<Int>(), seen: [Int] = []
    let first = max(0, Int(r.minY / (Self.tall + Self.gap)) * across), last = min(shown.count, (Int(r.maxY / (Self.tall + Self.gap)) + 1) * across)
    for i in shown.indices where i >= first && i < last || shown[i].index == at {
      let m = shown[i], f = spot(i); keep.insert(m.index); if f.intersects(scroll.contentView.bounds) { seen.insert(m.index, at: seen.count) }
      let c = cards[m.index] ?? { let c = ReadyCard(open: { [weak self] m in self?.editor.focusBoard.open(m.index, page: m.page, from: .list) }, status: { [weak self] m, v in self?.board.status(m, v) }, step: { [weak self] m, d in self?.step(m, d) }); cards[m.index] = c; c.show(m, page(m)); c.face.picture = photos.known(m.index); doc.addSubview(c); return c }()
      if c.frame != f { c.frame = f } }
    for (k, c) in cards where !keep.contains(k) { c.removeFromSuperview(); cards[k] = nil }
    // Tab goes in the order they are read.
    let l = shown.compactMap { cards[$0.index] }; if !doc.subviews.elementsEqual(l, by: ===) { let was = window?.firstResponder; doc.order(l); if let v = was as? NSView, v !== window?.firstResponder, v.isDescendant(of: doc) { window?.makeFirstResponder(v) } }; photos.want(seen, in: CGSize(width: wide - 24, height: Self.photo - 24), density) }
  private var focusedCard: Int? { guard let v = window?.firstResponder as? NSView, v.isDescendant(of: doc) else { return nil }; return cards.first { v.isDescendant(of: $0.value) }?.key }
  /// The arrow keys: left and right, or a row up and down.
  private func step(_ m: Scene.Marked?, _ d: (x: Int, y: Int)) {
    guard !shown.isEmpty else { return }; let i = m.flatMap { m in shown.firstIndex { $0.index == m.index } }, to = i.map { $0 + d.x + d.y * across } ?? 0; guard shown.indices.contains(to) else { return }
    doc.scrollToVisible(spot(to).insetBy(dx: 0, dy: -Self.gap)); arrange(); if let c = cards[shown[to].index] { window?.makeFirstResponder(c.face) } }

  /// Keys while the list is open. Those of the canvas behind it do nothing.
  func takes(_ e: NSEvent) -> Bool {
    let f = e.modifierFlags.intersection([.command, .option, .control, .shift]); if e.keyCode == 53 { board.close(); return true }
    if f == .shift, e.charactersIgnoringModifiers?.lowercased() == "d" { editor.handover.toggle(); return true }; if f.contains(.control) { return editor.browser.key(e) }
    // Copy, paste and the like are meant for layers, and there are none to see here.
    if f.contains(.command) { return editor.isForLayers(e) || editor.key(e) }
    if window?.firstResponder === self, Self.arrows[e.keyCode] != nil { step(nil, (0, 0)); return true }
    return !([36, 48, 49, 76].contains(e.keyCode) || Self.arrows[e.keyCode] != nil) }
  static let arrows: [UInt16: (x: Int, y: Int)] = [123: (-1, 0), 124: (1, 0), 125: (0, 1), 126: (0, -1)]
  // Nothing behind it gets the pointer.
  override func mouseDown(with e: NSEvent) { window?.makeFirstResponder(self) }
  override func rightMouseDown(with e: NSEvent) {}
  override func scrollWheel(with e: NSEvent) {}
  override func magnify(with e: NSEvent) {}
  override func resetCursorRects() { addCursorRect(bounds, cursor: .arrow) }
}
private extension NSView { func order(_ l: [NSView]) { for (i, v) in l.enumerated() where i >= subviews.count || subviews[i] !== v { if i == 0 { addSubview(v, positioned: .below, relativeTo: nil) } else { addSubview(v, positioned: .above, relativeTo: l[i - 1]) } } } }

/// One design: its picture with its status in the corner, its name, and where and when.
final class ReadyCard: NSView {
  let face: ReadyFace, badge: StatusTag; private var m: Scene.Marked!
  override var isFlipped: Bool { true }
  init(open: @escaping (Scene.Marked) -> Void, status: @escaping (Scene.Marked, NSView) -> Void, step: @escaping (Scene.Marked, (x: Int, y: Int)) -> Void) {
    weak var me: ReadyCard?; face = ReadyFace({ me.map { open($0.m) } }) { d in me.map { step($0.m, d) } }; badge = StatusTag { t in me.map { status($0.m, t) } }; badge.keyed = true; super.init(frame: .zero); me = self; setAccessibilityElement(false); addSubview(face); addSubview(badge) }
  required init?(coder: NSCoder) { nil }
  func show(_ m: Scene.Marked, _ page: String) { self.m = m; badge.show(m.mark.status, true); face.show(m, page); needsLayout = true }
  override func layout() { super.layout(); face.frame = bounds; let w = StatusTag.width(m.mark.status, true); badge.frame = NSRect(x: bounds.width - w - 8, y: 8, width: w, height: 16) }
}

final class ReadyFace: Control {
  private let run: () -> Void, step: ((x: Int, y: Int)) -> Void; private var name = "", place = "", note = ""; var picture: CGImage? { didSet { if picture !== oldValue { needsDisplay = true } } }
  init(_ f: @escaping () -> Void, _ s: @escaping ((x: Int, y: Int)) -> Void) { run = f; step = s; super.init(frame: .zero); setAccessibilityElement(true); setAccessibilityRole(.button) }
  required init?(coder: NSCoder) { nil }
  private static let ago: RelativeDateTimeFormatter = { let f = RelativeDateTimeFormatter(); f.dateTimeStyle = .named; return f }()
  func show(_ m: Scene.Marked, _ page: String) {
    // A clock that ran ahead says "now", not "in 5 minutes".
    let when = m.mark.time.map { t in -t.timeIntervalSinceNow < 60 ? "just now" : Self.ago.localizedString(for: t, relativeTo: Date()) }; name = m.name.split(whereSeparator: \.isNewline).joined(separator: " "); place = [page, when.map { "Updated " + $0 }].compactMap { $0 }.filter { !$0.isEmpty }.joined(separator: " · ")
    note = m.mark.note.split(whereSeparator: \.isNewline).joined(separator: " "); toolTip = m.mark.note.isEmpty ? "Open “\(name)” in focus view" : m.mark.note; setAccessibilityLabel([name, Editor.words(m.mark.status), place, note].filter { !$0.isEmpty }.joined(separator: ", ")); needsDisplay = true }
  override var acceptsFirstResponder: Bool { takesFocus }
  override func draw(_ r: NSRect) {
    let q = NSRect(x: 0.5, y: 0.5, width: bounds.width - 1, height: ReadyView.photo - 1), p = NSBezierPath(roundedRect: q, xRadius: 8, yRadius: 8); (pressed ? UI.raisedDown : hovering ? UI.raisedHover : UI.raised).setFill(); p.fill(); (focused ? UI.brand : hovering || pressed ? UI.lineHover : UI.line).setStroke(); p.lineWidth = focused ? 2 : 1; p.stroke()
    if let im = picture, let g = NSGraphicsContext.current?.cgContext { let b = q.insetBy(dx: 12, dy: 12), k = min(b.width / CGFloat(im.width), b.height / CGFloat(im.height), 1), z = CGSize(width: CGFloat(im.width) * k, height: CGFloat(im.height) * k)
      g.saveGState(); g.interpolationQuality = .high; g.translateBy(x: b.midX - z.width / 2, y: b.midY + z.height / 2); g.scaleBy(x: 1, y: -1); g.draw(im, in: CGRect(origin: .zero, size: z)); g.restoreGState() }
    write(name, UI.font(11, .semibold), UI.ink, in: NSRect(x: 0, y: ReadyView.photo + 8, width: bounds.width, height: 16)); write(place, UI.font(), UI.dim, in: NSRect(x: 0, y: ReadyView.photo + 26, width: bounds.width, height: 16)); if !note.isEmpty { write(note, UI.font(), UI.ink, in: NSRect(x: 0, y: ReadyView.photo + 44, width: bounds.width, height: 16)) } }
  override func resetCursorRects() { addCursorRect(bounds, cursor: .pointingHand) }
  override func mouseDown(with e: NSEvent) { settle(); if press(in: bounds, { pressed = $0 }) { run() } }
  override func keyDown(with e: NSEvent) { if [36, 49, 76].contains(e.keyCode) { run() } else if let d = ReadyView.arrows[e.keyCode] { step(d) } else { super.keyDown(with: e) } }
  override func accessibilityPerformPress() -> Bool { run(); return true }
}

/// Pictures of designs on any page, drawn one after the other beside the window, the ones in view first.
final class DesignPhotos {
  private let engine: Engine?, lock = NSLock(), kept = NSCache<NSNumber, CGImage>(); private var wanted: [Int] = [], busy = false, over = false, size = CGSize.zero, at = -1, fresh = Set<Int>(), bad = Set<Int>()
  var arrived: (Int, CGImage) -> Void = { _, _ in }; private(set) var slowest = 0.0
  init(_ e: Engine?) { engine = e; kept.countLimit = 80 }
  func known(_ i: Int) -> CGImage? { kept.object(forKey: i as NSNumber) }
  func stop() { lock.lock(); over = true; wanted = []; lock.unlock() }
  /// After a change every picture is drawn again. The old one stays until then.
  func renew(_ revision: Int) { guard at != revision else { return }; at = revision; lock.lock(); fresh = []; bad = []; lock.unlock() }
  /// Drawn at the last change and still kept, or not to be drawn at all.
  private func has(_ i: Int) -> Bool { bad.contains(i) || fresh.contains(i) && known(i) != nil }
  func want(_ l: [Int], in s: CGSize, _ k: CGFloat) {
    guard engine != nil, s.width > 0, s.height > 0 else { return }; lock.lock(); wanted = l.filter { !has($0) }; size = CGSize(width: s.width * k, height: s.height * k); let go = !busy && !over && !wanted.isEmpty; if go { busy = true }; lock.unlock(); if go { let t = Thread { [weak self] in self?.work() }; t.stackSize = 16 << 20; t.qualityOfService = .utility; t.start() } }     // deep designs need a deep stack
  private func isWanted(_ i: Int) -> Bool { lock.lock(); defer { lock.unlock() }; return !over && wanted.contains(i) }
  private func work() { while autoreleasepool(invoking: one) {} }
  /// Draws the next one that is wanted. False when there is none.
  private func one() -> Bool {
    guard let g = engine else { return false }
    lock.lock(); guard !over, let i = wanted.first else { busy = false; lock.unlock(); return false }; let z = size; lock.unlock(); var cut = false; let from = CACurrentMediaTime()
    let im: CGImage? = g.shared { pause in guard let s = try? g.scene.alone(i) else { return nil }; defer { withExtendedLifetime(s.page) {} }; return Painter(g.scene, g.archive).preview(s.design, ExportSpec(.png), in: z) { [weak self] in _ = pause(); cut = self?.isWanted(i) != true; return !cut } }
    // What was read of the design isn't kept. One scrolled away while it was drawn is asked for again when it comes back.
    g.shared { _ in g.scene.trim() }; lock.lock(); slowest = max(slowest, (CACurrentMediaTime() - from) * 1000); wanted.removeAll { $0 == i }; if !cut { if im == nil { bad.insert(i) } else { fresh.insert(i) } }; lock.unlock(); if !cut, let im { kept.setObject(im, forKey: i as NSNumber); DispatchQueue.main.async { [weak self] in self?.arrived(i, im) } }; return true }
}
