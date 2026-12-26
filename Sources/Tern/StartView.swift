import AppKit
import FigCodec

/// The first tab: the way back to the files. It looks like a tab and is chosen while they show.
final class HomeTab: Control {
  private let run: () -> Void; var chosen = false { didSet { needsDisplay = true; setAccessibilityValue(chosen) } }
  init(_ f: @escaping () -> Void) { run = f; super.init(frame: .zero); toolTip = "Home"; setAccessibilityElement(true); setAccessibilityRole(.button); setAccessibilityLabel("Home") }
  required init?(coder: NSCoder) { nil }
  override var intrinsicContentSize: NSSize { NSSize(width: 40, height: 38) }
  override var acceptsFirstResponder: Bool { takesFocus }
  override var mouseDownCanMoveWindow: Bool { false }
  override func draw(_ r: NSRect) {
    if chosen { UI.panel.setFill(); bounds.fill() } else if hovering || pressed || focused { let q = NSBezierPath(roundedRect: NSRect(x: bounds.midX - 12, y: bounds.midY - 12, width: 24, height: 24), xRadius: UI.radius, yRadius: UI.radius); (pressed ? UI.raisedDown : UI.raisedHover).setFill(); if hovering || pressed { q.fill() }; if focused { UI.brand.setStroke(); q.stroke() } }
    symbol(chosen ? "house.fill" : "house", 12, UI.ink)?.paint(in: bounds) }
  override func mouseDown(with e: NSEvent) { settle(); if press(in: bounds, { pressed = $0 }) { run() } }
  override func keyDown(with e: NSEvent) { if [36, 49].contains(e.keyCode) { run() } else { super.keyDown(with: e) } }
  override func accessibilityPerformPress() -> Bool { run(); return true }
}

/// A place in the list at the left of the files.
final class SideRow: Control {
  private let title: String, icon: String, run: () -> Void; var count = 0 { didSet { needsDisplay = true } }
  var chosen = false { didSet { needsDisplay = true; setAccessibilityValue(chosen) } }
  init(_ t: String, _ i: String, _ f: @escaping () -> Void) { title = t; icon = i; run = f; super.init(frame: .zero); setAccessibilityElement(true); setAccessibilityRole(.button); setAccessibilityLabel(t) }
  required init?(coder: NSCoder) { nil }
  override var acceptsFirstResponder: Bool { takesFocus }
  override func draw(_ r: NSRect) {
    let q = NSBezierPath(roundedRect: bounds.insetBy(dx: 0.5, dy: 0.5), xRadius: UI.radius, yRadius: UI.radius); if chosen || hovering || pressed { (chosen ? UI.tint : pressed ? UI.raisedHover : UI.raised).setFill(); q.fill() }; if focused { UI.brand.setStroke(); q.stroke() }
    symbol(icon, 12, UI.ink)?.paint(in: NSRect(x: 4, y: 0, width: 24, height: bounds.height)); write(title, UI.font(11, chosen ? .medium : .regular), UI.ink, in: NSRect(x: 36, y: 0, width: bounds.width - 72, height: bounds.height)); if count > 0 { write("\(count)", UI.font(11), UI.dim, in: NSRect(x: bounds.width - 40, y: 0, width: 32, height: bounds.height), .right) } }
  override func mouseDown(with e: NSEvent) { settle(); if press(in: bounds, { pressed = $0 }) { run() } }
  override func keyDown(with e: NSEvent) { if [36, 49].contains(e.keyCode) { run() } else { super.keyDown(with: e) } }
  override func accessibilityPerformPress() -> Bool { run(); return true }
}

/// The files: places at the left, and the designs of the chosen one as cards. Files can also be dropped anywhere on it.
final class StartView: NSView {
  var open: (URL) -> Void = { _ in }, browse: () -> Void = {}, create: () -> Void = {}, main: (MarkButton) -> Void = { _ in }
  /// Called when the list of recent designs has changed.
  var again: () -> Void = {}
  private static let side: CGFloat = 240, edge: CGFloat = 24, gap: CGFloat = 24
  /// Which place was open last, also after a file was opened and closed.
  private static var drafting = false
  private func tell(_ t: String) { if let v = window?.stage { Toast.show(t, .info, in: v) } }
  private func recents(_ l: [URL], _ told: String) {
    let was = Recent.all, again = again, host = window?.stage; Recent.put(l); again()
    if let v = host { Toast.show(told, .info, in: v, action: ("Undo", { Recent.put(was); again() })) } }
  private var over = false { didSet { needsDisplay = true; frameLine.isHidden = !over } }
  private let mark = MarkButton(), brand = label(appName, 13, UI.ink, .semibold), find = Field(icon: "magnifyingglass", numeric: false, help: "Search your files"), heading = label("Recents", 24, UI.ink, .semibold), roll = PanelScroll(), page = Sheet(), frameLine = NSView()
  private var rows: [SideRow] = [], new: Button!, old: Button!, parts: [(title: NSTextField?, cards: [FileCard])] = [], empty: NSStackView?, none = label("No files with that name.", 11, UI.dim), hint = label("You can also drop a .fig or .sketch file anywhere in this window.", 11, UI.dim)
  private let drafts = Drafts.waiting, files = Recent.all
  private final class Sheet: NSView { override var isFlipped: Bool { true } }
  override var isFlipped: Bool { true }
  override init(frame: NSRect) {
    super.init(frame: frame); wantsLayer = true; registerForDraggedTypes([.fileURL])
    old = Button("Open .fig file…", icon: "folder", .secondary, size: .large, help: "Open a design (⌘O)") { [weak self] in self?.browse() }; new = Button("New design", icon: "plus", .primary, size: .large, help: "Start with an empty page (⌘N)") { [weak self] in self?.create() }
    rows = [SideRow("Recents", "clock") { [weak self] in self?.go(false) }, SideRow("Drafts", "doc") { [weak self] in self?.go(true) }]; rows[1].count = drafts.count; rows[1].toolTip = "New designs that are not saved yet"
    find.placeholder = "Search files"; find.typed = { [weak self] _ in self?.fill() }; mark.open = { [weak self] in self?.main($0) }
    roll.documentView = page; roll.drawsBackground = false; roll.hasVerticalScroller = true; roll.verticalScroller = SlimScroller(); roll.scrollerStyle = .overlay; roll.automaticallyAdjustsContentInsets = false
    frameLine.wantsLayer = true; frameLine.layer?.borderWidth = 2; frameLine.isHidden = true; if drafts.isEmpty { Self.drafting = false }
    for v in [mark, brand, find] + rows + [heading, new, old, roll, frameLine] as [NSView] { addSubview(v) }; go(Self.drafting) }
  required init?(coder: NSCoder) { nil }
  private func go(_ d: Bool) { Self.drafting = d; rows[0].chosen = !d; rows[1].chosen = d; heading.stringValue = d ? "Drafts" : "Recents"; find.value = ""; fill() }
  private func card(_ u: URL, draft: Bool, _ left: Bool) -> FileCard {
    let c = FileCard(u, left: left) { [weak self] in self?.open(u) }; if draft { return c }
    // One that is open is renamed through its tab, so that the design goes along. Work that isn't exported yet belongs to the file under its name.
    let title = u.deletingPathExtension().lastPathComponent
    c.rename = { [weak self] n in
      if let e = Desk.editors.first(where: { $0.browser.session?.url.path == u.path }) { e.rename(file: n); self?.again(); return }; if Desk.sessions.contains(where: { $0.session.url.path == u.path }) { self?.tell("“\(title)” is open in a tab. Rename it there"); return }
      if SavedWork.designs[u.path] != nil { self?.tell("“\(title)” has changes that aren’t exported yet. Open it and rename it there"); return }
      do { let to = try FileActions.move(u, n); Recent.put(Recent.stored.map { $0.path == u.path ? to : $0 }); self?.again() } catch { self?.tell((error as? Refusal)?.message ?? error.localizedDescription) } }
    c.duplicate = { [weak self] in let to = FileActions.copyPlace(u); do { try FileManager.default.copyItem(at: u, to: to); self?.open(to) } catch { self?.tell(error.localizedDescription) } }
    c.forget = { [weak self] in self?.recents(Recent.all.filter { $0.path != u.path }, "Removed “\(u.deletingPathExtension().lastPathComponent)” from recents. The file is still there.") }
    if files.count > 1 { c.forgetAll = { [weak self] in self?.recents([], "Cleared the recent designs. The files are still there.") } }; return c }
  private var cards: [URL: FileCard] = [:]
  private func fill() {
    page.subviews.forEach { $0.removeFromSuperview() }; empty?.removeFromSuperview(); empty = nil; parts = []; let word = find.value.lowercased().trimmingCharacters(in: .whitespaces), left = SavedWork.designs, d = Self.drafting
    func some(_ l: [URL], _ title: String?, draft: Bool) { let c = l.filter { word.isEmpty || $0.deletingPathExtension().lastPathComponent.lowercased().contains(word) }.map { u -> FileCard in if let c = cards[u] { return c }; let c = card(u, draft: draft, !draft && left[u.path] != nil); cards[u] = c; return c }; if !c.isEmpty { parts.append((title.map { label($0, 13, UI.ink, .semibold) }, c)) } }
    if d { some(drafts, nil, draft: true) } else { some(drafts, "Not saved yet", draft: true); some(files, drafts.isEmpty ? nil : "Recently opened", draft: false) }
    for p in parts { if let t = p.title { page.addSubview(t) }; p.cards.forEach(page.addSubview) }
    if drafts.isEmpty && files.isEmpty || d && drafts.isEmpty { let t = label(d ? "No drafts" : "Drop a .fig or .sketch file here, or start a new design", 15, UI.ink, .semibold), e = label(d ? "New designs you haven't saved yet show up here." : "Your original is never changed. Edits are exported as a new file.", 11), s = NSStackView(views: [t, e]); s.orientation = .vertical; s.spacing = 8; empty = s; addSubview(s) }
    else if parts.isEmpty { page.addSubview(none) } else if word.isEmpty { page.addSubview(hint) }
    lay() }
  override func setFrameSize(_ s: NSSize) { super.setFrameSize(s); lay() }
  private func lay() {
    guard new != nil else { return }; let w = bounds.width, h = bounds.height, x0 = Self.side + 1; mark.frame = NSRect(x: 12, y: 12, width: 32, height: 32); brand.frame = NSRect(x: 52, y: 20, width: 160, height: 17); find.frame = NSRect(x: 16, y: 60, width: Self.side - 32, height: 24)
    for (i, r) in rows.enumerated() { r.frame = NSRect(x: 8, y: 100 + CGFloat(i) * 32, width: Self.side - 16, height: 28) }
    let a = new.intrinsicContentSize, b = old.intrinsicContentSize; old.frame = NSRect(x: w - Self.edge - b.width, y: 24, width: b.width, height: b.height); new.frame = NSRect(x: old.frame.minX - 8 - a.width, y: 24, width: a.width, height: a.height); heading.frame = NSRect(x: x0 + Self.edge, y: 24, width: max(new.frame.minX - x0 - Self.edge * 2, 0), height: 32)
    roll.frame = NSRect(x: x0, y: 72, width: max(w - x0, 0), height: max(h - 72, 0)); frameLine.frame = bounds
    let room = w - x0 - Self.edge * 2, n = max(1, Int((room + Self.gap) / (260 + Self.gap))), wide = min(((room - CGFloat(n - 1) * Self.gap) / CGFloat(n)).rounded(.down), 360), tall = FileCard.tall(wide); var y: CGFloat = 16
    for p in parts { if let t = p.title { t.frame = NSRect(x: Self.edge, y: y, width: room, height: 18); y += 34 }; for (i, c) in p.cards.enumerated() { c.frame = NSRect(x: Self.edge + CGFloat(i % n) * (wide + Self.gap), y: y + CGFloat(i / n) * (tall + Self.gap), width: wide, height: tall) }; y += CGFloat((p.cards.count + n - 1) / n) * (tall + Self.gap) + 8 }
    for t in [none, hint] where t.superview === page { t.frame = NSRect(x: Self.edge, y: y, width: room, height: 16); y += 40 }; page.frame = NSRect(x: 0, y: 0, width: roll.frame.width, height: max(y, roll.frame.height))
    if let e = empty { let z = e.fittingSize; e.frame = NSRect(x: x0 + ((w - x0 - z.width) / 2).rounded(), y: ((h - z.height) / 2).rounded(), width: z.width, height: z.height) } }
  override func draw(_ r: NSRect) { UI.panel.setFill(); bounds.fill(); UI.line.setFill(); NSRect(x: Self.side, y: 0, width: 1, height: bounds.height).fill() }
  
  override func viewDidChangeEffectiveAppearance() { super.viewDidChangeEffectiveAppearance(); needsDisplay = true }
  override func draggingEntered(_ s: NSDraggingInfo) -> NSDragOperation { over = !s.openable.isEmpty; frameLine.layer?.borderColor = effectiveAppearance.resolve(UI.brand).cgColor; return over ? .copy : [] }
  override func draggingExited(_ s: NSDraggingInfo?) { over = false }
  override func performDragOperation(_ s: NSDraggingInfo) -> Bool {
    over = false
    let l = s.openable; l.forEach(open); return !l.isEmpty }
}
