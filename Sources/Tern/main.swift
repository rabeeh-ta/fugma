import AppKit
import UniformTypeIdentifiers
import CryptoKit
import FigCodec

let figType = UTType(filenameExtension: "fig") ?? .data
func label(_ s: String, _ size: CGFloat = 12, _ c: NSColor = Look.dim, _ w: NSFont.Weight = .regular) -> NSTextField {
  let l = NSTextField(labelWithString: s); l.font = .systemFont(ofSize: size, weight: w); l.textColor = c; l.lineBreakMode = .byTruncatingTail; return l }

/// The last view of each file, shown immediately on reopening.
struct LastView: Codable { var page: Int, x, y, zoom: Double
  private static let lock = NSLock()
  private static var known: [String: (Date?, Any?, URL)] = [:]
  static func base(_ u: URL) -> URL? {
    guard let a = try? FileManager.default.attributesOfItem(atPath: u.path), let dir = FileManager.default.urls(for: .cachesDirectory, in: .userDomainMask).first?.appendingPathComponent("Tern") else { return nil }
    lock.lock(); defer { lock.unlock() }; if let k = known[u.path], k.0 == a[.modificationDate] as? Date, k.1 as? Int == a[.size] as? Int { return k.2 }
    try? FileManager.default.createDirectory(at: dir, withIntermediateDirectories: true)
    let key = "\(u.path)|\(a[.size] ?? 0)|\((a[.modificationDate] as? Date)?.timeIntervalSince1970 ?? 0)"
    let out = dir.appendingPathComponent(SHA256.hash(data: Data(key.utf8)).prefix(12).map { String(format: "%02x", $0) }.joined())
    known[u.path] = (a[.modificationDate] as? Date, a[.size] as? Int, out); return out
  }
}

/// Recent designs, newest first.
enum Recent {
  static var all: [URL] { (Share.store.stringArray(forKey: "recent") ?? []).map { URL(fileURLWithPath: $0) }.filter { FileManager.default.fileExists(atPath: $0.path) } }
  static func add(_ u: URL) { guard !Drafts.has(u) else { return }; Share.store.set(Array(([u.path] + all.map(\.path).filter { $0 != u.path }).prefix(8)), forKey: "recent") }
  static func put(_ l: [URL]) { Share.store.set(l.map(\.path), forKey: "recent") }
}
final class FileCard: Control {
  let url: URL, run: () -> Void; private var picture: NSImage?
  /// Takes it off the list of recent designs. The file stays where it is.
  var forget: (() -> Void)?, forgetAll: (() -> Void)?
  private var detail = ""
  /// `left`: changes to it are waiting to be saved or exported.
  init(_ u: URL, left: Bool = false, run: @escaping () -> Void) {
    url = u; self.run = run; super.init(frame: .zero); toolTip = u.path
    setAccessibilityElement(true); setAccessibilityRole(.button); setAccessibilityLabel("Open " + u.deletingPathExtension().lastPathComponent)
    if let v = try? u.resourceValues(forKeys: [.fileSizeKey, .contentModificationDateKey]) {
      let f = RelativeDateTimeFormatter(); f.dateTimeStyle = .named
      detail = [v.contentModificationDate.map { "Edited " + f.localizedString(for: min($0, Date()), relativeTo: Date()) }, v.fileSize.map { ByteCountFormatter.string(fromByteCount: Int64($0), countStyle: .file) }].compactMap { $0 }.joined(separator: "  ·  ") }
    if left { detail = "Has changes of yours, not in the file yet"; setAccessibilityHelp(detail) }
    DispatchQueue.global(qos: .userInitiated).async {
      if Drafts.has(u) { Self.drafted(u) { [weak self] im in self?.picture = im; self?.needsDisplay = true }; return }     // its file is still the empty page it started as
      let last = LastView.base(u).flatMap { try? Data(contentsOf: $0.appendingPathExtension("png")) }.flatMap(Self.unpacked)
      let im = last ?? (try? Archive(u).read("thumbnail.png")).flatMap { $0 }.flatMap(Self.unpacked)
      DispatchQueue.main.async { self.picture = im; self.needsDisplay = true } }
  }
  /// A new design as it was left, drawn from the work that waits for it. One at a time.
  private static let drawing = OperationQueue(); private static func drafted(_ u: URL, _ then: @escaping (NSImage?) -> Void) {
    drawing.maxConcurrentOperationCount = 1; drawing.addOperation { let done = DispatchSemaphore(value: 0), t = Thread { autoreleasepool { let im = SavedWork.picture(of: u, CGSize(width: 536, height: 300)); DispatchQueue.main.async { then(im.map { NSImage(cgImage: $0, size: NSSize(width: $0.width, height: $0.height)) }) } }; done.signal() }
      t.stackSize = 16 << 20; t.qualityOfService = .userInitiated; t.start(); done.wait() } }
  /// The picture, unpacked. Done away from the main thread, which would otherwise unpack a whole window while it draws the card.
  private static func unpacked(_ d: Data) -> NSImage? {
    guard let s = CGImageSourceCreateWithData(d as CFData, nil), let p = CGImageSourceCopyPropertiesAtIndex(s, 0, nil) as? [CFString: Any], let w = p[kCGImagePropertyPixelWidth] as? Double, let h = p[kCGImagePropertyPixelHeight] as? Double, w > 0, h > 0 else { return NSImage(data: d) }
    // Only as large as the card shows it on a sharp screen. A whole window takes 17 MB, and was made smaller again each time the pointer touched a card.
    let k = min(max(536 / w, 300 / h), 1), o = [kCGImageSourceCreateThumbnailFromImageAlways: true, kCGImageSourceShouldCacheImmediately: true, kCGImageSourceThumbnailMaxPixelSize: Int((max(w, h) * k).rounded(.up))] as [CFString: Any]
    guard let c = CGImageSourceCreateThumbnailAtIndex(s, 0, o as CFDictionary) else { return NSImage(data: d) }
    return NSImage(cgImage: c, size: NSSize(width: c.width, height: c.height))
  }
  required init?(coder: NSCoder) { nil }
  override var intrinsicContentSize: NSSize { NSSize(width: 268, height: 214) }
  override var acceptsFirstResponder: Bool { true }
  override func draw(_ r: NSRect) {
    let whole = NSBezierPath(roundedRect: bounds.insetBy(dx: 1, dy: 1), xRadius: 10, yRadius: 10)
    UI.panel.setFill(); whole.fill()
    let top = NSRect(x: 1, y: 1, width: bounds.width - 2, height: 150)
    NSGraphicsContext.saveGraphicsState(); whole.addClip(); UI.raised.setFill(); top.fill()
    if let im = picture, im.size.width > 0, im.size.height > 0 { NSBezierPath(rect: top).addClip(); let k = max(top.width / im.size.width, top.height / im.size.height), s = NSSize(width: im.size.width * k, height: im.size.height * k)
      im.draw(in: NSRect(x: top.midX - s.width / 2, y: top.midY - s.height / 2, width: s.width, height: s.height), from: .zero, operation: .sourceOver, fraction: 1, respectFlipped: true, hints: [.interpolation: NSImageInterpolation.high.rawValue]) }
    NSGraphicsContext.restoreGraphicsState()
    (hovering || window?.firstResponder === self ? UI.accent : UI.line).setStroke(); whole.lineWidth = focused ? 2 : hovering ? 1.5 : 1; whole.stroke()
    let st = NSMutableParagraphStyle(); st.lineBreakMode = .byTruncatingTail
    NSAttributedString(string: url.deletingPathExtension().lastPathComponent, attributes: [.font: NSFont.systemFont(ofSize: 13, weight: .semibold), .foregroundColor: UI.ink, .paragraphStyle: st]).draw(in: NSRect(x: 14, y: 163, width: bounds.width - 28, height: 18))
    NSAttributedString(string: detail, attributes: [.font: NSFont.systemFont(ofSize: 11), .foregroundColor: UI.dim, .paragraphStyle: st]).draw(in: NSRect(x: 14, y: 184, width: bounds.width - 28, height: 16))
  }
  override func mouseUp(with e: NSEvent) { if bounds.contains(convert(e.locationInWindow, from: nil)) { run() } }
  override func mouseDown(with e: NSEvent) {}
  override func rightMouseDown(with e: NSEvent) { Tooltip.hide(); ContextMenu.show(entries, at: e, in: self) }
  private var entries: [MenuEntry] {
    var l = [MenuEntry("Open", icon: "folder", run: run)]
    if let forget { let u = url; l += [MenuEntry("Show in Finder", icon: "magnifyingglass") { NSWorkspace.shared.activateFileViewerSelecting([u]) }, .separator, MenuEntry("Remove from Recents", icon: "xmark", shortcut: "⌫", run: forget)] }
    if let forgetAll { l.append(MenuEntry("Clear All Recents", run: forgetAll)) }
    return l }
  override func keyDown(with e: NSEvent) { if [36, 49].contains(e.keyCode) { run() } else if [51, 117].contains(e.keyCode), let forget { forget() } else { super.keyDown(with: e) } }
  override func accessibilityPerformPress() -> Bool { run(); return true }
  override func accessibilityPerformShowMenu() -> Bool { MenuList.show(entries, from: NSRect(x: 14, y: 163, width: 1, height: 18), in: self); return true }
}
final class StartView: NSView {
  var open: (URL) -> Void = { _ in }, browse: () -> Void = {}, create: () -> Void = {}
  /// Called when the list of recent designs has changed.
  var again: () -> Void = {}
  private func recents(_ l: [URL], _ told: String) {
    let was = Recent.all, again = again, host = window?.contentView; Recent.put(l); again()
    if let v = host { Toast.show(told, .info, in: v, action: ("Undo", { Recent.put(was); again() })) } }
  private var over = false { didSet { layer?.borderWidth = over ? 3 : 0 } }
  override init(frame: NSRect) {
    super.init(frame: frame); fill(UI.ground); themed { $0.layer?.borderColor = UI.accent.cgColor }; registerForDraggedTypes([.fileURL])
    let mark = NSTextField(labelWithString: appName); mark.font = NSFont(name: "NewYork-Semibold", size: 30) ?? .systemFont(ofSize: 30, weight: .bold); mark.textColor = UI.accent
    let b = Button("Open .fig file…", icon: "folder", .primary, help: "Open a design (⌘O)") { [weak self] in self?.browse() }
    let new = Button("New design", icon: "plus", .secondary, help: "Start with an empty page (⌘N)") { [weak self] in self?.create() }
    let head = NSStackView(views: [mark, NSView(), new, b])
    let left = SavedWork.designs, drafts = Drafts.waiting, files = Array(Recent.all.prefix(drafts.isEmpty ? 6 : 3)), body = NSStackView(); body.orientation = .vertical; body.alignment = .leading; body.spacing = 20
    func cards(_ l: [URL], new: Bool = false) { for i in stride(from: 0, to: l.count, by: 3) { let row = NSStackView(views: l[i..<min(i + 3, l.count)].map { u -> FileCard in
      let c = FileCard(u, left: !new && left[u.path] != nil) { [weak self] in self?.open(u) }; if new { return c }
      c.forget = { [weak self] in self?.recents(Recent.all.filter { $0.path != u.path }, "Removed “\(u.deletingPathExtension().lastPathComponent)” from recents. The file is still there.") }
      if files.count > 1 { c.forgetAll = { [weak self] in self?.recents([], "Cleared the recent designs. The files are still there.") } }
      return c }); row.spacing = 20; body.addArrangedSubview(row) } }
    if !drafts.isEmpty { body.addArrangedSubview(label("Not saved yet" + (drafts.count > 3 ? ", and \(drafts.count - 3) more" : ""), 13, UI.ink, .semibold)); cards(Array(drafts.prefix(3)), new: true) }
    if files.isEmpty, drafts.isEmpty {
      let t = label("Drop a .fig file here, or start a new design", 20, UI.ink, .semibold), d = label("Your original is never changed. Edits are exported as a new file.", 13)
      let s = NSStackView(views: [t, d]); s.orientation = .vertical; s.spacing = 8; body.addArrangedSubview(s); body.alignment = .centerX
    } else {
      if !files.isEmpty { body.addArrangedSubview(label("Recent designs", 13, UI.ink, .semibold)); cards(files) }
      body.addArrangedSubview(label("You can also drop a .fig file anywhere in this window."))
    }
    for v in [head, body] { v.translatesAutoresizingMaskIntoConstraints = false; addSubview(v) }
    NSLayoutConstraint.activate([head.topAnchor.constraint(equalTo: topAnchor, constant: 60), head.centerXAnchor.constraint(equalTo: centerXAnchor), head.widthAnchor.constraint(equalToConstant: 844),
      files.isEmpty && drafts.isEmpty ? body.centerYAnchor.constraint(equalTo: centerYAnchor) : body.topAnchor.constraint(equalTo: head.bottomAnchor, constant: 40),
      files.isEmpty && drafts.isEmpty ? body.centerXAnchor.constraint(equalTo: centerXAnchor) : body.leadingAnchor.constraint(equalTo: head.leadingAnchor)])
  }
  required init?(coder: NSCoder) { nil }
  override func draggingEntered(_ s: NSDraggingInfo) -> NSDragOperation { over = !s.designs.isEmpty; return over ? .copy : [] }
  override func draggingExited(_ s: NSDraggingInfo?) { over = false }
  override func performDragOperation(_ s: NSDraggingInfo) -> Bool {
    over = false
    let l = s.designs; l.forEach(open); return !l.isEmpty }
}

/// A value you can click to copy.
final class ValueRow: Control {
  let name: String, value: String, tint: NSColor?, copy: String; private var copied = false
  init(_ name: String, _ value: String, tint: NSColor? = nil, copy: String? = nil) { self.name = name; self.value = value; self.tint = tint; self.copy = copy ?? value; super.init(frame: .zero); toolTip = "Click to copy"; setAccessibilityElement(true); setAccessibilityRole(.button); setAccessibilityLabel("\(name) \(value), copy") }
  required init?(coder: NSCoder) { nil }
  override func draw(_ r: NSRect) {
    if hovering { UI.raised.setFill(); NSBezierPath(roundedRect: bounds.insetBy(dx: -4, dy: 0), xRadius: 6, yRadius: 6).fill() }
    if focused { UI.accent.setStroke(); let l = NSBezierPath(roundedRect: bounds.insetBy(dx: 0.75, dy: 0.75), xRadius: 5, yRadius: 5); l.lineWidth = 1.5; l.stroke() }
    var x: CGFloat = 0
    if let t = tint { let p = NSBezierPath(roundedRect: NSRect(x: 0.5, y: 6, width: 16, height: 16), xRadius: 4, yRadius: 4); t.setFill(); p.fill(); UI.lineHover.setStroke(); p.stroke(); x = 24 }
    let st = NSMutableParagraphStyle(); st.lineBreakMode = .byTruncatingTail
    let right = NSMutableParagraphStyle(); right.lineBreakMode = .byTruncatingTail; right.alignment = .right
    NSAttributedString(string: name, attributes: [.font: UI.font(), .foregroundColor: tint == nil ? UI.dim : UI.ink, .paragraphStyle: st]).draw(in: NSRect(x: x, y: 6, width: 96, height: 17))
    NSAttributedString(string: copied ? "Copied" : value, attributes: [.font: UI.font(12, .medium), .foregroundColor: copied ? UI.accent : UI.ink, .paragraphStyle: right]).draw(in: NSRect(x: 84, y: 6, width: bounds.width - 84, height: 17))
  }
  override var acceptsFirstResponder: Bool { takesFocus }
  override func keyDown(with e: NSEvent) { if [36, 49, 76].contains(e.keyCode) { press() } else { super.keyDown(with: e) } }
  override func mouseDown(with e: NSEvent) { press() }
  private func press() { Share.copy(copy); copied = true; needsDisplay = true
    DispatchQueue.main.asyncAfter(deadline: .now() + 0.9) { [weak self] in self?.copied = false; self?.needsDisplay = true } }
  override func accessibilityPerformPress() -> Bool { press(); return true }
}
final class Bar: NSView { override var mouseDownCanMoveWindow: Bool { true }
  override func draw(_ r: NSRect) { UI.panel.setFill(); bounds.fill(); UI.line.setFill(); NSRect(x: 0, y: 0, width: bounds.width, height: 1).fill() } }

final class Editor: NSObject, NSWindowDelegate, NSOutlineViewDataSource, NSOutlineViewDelegate {
  let window: NSWindow, canvas = Canvas(frame: .zero), layers = LayerList(), pages = PageList(), status = label("", 11)
  var url: URL?, engine: Engine?, pageIndex = 0, revision = 0, exported = false, quiet = false, started = Date()
  var undo = UndoManager()
  lazy var agents = Agents(self)
  lazy var updates = Updates(self)
  lazy var browser = Browser(self)
  lazy var handover = Handover(self)
  lazy var linker = LinkMode(self)
  lazy var modes = ModeBoard(self)
  lazy var extras = Extras(self)
  lazy var safety = Safety(self)
  lazy var shareOut = ShareOut(self)
  lazy var scaler = Scaler(self)
  lazy var hands = Hands(self)
  var unsaved = false { didSet { revision += 1; browser.editedChanged(); safety.changed(); Comparison.current?.edited(); extras.changed() } }
  var root: NSView?, colours: [NSColor] = [], coloursOf: Node?, trial: (node: Node, old: Snapshot)?, trials: [(node: Node, old: Snapshot)] = [], nextTry: (node: Node, edits: [Edit])?, borrowed: Step?
  /// The outline on the canvas shows a size that is still being dragged in the panel.
  var sizing = false
  let work = Paintwork()
  var points: PointEditor?, texting: TextEditing?, textPanel: TextPanel?, stylePanel: StylePanel?
  let fields = ["Name": Field("", numeric: false, help: "Layer name"), "X": Field("X", help: "Horizontal position"), "Y": Field("Y", help: "Vertical position"),
    "Width": Field("W", range: 0.01...1e6, help: "Width"), "Height": Field("H", range: 0.01...1e6, help: "Height"),
    "Rotation": Field("R", suffix: "°", range: -360...360, help: "Rotation"), "Opacity": Field(icon: "tern.opacity", suffix: "%", range: 0...100, help: "Layer opacity"), "Radius": Field(icon: "tern.corner", range: 0...1e5, help: "Corner radius")]
  let note = label("", 11), empty = label("Select a layer to see its properties.", 12)
  var eye: Button!, groups: [NSView] = [], ready = false
  /// Takes a layer out of the arrangement of the frame around it, so that it is placed by hand.
  lazy var placed: Button = { let b = Button("", icon: "pin", .ghost, size: .compact, help: "Place by hand, over the other layers of the frame") { [weak self] in if let self { place(byHand: placed.chosen) } }; b.toggles = true; b.isHidden = true; return b }()
  let extra = NSStackView(), kind = label("", 11, UI.dim, .medium), edited = label("Edited", 11, UI.accent, .medium), count = label("", 11), search = Field(icon: "magnifyingglass", numeric: false, help: "Find a screen or section")
  var keepButton: Button?, sizes: NSStackView?
  var moveTool: Button!, handTool: Button!, shapeTools: [(type: String, button: Button)] = [], aligns: NSStackView!, spaces: NSStackView!
  var found: [Node]? { didSet { if found == nil, hands.kind != nil { hands.kind = nil } } }

  override init() {
    window = MainWindow(contentRect: NSRect(x: 0, y: 0, width: 1320, height: 820), styleMask: [.titled, .closable, .miniaturizable, .resizable, .fullSizeContentView], backing: .buffered, defer: false)
    super.init()
    window.title = appName; window.titlebarAppearsTransparent = true; window.titleVisibility = .hidden; window.minSize = NSSize(width: 980, height: 600); window.delegate = self; window.isReleasedWhenClosed = false; window.center()
    if Share.store === UserDefaults.standard { window.setFrameAutosaveName("Main") }     // the size and place of last time, but not from tests
    canvas.onSelect = { [weak self] n in self?.follow(n) }
    wireSelection()
    canvas.onMove = { [weak self] in self?.browser.resting.moved() }; canvas.onView = { [weak self] in self?.showStatus(); self?.canvas.subviews.forEach { $0.needsDisplay = true } }
    // Shortcuts work wherever the focus is, except while typing. Lists and buttons keep the keys they use themselves.
    NSEvent.addLocalMonitorForEvents(matching: .keyDown) { [weak self] e in
      guard let self else { return e }; if let p = self.browser.player, e.window === self.window { return p.takes(e) ? nil : e }
      guard self.ready, e.window === self.window, let r = self.window.firstResponder, !(r is NSText), !(r is TextEditing), r !== self.canvas else { return e }
      if let l = self.modes.list, let v = r as? NSView, v.isDescendant(of: l) { return l.takes(e) ? nil : e }
      if e.modifierFlags.contains(.command) { return self.key(e) ? nil : e }
      if self.keeps(e.keyCode, r) || (r is FileCard) { return e }
      if e.keyCode == 53, !(r is LayerList) { self.window.makeFirstResponder(self.canvas); return nil }     // back to the design, with what was selected
      self.window.makeFirstResponder(self.canvas); self.canvas.keyDown(with: e); return nil
    }
    Field.returnFocus = canvas; ColorPicker.documentColors = { [weak self] in self?.colours ?? [] }
    canvas.onSharp = { [weak self] in self?.sharp() }
    home()
  }
  func home() { ready = false; let s = StartView(frame: .zero); s.open = { [weak self] in self?.open($0) }; s.browse = { [weak self] in self?.browse() }; s.create = { [weak self] in self?.newDesign() }; s.again = { [weak self] in if self?.browser.session == nil { self?.home() } }; browser.show(s) }
  @objc func browse() { let p = NSOpenPanel(); p.allowedContentTypes = [figType]; if p.ask() == .OK, let u = p.url { open(u) } }

  var leftWide: NSLayoutConstraint!, rightWide: NSLayoutConstraint!
  func layout() {
    if let r = root { browser.show(r); ready = true; return }
    // Top bar
    let bar = Bar(), panelsButton = Button("", icon: "sidebar.squares.leading", .ghost, help: "Hide panels (⌘\\)") { [weak self] in self?.browser.togglePanels() }, searchButton = Button("", icon: "magnifyingglass", .ghost, help: "Search the whole file (⌘F)") { [weak self] in self?.browser.searchFile() }
    moveTool = Button("", icon: "cursorarrow", .ghost, help: "Move (V)") { [weak self] in self?.tool(hand: false) }
    handTool = Button("", icon: "hand.raised", .ghost, help: "Hand, or hold Space (H)") { [weak self] in self?.tool(hand: true) }
    let titles = NSStackView(views: [panelsButton, searchButton, modes.bar, edited]); titles.spacing = 4; titles.setCustomSpacing(10, after: searchButton); titles.setCustomSpacing(10, after: modes.bar)
    shapeTools = [("FRAME", "square.dashed", "Frame (F)"), ("ROUNDED_RECTANGLE", "rectangle", "Rectangle (R)"), ("ELLIPSE", "circle", "Ellipse (O)"), ("LINE", "line.diagonal", "Line (L)"), ("ARROW", "arrow.up.right", "Arrow (⇧L)"), ("TEXT", "character.cursor.ibeam", "Text (T)"), ("PEN", "pencil.tip", "Pen (P)")].map { i in (i.0, Button("", icon: i.1, .ghost, help: i.2) { [weak self] in self?.tool(shape: i.0) }) }
    let tools = NSStackView(views: [moveTool, handTool, scaler.button, rule()] + shapeTools.map(\.button) + [moreTools(), rule(), Button("", icon: "arrow.uturn.backward", .ghost, help: "Undo (⌘Z)") { [weak self] in self?.undoEdit() }, Button("", icon: "arrow.uturn.forward", .ghost, help: "Redo (⇧⌘Z)") { [weak self] in self?.redoEdit() }]); tools.spacing = 4
    let keep = Button("Export .fig", icon: "square.and.arrow.up", .primary, help: "Export a new .fig file (⇧⌘E)") { [weak self] in guard let self else { return }; if self.own { self.save() } else { self.export() } }; keepButton = keep; showOwn()
    let actions = NSStackView(views: [Button("", icon: "minus.magnifyingglass", .ghost, help: "Zoom out (⌘−)") { [weak self] in self?.zoomOut() }, status, Button("", icon: "plus.magnifyingglass", .ghost, help: "Zoom in (⌘+)") { [weak self] in self?.zoomIn() },
      Button("Fit", .secondary, help: "Show the whole page (⇧1)") { [weak self] in guard let self, let p = self.canvas.page else { return }; self.canvas.fit(Painter.bounds(p)) }, Button("Play", icon: "play.fill", .secondary, help: "Play the prototype (⇧Space)") { [weak self] in self?.browser.play() }, Button("Show", icon: "rectangle.inset.filled", .secondary, help: "Show screens full screen (⌥⌘↩)") { [weak self] in self?.browser.present() }, keep])
    actions.insertArrangedSubview(agents.chips, at: 0)
    actions.spacing = 4; for k in 4...6 { actions.setCustomSpacing(8, after: actions.views[k]) }; status.alignment = .center; status.font = UI.font(12, .medium); status.textColor = UI.ink; status.widthAnchor.constraint(greaterThanOrEqualToConstant: 48).isActive = true; status.setContentCompressionResistancePriority(.required, for: .horizontal)
    for v in [titles, tools, actions] { v.translatesAutoresizingMaskIntoConstraints = false; bar.addSubview(v); v.centerYAnchor.constraint(equalTo: bar.centerYAnchor).isActive = true }
    NSLayoutConstraint.activate([titles.leadingAnchor.constraint(equalTo: bar.leadingAnchor, constant: 12), tools.centerXAnchor.constraint(equalTo: bar.centerXAnchor), actions.trailingAnchor.constraint(equalTo: bar.trailingAnchor, constant: -12)])
    // Pages and layers
    let col = NSTableColumn(identifier: .init("name")); layers.addTableColumn(col); layers.outlineTableColumn = col; layers.autoresizesOutlineColumn = false; layers.headerView = nil; layers.dataSource = self; layers.delegate = self
    layers.backgroundColor = UI.panel; layers.rowHeight = 28; layers.indentationPerLevel = 14; layers.target = self; layers.doubleAction = #selector(zoomToLayer); layers.intercellSpacing = .zero; layers.focusRingType = .none; layers.style = .plain; layers.setAccessibilityLabel("Layers")
    let scroll = PanelScroll(); scroll.documentView = layers; scroll.hasVerticalScroller = true; scroll.drawsBackground = false; scroll.verticalScroller = SlimScroller(); scroll.scrollerStyle = .overlay; scroll.automaticallyAdjustsContentInsets = false
    wirePages(); pages.pick = { [weak self] in self?.changePage($0) }; search.placeholder = "Find a screen"; search.typed = { [weak self] in self?.find($0) }
    let head = NSStackView(views: [label("Layers", 11, UI.ink, .semibold), NSView(), count, hands.sieve])
    var tall: CGFloat = 0; let split = Grip(across: false, "Height of the page list", moved: { [weak self] in self?.pages.size(tall + $0) }, reset: { [weak self] in self?.pages.size(nil) }); split.began = { [weak self] in tall = self?.pages.rowsTall ?? 0 }
    split.translatesAutoresizingMaskIntoConstraints = false; split.heightAnchor.constraint(equalToConstant: 9).isActive = true
    let left = NSStackView(views: [pages, split] + browser.leftPanel([search, head, scroll])); left.orientation = .vertical; left.spacing = 8; left.setCustomSpacing(14, after: search); left.setCustomSpacing(1, after: pages); left.setCustomSpacing(4, after: split); split.widthAnchor.constraint(equalTo: left.widthAnchor).isActive = true; left.edgeInsets = NSEdgeInsets(top: 12, left: 0, bottom: 0, right: 0)
    for v in [browser.mode, search, head] as [NSView] { v.widthAnchor.constraint(equalTo: left.widthAnchor, constant: -24).isActive = true }; for v in [pages, scroll, browser.library] as [NSView] { v.widthAnchor.constraint(equalTo: left.widthAnchor).isActive = true }
    // Properties
    wireSums(); for (k, f) in fields { f.commit = { [weak self] in self?.commit(k, $0) }; f.scrubbed = { [weak self] in self?.commit(k, Field.text($0)) }; if f.numeric { f.scrubbing = { [weak self] in self?.preview(k, CGFloat($0)) } } }
    eye = Button("", icon: "eye", .ghost, help: "Show or hide layer (⇧⌘H)") { [weak self] in self?.toggleShown() }
    aligns = NSStackView(views: [("align.horizontal.left", "Align left (⌥A)", 0, -1), ("align.horizontal.center", "Align centre (⌥H)", 1, -1), ("align.horizontal.right", "Align right (⌥D)", 2, -1), ("align.vertical.top", "Align top (⌥W)", -1, 0), ("align.vertical.center", "Align middle (⌥V)", -1, 1), ("align.vertical.bottom", "Align bottom (⌥S)", -1, 2)].map { i in Button("", icon: i.0, .ghost, help: i.1) { [weak self] in self?.alignPicked(i.2, i.3) } })
    aligns.distribution = .equalSpacing
    spaces = NSStackView(views: [Button("Space across", icon: "distribute.horizontal.center", .secondary, help: "Equal gaps across (⌃⌥H)") { [weak self] in self?.distribute(across: true) }, Button("Space down", icon: "distribute.vertical.center", .secondary, help: "Equal gaps down (⌃⌥V)") { [weak self] in self?.distribute(across: false) }]); spaces.distribution = .fillEqually; spaces.spacing = 8
    let flips = NSStackView(views: [Button("", icon: "arrow.left.and.right.righttriangle.left.righttriangle.right", .ghost, help: "Flip horizontally (⇧H)") { [weak self] in self?.flip(true) }, Button("", icon: "arrow.up.and.down.righttriangle.up.righttriangle.down", .ghost, help: "Flip vertically (⇧V)") { [weak self] in self?.flip(false) }, NSView()]); flips.spacing = 4
    note.maximumNumberOfLines = 0; note.lineBreakMode = .byWordWrapping; note.preferredMaxLayoutWidth = 230; empty.maximumNumberOfLines = 0; empty.lineBreakMode = .byWordWrapping; empty.preferredMaxLayoutWidth = 230
    extra.orientation = .vertical; extra.alignment = .leading; extra.spacing = 0
    groups = [Group("Layer", [kind, fields["Name"]!, note], accessory: eye), Group("Position", [aligns, spaces, hands.gapRow, Group.pair(fields["X"]!, fields["Y"]!), Group.pair(fields["Width"]!, fields["Height"]!), Group.pair(fields["Rotation"]!, flips)], accessory: placed), Group("Appearance", [Group.pair(fields["Opacity"]!, fields["Radius"]!)]), extra, Group("Page", [hands.pageRow, empty, modes.pageRows, { let v = makeSizes(); sizes = v; return v }()])]
    let stack = NSStackView(views: [handover.head] + groups + [handover.panel, shareOut.panel]); stack.orientation = .vertical; stack.alignment = .leading; stack.spacing = 0; stack.translatesAutoresizingMaskIntoConstraints = false
    for v in stack.arrangedSubviews { v.widthAnchor.constraint(equalTo: stack.widthAnchor).isActive = true }
    let doc = TopView(); doc.translatesAutoresizingMaskIntoConstraints = false; doc.addSubview(stack)
    let right = PanelScroll(); right.documentView = doc; right.hasVerticalScroller = true; right.verticalScroller = SlimScroller(); right.scrollerStyle = .overlay; right.drawsBackground = true; right.backgroundColor = UI.panel; right.automaticallyAdjustsContentInsets = false
    for v in [left, right] as [NSView] { v.fill(UI.panel) }
    let root = NSView(), e1 = edge(), e2 = edge(); self.root = root
    leftWide = left.widthAnchor.constraint(equalToConstant: min(520, max(230, Prefs.size("leftWidth") ?? Self.usual))); rightWide = right.widthAnchor.constraint(equalToConstant: min(520, max(Self.usual, Prefs.size("rightWidth") ?? 0)))
    for v in [bar, left, canvas, right, e1, e2] as [NSView] { v.translatesAutoresizingMaskIntoConstraints = false; root.addSubview(v) }
    for v in [left, canvas, right, e1, e2] as [NSView] { NSLayoutConstraint.activate([v.topAnchor.constraint(equalTo: bar.bottomAnchor), v.bottomAnchor.constraint(equalTo: root.bottomAnchor)]) }
    NSLayoutConstraint.activate([bar.topAnchor.constraint(equalTo: root.topAnchor), bar.leadingAnchor.constraint(equalTo: root.leadingAnchor), bar.trailingAnchor.constraint(equalTo: root.trailingAnchor), bar.heightAnchor.constraint(equalToConstant: 48),
      left.leadingAnchor.constraint(equalTo: root.leadingAnchor), leftWide, e1.leadingAnchor.constraint(equalTo: left.trailingAnchor), canvas.leadingAnchor.constraint(equalTo: e1.trailingAnchor), canvas.trailingAnchor.constraint(equalTo: e2.leadingAnchor),
      e2.trailingAnchor.constraint(equalTo: right.leadingAnchor), rightWide, right.trailingAnchor.constraint(equalTo: root.trailingAnchor),
      stack.topAnchor.constraint(equalTo: doc.topAnchor), stack.leadingAnchor.constraint(equalTo: doc.leadingAnchor), stack.trailingAnchor.constraint(equalTo: doc.trailingAnchor), stack.bottomAnchor.constraint(equalTo: doc.bottomAnchor),
      doc.widthAnchor.constraint(equalTo: right.contentView.widthAnchor), doc.topAnchor.constraint(equalTo: right.contentView.topAnchor), doc.leadingAnchor.constraint(equalTo: right.contentView.leadingAnchor)])
    canvas.menuFor = { [weak self] in self?.menu($0) }; canvas.emptyMenu = { [weak self] in self?.pageMenu() }
    canvas.onDraw = { [weak self] in self?.draw($0, $1, $2) }; canvas.onKey = { [weak self] in self?.key($0) ?? false }; canvas.onShape = { [weak self] in self?.tool(shape: $0) }
    canvas.onLine = { [weak self] in self?.drawLine($0, $1, $2, $3) }
    canvas.onPoints = { [weak self] n in guard let self else { return false }; if let i = n.p.fills?.lastIndex(where: { $0.type == 5 && $0.visible && $0.scaleMode == 0 }), !n.insideInstance { self.fill(n); self.showPaint(n, .fills, i); return true }; guard self.hasPoints(n) else { return false }; self.editPoints(n); return true }
    canvas.onText = { [weak self] in self?.editText($0, at: $1) ?? false }
    canvas.takeFiles(); canvas.onTool = { [weak self] in self?.tool(hand: $0) }
    browser.install([bar, left, right, e1, e2] + grips(root, left, right)); browser.show(root); root.layoutSubtreeIfNeeded(); ready = true; tool(hand: false); fill(nil)
  }
  func rule() -> NSView { let v = edge(); v.heightAnchor.constraint(equalToConstant: 18).isActive = true; return v }
  func edge() -> NSView { let v = NSView(); v.fill(UI.line); v.widthAnchor.constraint(equalToConstant: 1).isActive = true; return v }
  func tool(hand: Bool = false, shape: String? = nil) { if shape != nil, handover.inspecting { handover.toggle() }; canvas.hand = hand; canvas.shape = shape; moveTool.chosen = !hand && shape == nil; handTool.chosen = hand; for t in shapeTools { t.button.chosen = t.type == shape }; scaler.use(false); showSizes(); toolChanged(shape, hand: hand) }

  // Adding, copying, removing and ordering layers
  func draw(_ type: String, _ f: CGRect, _ parent: Node) {
    endTrial()
    guard engine != nil else { return }
    if type == "TEXT" { newText(f, parent); return }
    if type == "SECTION" { drawSection(f, parent); return }
    if type == "STAR" || type == "REGULAR_POLYGON" { drawPoints(type == "STAR", f, parent); return }
    let r = f.applying(parent.p.type == "CANVAS" ? .identity : parent.toPage.inverted()), name = ["FRAME": "Frame", "ELLIPSE": "Ellipse"][type] ?? "Rectangle"
    act { g in var n: Node!; let s = try g.scene.recorded { n = try g.scene.create(type, name: g.scene.numbered(name, near: parent), in: parent, frame: r); if type == "FRAME" { try g.scene.adopt(n) } }; return (s, [n]) }; tool()
  }
  /// Where a layer's contents show in the list: nil if they are folded away. The page itself is the top level.
  func shelf(_ p: Node) -> (item: Any?, Void)? { p === canvas.page ? (nil, ()) : layers.isItemExpanded(p) ? (p, ()) : nil }
  func drawLine(_ arrow: Bool, _ a: CGPoint, _ b: CGPoint, _ parent: Node) {
    let down = parent.toPage.inverted(); tool()
    act { g in var n: Node!; let name = g.scene.numbered(arrow ? "Arrow" : "Line", near: parent), s = try g.scene.recorded { n = try g.scene.createLine(in: parent, from: a.applying(down), to: b.applying(down), end: arrow ? .arrow : .none); try g.scene.edit(n, .rename(name)) }; return (s, [n]) } }
  func key(_ e: NSEvent) -> Bool {
    if e.keyCode == 48, e.modifierFlags.intersection([.command, .option, .control]) == .option, browser.showing == nil { if e.modifierFlags.contains(.shift) { window.selectPreviousKeyView(nil) } else { window.selectNextKeyView(nil) }; return true }
    if points?.key(e) == true || browser.key(e) || extras.key(e) || helpers.key(e) || hands.key(e) { return true }
    let cmd = e.modifierFlags.contains(.command), alt = e.modifierFlags.contains(.option), shift = e.modifierFlags.contains(.shift), c = e.charactersIgnoringModifiers?.lowercased() ?? "", n = canvas.selected
    if !cmd, !alt, shift, !e.modifierFlags.contains(.control), let t = ["l": "ARROW", "p": "PENCIL", "s": "SECTION"][c] { tool(shape: t); return true }
    if !cmd, !alt, !shift, let t = ["l": "LINE", "f": "FRAME", "r": "ROUNDED_RECTANGLE", "o": "ELLIPSE", "t": "TEXT", "p": "PEN"][c] { tool(shape: t); return true }
    if alt, !cmd, !shift {
      let ctrl = e.modifierFlags.contains(.control)
      if ctrl { switch e.keyCode { case 4: distribute(across: true); return true; case 9: distribute(across: false); return true; default: return false } }
      if let (h, v) = [0: (0, -1), 4: (1, -1), 2: (2, -1), 13: (-1, 0), 9: (-1, 1), 1: (-1, 2)][Int(e.keyCode)] { alignPicked(h, v); return true }
    }
    if !cmd, !alt, shift, !e.modifierFlags.contains(.control), c == "a", !picked.isEmpty { autoLayout(); return true }
    if !cmd, !alt, !shift, c == "k" { scaler.use(true); return true }
    if cmd, !alt, !shift, let p = textPanel, p.key(c) { return true }; if textPanel?.nudge(e) == true { return true }
    guard let n else { return false }; if shapeKey(e) { return true }
    if !cmd, !alt, shift, !e.modifierFlags.contains(.control), c == "h" || c == "v" { flip(c == "h"); return true }
    switch e.keyCode {
    case 51, 117: if !linker.removeChosen() { deletePicked() }; return true
    case 36 where !shift && n.p.type == "TEXT": _ = editText(n); return true
    case 36 where !shift && !cmd && hasPoints(n): editPoints(n); return true
    case 36: let to = shift ? n.parent : kids(n).last; if let to, to.p.type != "CANVAS" { canvas.selected = to; reveal(to); fill(to) }; return true
    case 48: if let s = n.parent.map({ kids($0) }), let i = s.firstIndex(where: { $0 === n }) { let to = s[(i + (shift ? 1 : s.count - 1)) % s.count]; canvas.selected = to; reveal(to); fill(to) }; return true
    case 30 where cmd: orderPicked(up: true, all: alt); return true
    case 33 where cmd: orderPicked(up: false, all: alt); return true
    default: return false }
  }
  /// What a right-click on an empty place offers.
  func pageMenu() -> NSMenu {
    hands.press()
    let m = NSMenu(); m.autoenablesItems = false
    func item(_ t: String, _ a: Selector, _ k: String = "", _ f: NSEvent.ModifierFlags = .command, on: Bool = true) { let i = m.addItem(withTitle: t, action: a, keyEquivalent: k); i.keyEquivalentModifierMask = f; i.target = a == #selector(Browser.togglePanels) ? browser : self; i.isEnabled = on }
    item("Paste", #selector(paste(_:)), "v", on: canPaste); item("Paste Here", #selector(pasteHere), "", on: canPaste); item("Select All", #selector(selectAll(_:)), "a"); m.addItem(.separator())
    item("Show Whole Page", #selector(fitPage)); item("Actual Size", #selector(actual), "0"); m.addItem(.separator()); item("Hide or Show Panels", #selector(Browser.togglePanels), "\\")
    return m
  }
  @objc func fitPage() { if let p = canvas.page { canvas.fit(Painter.bounds(p)) } }
  // Getting things out
  func menu(_ n: Node) -> NSMenu {
    let m = NSMenu(); m.autoenablesItems = false; let own = n.isLoose
    func item(_ t: String, _ a: Selector, _ k: String = "", _ f: NSEvent.ModifierFlags = .command, on: Bool = true) { let i = m.addItem(withTitle: t, action: a, keyEquivalent: k); i.keyEquivalentModifierMask = f; i.target = self; i.isEnabled = on }
    if n.p.text != nil { item("Copy Text", #selector(copyText)) }
    item("Copy", #selector(copy(_:)), "c", on: own); item("Cut", #selector(cut(_:)), "x", on: own); item("Paste", #selector(paste(_:)), "v", on: canPaste); handMenu(m, own); m.addItem(.separator()); helpers.add(to: m)
    item("Copy as PNG", #selector(copyPicture), "c", [.command, .shift]); item("Copy as SVG", #selector(copySVG)); item("Copy as CSS", #selector(copyCSS)); item("Copy Link", #selector(copyLink), "l"); item("Export…", #selector(exportLayers), "s", [.command, .shift]); m.addItem(.separator())
    item("Bring to Front", #selector(toFront), "]", [.command, .option], on: own); item("Send to Back", #selector(toBack), "[", [.command, .option], on: own); m.addItem(.separator())
    item(n.p.visible == false ? "Show" : "Hide", #selector(toggleShown), "h", [.command, .shift]); item(n.p.pinned == true ? "Unlock" : "Lock", #selector(toggleLocked), "l", [.command, .shift], on: own); item("Duplicate", #selector(duplicateLayer), "d", on: own); item("Delete", #selector(deleteLayer), "\u{8}", [], on: own); componentMenu(n) { item($0, $1, $2, $3, on: $4) }
    m.addItem(.separator()); item("Group", #selector(groupLayers), "g", on: own); item("Frame Selection", #selector(frameLayers), "g", [.command, .option], on: own); item("Auto Layout", #selector(autoLayout), "a", [.command, .option], on: own); if own, ["CANVAS", "SECTION"].contains(n.parent?.p.type ?? "") { item("Wrap in Section", #selector(wrapInSection)); item("Mark as Ready to Build", #selector(markReady)) }; item("Ungroup", #selector(ungroupLayers), "g", [.command, .shift], on: own && picked.contains { ($0.p.type == "FRAME" || $0.isCombined) && $0.hasChildren }); shapeMenu(n) { item($0, $1, $2, $3, on: $4) }
    m.addItem(.separator()); item("Zoom to Layer", #selector(zoomToSelection), "2", .shift); return m
  }
  func picture(_ scale: CGFloat) -> Data? { guard let g = engine, let n = canvas.selected else { return nil }; return g.sync { g.painter.picture(n, scale: scale) }.flatMap(Painter.png) }
  @objc func copyText() { if let t = canvas.selected?.p.text { Share.copy(t) } }
  @objc func copyPicture() { guard let d = picture(2) else { NSSound.beep(); return }; Share.board.clearContents(); Share.board.setData(d, forType: .png) }
  @objc func exportLayers() { shareOut.start() }
  @objc func toFront() { orderPicked(up: true, all: true) }
  @objc func toBack() { orderPicked(up: false, all: true) }
  @objc func toggleShown() { let hide = picked.contains { $0.p.visible != false }; if !picked.isEmpty { change { _ in [.visible(!hide)] } } }
  @objc func deleteLayer() { deletePicked() }
  @objc func zoomToSelection() { if let f = canvas.selectionFrame { canvas.fit(f) } }
  @objc func duplicateLayer() { let d = hands.distance(); duplicatePicked(d ?? besideScreens(), chosen: d != nil) }
  /// A copy of a whole screen goes in the first free place to its right. On top of the original nobody would see it.
  private func besideScreens() -> CGPoint {
    guard let p = canvas.page, !picked.isEmpty, picked.allSatisfy({ $0.parent === p && ["FRAME", "SYMBOL", "INSTANCE", "SECTION"].contains($0.p.type ?? "") }) else { return .zero }
    let own = picked.reduce(CGRect.null) { $0.union($1.pageFrame) }, gap: CGFloat = own.width < 200 ? 20 : 100, others = kids(p).map(\.pageFrame); var x = own.width + gap
    while let hit = others.first(where: { $0.intersects(own.offsetBy(dx: x, dy: 0)) }) { x = hit.maxX - own.minX + gap }
    return CGPoint(x: x.rounded(), y: 0) }
  /// Matches top-level layers and the screens directly inside them.
  func find(_ q: String) {
    let t = q.trimmingCharacters(in: .whitespaces)
    if hands.kind != nil { hands.sift(t); return }
    if t.isEmpty { found = nil } else if let p = canvas.page { let all = p.children.flatMap { [$0] + ($0.p.type == "SECTION" ? kids($0).flatMap { [$0] + ($0.p.type == "SECTION" ? kids($0) : []) } : []) }; found = all.filter { ($0.p.name ?? "").localizedCaseInsensitiveContains(t) } }
    layers.reloadData(); showCount()
  }
  func showCount() { count.stringValue = found.map { $0.count == 1 ? "1 match" : "\($0.count) matches" } ?? "\(canvas.page?.children.count ?? 0)"; if ready { showSizes() } }
  func canAlign(_ n: Node) -> Bool { n.isLoose && n.parent != nil && !["CANVAS", "SECTION"].contains(n.parent!.p.type ?? "") }

  func open(_ u: URL) { if let l = LayerLink(u) { go(link: l) } else if u.isFileURL { browser.open(u) } }
  func load(_ i: Int, _ view: LastView? = nil) {
    guard let e = engine, let s = browser.session, i < e.scene.pages.count else { return }
    s.places.leave(self, s, to: e.scene.pages[i])
    e.dropBackground(); s.library?.thumbs?.forget(); s.library?.large?.forget(); agents.edits.forget(); linker.forget(); complete = false; s.complete = false; pageIndex = i; pages.index = i; canvas.reset(); fill(nil)
    guard let (page, ids) = try? e.sync({ e.scene.trim(); e.painter.trim(); e.scene.loosenSteps(); return try e.scene.emptyPage(i) }) else { return }
    window.makeFirstResponder(canvas)
    canvas.page = page; s.page = page; s.pageIndex = i; found = nil; search.value = ""; layers.reloadData()
    if let v = view { canvas.origin = CGPoint(x: v.x, y: v.y); canvas.zoom = v.zoom }
    let known = view == nil && s.places.come(self, s, page.index)     // back on a page: where it was left
    var left = ids.count, placed = view != nil || known
    if ids.isEmpty { complete = true; s.complete = true; showStatus(); showCount(); if view == nil && !known { canvas.zoom = 1; canvas.origin = CGPoint(x: -canvas.bounds.midX, y: -canvas.bounds.midY) }; canvas.arrange() }          // an empty page has nothing to wait for
    // Fit using layer sizes alone, before any layer contents are built.
    e.run(urgent: true) {
      // A damaged layer can lie absurdly far away. It should not decide what is shown first.
      let boxes = ids.map { (try? e.scene.frame($0)) ?? .null }, near = boxes.filter { max(abs($0.minX), abs($0.minY), abs($0.maxX), abs($0.maxY)) < 1e8 }, all = near.reduce(CGRect.null) { $0.union($1) }
      DispatchQueue.main.async {
        guard s.page === page else { return }     // the tab may be in the background by now: go on, but leave the canvas alone
        if !placed { placed = true; if self.canvas.page === page { self.canvas.fit(all) } else { s.whole = all } }
        let v = self.canvas.visiblePage
        let order = ids.indices.sorted { hypot(boxes[$0].midX - v.midX, boxes[$0].midY - v.midY) < hypot(boxes[$1].midX - v.midX, boxes[$1].midY - v.midY) }
        var built: [Int: Node] = [:], fresh: [Int] = [], due = false
        // Puts what has been built since last time in place. If a heavy layer is being drawn, it tries again a moment later instead of waiting.
        func put(_ tries: Int) {
          guard s.page === page else { return }; let here = self.canvas.page === page
          guard let areas = e.brief(tries < 8 ? 0.003 : 1, { () -> [CGRect] in
            page.children = built.sorted { $0.key < $1.key }.map(\.value); let new = Set(fresh)
            return here ? e.painter.affected(page.children.filter { new.contains($0.index) }.map { $0.extent.applying($0.p.transform ?? .identity) }) : [] }) else { DispatchQueue.main.asyncAfter(deadline: .now() + 0.004) { put(tries + 1) }; return }
          let new = fresh; fresh = []; due = false
          if left == 0 { s.complete = true }; guard here else { return }; new.forEach { self.browser.built(s, $0) }; self.canvas.invalidate(areas)
          if left == 0 { self.layers.reloadData(); self.showCount(); self.complete = true; self.browser.ready(s); self.mark("layers ready"); if self.canvas.idle { self.sharp() } }
          self.showStatus()
        }
        for k in order { e.run(urgent: false) {
          let n = try? e.scene.layer(ids[k])
          DispatchQueue.main.async {
            guard s.page === page else { return }
            left -= 1; if let n { built[k] = n }; fresh.append(ids[k]); if !due { due = true; put(0) }
          } } }
      }
    }
  }
  // Debug: TERN_SHOT=/path/prefix saves timings and a picture of the window, then quits.
  let shot = ProcessInfo.processInfo.environment["TERN_SHOT"]
  var notes = "", complete = false, sharpAt = Date(), finishing = false
  func mark(_ s: String) { if shot != nil { notes += String(format: "%6.0f ms  %@\n", Date().timeIntervalSince(started) * 1000, s) } }
  /// The page's most used solid colours, for the colour picker. Only looks at layers already read.
  func collectColours() {
    guard let e = engine, let p = canvas.page, coloursOf !== p else { return }; coloursOf = p
    // Beside everything else, and giving way often: it comes right after a page is there, which is when the first click does too.
    DispatchQueue.global(qos: .userInitiated).async {
      var uses: [String: Int] = [:], fonts = Set<[String]>()
      e.shared { pause in var todo = [p], seen = 0; while let n = todo.popLast(), seen < 20000 { seen += 1; if seen % 64 == 0 { _ = pause() }
        for x in (n.p.fills ?? []) + (n.p.strokes ?? []) where x.visible { if x.type == 0, x.color.count > 2 { uses[ColourCode.text(x.color, x.opacity, .hex), default: 0] += 1 } else if x.isGradient { for (c, _) in x.stops where c.count > 2 { uses[ColourCode.text(c, c.count > 3 ? c[3] : 1, .hex), default: 0] += 1 } } }
        if let f = n.p.font { fonts.insert(f) }
        if n.loaded { todo += n.children } } }
      // So the first change that makes text wrap again doesn't wait for its font file. Finding the fonts takes longest and needs nothing of the document.
      Fonts.prepare(fonts.filter { $0.count > 1 }.map { var t = TextStyle(); t.family = $0[0]; t.style = $0[1]; return t })
      let top = uses.sorted { ($0.value, $1.key) > ($1.value, $0.key) }.prefix(64).map(\.key)
      DispatchQueue.main.async { if self.canvas.page === p { self.colours = top.compactMap { ColorField.parse($0) ?? ColorField.deep($0) } } } }
  }
  func sharp() {
    TextEditing.settle(canvas)
    if let t = nextTry { nextTry = nil; DispatchQueue.main.async { if self.canvas.selected === t.node { self.tryOut(t.node, t.edits) } } }
    hands.again(); if complete { collectColours() }; Warm.input()     // a page still being read has only some of its colours
    guard let shot else { return }
    mark("view drawn"); sharpAt = Date(); guard complete, !finishing else { return }; finishing = true
    if ProcessInfo.processInfo.environment["TERN_SELECT"] != nil, let n = canvas.page?.children.first.flatMap({ kids($0).first }) {
      let deep = ProcessInfo.processInfo.environment["TERN_SELECT"] == "deep" ? kids(n).last ?? n : n
      canvas.selected = deep; reveal(deep); fill(deep); if deep !== n { canvas.fit(deep.pageFrame) }
      if let e = engine, !deep.insideInstance {
        let old = deep.p.transform
        apply(deep, .move(CGPoint(x: 7, y: 9))); let moved = deep.p.transform?.tx == 7 && e.scene.doc.edits.count == 1
        undo.undo(); mark("edit applied: \(moved), undo restored: \(deep.p.transform == old && e.scene.doc.edits.isEmpty)"); undo.removeAllActions(); unsaved = false
      }
    }
    capture(shot)
  }
  func capture(_ shot: String) {
    DispatchQueue.main.asyncAfter(deadline: .now() + 1.5) {
      if let v = self.window.contentView, let l = v.layer ?? { v.wantsLayer = true; return v.layer }(), let c = CGContext(data: nil, width: Int(v.bounds.width * 2), height: Int(v.bounds.height * 2), bitsPerComponent: 8, bytesPerRow: 0, space: CGColorSpace(name: CGColorSpace.sRGB)!, bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue) {
        c.scaleBy(x: 2, y: 2); l.render(in: c)
        if let im = c.makeImage(), let d = CGImageDestinationCreateWithURL(URL(fileURLWithPath: shot + ".png") as CFURL, "public.png" as CFString, 1, nil) { CGImageDestinationAddImage(d, im, nil); CGImageDestinationFinalize(d) }
      }
      try? self.notes.write(toFile: shot + ".txt", atomically: true, encoding: .utf8)
      DispatchQueue.main.asyncAfter(deadline: .now() + 2) { NSApp.terminate(nil) }
    }
  }
  func showStatus() { edited.isHidden = !unsaved; let z = canvas.zoom * 100; status.stringValue = z < 1 ? String(format: "%.1f%%", z) : "\(Int(z.rounded()))%" }
  func changePage(_ i: Int, _ view: LastView? = nil) { endTrial(); leaving(); browser.remember(); started = Date(); canvas.show(preview: nil); load(i, view) }
  @objc func zoomToLayer() { if let n = layers.item(atRow: layers.clickedRow) as? Node { canvas.fit(n.pageFrame) } }

  // Editing
  func area(_ n: Node) -> CGRect { engine.map { e in e.sync { e.painter.affected(n.extent.applying(n.toPage)) } } ?? n.pageFrame }
  /// Draws an edit while a colour is being dragged. Nothing is recorded: `endTrial` puts the layer back, then the final edit is applied once.
  func tryOut(_ n: Node, _ edits: [Edit]) {
    guard let g = engine else { return }
    // One drawing at a time. While it is busy only the newest colour is kept, so the pointer never waits.
    if !canvas.idle { nextTry = (n, edits); return }
    // With several layers selected, a colour is tried on all of them.
    let l = picked.count > 1 && picked.contains { $0 === n } ? picked : [n]
    // Layers a slot shows from its component are the copy's own for as long as something is tried on them.
    if trial?.node !== n { endTrial(); borrowed = g.sync { g.scene.canTake(l) ? try? g.scene.filling(l) { (Step(), 0) }.0 : nil }; trial = (n, g.sync { g.scene.state(n) }); trials = g.sync { l.filter { $0 !== n }.map { ($0, g.scene.state($0)) } } }
    let before = l.map(area); g.sync { for m in l { for e in edits { _ = try? g.scene.edit(m, e) } } }; canvas.invalidate(before + l.map(area) + fresher())
  }
  func endTrial() {
    hands.stop()
    texting?.finish(); nextTry = nil; if sizing { sizing = false; canvas.ghost = nil; canvas.drawSelection() }
    guard let t = trial, let g = engine else { trial = nil; return }; trial = nil
    let all = [t] + trials; trials = []; let before = all.map { area($0.node) }; g.sync { for x in all { g.scene.restore(x.node, x.old) }; if let b = borrowed { _ = g.scene.revert(b, g.archive) } }; borrowed = nil; canvas.invalidate(before + all.map { area($0.node) } + fresher())
  }
  func apply(_ n: Node, _ e: Edit) {
    endTrial()
    // The rows for fills and strokes speak for everything selected.
    var all = false; switch e { case .paint, .effect, .line, .look: all = true; default: break }; if all { all = picked.count > 1 && picked.contains { $0 === n } }
    act(on: [n]) { g in (try g.scene.change((all ? picked : [n]).map { ($0, [e]) }), nil) }
  }
  func fill(_ n: Node?) {
    endTrial(); browser.trimmed(); if let p = points, !p.follow(n) { leavePoints(); return }
    Later.cancel("panel"); shareOut.fill(); guard ready, !handover.fill(n) else { work.knobs?.clear(); return }
    for (i, g) in groups.enumerated() { g.isHidden = (n == nil) != (i == groups.count - 1) }
    guard let n else { work.keep([]); showKnobs(); showSizes(); loneStyle(); return }
    work.keep(picked); defer { showKnobs() }
    if picked.count > 1 { fillMany(); return }
    panel { [self] in details(n); copyPanel(n); makingPanel(n); handoffRow(n); extras.panel(n); modes.fill([n]); wireVariables([n]); helpers.panel([n]); showKnobs() }; aligns.isHidden = !canAlign(n)
    kind.stringValue = n.isGroup ? "Group" : ["FRAME": "Frame", "TEXT": "Text", "INSTANCE": "Component copy", "SYMBOL": "Main component", "SECTION": "Section", "ROUNDED_RECTANGLE": "Rectangle", "ELLIPSE": "Ellipse", "VECTOR": "Vector", "LINE": "Line", "STAR": "Star", "REGULAR_POLYGON": "Polygon", "BOOLEAN_OPERATION": "Combined shape", "TRANSFORM": "Repeat group"][n.p.type ?? ""] ?? "Layer"
    let ok = n.isLoose, s = n.p.size ?? .zero, t = n.p.transform ?? .identity
    let v = ["Name": n.p.name ?? "", "X": Field.text(t.tx), "Y": Field.text(t.ty), "Width": Field.text(s.width), "Height": Field.text(s.height), "Rotation": Field.text(angle(t)), "Opacity": Field.text(Double(n.p.opacity ?? 1) * 100), "Radius": Field.text(Double(n.p.radii?.max() ?? 0))]
    let isBox = Painter.boxes.contains(n.p.type ?? "") && !["SECTION", "ELLIPSE"].contains(n.p.type ?? "") || n.isShape
    for (k, f) in fields { f.value = v[k]!; f.isEnabled = (ok || ["Opacity", "Radius"].contains(k)) && (!["Width", "Height"].contains(k) || canvas.canResize(n) || (k == "Width" && n.p.type == "LINE")) && (k != "Radius" || isBox) }
    if Set(n.p.radii ?? []).count > 1 { fields["Radius"]!.value = ""; fields["Radius"]!.isMixed = true }
    eye.isEnabled = true; eye.isOn = n.p.visible != false
    note.stringValue = "Part of a component copy. Its place, size and name come from the component."; note.isHidden = ok; limit(n)
  }
  /// Builds the lower half of the panel once the selection itself is on screen.
  func panel(_ f: @escaping () -> Void) {
    let l = picked, p = canvas.page
    Later.run("panel") { [weak self] in self?.steady("panel") { guard let self, self.ready, self.canvas.page === p, self.picked.count == l.count, zip(self.picked, l).allSatisfy({ $0 === $1 }) else { return }
      let at = self.focused(in: self.extra); f(); self.focus(at, in: self.extra); if l.count == 1, l[0].p.type == "TEXT" { self.canvas.drawSelection() } } }
  }
  func details(_ n: Node) {
    extra.arrangedSubviews.forEach { $0.removeFromSuperview() }
    func add(_ t: String, _ rows: [NSView]) { guard !rows.isEmpty else { return }; let g = Group(t, rows); extra.addArrangedSubview(g); g.widthAnchor.constraint(equalTo: extra.widthAnchor).isActive = true }
    func num(_ v: CGFloat) -> String { Field.text(Double(v)) }
    func paint(_ p: Paint) -> NSView {
      let pct = p.opacity < 0.995 ? "  \(num(p.opacity * 100))%" : ""
      if p.type == 0 { let c = NSColor(srgbRed: p.color[0], green: p.color[1], blue: p.color[2], alpha: 1), h = "#" + ColorField.hex(c); return ValueRow(p.visible ? "Solid" : "Hidden", h + pct, tint: c.withAlphaComponent(p.opacity), copy: h) }
      let names = [1: "Linear gradient", 2: "Radial gradient", 3: "Angular gradient", 4: "Diamond gradient", 5: "Image", 7: "Video", 8: "Pattern"]
      let hexes = p.stops.map { "#" + ColorField.hex(NSColor(srgbRed: $0.0[0], green: $0.0[1], blue: $0.0[2], alpha: 1)) }
      return ValueRow(names[p.type] ?? "Other", hexes.isEmpty ? (pct.isEmpty ? "100%" : pct) : hexes.joined(separator: " → ")) }
    if showText(n) {} else if let f = n.p.font, n.p.type == "TEXT" { add("Text", [ValueRow("Font", f[0]), ValueRow("Style", f[1])] + (n.p.fontSize.map { [ValueRow("Size", num($0))] } ?? []) + (n.p.text.map { [ValueRow("Content", $0)] } ?? [])) }
    scaler.show(); showFlow(n); showVector(n); showRepeat(n); showShape([n]); showStyles([n])
    let plain = n.p.type == "SECTION", canEdit = true
    func paints(_ title: String, _ list: PaintList, _ ps: [Paint], _ more: [NSView]) {
      if !canEdit { add(title, ps.reversed().map(paint) + (ps.isEmpty ? [] : more)); return }
      let plus = Button("", icon: "plus", .ghost, help: "Add " + title.lowercased()) { [weak self] in self?.apply(n, .paint(list, .add)) }
      let g = Group(title, (styleRow([n], list).map { [$0] } ?? ps.enumerated().reversed().map { paintRow(n, list, $0, $1) }) + (ps.isEmpty ? [] : more), accessory: plus); extra.addArrangedSubview(g); g.widthAnchor.constraint(equalTo: extra.widthAnchor).isActive = true }
    if n.p.type != "LINE" || n.p.fills?.isEmpty == false { paints("Fill", .fills, n.p.fills ?? [], []) }
    let width = n.isBox || n.p.type == "LINE" || n.isShape ? widthRows([n]) : [ValueRow("Width", num(n.p.strokeWeight ?? 1))]
    paints("Stroke", .strokes, n.p.strokes ?? [], width + (plain ? [] : (n.p.type == "LINE" ? lineRows(n) : borderRows(n)) + strokeRows([n]) + roughRows(n)))
    if !plain { effects([n]); return }
    let names = [0: "Inner shadow", 1: "Drop shadow", 2: "Layer blur", 3: "Background blur"]
    add("Effects", (n.p.effects ?? []).filter(\.visible).map { e in ValueRow(names[e.type] ?? "Effect", e.type < 2 ? "\(num(e.offset.x)), \(num(e.offset.y)), \(num(e.radius))" : num(e.radius), tint: e.type < 2 ? NSColor(srgbRed: e.color[0], green: e.color[1], blue: e.color[2], alpha: e.color[3]) : nil) })
  }
  func commit(_ k: String, _ text: String) {
    guard let one = canvas.selected, one.isLoose || ["Opacity", "Radius"].contains(k) else { return }
    if k == "Name" { rename(one, text); return }
    guard let d = Double(text) else { fill(one); return }
    change { [self] n in edits(k, CGFloat(d), n) }
  }
  /// What a new number in one of the main fields does to a layer.
  func edits(_ k: String, _ v: CGFloat, _ n: Node) -> [Edit] {
    let t = n.p.transform ?? .identity, s = n.p.size ?? .zero
    switch k {
    case "X": return [.move(CGPoint(x: v, y: t.ty))]
    case "Y": return [.move(CGPoint(x: t.tx, y: v))]
    case "Width": return [.resize(CGSize(width: v, height: s.height))]
    case "Height": return [.resize(CGSize(width: s.width, height: v))]
    case "Rotation": return [.transform(turned(t, s, v - CGFloat(angle(t))))]
    case "Radius": return [.radius(v)]
    default: return [.opacity(v / 100)] }
  }
  /// Turns a layer about its own centre. Positive is anticlockwise.
  func turned(_ t: CGAffineTransform, _ s: CGSize, _ degrees: CGFloat) -> CGAffineTransform {
    let c = CGPoint(x: s.width / 2, y: s.height / 2).applying(t)
    return t.concatenating(CGAffineTransform(translationX: -c.x, y: -c.y)).concatenating(CGAffineTransform(rotationAngle: -degrees * .pi / 180)).concatenating(CGAffineTransform(translationX: c.x, y: c.y))
  }
  func flip(_ h: Bool) {
    // Several layers flip as one picture, about the middle of the box around them.
    guard let f = canvas.selectionFrame else { return }; let many = picked.count > 1
    act { g in (try g.scene.change(g.scene.tops(picked).map { n in let s = n.p.size ?? .zero, up = n.parent?.toPage ?? .identity
      let own = CGAffineTransform(a: h ? -1 : 1, b: 0, c: 0, d: h ? 1 : -1, tx: h ? s.width : 0, ty: h ? 0 : s.height).concatenating(n.p.transform ?? .identity)
      let all = n.toPage.concatenating(CGAffineTransform(a: h ? -1 : 1, b: 0, c: 0, d: h ? 1 : -1, tx: h ? f.midX * 2 : 0, ty: h ? 0 : f.midY * 2)).concatenating(up.inverted())
      return (n, [.transform(many ? all : own)]) }), nil) }
  }
  @objc func undoEdit() { if let t = texting { t.back(); return }; points?.finish(); endTrial(); undo.undo() }
  @objc func redoEdit() { if let t = texting { t.forward(); return }; endTrial(); undo.redo() }
  @objc func zoomIn() { canvas.setZoom(canvas.zoom * 1.5, at: CGPoint(x: canvas.bounds.midX, y: canvas.bounds.midY)) }
  @objc func zoomOut() { canvas.setZoom(canvas.zoom / 1.5, at: CGPoint(x: canvas.bounds.midX, y: canvas.bounds.midY)) }
  @objc func actual() { canvas.setZoom(1, at: CGPoint(x: canvas.bounds.midX, y: canvas.bounds.midY)) }
  @objc func export() { exportFile() }
  /// `then` runs once the file is written, not when that was cancelled.
  func exportFile(then: (() -> Void)? = nil) {
    guard let e = engine, let u = url else { return }
    let p = NSSavePanel(); p.allowedContentTypes = [figType]; p.nameFieldStringValue = u.deletingPathExtension().lastPathComponent + (own ? " copy.fig" : " edited.fig")
    guard p.ask() == .OK, let out = p.url else { return }
    if let s = browser.session, !free(out, for: s) { return }
    if own, out.standardizedFileURL.path == u.standardizedFileURL.path { save(then: then); return }
    guard out.resolvingSymlinksInPath().path.lowercased() != u.resolvingSymlinksInPath().path.lowercased() else { let a = NSAlert(); a.messageText = "Choose a different name"; a.informativeText = "\(appName) never replaces the original file."; a.ask(); return }
    write(to: out, then: then)
  }
  /// `saving` makes the new file the design's own; otherwise it is a copy to pass on.
  func write(to out: URL, saving: Bool = false, then: (() -> Void)? = nil) {
    endTrial()
    guard let e = engine, let s = browser.session else { return }
    status.stringValue = saving ? "Saving…" : "Exporting…"; s.exporting += 1; let copy = s.own && !saving
    let now = e.sync { e.scene.stylesPending ? nil : e.scene.doc.changes }, at = revision
    DispatchQueue.global(qos: .userInitiated).async { let r = Result { () -> String? in 
        let cover = s.own ? e.shared { pause in (try? e.scene.page(0)).flatMap { e.painter.cover($0, pause: pause) } } : nil
        try e.scene.export(from: e.archive, to: out, changes: now ?? e.settled(), cover: cover); return saving ? try Archive(out).version : nil }
      DispatchQueue.main.async { s.exporting -= 1; if case .failure(let x) = r { NSAlert(error: x).ask() } else { if copy {} else if self.browser.session === s { self.exported = true; if self.revision == at { self.unsaved = false; self.window.isDocumentEdited = false } } else { s.exported = true; if s.revision == at { s.unsaved = false; self.safety.forget(s); self.browser.showTabs() } }
        if saving, case .success(let v) = r { self.saved(s, out, v) }
        if let r = self.root { Toast.show((saving ? "Saved " : "Exported ") + out.deletingPathExtension().lastPathComponent, .done, in: r, action: ("Show in Finder", { NSWorkspace.shared.activateFileViewerSelecting([out]) })) }; then?() }; self.showStatus() } }
  }
  func windowShouldClose(_ w: NSWindow) -> Bool { NSApp.terminate(nil); return false }

  // Layer list
  func kids(_ i: Any?) -> [Node] {
    if i == nil, let f = found { return f.reversed() }
    guard let n = i as? Node ?? canvas.page else { return [] }; return n.ready ?? engine?.sync { n.children } ?? [] }
  func outlineView(_ o: NSOutlineView, numberOfChildrenOfItem i: Any?) -> Int { kids(i).count }
  func outlineView(_ o: NSOutlineView, child x: Int, ofItem i: Any?) -> Any { let k = kids(i); return k[k.count - 1 - x] }
  func outlineView(_ o: NSOutlineView, isItemExpandable i: Any) -> Bool { (i as? Node)?.hasChildren ?? false }
  func outlineView(_ o: NSOutlineView, viewFor c: NSTableColumn?, item: Any) -> NSView? {
    let n = item as! Node, id = NSUserInterfaceItemIdentifier("cell"), v = o.makeView(withIdentifier: id, owner: nil) as? NSTableCellView ?? { let v = NSTableCellView(); v.identifier = id; let t = label(""), i = NSImageView(); t.allowsExpansionToolTips = true; v.addSubview(t); v.addSubview(i); v.textField = t; v.imageView = i
      for q in [t, i] as [NSView] { q.translatesAutoresizingMaskIntoConstraints = false; q.centerYAnchor.constraint(equalTo: v.centerYAnchor).isActive = true }
      NSLayoutConstraint.activate([i.leadingAnchor.constraint(equalTo: v.leadingAnchor), i.widthAnchor.constraint(equalToConstant: 14), t.leadingAnchor.constraint(equalTo: i.trailingAnchor, constant: 6), t.trailingAnchor.constraint(equalTo: v.trailingAnchor, constant: -56)]); return v }()
    let (icon, word) = Self.look(n)
    v.textField!.stringValue = (n.p.name ?? "").split(whereSeparator: \.isNewline).joined(separator: " "); v.textField!.textColor = n.p.visible == false ? Look.dim.withAlphaComponent(0.5) : Look.ink
    v.imageView!.image = Self.icon(icon, word); v.imageView!.contentTintColor = Self.isComponent(n, engine) ? UI.part : Look.dim; return v
  }
  private static var icons: [String: NSImage] = [:]
  private static func icon(_ name: String, _ type: String?) -> NSImage? { let k = name + (type ?? ""); if let i = icons[k] { return i }; let i = NSImage(systemSymbolName: name, accessibilityDescription: type); icons[k] = i; return i }
  func outlineView(_ o: NSOutlineView, rowViewForItem item: Any) -> NSTableRowView? {
    let n = item as! Node, id = NSUserInterfaceItemIdentifier("row"), r = o.makeView(withIdentifier: id, owner: nil) as? LayerRow ?? { let r = LayerRow(); r.identifier = id; return r }()
    r.toggle = { [weak self] in self?.apply(n, .visible(n.p.visible == false)) }; r.forced = n.p.visible == false; r.locked = n.p.pinned == true; r.lockable = n.isLoose; return r
  }
  func outlineViewSelectionDidChange(_ o: Notification) { guard !quiet else { return }; let n = layers.item(atRow: layers.selectedRow) as? Node; canvas.select(layers.selectedRowIndexes.compactMap { layers.item(atRow: $0) as? Node }.filter { $0 !== n } + (n.map { [$0] } ?? [])); fill(n)
    // Picking a layer you can't see, or a search result, takes you to it.
    if let n, found != nil || !canvas.visiblePage.intersects(n.pageFrame) { bring(n) }
  }
  /// Brings the panels in line with a new selection. The list may have to open many rows, so it comes after the canvas.
  func follow(_ n: Node?) {
    Later.run("reveal") { [weak self] in guard let self, self.canvas.selected === n else { return }; self.reveal(n) }; fill(n)
  }
  func reveal(_ n: Node?) {
    Later.cancel("reveal")
    quiet = true; defer { quiet = false }
    guard let n else { layers.deselectAll(nil); return }
    var opened = Set<ObjectIdentifier>(), shut: [Node] = []; let l = n === canvas.selected && picked.count <= 1000 ? picked : [n]     // opening the list for thousands would take longer than finding them
    for m in l { var chain: [Node] = [], k = m.parent; while let q = k, !opened.contains(ObjectIdentifier(q)) { chain.append(q); opened.insert(ObjectIdentifier(q)); k = q.parent }
      shut += chain.reversed().filter { $0 !== canvas.page && !layers.isItemExpanded($0) } }
    // In one go for all of them, so the rows in view are made one time.
    if !shut.isEmpty { NSAnimationContext.beginGrouping(); NSAnimationContext.current.duration = 0; layers.beginUpdates(); for q in shut { layers.expandItem(q) }; layers.endUpdates(); NSAnimationContext.endGrouping() }
    let rows = IndexSet(l.map { layers.row(forItem: $0) }.filter { $0 >= 0 }); if rows != layers.selectedRowIndexes { layers.selectRowIndexes(rows, byExtendingSelection: false) }
    let r = layers.row(forItem: n); if r >= 0 { layers.scrollRowToVisible(r) }
  }
}

extension Editor: NSMenuItemValidation {
  @objc func light() { Theme.current = .light }
  @objc func dark() { Theme.current = .dark }
  @objc func system() { Theme.current = .system }
  func validateMenuItem(_ i: NSMenuItem) -> Bool {
    if browser.player != nil, let a = i.action, !Browser.whilePlaying.contains(a) { return false }
    let t: [Selector: Theme] = [#selector(light): .light, #selector(dark): .dark, #selector(system): .system]
    if let a = i.action, let v = t[a] { i.state = Theme.current == v ? .on : .off }
    if let u = undoItem(i) { return u }; guard let a = i.action else { return true }
    // What needs a design, or something selected in it, is off without one.
    if !ready || engine == nil { return Self.always.contains(a) }
    return canvas.selected != nil || !Self.onLayers.contains(a)
  }
  private static let always: Set<Selector> = [#selector(newDesign), #selector(browse), #selector(commandPanel), #selector(light), #selector(dark), #selector(system)]
  private static let onLayers: Set<Selector> = [#selector(swapPaints), #selector(pasteOnTop), #selector(pasteInstead), #selector(copySVG), #selector(copyCSS), #selector(tidyPicked), #selector(toggleLocked), #selector(selectOthers), #selector(copy(_:)), #selector(cut(_:)), #selector(exportLayers), #selector(duplicateLayer), #selector(copyPicture), #selector(groupLayers), #selector(ungroupLayers), #selector(frameLayers), #selector(toFront), #selector(toBack), #selector(bringForward), #selector(sendBackward), #selector(toggleShown), #selector(deleteLayer),
    #selector(alignLeft), #selector(alignMiddleAcross), #selector(alignRight), #selector(alignTop), #selector(alignMiddleDown), #selector(alignBottom), #selector(spaceAcross), #selector(spaceDown), #selector(makeComponent), #selector(combineVariants), #selector(addVariant), #selector(goToMain), #selector(pushToMain), #selector(selectMatching), #selector(replaceEveryUse), #selector(resetCopies), #selector(detachCopies)]
}

final class LayerList: NSOutlineView {
  private(set) lazy var pointing = RowPointing(self)
  override func updateTrackingAreas() { super.updateTrackingAreas(); pointing.track() }
  override func didAdd(_ v: NSTableRowView, forRow r: Int) { super.didAdd(v, forRow: r); (v as? LayerRow)?.hover = false; pointing.soon() }
  override func layout() { super.layout(); pointing.soon() }
  var drags: LayerDrag?
  override func acceptsFirstMouse(for e: NSEvent?) -> Bool { true }
  override func menu(for e: NSEvent) -> NSMenu? { drags?.menu(e); return nil }
  override func becomeFirstResponder() -> Bool { let ok = super.becomeFirstResponder(); enclosingScrollView?.outline(ok); return ok }
  override func resignFirstResponder() -> Bool { enclosingScrollView?.outline(false); return super.resignFirstResponder() }
  /// AppKit ignores a click on a row while the window is not in front. Here it selects, like everywhere else in Tern.
  override func mouseDown(with e: NSEvent) {
    let p = convert(e.locationInWindow, from: nil), r = row(at: p)
    if r >= 0, let d = drags, !frameOfOutlineCell(atRow: r).contains(p) { d.down(e, r) } else { super.mouseDown(with: e) }; pointing.soon()
  }
}
final class TopView: NSView { override var isFlipped: Bool { true }
  override func draw(_ r: NSRect) { UI.panel.setFill(); r.fill() } }
/// Keeps the slim scroller floating over the content, whatever the system mouse setting is.
final class PanelScroll: NSScrollView {
  override var scrollerStyle: NSScroller.Style { get { .overlay } set { super.scrollerStyle = .overlay } }
}

final class App: NSObject, NSApplicationDelegate {
  var editor: Editor!, waiting: [URL] = [], driver: Driver?
  func applicationDidFinishLaunching(_ n: Notification) {
    Theme.apply(); if Gallery.start() { return }
    let last = Prefs.tabs; editor = Editor(); let bar = NSMenu()
    func menu(_ t: String, _ items: [(String, Selector, String, NSEvent.ModifierFlags, AnyObject?)]) { let m = NSMenu(title: t); for i in items { let x = m.addItem(withTitle: i.0, action: i.1, keyEquivalent: i.2); x.keyEquivalentModifierMask = i.3; x.target = i.4 }; let h = NSMenuItem(); h.submenu = m; bar.addItem(h) }
    menu(appName, [("About \(appName)", #selector(NSApplication.orderFrontStandardAboutPanel(_:)), "", .command, NSApp), ("Check for Updates…", #selector(Editor.lookForUpdates), "", .command, editor), ("Settings…", #selector(Browser.openSettings), ",", .command, editor.browser), ("Hide \(appName)", #selector(NSApplication.hide(_:)), "h", .command, NSApp), ("Quit \(appName)", #selector(NSApplication.terminate(_:)), "q", .command, NSApp)])
    menu("File", [("New Design", #selector(Editor.newDesign), "n", .command, editor), ("Open…", #selector(Editor.browse), "o", .command, editor), ("Save", #selector(Editor.save as (Editor) -> () -> Void), "s", .command, editor), ("Place Image…", #selector(Editor.placeImages), "k", [.command, .shift], editor), ("Export .fig…", #selector(Editor.export), "e", [.command, .shift], editor), ("Export Selected Layers…", #selector(Editor.exportLayers), "s", [.command, .shift], editor)])
    menu("Edit", [("Undo", #selector(Editor.undoEdit), "z", .command, editor), ("Redo", #selector(Editor.redoEdit), "z", [.command, .shift], editor), ("Duplicate", #selector(Editor.duplicateLayer), "d", .command, editor), ("Select All", #selector(NSText.selectAll(_:)), "a", .command, nil), ("Cut", #selector(NSText.cut(_:)), "x", .command, nil), ("Copy", #selector(NSText.copy(_:)), "c", .command, nil), ("Paste", #selector(NSText.paste(_:)), "v", .command, nil), ("Copy as PNG", #selector(Editor.copyPicture), "c", [.command, .shift], editor)])
    menu("Arrange", [("Group", #selector(Editor.groupLayers), "g", .command, editor), ("Ungroup", #selector(Editor.ungroupLayers), "g", [.command, .shift], editor), ("Frame Selection", #selector(Editor.frameLayers), "g", [.command, .option], editor), ("Auto Layout", #selector(Editor.autoLayout), "a", [.command, .option], editor), ("Wrap in Section", #selector(Editor.wrapInSection), "", .command, editor), ("Mark as Ready to Build", #selector(Editor.markReady), "", .command, editor),
      ("Bring to Front", #selector(Editor.toFront), "]", [.command, .option], editor), ("Bring Forward", #selector(Editor.bringForward), "]", .command, editor), ("Send Backward", #selector(Editor.sendBackward), "[", .command, editor), ("Send to Back", #selector(Editor.toBack), "[", [.command, .option], editor),
      ("Align Left", #selector(Editor.alignLeft), "", .command, editor), ("Align Centre", #selector(Editor.alignMiddleAcross), "", .command, editor), ("Align Right", #selector(Editor.alignRight), "", .command, editor), ("Align Top", #selector(Editor.alignTop), "", .command, editor), ("Align Middle", #selector(Editor.alignMiddleDown), "", .command, editor), ("Align Bottom", #selector(Editor.alignBottom), "", .command, editor),
      ("Space Evenly Across", #selector(Editor.spaceAcross), "", .command, editor), ("Space Evenly Down", #selector(Editor.spaceDown), "", .command, editor), ("Show or Hide", #selector(Editor.toggleShown), "h", [.command, .shift], editor)])
    menu("Component", [("Make Component", #selector(Editor.makeComponent), "k", [.command, .option], editor), ("Combine as Variants", #selector(Editor.combineVariants), "", .command, editor), ("Add Variant", #selector(Editor.addVariant), "", .command, editor), ("Go to Main Component", #selector(Editor.goToMain), "", .command, editor), ("Back to Copy", #selector(Editor.backToCopy), "", .command, editor), ("Push Changes to Main", #selector(Editor.pushToMain), "", .command, editor), ("Select in All Variants", #selector(Editor.selectMatching), "", .command, editor), ("Replace Every Use…", #selector(Editor.replaceEveryUse), "", .command, editor), ("Reset All Changes", #selector(Editor.resetCopies), "", .command, editor), ("Detach", #selector(Editor.detachCopies), "b", [.command, .option], editor)])
    menu("Page", [("New Page", #selector(Editor.newPage), "", .command, editor), ("Add Divider", #selector(Editor.newDivider), "", .command, editor), ("Rename Page", #selector(Editor.renameThisPage), "", .command, editor), ("Duplicate Page", #selector(Editor.copyThisPage), "", .command, editor), ("Delete Page", #selector(Editor.removeThisPage), "", .command, editor)])
    menu("View", [("Zoom In", #selector(Editor.zoomIn), "=", .command, editor), ("Zoom Out", #selector(Editor.zoomOut), "-", .command, editor), ("Actual Size", #selector(Editor.actual), "0", .command, editor), ("Light", #selector(Editor.light), "", .command, editor), ("Dark", #selector(Editor.dark), "", .command, editor), ("Match System", #selector(Editor.system), "", .command, editor)])
    editor.browser.menus(bar); editor.commandMenus(bar); bar.insertItem(editor.agents.menuItem(), at: bar.numberOfItems - 1); editor.agents.start()
    CompareMenu.add(to: bar, editor); editor.shapeMenus(bar); editor.handMenus(bar); Extras.add(to: bar, editor); editor.helpers.menus(bar)
    NSApp.mainMenu = bar; if !Driver.hidden { editor.window.makeKeyAndOrderFront(nil); NSApp.activate(ignoringOtherApps: true) }
    editor.updates.start(); driver = Driver(editor)
    if let s = editor.shot, waiting.isEmpty { editor.capture(s) } else {
      // A double-clicked design comes to the front of the ones from last time.
      let again = Updates.reopens(); if Prefs.reopens || again { editor.browser.restore(last.files, waiting.isEmpty ? last.at : -1) }; waiting.forEach(editor.open); waiting = [] }
  }
  func application(_ a: NSApplication, open urls: [URL]) { if editor == nil { waiting += urls } else { urls.forEach(editor.open) } }
  func applicationShouldTerminate(_ s: NSApplication) -> NSApplication.TerminateReply { editor.browser.mayQuit() ? .terminateNow : .terminateCancel }
  func applicationWillTerminate(_ n: Notification) { editor?.updates.finish() }
}
let app = Driver.hidden ? QuietApp.shared : NSApplication.shared, delegate = App()
Kept.folder = FileManager.default.urls(for: .cachesDirectory, in: .userDomainMask).first?.appendingPathComponent("Tern/Designs")
app.setActivationPolicy(Driver.hidden ? .accessory : .regular); app.delegate = delegate; app.run()
