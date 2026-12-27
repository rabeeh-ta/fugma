import AppKit
import UniformTypeIdentifiers
import CryptoKit
import FigCodec

let figType = UTType(filenameExtension: "fig") ?? .data
func label(_ s: String, _ size: CGFloat = 12, _ c: NSColor = Look.dim, _ w: NSFont.Weight = .regular) -> NSTextField {
  let l = NSTextField(labelWithString: s); l.font = UI.font(size, w); l.textColor = c; l.lineBreakMode = .byTruncatingTail; return l }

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
  /// Also those whose file isn't there any more.
  static var stored: [URL] { (Share.store.stringArray(forKey: "recent") ?? []).map { URL(fileURLWithPath: $0) } }
  static func add(_ u: URL) { guard !Drafts.has(u) else { return }; Share.store.set(Array(([u.path] + all.map(\.path).filter { $0 != u.path }).prefix(8)), forKey: "recent") }
  static func put(_ l: [URL]) { Share.store.set(l.map(\.path), forKey: "recent") }
}
final class FileCard: Control {
  let url: URL, run: () -> Void; private var picture: NSImage?
  /// Takes it off the list of recent designs. The file stays where it is.
  var forget: (() -> Void)?, forgetAll: (() -> Void)?, rename: ((String) -> Void)?, duplicate: (() -> Void)?; private let typing = NameField()
  private var detail = ""
  /// `left`: changes to it are waiting to be saved or exported.
  init(_ u: URL, left: Bool = false, run: @escaping () -> Void) {
    url = u; self.run = run; super.init(frame: .zero); toolTip = u.path
    setAccessibilityElement(true); setAccessibilityRole(.button); setAccessibilityLabel("Open " + u.deletingPathExtension().lastPathComponent)
    if let v = try? u.resourceValues(forKeys: [.fileSizeKey, .contentModificationDateKey]) {
      let f = RelativeDateTimeFormatter(); f.dateTimeStyle = .named
      detail = [v.contentModificationDate.map { "Edited " + f.localizedString(for: min($0, Date()), relativeTo: Date()) }, v.fileSize.map { ByteCountFormatter.string(fromByteCount: Int64($0), countStyle: .file) }].compactMap { $0 }.joined(separator: " · ") }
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
  /// Its height at a width: the picture, and below it the name and when it was changed.
  static func tall(_ w: CGFloat) -> CGFloat { (w * 0.545).rounded() + 52 }
  override var intrinsicContentSize: NSSize { NSSize(width: 280, height: Self.tall(280)) }
  override var acceptsFirstResponder: Bool { true }
  var name: String { url.deletingPathExtension().lastPathComponent }
  override func draw(_ r: NSRect) {
    let whole = NSBezierPath(roundedRect: bounds.insetBy(dx: 0.5, dy: 0.5), xRadius: 13, yRadius: 13), top = NSRect(x: 0, y: 0, width: bounds.width, height: bounds.height - 52); (pressed ? UI.raised : UI.panel).setFill(); whole.fill()
    NSGraphicsContext.saveGraphicsState(); whole.addClip(); UI.raised.setFill(); top.fill()
    if let im = picture, im.size.width > 0, im.size.height > 0 { NSBezierPath(rect: top).addClip(); let k = max(top.width / im.size.width, top.height / im.size.height), s = NSSize(width: im.size.width * k, height: im.size.height * k)
      im.draw(in: NSRect(x: top.midX - s.width / 2, y: top.midY - s.height / 2, width: s.width, height: s.height), from: .zero, operation: .sourceOver, fraction: 1, respectFlipped: true, hints: [.interpolation: NSImageInterpolation.high.rawValue]) }
    NSGraphicsContext.restoreGraphicsState(); UI.line.setFill(); NSRect(x: 0, y: top.maxY - 1, width: bounds.width, height: 1).fill()
    let on = focused; (on ? UI.brand : hovering ? UI.lineHover : UI.line).setStroke(); whole.lineWidth = on ? 2 : 1; whole.stroke()
    let q = NSRect(x: 16, y: top.maxY + 18, width: 16, height: 16); UI.brand.setFill(); NSBezierPath(roundedRect: q, xRadius: 3, yRadius: 3).fill(); UI.symbol("pencil.tip", 9, UI.onAccent)?.paint(in: q)
    write(name, UI.font(11, .medium), UI.ink, in: NSRect(x: 42, y: top.maxY + 9, width: bounds.width - 58, height: 17)); write(detail, UI.font(11), UI.dim, in: NSRect(x: 42, y: top.maxY + 26, width: bounds.width - 58, height: 17)) }
  override func mouseDown(with e: NSEvent) { settle(); if press(in: bounds, { pressed = $0 }) { run() } }
  override func rightMouseDown(with e: NSEvent) { Tooltip.hide(); ContextMenu.show(entries, at: e, in: self) }
  private var entries: [MenuEntry] {
    var l = [MenuEntry("Open", icon: "folder", run: run)]
    if let forget { let u = url; l += [MenuEntry("Show in Finder", icon: "magnifyingglass") { NSWorkspace.shared.activateFileViewerSelecting([u]) }, .separator]
      if let rename { l.append(MenuEntry("Rename", icon: "pencil") { [weak self] in guard let self else { return }; self.typing.begin(self.name, help: "File name", in: self, NSRect(x: 34, y: self.bounds.height - 49, width: self.bounds.width - 44, height: 24), rename) }) }; if let duplicate { l.append(MenuEntry("Duplicate", icon: "plus.square.on.square", run: duplicate)) }
      l += [.separator, MenuEntry("Remove from Recents", icon: "xmark", shortcut: "⌫", run: forget)] }
    if let forgetAll { l.append(MenuEntry("Clear All Recents", run: forgetAll)) }
    return l }
  override func keyDown(with e: NSEvent) { if [36, 49].contains(e.keyCode) { run() } else if [51, 117].contains(e.keyCode), let forget { forget() } else { super.keyDown(with: e) } }
  override func accessibilityPerformPress() -> Bool { run(); return true }
  override func accessibilityPerformShowMenu() -> Bool { MenuList.show(entries, from: NSRect(x: 16, y: bounds.height - 40, width: 1, height: 18), in: self); return true }
}
/// A value you can click to copy.
final class ValueRow: Control {
  /// Runs when it is pressed, after the value was copied. With `opens` nothing is copied.
  var then: (() -> Void)?, opens = false
  let name: String, value: String, tint: NSColor?, copy: String; private var copied = false
  init(_ name: String, _ value: String, tint: NSColor? = nil, copy: String? = nil) { self.name = name; self.value = value; self.tint = tint; self.copy = copy ?? value; super.init(frame: .zero); toolTip = "Click to copy"; setAccessibilityElement(true); setAccessibilityRole(.button); setAccessibilityLabel("\(name) \(value), copy") }
  required init?(coder: NSCoder) { nil }
  override func draw(_ r: NSRect) {
    if hovering { UI.field.setFill(); NSBezierPath(roundedRect: bounds.insetBy(dx: -4, dy: 0), xRadius: UI.radius, yRadius: UI.radius).fill() }
    if focused { UI.accent.setStroke(); let l = NSBezierPath(roundedRect: bounds.insetBy(dx: 0.75, dy: 0.75), xRadius: 5, yRadius: 5); l.lineWidth = 1.5; l.stroke() }
    var x: CGFloat = 0
    if let t = tint { let p = NSBezierPath(roundedRect: NSRect(x: 0.5, y: bounds.midY - 8, width: 16, height: 16), xRadius: 4, yRadius: 4); t.seen.setFill(); p.fill(); UI.lineHover.setStroke(); p.stroke(); x = 24 }
    let st = NSMutableParagraphStyle(); st.lineBreakMode = .byTruncatingTail
    let right = NSMutableParagraphStyle(); right.lineBreakMode = .byTruncatingTail; right.alignment = .right
    NSAttributedString(string: name, attributes: [.font: UI.font(), .foregroundColor: tint == nil ? UI.dim : UI.ink, .paragraphStyle: st]).draw(in: NSRect(x: x, y: bounds.midY - 7, width: 96, height: 15))
    NSAttributedString(string: copied ? "Copied" : value, attributes: [.font: UI.font(), .foregroundColor: copied ? UI.accent : UI.ink, .paragraphStyle: right]).draw(in: NSRect(x: 84, y: bounds.midY - 7, width: bounds.width - 84, height: 15))
  }
  override var acceptsFirstResponder: Bool { takesFocus }
  override func keyDown(with e: NSEvent) { if [36, 49, 76].contains(e.keyCode) { press() } else { super.keyDown(with: e) } }
  override func mouseDown(with e: NSEvent) { press() }
  private func press() { defer { then?() }; if opens { return }; Share.copy(copy); copied = true; needsDisplay = true
    DispatchQueue.main.asyncAfter(deadline: .now() + 0.9) { [weak self] in self?.copied = false; self?.needsDisplay = true } }
  override func accessibilityPerformPress() -> Bool { press(); return true }
}
final class Bar: NSView { override var mouseDownCanMoveWindow: Bool { true }
  override func draw(_ r: NSRect) { UI.raised.setFill(); bounds.fill(); UI.line.setFill(); NSRect(x: 0, y: 0, width: bounds.width, height: 1).fill() } }

final class Editor: NSObject, NSWindowDelegate, NSOutlineViewDataSource, NSOutlineViewDelegate {
  /// Its own window, and the one it works in: as the second half of a split that is the window of its host.
  let frame: NSWindow; weak var host: Editor?; var window: NSWindow { host?.frame ?? frame }
  let canvas = Canvas(frame: .zero), layers = LayerList(), pages = PageList(), status = ZoomButton()
  /// What the numbers of the open file mean. Painting asks this instead of the document.
  var profile = ColorProfile.srgb, redraws = false
  var engine: Engine? { didSet { guard engine !== oldValue else { return }; let p = engine.map { g in g.sync { g.scene.profile } } ?? .srgb; redraws = false; if p != profile { profile = p; repaintColors() } } }
  var url: URL?, pageIndex = 0, revision = 0, quiet = false, started = Date()
  var undo = FileUndo() { didSet { undo.editor = self } }
  /// Where the keyboard goes back to after a field, while another window is used.
  weak var focusHome: NSView?; var seenLooks: [Bool]?
  /// Who works with the file from outside, beside the main button.
  lazy var agentChips = AgentChips(self)
  private(set) lazy var multi = MultiEdit(self)
  lazy var browser = Browser(self)
  lazy var handover = Handover(self)
  lazy var statusTags = StatusTags(self)
  lazy var kindMenu = KindMenu(kind) { [weak self] in self?.kindEntries() ?? [] }
  lazy var readyBoard = ReadyBoard(self)
  lazy var focusBoard = FocusBoard(self)
  lazy var linker = LinkMode(self)
  lazy var modes = ModeBoard(self)
  lazy var extras = Extras(self)
  lazy var shareOut = ShareOut(self)
  lazy var scaler = Scaler(self)
  lazy var tracks = TrackDesk(self)
  lazy var hands = Hands(self)
  private(set) var slotMarks: SlotMarks?, slotPlus: SlotPlus?, setPlus: SetPlus?, propertyGlow: PropertyGlow?
  private(set) lazy var rail = Rail(self); private(set) lazy var fonts = FontWatch(self); var fontWindow: MissingFonts?, checkWindow: CheckWindow?, exportWindow: ExportWindow?
  private(set) lazy var slimHead = SlimHead(self)
  private(set) lazy var inspector = Inspector(self)
  private(set) lazy var dock = ToolDock(self)
  private(set) lazy var vectorBar = VectorBar(self)
  private(set) lazy var fileHead = FileHead(self)
  var unsaved = false { didSet { revision += 1; browser.preview?.changed(); browser.editedChanged(); if !told { safety.changed(self) }; Comparison.current?.edited(); extras.changed(); fonts.changed(); weigher.changed(); alike() } }
  var exported = false { didSet { alike() } }
  /// What it says now comes from the same file in another tab.
  var told = false
  var root: NSView?, colours: [NSColor] = [], coloursOf: Node?, trial: (node: Node, old: Snapshot)?, trials: [(node: Node, old: Snapshot)] = [], nextTry: (node: Node, edits: [Edit])?, borrowed: Step?
  /// The outline on the canvas shows a size that is still being dragged in the panel.
  let work = Paintwork()
  var points: PointEditor? { didSet { vectorBar.follow(points) } }
  /// The picture that is being cropped.
  var cropping: CropView?
  /// The bar for making an outline simpler or moving it, while it is open.
  var tuning: TuneBar?
  var linkShown: Canvas.Linked?, texting: TextEditing?, textPanel: TextPanel?, stylePanel: StylePanel?
  /// What the buttons in the panel open beside it, by the place it belongs to, and the one to open as soon as the panel has it.
  var asides: [String: Aside] = [:], wantsAside: String?
  let fields = ["Name": Field("", numeric: false, help: "Layer name"), "X": Field("X", help: "Horizontal position"), "Y": Field("Y", help: "Vertical position"),
    "Width": Field("W", range: 0...1e6, help: "Width"), "Height": Field("H", range: 0...1e6, help: "Height"),
    "Rotation": Field(icon: "tern.angle", suffix: "°", range: -360...360, help: "Rotation"), "Opacity": Field(icon: "tern.opacity", suffix: "%", range: 0...100, help: "Layer opacity"), "Radius": Field(icon: "tern.corner", range: 0...1e5, help: "Corner radius")]
  let note = label("", 11), empty = label("Select a layer to see its properties.", 12)
  var eye: Button!, groups: [NSView] = [], ready = false
  /// Takes a layer out of the arrangement of the frame around it, so that it is placed by hand.
  lazy var placed: Button = { let b = Button("", icon: "plus.viewfinder", .ghost, help: "Ignore auto layout") { [weak self] in if let self { place(byHand: placed.chosen) } }; b.toggles = true; b.isHidden = true; return b }()
  let extra = NSStackView(), kind = label("", 11, UI.dim, .medium), edited = label("Edited", 11, UI.accent, .medium), count = label("", 11), search = Field(icon: "magnifyingglass", numeric: false, help: "Find a screen or section")
  var keepButton: Button?, pagePanel: PagePanel?, keysPanel: ShortcutPanel?, floorTall: NSLayoutConstraint?
  var aligns: NSView!, spaces: NSView!
  /// The row of a new text while it is typed, see TypedRow. It is no layer yet.
  var typedRow: Node?
  var found: [Node]? { didSet { if found == nil, hands.kind != nil { hands.kind = nil } } }

  override init() {
    frame = MainWindow(contentRect: NSRect(x: 0, y: 0, width: 1320, height: 820), styleMask: [.titled, .closable, .miniaturizable, .resizable, .fullSizeContentView], backing: .buffered, defer: false)
    super.init(); Desk.add(self); undo.editor = self
    window.title = appName; window.titlebarAppearsTransparent = true; window.titleVisibility = .hidden; smallest(); window.delegate = self; window.isReleasedWhenClosed = false; window.center()
    if Share.store === UserDefaults.standard { if Desk.editors.count == 1 { window.setFrameAutosaveName("Main") } }     // the size and place of last time, but not from tests
    canvas.onSelect = { [weak self] n in self?.browser.preview?.chosen(n); self?.follow(n); self?.canvas.readable.chosen(); self?.warmFonts() }
    wireSelection()
    canvas.onMove = { [weak self] in self?.browser.resting.moved() }; canvas.onView = { [weak self] in self?.hands.viewMoved(); self?.showStatus(); self?.nameTyping.follow(); self?.canvas.subviews.forEach { $0.needsDisplay = true } }
    // Shortcuts work wherever the focus is, except while typing. Lists and buttons keep the keys they use themselves.
    NSEvent.addLocalMonitorForEvents(matching: .keyDown) { [weak self] raw in
      guard let self, Desk.front === self else { return raw }; if let p = self.browser.player, raw.window === self.window { return p.takes(raw) ? nil : raw }
      if let v = self.browser.preview, raw.window === self.window, v.hasKeys, v.takes(raw) { return nil }
      if SketchOpening.takes(raw) { return nil }
      if self.sizeKey(raw) { return nil }; guard let e = raw.window === self.window ? self.heard(raw) : raw else { return nil }
      if self.ready, e.window === self.window, let l = self.focusBoard.view, let r = self.window.firstResponder, !(r is NSText), !(r is TextEditing) { return l.takes(e) ? nil : e }
      if e.keyCode == 97, self.ready, e.window === self.window, Popup.current == nil, e.modifierFlags.intersection([.command, .option, .control]).isEmpty { self.hop(e.modifierFlags.contains(.shift) ? -1 : 1); return nil }
      guard self.ready, e.window === self.window, let r = self.window.firstResponder, !(r is NSText), !(r is TextEditing), r !== self.canvas else { return e }
      if let l = self.modes.list, let v = r as? NSView, v.isDescendant(of: l) { return l.takes(e) ? nil : e }
      if let l = self.readyBoard.view, let v = r as? NSView, v.isDescendant(of: l) { return l.takes(e) ? nil : e }
      if e.modifierFlags.contains(.command) { return self.key(e) ? nil : e }
      if self.keeps(e.keyCode, r) || (r is FileCard) { return e }
      if e.keyCode == 53, !(r is LayerList) { self.window.makeFirstResponder(self.canvas); return nil }     // back to the design, with what was selected
      self.window.makeFirstResponder(self.canvas); self.canvas.keyDown(with: e); return nil
    }
    canvas.onOverlay = { [weak self] in if let self, Desk.front === self { agents.place() } }
    canvas.onSharp = { [weak self] in self?.sharp() }
    home()
  }
  func home() { ready = false; let s = StartView(frame: .zero); s.open = { [weak self] in self?.open($0) }; s.browse = { [weak self] in self?.browse() }; s.create = { [weak self] in self?.newDesign() }; s.main = { [weak self] in self?.openMain($0) }; s.again = { [weak self] in if self?.browser.session == nil { self?.home() } }; browser.show(s) }
  @objc func browse() { let p = NSOpenPanel(); p.allowedContentTypes = [figType, sketchType, .png, .jpeg]; if p.ask() == .OK, let u = p.url { open(u) } }

  var leftWide: NSLayoutConstraint!, rightWide: NSLayoutConstraint!
  /// The panel beside the bar at the far left, the line above the layers, and what narrows them down.
  lazy var weigher = Weigher(self); var meter: MemoryMeter?, fileStack: NSStackView!
  private(set) var leftSide: NSView!, layerHead: ListHead!, finder: NSStackView!
  /// Shows the search and the filter above the layers, or puts them away again.
  @objc func filterLayers() {
    guard ready, browser.showing == nil else { NSSound.beep(); return }; if finder.isHidden { browser.look(0); if layerHead.folded { layerHead.arrow.accessibilityPerformPress() }; finder.isHidden = false; leftSide.layoutSubtreeIfNeeded(); window.makeFirstResponder(search.subviews.first { ($0 as? NSTextField)?.isEditable == true }); return }
    finder.isHidden = true; hands.kind = nil; search.value = ""; find(""); window.makeFirstResponder(canvas) }
  func layout() {
    if let r = root { browser.show(r); ready = true; return }
    slotMarks = SlotMarks(self); slotPlus = SlotPlus(self); setPlus = SetPlus(self); propertyGlow = PropertyGlow(canvas)
    // Pages and layers
    let col = NSTableColumn(identifier: .init("name")); layers.addTableColumn(col); layers.outlineTableColumn = col; layers.autoresizesOutlineColumn = false; layers.columnAutoresizingStyle = .noColumnAutoresizing; layers.headerView = nil; layers.dataSource = self; layers.delegate = self
    layers.backgroundColor = UI.panel; layers.rowHeight = 32; layers.indentationPerLevel = 24; layers.target = self; layers.doubleAction = #selector(zoomToLayer); layers.intercellSpacing = .zero; layers.focusRingType = .none; layers.style = .plain; layers.setAccessibilityLabel("Layers")
    let scroll = PanelScroll(); scroll.documentView = layers; scroll.hasVerticalScroller = true; scroll.drawsBackground = false; scroll.verticalScroller = SlimScroller(); scroll.scrollerStyle = .overlay; scroll.automaticallyAdjustsContentInsets = false; scroll.hasHorizontalScroller = true; scroll.horizontalScroller = SlimScroller(); scroll.horizontalScrollElasticity = .none; layers.wide()
    pages.seek = { [weak self] in self?.seek(replacing: false) }; wirePages(); pages.pick = { [weak self] in self?.changePage($0) }; search.placeholder = "Find a layer"; search.typed = { [weak self] in self?.find($0) }
    layerHead = ListHead("Layers", [Button("", icon: "tern.collapse", .ghost, size: .compact, help: "Collapse layers (⌥L)") { [weak self] in self?.foldAll() }]) { [weak self, weak scroll] in guard let self, let scroll else { return }; layerHead.folded.toggle(); scroll.isHidden = layerHead.folded }
    finder = NSStackView(views: [search, count, hands.sieve, Button("", icon: "xmark", .ghost, size: .compact, help: "Close") { [weak self] in self?.filterLayers() }]); finder.spacing = 4; finder.edgeInsets = NSEdgeInsets(top: 0, left: 16, bottom: 8, right: 4); finder.isHidden = true
    var tall: CGFloat = 0; let split = Grip(across: false, "Height of the page list", moved: { [weak self] in self?.pages.size(tall + $0) }, reset: { [weak self] in self?.pages.size(nil) }); split.began = { [weak self] in tall = self?.pages.rowsTall ?? 0 }
    split.translatesAutoresizingMaskIntoConstraints = false; split.heightAnchor.constraint(equalToConstant: 9).isActive = true
    let file = NSStackView(views: [fileHead, pages, split, layerHead, finder, scroll]); file.orientation = .vertical; file.spacing = 0; for v in file.arrangedSubviews { v.widthAnchor.constraint(equalTo: file.widthAnchor).isActive = true }; file.setHuggingPriority(.init(1), for: .vertical); fileStack = file; showMemory()
    // The bar at the far left, and beside it the pages and layers or the components.
    leftSide = NSView(); for v in browser.leftPanel([file]) { v.translatesAutoresizingMaskIntoConstraints = false; leftSide.addSubview(v); NSLayoutConstraint.activate([v.topAnchor.constraint(equalTo: leftSide.topAnchor), v.leadingAnchor.constraint(equalTo: leftSide.leadingAnchor), v.trailingAnchor.constraint(equalTo: leftSide.trailingAnchor), v.bottomAnchor.constraint(equalTo: leftSide.bottomAnchor)]) }
    let left = NSView(); for v in [rail, leftSide] as [NSView] { v.translatesAutoresizingMaskIntoConstraints = false; left.addSubview(v); NSLayoutConstraint.activate([v.topAnchor.constraint(equalTo: left.topAnchor), v.bottomAnchor.constraint(equalTo: left.bottomAnchor)]) }
    NSLayoutConstraint.activate([rail.leadingAnchor.constraint(equalTo: left.leadingAnchor), rail.widthAnchor.constraint(equalToConstant: Rail.wide), leftSide.leadingAnchor.constraint(equalTo: rail.trailingAnchor), leftSide.trailingAnchor.constraint(equalTo: left.trailingAnchor)])
    // Properties
    wireSums(); for (k, f) in fields { f.commit = { [weak self] in self?.commit(k, $0) }; f.scrubbed = { [weak self] in self?.commit(k, Field.text($0)) }; if f.numeric { f.scrubbing = { [weak self] in self?.preview(k, CGFloat($0)) } } }
    empty.maximumNumberOfLines = 0; empty.lineBreakMode = .byWordWrapping; empty.preferredMaxLayoutWidth = 200
    extra.orientation = .vertical; extra.alignment = .leading; extra.spacing = 0
    groups = inspector.fixed + [extra, { let v = PagePanel(self); pagePanel = v; return v }()]
    let stack = NSStackView(views: groups + [handover.panel, shareOut.panel]); stack.orientation = .vertical; stack.alignment = .leading; stack.spacing = 0; stack.translatesAutoresizingMaskIntoConstraints = false
    for v in stack.arrangedSubviews { v.widthAnchor.constraint(equalTo: stack.widthAnchor).isActive = true }
    let doc = TopView(); doc.translatesAutoresizingMaskIntoConstraints = false; doc.addSubview(stack)
    let right = PanelScroll(); right.documentView = doc; right.hasVerticalScroller = true; right.verticalScroller = SlimScroller(); right.scrollerStyle = .overlay; right.drawsBackground = true; right.backgroundColor = UI.panel; right.automaticallyAdjustsContentInsets = false
    let side = NSView(), top = panelTop(); for v in [right, top] as [NSView] { v.translatesAutoresizingMaskIntoConstraints = false; side.addSubview(v) }
    for v in [left, side] as [NSView] { v.fill(UI.panel) }
    let root = NSView(), e1 = edge(), e2 = edge(); self.root = root
    // What stands under everything, as high as the shortcuts panel when that is open.
    let floor = NSLayoutGuide(), under = floor.heightAnchor.constraint(equalToConstant: 0); root.addLayoutGuide(floor); NSLayoutConstraint.activate([floor.bottomAnchor.constraint(equalTo: root.bottomAnchor), under]); floorTall = under
    leftWide = leftSide.widthAnchor.constraint(equalToConstant: min(520, max(230, Prefs.size("leftWidth") ?? Self.usual))); rightWide = side.widthAnchor.constraint(equalToConstant: min(520, max(Self.usual, Prefs.size("rightWidth") ?? 0)))
    for v in [left, canvas, side, e1, e2] as [NSView] { v.translatesAutoresizingMaskIntoConstraints = false; root.addSubview(v) }
    for v in [left, canvas, side, e1, e2] as [NSView] { NSLayoutConstraint.activate([v.topAnchor.constraint(equalTo: root.topAnchor), v.bottomAnchor.constraint(equalTo: floor.topAnchor)]) }
    NSLayoutConstraint.activate([// The first group's own line lies under the one that closes the top.
      top.topAnchor.constraint(equalTo: side.topAnchor), top.leadingAnchor.constraint(equalTo: side.leadingAnchor), top.trailingAnchor.constraint(equalTo: side.trailingAnchor), right.topAnchor.constraint(equalTo: top.bottomAnchor, constant: -1), right.leadingAnchor.constraint(equalTo: side.leadingAnchor), right.trailingAnchor.constraint(equalTo: side.trailingAnchor), right.bottomAnchor.constraint(equalTo: side.bottomAnchor),
      left.leadingAnchor.constraint(equalTo: root.leadingAnchor), leftWide, e1.leadingAnchor.constraint(equalTo: left.trailingAnchor), canvas.leadingAnchor.constraint(equalTo: e1.trailingAnchor), canvas.trailingAnchor.constraint(equalTo: e2.leadingAnchor),
      e2.trailingAnchor.constraint(equalTo: side.leadingAnchor), rightWide, side.trailingAnchor.constraint(equalTo: root.trailingAnchor),
      stack.topAnchor.constraint(equalTo: doc.topAnchor), stack.leadingAnchor.constraint(equalTo: doc.leadingAnchor), stack.trailingAnchor.constraint(equalTo: doc.trailingAnchor), stack.bottomAnchor.constraint(equalTo: doc.bottomAnchor),
      doc.widthAnchor.constraint(equalTo: right.contentView.widthAnchor), doc.topAnchor.constraint(equalTo: right.contentView.topAnchor), doc.leadingAnchor.constraint(equalTo: right.contentView.leadingAnchor)])
    canvas.menuFor = { [weak self] in self?.menu($0) }; canvas.emptyMenu = { [weak self] in self?.pageMenu() }
    canvas.onDraw = { [weak self] in self?.draw($0, $1, $2) }; canvas.onToolAt = { [weak self] in self?.framePlus.look($0) }; canvas.onToolView = { [weak self] in self?.framePlus.place() }; canvas.onKey = { [weak self] in self?.key($0) ?? false }; canvas.onShape = { [weak self] in self?.tool(shape: $0) }
    canvas.onLine = { [weak self] in self?.drawLine($0, $1, $2, $3) }
    canvas.onPoints = { [weak self] n in guard let self else { return false }; if let i = n.p.fills?.lastIndex(where: { $0.type == 5 && $0.visible }) { self.cropImage(n, (.fills, i)); return true }; guard self.hasPoints(n) else { return false }; self.editPoints(n); return true }
    canvas.onEdge = { [weak self] n, d, fill in self?.sizeByEdge(n, d, fill) }
    canvas.onName = { [weak self] in self?.nameTyping.begin($0) }
    canvas.onLink = { [weak self] in self?.pointed($0) }; canvas.onFollow = { [weak self] in self?.follow($0) }; canvas.onTypedAt = { [weak self] in self?.texting?.pointed($0) }
    canvas.onText = { [weak self] n, p in guard let self else { return false }; return multi.isOn && manyTexts != nil ? editTexts(from: n, at: p) : editText(n, at: p) }; multi.wire()
    _ = statusTags; readyBoard.install(in: file, pages: pages, layers: layerHead)
    canvas.takeFiles(); canvas.onTool = { [weak self] in self?.tool(hand: $0) }
    dock.attach(root, over: canvas); vectorBar.attach(root, over: dock); slimHead.attach(root, over: canvas); canvas.onEscape = { [weak self] in guard let self else { return false }; let side = SideWindow.current; if closeFloat() { side?.light(); return true }; if !pages.chosen.isEmpty { pages.chosen = []; return true }; if work.rows != nil { highlight(nil); return true }; if pagePanel?.guides.on == true { pagePanel?.guides.close(); return true }; return false }; canvas.onPress = { [weak self] in self?.highlight(nil); self?.pages.chosen = [] }; canvas.covered = { [weak self] in self?.dock.covers($0) == true || self?.vectorBar.covers($0) == true || self?.cropping?.bar.covers($0) == true || self?.slimHead.covers($0) == true || self?.browser.preview?.covers($0) == true }
    wireLooking()
    browser.install([dock, left, side, e1, e2] + grips(root, left, side)); browser.show(root); root.layoutSubtreeIfNeeded(); ready = true; tool(hand: false); fill(nil)
  }
  func rule() -> NSView { let v = edge(); v.heightAnchor.constraint(equalToConstant: 18).isActive = true; return v }
  func edge() -> NSView { let v = NSView(); v.fill(UI.line); v.widthAnchor.constraint(equalToConstant: 1).isActive = true; return v }
  func tool(hand: Bool = false, shape: String? = nil) { if shape != nil, handover.inspecting { return }; CanvasCover.current?.end(); canvas.hand = hand; canvas.shape = shape; dock.show(hand ? "HAND" : shape ?? "MOVE"); scaler.use(false); showSizes(); toolChanged(shape, hand: hand) }

  // Adding, copying, removing and ordering layers
  private(set) lazy var framePlus = FramePlus(self)
  func draw(_ type: String, _ f: CGRect, _ parent: Node) {
    endTrial()
    guard engine != nil else { return }
    if type == "TEXT" { newText(f, parent); return }
    if type == "SECTION" { drawSection(f, parent); return }
    if type == "SLICE" { let r = f.applying(parent.p.type == "CANVAS" ? .identity : parent.toPage.inverted()); act { g in var n: Node!; let s = try g.scene.recorded { n = try g.scene.createSlice(in: parent, frame: r) }; return (s, [n]) }; tool(); return }
    if type == "STAR" || type == "REGULAR_POLYGON" { drawPoints(type == "STAR", f, parent); return }
    let r = f.applying(parent.p.type == "CANVAS" ? .identity : parent.toPage.inverted()), name = ["FRAME": "Frame", "ELLIPSE": "Ellipse"][type] ?? "Rectangle"
    land(in: parent) { g in var n: Node!; let s = try g.scene.recorded { n = try g.scene.create(type, name: g.scene.numbered(name, near: parent), in: parent, frame: r); if type == "FRAME" { try g.scene.adopt(n) }; try rise(n, g) }; return (s, [n]) }; tool()
  }
  /// "…or, just above the layer you currently have selected": https://help.figma.com/hc/en-us/articles/360039831974. Where a frame arranges its layers the pointer decides.
  func rise(_ n: Node, _ g: Engine, over: [Node]? = nil) throws {
    guard let p = n.parent, !p.arranges, let k = (over ?? canvas.drawnOver).last(where: { $0.parent === p && $0 !== n }), let i = p.children.firstIndex(where: { $0 === k }), i + 1 < p.children.count - 1 else { return }; _ = try g.scene.move([n], into: p, at: i + 1) }
  /// Where a layer's contents show in the list: nil if they are folded away. The page itself is the top level.
  func shelf(_ p: Node) -> (item: Any?, Void)? { p === canvas.page ? (nil, ()) : layers.isItemExpanded(p) ? (p, ()) : nil }
  /// Makes something new where the pointer was pressed. `at`: where, if that isn't the last place the canvas was asked about.
  func land(in home: Node, at p: CGPoint? = nil, _ f: (Engine) throws -> (Step, [Node]?)) { let q = p ?? canvas.landed; act { g in try g.scene.landed(in: home, at: q) { try f(g) } } }
  func drawLine(_ arrow: Bool, _ a: CGPoint, _ b: CGPoint, _ parent: Node) {
    let down = parent.toPage.inverted(); tool()
    land(in: parent) { g in var n: Node!; let name = g.scene.numbered(arrow ? "Arrow" : "Line", near: parent), s = try g.scene.recorded { n = try g.scene.createLine(in: parent, from: a.applying(down), to: b.applying(down), end: arrow ? .arrow : .none); try g.scene.edit(n, .rename(name)); try rise(n, g) }; return (s, [n]) } }
  func key(_ e: NSEvent) -> Bool {
    if e.keyCode == 48, e.modifierFlags.intersection([.command, .option, .control]) == .option, browser.showing == nil { if e.modifierFlags.contains(.shift) { window.selectPreviousKeyView(nil) } else { window.selectNextKeyView(nil) }; return true }
    if extras.toolKey(e) { return true }
    if let d = Dropper.current { if d.key(e) { return true } } else if cropping?.key(e) == true { return true }
    if points == nil, canvas.byKey.key(e) { return true }
    if handover.inspecting { return lookKey(e) }
    if tuning?.key(e) == true { return true }
    if points?.key(e) == true || browser.key(e) || extras.key(e) || helpers.key(e) || hands.key(e) || menuKey(e) { return true }
    let cmd = e.modifierFlags.contains(.command), alt = e.modifierFlags.contains(.option), shift = e.modifierFlags.contains(.shift), c = e.charactersIgnoringModifiers?.lowercased() ?? "", n = canvas.selected
    if !cmd, !alt, shift, !e.modifierFlags.contains(.control), c == "d" || c == "e" { if c == "d" { handover.toggle() } else { handover.choose(handover.linking ? 0 : 2) }; return true }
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
    if n == nil, !pages.chosen.isEmpty, !cmd, e.keyCode == 51 || e.keyCode == 117 { deleteLayer(); return true }
    guard let n else { return false }; if shapeKey(e) { return true }
    if !cmd, !alt, shift, !e.modifierFlags.contains(.control), c == "h" || c == "v" { flip(c == "h"); return true }
    switch e.keyCode {
    case 51, 117: if !linker.removeChosen() { deleteLayer() }; return true
    case 36 where !shift && !cmd && manyTexts != nil: editTexts(); return true
    case 36 where !shift && n.isWords: _ = editText(n); return true
    case 36 where !shift && !cmd && pickedHavePoints: editPoints(pointed); return true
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
    item("Paste here", #selector(pasteHere), "", on: canPaste); m.addItem(.separator()); item("Show/Hide UI", #selector(Browser.togglePanels), "\\"); m.addItem(.separator()); item("Actions…", #selector(commandPanel), "k")
    return m
  }
  @objc func fitPage() { if let v = focusBoard.view { v.fit() } else if let p = canvas.page { canvas.fit(Painter.bounds(p)) } }
  // Getting things out
  func menu(_ n: Node) -> NSMenu {
    highlight(nil)
    let m = NSMenu(); m.autoenablesItems = false; let own = n.isLoose
    func item(_ t: String, _ a: Selector, _ k: String = "", _ f: NSEvent.ModifierFlags = .command, on: Bool = true) { let i = m.addItem(withTitle: t, action: a, keyEquivalent: k); i.keyEquivalentModifierMask = f; i.target = self; i.isEnabled = on }
    if n.p.text != nil { item("Copy text", #selector(copyText)) }
    item("Copy", #selector(copy(_:)), "c", on: own); item("Cut", #selector(cut(_:)), "x", on: own); item("Paste", #selector(paste(_:)), "v", on: canPaste); handMenu(m, own); m.addItem(.separator()); helpers.add(to: m)
    item("Copy as PNG", #selector(copyPicture), "c", [.command, .shift]); item("Copy as SVG", #selector(copySVG)); item("CSS", #selector(copyCSS)); item("iOS", #selector(copyIOS)); item("Android", #selector(copyAndroid)); item("Copy link to selection", #selector(copyLink), "l"); item("Export…", #selector(exportLayers), "s", [.command, .shift]); m.addItem(.separator())
    item("Bring to front", #selector(toFront), "]", [.command, .option], on: own); item("Send to back", #selector(toBack), "[", [.command, .option], on: own); m.addItem(.separator())
    item("Show/Hide", #selector(toggleShown), "h", [.command, .shift]); item("Lock/Unlock", #selector(toggleLocked), "l", [.command, .shift], on: own); item("Duplicate", #selector(duplicateLayer), "d", on: own); item("Delete", #selector(deleteLayer), "\u{8}", [], on: own); componentMenu(n) { item($0, $1, $2, $3, on: $4) }
    if own, picked.count == 1, canStart(n) { item("Add starting point", #selector(addStart)) }
    m.addItem(.separator()); item("Group selection", #selector(groupLayers), "g", on: own); item("Frame selection", #selector(frameLayers), "g", [.command, .option], on: own); item("Add auto layout", #selector(autoLayout), on: own); if own, ["CANVAS", "SECTION"].contains(n.parent?.p.type ?? "") { item("Wrap in new section", #selector(wrapInSection)); item("Mark as ready for dev", #selector(markReady)) }; if own, picked.contains(where: { ($0.p.type == "FRAME" || $0.isCombined) && $0.hasChildren }) { item("Ungroup", #selector(ungroupLayers), "g", [.command, .shift]) }; shapeMenu(n) { item($0, $1, $2, $3, on: $4) }
    m.addItem(.separator()); if let u = underItem() { m.addItem(u) }; m.addItem(pageItem())
    if let w = swapItem(n) { m.addItem(w) }
    for (t, a) in [("Flip horizontal", #selector(flipAcross)), ("Flip vertical", #selector(flipDown))] { item(t, a, on: own) }; return MenuBar.only(m, MenuPlan.layer)
  }
  func picture(_ scale: CGFloat) -> Data? { guard let g = engine, let n = canvas.selected else { return nil }; return g.sync { g.painter.picture(n, scale: scale) }.flatMap { Painter.png($0, dots: 72 * scale) } }
  @objc func copyText() { if let t = canvas.selected?.p.text { Share.copy(t) } }
  @objc func copyPicture() { copyOut("PNG") { p, l, dots in try p.export(together: l, ExportSpec(.png, .times(p.copyScale(l, preview: dots)))) } }
  @objc func exportLayers() { shareOut.start() }
  @objc func toFront() { orderPicked(up: true, all: true) }
  @objc func toBack() { orderPicked(up: false, all: true) }
  @objc func toggleShown() { let hide = picked.contains { $0.p.visible != false }; if !picked.isEmpty { change { _ in [.visible(!hide)] } } }
  @objc func deleteLayer() { if linker.removeChosen() { return }; if picked.isEmpty, !pages.chosen.isEmpty { removePages(pages.chosen.sorted()) } else { deletePicked() } }
  @objc func zoomToSelection() { if let f = front.wholeFrame { front.fit(f) } }
  @objc func duplicateLayer() { if duplicateRows() || hands.handles.copyMarked() { return }; let d = hands.distance(); duplicatePicked(d ?? besideScreens(), chosen: d != nil, turn: d == nil ? nil : hands.turning(), growing: true) }
  /// A copy of a whole screen goes in the first free place to its right. On top of the original nobody would see it.
  private func besideScreens() -> CGPoint {
    guard let p = picked.first?.parent, ["CANVAS", "SECTION"].contains(p.p.type ?? ""), picked.allSatisfy({ $0.parent === p && ["FRAME", "SECTION"].contains($0.p.type ?? "") && !$0.isGroup }) else { return .zero }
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

  func open(_ u: URL) { if let l = LayerLink(u) { go(link: l) } else if u.isFileURL { if Drafts.isPicture(u) { browser.open(picture: u) } else { browser.open(u) } } }
  func load(_ i: Int, _ view: LastView? = nil) {
    guard let e = engine, let s = browser.session, i < e.scene.pages.count else { return }
    s.places.leave(self, s, to: e.scene.pages[i])
    e.dropBackground(sparing: twins.compactMap(\.canvas.page)); s.library?.thumbs?.forget(); s.library?.large?.forget(); agents.edits.forget(); linker.forget(); complete = false; s.complete = false; pageIndex = i; pages.index = i; canvas.reset(); fill(nil)
    guard let (page, ids) = try? e.sync({ e.scene.trim(); e.painter.trim(); e.scene.loosenSteps(); return try e.scene.emptyPage(i) }) else { return }
    if isHalf { window.makeFirstResponder(canvas) }
    canvas.page = page; s.page = page; s.pageIndex = i; found = nil; search.value = ""; layers.reloadData()
    if let v = view { canvas.origin = CGPoint(x: v.x, y: v.y); canvas.zoom = v.zoom }
    let known = view == nil && s.places.come(self, s, page.index)     // back on a page: where it was left
    var left = ids.count, placed = view != nil || known
    if ids.isEmpty { complete = true; s.complete = true; showStatus(); showCount(); if view == nil && !known { canvas.zoom = 1; canvas.origin = CGPoint(x: -canvas.bounds.midX, y: -canvas.bounds.midY) }; canvas.arrange(); browser.arrive(s) }          // an empty page has nothing to wait for
    // Fit using layer sizes alone, before any layer contents are built.
    e.run(urgent: true) {
      // A damaged layer can lie absurdly far away. It should not decide what is shown first.
      let boxes = ids.map { (try? e.scene.frame($0)) ?? .null }, near = boxes.filter { max(abs($0.minX), abs($0.minY), abs($0.maxX), abs($0.maxY)) < 1e8 }, all = near.reduce(CGRect.null) { $0.union($1) }
      DispatchQueue.main.async {
        guard s.page === page else { return }     // the tab may be in the background by now: go on, but leave the canvas alone
        let me = Desk.live(s) ?? self; if !placed { placed = true; if me.canvas.page === page { me.canvas.fit(all) } else { s.whole = all } }
        let v = me.canvas.visiblePage
        let order = ids.indices.sorted { hypot(boxes[$0].midX - v.midX, boxes[$0].midY - v.midY) < hypot(boxes[$1].midX - v.midX, boxes[$1].midY - v.midY) }
        var built: [Int: Node] = [:], fresh: [Int] = [], due = false
        // Puts what has been built since last time in place. If a heavy layer is being drawn, it tries again a moment later instead of waiting.
        func put(_ tries: Int) {
          guard s.page === page else { return }; let me = Desk.live(s) ?? self, here = me.canvas.page === page     // the window that has the file by now
          guard let areas = e.brief(tries < 8 ? 0.003 : 1, { () -> [CGRect] in
            page.children = built.sorted { $0.key < $1.key }.map(\.value); let new = Set(fresh)
            return here ? e.painter.affected(page.children.filter { new.contains($0.index) }.map { $0.extent.applying($0.p.transform ?? .identity) }) : [] }) else { DispatchQueue.main.asyncAfter(deadline: .now() + 0.004) { put(tries + 1) }; return }
          let new = fresh; fresh = []; due = false
          if left == 0 { s.complete = true }; guard here else { return }; new.forEach { me.browser.built(s, $0) }; me.canvas.invalidate(areas)
          if left == 0 { me.layers.reloadData(); me.showCount(); me.complete = true; me.browser.ready(s); me.mark("layers ready"); if me.canvas.idle { me.sharp() } }
          // The connections of a page that was switched to while they show.
          if left == 0 { me.linker.arrows.place() }
          me.showStatus()
        }
        for k in order { e.run(urgent: false, for: page) {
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
    // It may be taken back before its turn comes.
    if nextTry != nil { DispatchQueue.main.async { if let t = self.nextTry { self.nextTry = nil; if self.canvas.selected === t.node { self.tryOut(t.node, t.edits) } } } }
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
      if let v = self.window.contentView, let l = v.layer ?? { v.wantsLayer = true; return v.layer }(), let c = CGContext(data: nil, width: Int(v.frame.width * 2), height: Int(v.frame.height * 2), bitsPerComponent: 8, bytesPerRow: 0, space: CGColorSpace(name: CGColorSpace.sRGB)!, bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue) {
        c.scaleBy(x: 2 * UI.scale, y: 2 * UI.scale); l.render(in: c)
        if let im = c.makeImage(), let d = CGImageDestinationCreateWithURL(URL(fileURLWithPath: shot + ".png") as CFURL, "public.png" as CFString, 1, nil) { CGImageDestinationAddImage(d, im, nil); CGImageDestinationFinalize(d) }
      }
      try? self.notes.write(toFile: shot + ".txt", atomically: true, encoding: .utf8)
      DispatchQueue.main.asyncAfter(deadline: .now() + 2) { NSApp.terminate(nil) }
    }
  }
  func showStatus() { edited.isHidden = !unsaved; let z = front.zoom * 100; status.words = z < 1 ? String(format: "%.1f%%", z) : "\(Int(z.rounded()))%"; slimHead.zoom.words = status.words }
  func changePage(_ i: Int, _ view: LastView? = nil) { endTrial(); leaving(); browser.remember(); started = Date(); canvas.show(preview: nil); load(i, view) }
  @objc func zoomToLayer() { if let n = layers.item(atRow: layers.clickedRow) as? Node { canvas.fit(n.pageFrame) } }

  // Editing
  func area(_ n: Node) -> CGRect { engine.map { e in e.sync { e.painter.affected(n.reach) } } ?? n.pageFrame }
  /// Draws an edit while a colour is being dragged. Nothing is recorded: `endTrial` puts the layer back, then the final edit is applied once.
  func tryOut(_ n: Node, _ edits: [Edit]) {
    if onlyLooks { return }
    guard let g = engine else { return }
    // One drawing at a time. While it is busy only the newest colour is kept, so the pointer never waits.
    if !canvas.idle { nextTry = (n, edits); return }
    // With several layers selected, a colour is tried on all of them.
    let l = picked.count > 1 && picked.contains { $0 === n } ? picked : [n]
    // Layers a slot shows from its component are the copy's own for as long as something is tried on them.
    if trial?.node !== n { endTrial(); borrowed = g.sync { g.scene.canTake(l) ? try? g.scene.filling(l) { (Step(), 0) }.0 : nil }; trial = (n, g.sync { g.scene.state(n) }); trials = g.sync { l.filter { $0 !== n }.map { ($0, g.scene.state($0)) } } }
    let before = l.map(area); g.sync { for m in l { for e in edits { _ = try? g.scene.edit(m, e) } } }; canvas.invalidate(before + l.map(area) + fresher())
  }
  /// The bar over the tools goes with it, unless the bar itself asks or the selection stays as it is.
  func endTrial(bar stays: Bool = false) {
    if !stays { tuning?.close() }
    hands.stop()
    texting?.finish(); nextTry = nil
    guard let t = trial, let g = engine else { trial = nil; return }; trial = nil
    let all = [t] + trials; trials = []; let before = all.map { area($0.node) }; g.sync { for x in all { g.scene.restore(x.node, x.old) }; if let b = borrowed { _ = g.scene.revert(b, g.archive) } }; borrowed = nil; canvas.invalidate(before + all.map { area($0.node) } + fresher()); safety.settled(self)
  }
  func apply(_ n: Node, _ e: Edit) {
    endTrial()
    // The rows for fills and strokes speak for everything selected.
    var all = false; switch e { case .paint, .effect, .line, .look: all = true; default: break }; if all { all = picked.count > 1 && picked.contains { $0 === n } }
    let l = all ? picked : multi.mates(n); act(on: l) { g in (try g.scene.change(l.map { ($0, [e]) }), nil) }
  }
  func fill(_ n: Node?) {
    multi.widen()
    endTrial(bar: true); tuning?.follow(n); browser.trimmed(); if let p = points, !p.follow(n) { leavePoints(); return }; if let c = cropping, !c.follow(n) { leaveCrop(); return }
    Later.cancel("panel", of: self); shareOut.fill(); guard ready, !handover.fill(n) else { work.knobs?.clear(); return }; if n == nil { asides = [:] } else if SideWindow.current?.aside.key.hasPrefix("export") == false, asides.isEmpty { settle() }
    for (i, g) in groups.enumerated() { g.isHidden = (n == nil) != (i == groups.count - 1) }
    guard let n else { work.keep([]); inspector.clear(); clearPanel(); Self.forgetLimits(); canvas.ties.show([]); showKnobs(); pagePanel?.show(); loneStyle(); settle(); return }
    work.keep(picked); defer { showKnobs() }
    if picked.count > 1 { fillMany(); onlyPoints(); return }
    panel { [self] in details(n); copyPanel(n); makingPanel(n); handoffRow(n); extras.panel(n); modes.fill([n]); wireVariables([n]); helpers.panel([n]); showKnobs(); multi.panel() }; lineUp(canAlign(n))
    kind.stringValue = kindName(n)
    let ok = n.isLoose, s = n.p.size ?? .zero, t = n.framed
    let v = ["Name": n.p.name ?? "", "X": Field.text(t.tx), "Y": Field.text(t.ty), "Width": Field.text(s.width), "Height": Field.text(s.height), "Rotation": Field.text(angle(t)), "Opacity": Field.text(Double(n.p.opacity ?? 1) * 100), "Radius": Field.text(Double(n.p.radii?.max() ?? 0))]
    let isBox = Painter.boxes.contains(n.p.type ?? "") && !["SECTION", "ELLIPSE"].contains(n.p.type ?? "") || n.isShape
    for (k, f) in fields { f.value = v[k]!; f.isEnabled = (ok || ["Opacity", "Radius"].contains(k) || k == "Name" && canRename(n)) && (!["Width", "Height"].contains(k) || canvas.canResize(n) && (k != "Height" || n.p.type != "LINE")) && (k != "Radius" || isBox) }
    if Set(n.p.radii ?? []).count > 1 { fields["Radius"]!.value = ""; fields["Radius"]!.isMixed = true }
    showEye(n.p.visible != false); inspector.show([n], radius: isBox); onlyPoints()
    note.stringValue = "Part of an instance. Its position and size come from the main component."; note.isHidden = ok; limit(n)
  }
  /// Builds the lower half of the panel once the selection itself is on screen.
  func panel(_ f: @escaping () -> Void) {
    let l = picked, p = canvas.page
    Later.run("panel", of: self) { [weak self] in self?.steady("panel") { guard let self, self.ready, self.canvas.page === p, self.picked.count == l.count, zip(self.picked, l).allSatisfy({ $0 === $1 }) else { return }
      let stack = self.extra.superview!, at = self.focused(in: stack); f(); self.sortPanel(); self.onlyPoints(); self.settle(); if self.focused(in: stack) == nil { self.focus(at, in: stack) }; if l.count == 1, l[0].p.type == "TEXT" { self.canvas.drawSelection() } } }
  }
  /// The eye in the head of Appearance. A hidden layer has it closed.
  func showEye(_ on: Bool) { eye.isEnabled = true; eye.icon = on ? "eye" : "eye.slash"; eye.toolTip = on ? "Hide (⇧⌘H)" : "Show (⇧⌘H)" }
  func details(_ n: Node) {
    clearPanel()
    func add(_ t: String, _ rows: [NSView]) { guard !rows.isEmpty else { return }; let g = Group(t, rows); extra.addArrangedSubview(g); g.widthAnchor.constraint(equalTo: extra.widthAnchor).isActive = true }
    func num(_ v: CGFloat) -> String { Field.text(Double(v)) }
    func paint(_ p: Paint) -> NSView {
      let pct = p.opacity < 0.995 ? "  \(num(p.opacity * 100))%" : ""
      if p.type == 0 { let c = NSColor(srgbRed: p.color[0], green: p.color[1], blue: p.color[2], alpha: 1), h = "#" + ColorField.hex(c); return ValueRow(p.visible ? "Solid" : "Hidden", h + pct, tint: c.withAlphaComponent(p.opacity), copy: h) }
      let names = [1: "Linear gradient", 2: "Radial gradient", 3: "Angular gradient", 4: "Diamond gradient", 5: "Image", 7: "Video", 8: "Pattern", 10: "Shader"]
      let hexes = p.stops.map { "#" + ColorField.hex(NSColor(srgbRed: $0.0[0], green: $0.0[1], blue: $0.0[2], alpha: 1)) }
      return ValueRow(names[p.type] ?? "Other", hexes.isEmpty ? (pct.isEmpty ? "100%" : pct) : hexes.joined(separator: " → ")) }
    showStyles([n]); let words = showText(n); inspector.arrange([n], size: words ? textPanel?.box : nil); if words {} else if let f = n.p.font, n.isWords { add("Typography", [ValueRow("Font", f[0]), ValueRow("Style", f[1])] + (n.p.fontSize.map { [ValueRow("Size", num($0))] } ?? []) + (n.p.text.map { [ValueRow("Content", $0)] } ?? [])) }
    if n.isSlice { return }
    scaler.show(); showVector(n); showRepeat(n)
    let plain = n.p.type == "SECTION", canEdit = true
    func paints(_ title: String, _ list: PaintList, _ ps: [Paint], _ more: [NSView]) {
      if !canEdit { add(title, ps.reversed().map(paint) + (ps.isEmpty ? [] : more)); return }
      let plus = Button("", icon: "plus", .ghost, help: "Add " + title.lowercased()) { [weak self] in self?.apply(n, .paint(list, .add)) }
      let g = Group(title, (styleRow([n], list) ?? ps.enumerated().reversed().map { paintRow(n, list, $0, $1) }) + (ps.isEmpty ? [] : more), accessory: styling(list == .fills ? .fill : .stroke, plus)); extra.addArrangedSubview(g); g.widthAnchor.constraint(equalTo: extra.widthAnchor).isActive = true }
    showImage(n)
    if n.p.type != "LINE" || n.p.fills?.isEmpty == false { paints("Fill", .fills, n.p.fills ?? [], canEdit ? shareOut.fillSwitch([n]) : []) }
    paints("Stroke", .strokes, n.p.strokes ?? [], n.p.strokes?.isEmpty != false ? [] : n.isBox || n.p.type == "LINE" || n.isShape || n.isWords ? strokeGroup([n], plain ? [] : endRows(n)) : [ValueRow("Weight", num(n.p.strokeWeight ?? 1))])
    if !plain { effects([n]); return }
    let names = [0: "Inner shadow", 1: "Drop shadow", 2: "Layer blur", 3: "Background blur"]
    add("Effects", inSpace([n]) + (n.p.effects ?? []).filter(\.visible).map { e in ValueRow(names[e.type] ?? "Effect", e.type < 2 ? "\(num(e.offset.x)), \(num(e.offset.y)), \(num(e.radius))" : num(e.radius), tint: e.type < 2 ? NSColor(srgbRed: e.color[0], green: e.color[1], blue: e.color[2], alpha: e.color[3]) : nil) })
  }
  func commit(_ k: String, _ text: String) {
    guard let one = canvas.selected, one.isLoose || ["Opacity", "Radius"].contains(k) || ["Width", "Height"].contains(k) && engine?.sync({ engine!.scene.canSize(one) }) == true else { return }
    if k == "Name" { rename(one, text); return }
    guard let d = Double(text) else { fill(one); return }
    change { [self] n in edits(k, CGFloat(d), n) }
  }
  /// What a new number in one of the main fields does to a layer.
  func edits(_ k: String, _ v: CGFloat, _ n: Node) -> [Edit] {
    let t = n.framed, s = n.p.size ?? .zero
    func at(_ x: CGFloat, _ y: CGFloat) -> [Edit] { var q = t; q.tx = x; q.ty = y; let o = n.written(q); return [.move(CGPoint(x: o.tx, y: o.ty))] }
    switch k {
    case "X": return at(v, t.ty)
    case "Y": return at(t.tx, v)
    case "Width": return [.resize(CGSize(width: v, height: s.height))]
    case "Height": return [.resize(CGSize(width: s.width, height: v))]
    case "Rotation": return [.transform(n.written(turned(t, s, v - CGFloat(angle(t)), about: canvas.arranger.pivot.share(n))))]
    case "Radius": return [.radius(v)]
    default: return [.opacity(v / 100)] }
  }
  /// Turns a layer about a point of its own, a share of its width and height. Positive is anticlockwise.
  func turned(_ t: CGAffineTransform, _ s: CGSize, _ degrees: CGFloat, about k: CGPoint = CGPoint(x: 0.5, y: 0.5)) -> CGAffineTransform {
    let c = CGPoint(x: s.width * k.x, y: s.height * k.y).applying(t)
    return t.concatenating(CGAffineTransform(translationX: -c.x, y: -c.y)).concatenating(CGAffineTransform(rotationAngle: -degrees * .pi / 180)).concatenating(CGAffineTransform(translationX: c.x, y: c.y))
  }
  func flip(_ h: Bool) {
    // Several layers flip as one picture, about the middle of the box around them.
    guard canvas.selectionFrame != nil else { return }
    actEach { [self] g in let f = pickedFrame ?? .zero, many = picked.count > 1; return (try g.scene.change(g.scene.tops(picked).map { n in let s = n.p.size ?? .zero, up = n.parent?.toPage ?? .identity
      let own = CGAffineTransform(a: h ? -1 : 1, b: 0, c: 0, d: h ? 1 : -1, tx: h ? s.width : 0, ty: h ? 0 : s.height).concatenating(n.p.transform ?? .identity)
      let all = n.toPage.concatenating(CGAffineTransform(a: h ? -1 : 1, b: 0, c: 0, d: h ? 1 : -1, tx: h ? f.midX * 2 : 0, ty: h ? 0 : f.midY * 2)).concatenating(up.inverted())
      return (n, [.transform(many ? all : own)]) }), nil) }
  }
  @objc func flipAcross() { flip(true) }
  @objc func flipDown() { flip(false) }
  @objc func undoEdit() { if let t = texting { t.back(); return }; if !mayTakeBack(again: false) { NSSound.beep(); return }; points?.finish(); endTrial(); undo.undo() }
  @objc func redoEdit() { if let t = texting { t.forward(); return }; if !mayTakeBack(again: true) { NSSound.beep(); return }; endTrial(); undo.redo() }
  @objc func zoomIn() { let c = front; c.setZoom(c.zoom * 1.5, at: CGPoint(x: c.bounds.midX, y: c.bounds.midY)) }
  @objc func zoomOut() { let c = front; c.setZoom(c.zoom / 1.5, at: CGPoint(x: c.bounds.midX, y: c.bounds.midY)) }
  @objc func actual() { let c = front; c.setZoom(1, at: CGPoint(x: c.bounds.midX, y: c.bounds.midY)) }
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
    status.words = saving ? "Saving…" : "Exporting…"; s.exporting += 1; let copy = s.own && !saving
    let now = e.sync { e.scene.stylesPending ? nil : e.scene.doc.changes }, at = revision
    DispatchQueue.global(qos: .userInitiated).async { let r = Result { () -> String? in 
        let cover = s.own ? e.shared { pause in (try? e.scene.page(0)).flatMap { e.painter.cover($0, pause: pause) } } : nil
        try e.scene.export(from: e.archive, to: out, changes: now ?? e.settled(), cover: cover); return saving ? try Archive(out).version : nil }
      DispatchQueue.main.async { s.exporting -= 1; if case .failure(let x) = r { NSAlert(error: x).ask() } else { if copy {} else if let e = Desk.live(s) { e.exported = true; if e.revision == at { e.unsaved = false; e.titled() } } else { s.exported = true; if s.revision == at { s.unsaved = false; self.safety.forget(s); Desk.holding(s)?.browser.showTabs() } }
        if saving, case .success(let v) = r { (Desk.holding(s) ?? self).saved(s, out, v) }
        if let r = Desk.front.root { Toast.show((saving ? "Saved " : "Exported ") + out.deletingPathExtension().lastPathComponent, .done, in: r, action: ("Show in Finder", { NSWorkspace.shared.activateFileViewerSelecting([out]) })) }; then?() }; self.showStatus() } }
  }
  func windowShouldClose(_ w: NSWindow) -> Bool { Desk.close(self); return false }
  func windowDidBecomeKey(_ n: Notification) { Desk.came(half) }

  // Layer list
  func kids(_ i: Any?) -> [Node] {
    if i == nil, let f = found { return f.reversed() }
    guard let n = i as? Node ?? canvas.page else { return [] }; return withTyped(n.ready ?? engine?.sync { n.children } ?? [], n) }
  func outlineView(_ o: NSOutlineView, numberOfChildrenOfItem i: Any?) -> Int { kids(i).count }
  func outlineView(_ o: NSOutlineView, child x: Int, ofItem i: Any?) -> Any { let k = kids(i); return k[k.count - 1 - x] }
  func outlineView(_ o: NSOutlineView, isItemExpandable i: Any) -> Bool { guard let n = i as? Node else { return false }; return n.hasChildren || typedRow?.parent === n }
  func outlineView(_ o: NSOutlineView, viewFor c: NSTableColumn?, item: Any) -> NSView? {
    let n = item as! Node, id = NSUserInterfaceItemIdentifier("cell"), v = o.makeView(withIdentifier: id, owner: nil) as? NSTableCellView ?? { let v = NSTableCellView(); v.identifier = id; let t = label(""), i = NSImageView(), s = label("", 11, UI.dim); t.allowsExpansionToolTips = true; s.identifier = Weigher.id; s.setContentCompressionResistancePriority(.required, for: .horizontal); s.setContentHuggingPriority(.required, for: .horizontal); v.addSubview(t); v.addSubview(i); v.addSubview(s); v.textField = t; v.imageView = i
      for q in [t, i, s] as [NSView] { q.translatesAutoresizingMaskIntoConstraints = false; q.centerYAnchor.constraint(equalTo: v.centerYAnchor).isActive = true }
      NSLayoutConstraint.activate([i.leadingAnchor.constraint(equalTo: v.leadingAnchor), i.widthAnchor.constraint(equalToConstant: 16), i.heightAnchor.constraint(equalToConstant: 16), t.leadingAnchor.constraint(equalTo: i.trailingAnchor, constant: 7), s.trailingAnchor.constraint(equalTo: v.trailingAnchor, constant: -52)])
      let rest = t.trailingAnchor.constraint(equalTo: s.leadingAnchor), m = ModeTag(); rest.isActive = true; v.addSubview(m); m.centerYAnchor.constraint(equalTo: v.centerYAnchor).isActive = true; m.stand(after: t, before: s, instead: rest); return v }()
    if n === typedRow { v.textField!.font = UI.font(12); let (icon, word) = Self.look(n), ink = Self.isComponent(n, engine) ? UI.part : Look.ink; Weigher.mark(v, ""); v.subviews.lazy.compactMap { $0 as? ModeTag }.first?.show([]); v.textField!.stringValue = n.p.name ?? ""; v.textField!.textColor = ink; v.imageView!.image = Self.icon(icon, word); v.imageView!.contentTintColor = ink; v.imageView!.alphaValue = 1; return v }
    let weight = weigher.text(n); Weigher.mark(v, weight.isEmpty && stays(n) ? "Fixed" : weight)
    modes.mark(v, n)
    let (icon, word) = Self.look(n), part = Self.isComponent(n, engine), ink = part ? UI.part : Look.ink
    // "Figma bolds top-level frames in the layers panel and shows the name of any top-level frames on the canvas": https://help.figma.com/hc/en-us/articles/360041539473
    v.textField!.font = UI.font(12, Self.isTop(n) ? .semibold : .regular)
    v.textField!.stringValue = Self.shown(name: n).split(whereSeparator: \.isNewline).joined(separator: " "); v.textField!.textColor = n.p.visible == false ? ink.withAlphaComponent(0.4) : ink
    v.imageView!.image = Self.icon(icon, word); v.imageView!.contentTintColor = ink; v.imageView!.alphaValue = n.p.visible == false ? 0.4 : 1; return v
  }
  private static var icons: [String: NSImage] = [:]
  private static func icon(_ name: String, _ type: String?) -> NSImage? { let k = name + (type ?? ""); if let i = icons[k] { return i }; let i = LayerIcon.image(name).map { $0.copy() as! NSImage }; i?.accessibilityDescription = type; icons[k] = i; return i }
  /// A frame or component that lies on the page itself, or in a section on it.
  static func isTop(_ n: Node) -> Bool { ["FRAME", "SYMBOL"].contains(n.p.type ?? "") && !n.isGroup && ["CANVAS", "SECTION"].contains(n.parent?.p.type ?? "") }
  func outlineView(_ o: NSOutlineView, rowViewForItem item: Any) -> NSTableRowView? {
    let n = item as! Node, id = NSUserInterfaceItemIdentifier("row"), r = o.makeView(withIdentifier: id, owner: nil) as? LayerRow ?? { let r = LayerRow(); r.identifier = id; return r }()
    if n === typedRow { r.toggle = {}; r.forced = false; r.locked = false; r.lockable = false; r.isNew = false; return r }
    r.toggle = { [weak self] in self?.apply(n, .visible(n.p.visible == false)) }; r.forced = n.p.visible == false; r.locked = n.p.pinned == true; r.lockable = n.isLoose; r.isNew = isSuggested(n); return r
  }
  func outlineViewSelectionDidChange(_ o: Notification) { guard !quiet else { return }; let n = layers.item(atRow: layers.selectedRow) as? Node; canvas.select(layers.selectedRowIndexes.compactMap { layers.item(atRow: $0) as? Node }.filter { $0 !== n } + (n.map { [$0] } ?? [])); fill(n)
    seen(picked)
    // Picking a layer you can't see, or a search result, takes you to it.
    if let n, found != nil || !canvas.visiblePage.intersects(n.pageFrame) { bring(n) }
  }
  /// Brings the panels in line with a new selection. The list may have to open many rows, so it comes after the canvas.
  func follow(_ n: Node?) {
    Later.run("reveal", of: self) { [weak self] in guard let self, self.canvas.selected === n else { return }; self.reveal(n) }; fill(n)
  }
  func reveal(_ n: Node?) {
    Later.cancel("reveal", of: self)
    quiet = true; defer { quiet = false }
    guard let n else { layers.deselectAll(nil); return }
    var opened = Set<ObjectIdentifier>(), shut: [Node] = []; let l = n === canvas.selected && picked.count <= 1000 ? picked : [n]     // opening the list for thousands would take longer than finding them
    for m in l { var chain: [Node] = [], k = m.parent; while let q = k, !opened.contains(ObjectIdentifier(q)) { chain.append(q); opened.insert(ObjectIdentifier(q)); k = q.parent }
      shut += chain.reversed().filter { $0 !== canvas.page && !layers.isItemExpanded($0) } }
    // In one go for all of them, so the rows in view are made one time.
    if !shut.isEmpty { NSAnimationContext.beginGrouping(); NSAnimationContext.current.duration = 0; layers.beginUpdates(); for q in shut { layers.expandItem(q) }; layers.endUpdates(); NSAnimationContext.endGrouping() }
    let rows = IndexSet(l.map { layers.row(forItem: $0) }.filter { $0 >= 0 }); if rows != layers.selectedRowIndexes { layers.selectRowIndexes(rows, byExtendingSelection: false) }
    let r = layers.row(forItem: n); if r >= 0 { layers.scrollRowToVisible(r) }
    seen(l)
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
    if i.action == #selector(flipMemory) { i.state = Prefs.memory ? .on : .off; return browser.showing == nil }
    if let u = undoItem(i) { return u }; guard let a = i.action else { return true }
    // What needs a design, or something selected in it, is off without one.
    if !ready || engine == nil { return Self.always.contains(a) }
    // Alone in the focus view a design is only looked at.
    if focusBoard.bars(i) || focusBoard.view != nil && Self.onLayers.contains(a) && !Self.reading.contains(a) { return false }
    return canvas.selected != nil || !Self.onLayers.contains(a)
  }
  /// Whether a key is one for layers, so that a window in front can keep it away from them.
  func isForLayers(_ e: NSEvent) -> Bool {
    func look(_ m: NSMenu) -> Bool { m.items.contains { i in if let s = i.submenu { return look(s) }; let usual = KeyMap.usual(i); guard !usual.key.isEmpty, let a = i.action, Self.onLayers.contains(a) || a == #selector(paste(_:)) || a == #selector(selectAll(_:)) else { return false }
      let c = usual.key, up = c != c.lowercased() ? usual.mods.union(.shift) : usual.mods; return c.lowercased() == e.charactersIgnoringModifiers?.lowercased() && up == e.modifierFlags.intersection([.command, .option, .control, .shift]) } }
    return NSApp.mainMenu.map(look) ?? false }
  private static let always: Set<Selector> = [#selector(newDesign), #selector(newFromSketch), #selector(browse), #selector(commandPanel), #selector(light), #selector(dark), #selector(system)]
  private static let onLayers: Set<Selector> = [#selector(copyText), #selector(zoomToSelection), #selector(makeComponents), #selector(swapPaints), #selector(pasteOnTop), #selector(pasteInstead), #selector(copySVG), #selector(copyCSS), #selector(copyIOS), #selector(copyAndroid), #selector(tidyPicked), #selector(toggleLocked), #selector(selectOthers), #selector(copy(_:)), #selector(cut(_:)), #selector(exportLayers), #selector(duplicateLayer), #selector(copyPicture), #selector(groupLayers), #selector(ungroupLayers), #selector(frameLayers), #selector(toFront), #selector(toBack), #selector(bringForward), #selector(sendBackward), #selector(toggleShown), #selector(deleteLayer),
    #selector(alignLeft), #selector(alignMiddleAcross), #selector(alignRight), #selector(alignTop), #selector(alignMiddleDown), #selector(alignBottom), #selector(spaceAcross), #selector(spaceDown), #selector(makeComponent), #selector(combineVariants), #selector(addVariant), #selector(goToMain), #selector(pushToMain), #selector(selectMatching), #selector(replaceEveryUse), #selector(resetCopies), #selector(detachCopies)]
}

final class LayerList: NSOutlineView {
  /// Lights up the rows of these layers, as if the pointer was on them.
  func glow(_ l: [Node]) { let on = Set(l.map(ObjectIdentifier.init)); enumerateAvailableRowViews { w, r in (w as? LayerRow)?.hover = (item(atRow: r) as? Node).map { on.contains(ObjectIdentifier($0)) } ?? false } }
  private(set) lazy var pointing = RowPointing(self)
  override func updateTrackingAreas() { super.updateTrackingAreas(); pointing.track() }
  override func didAdd(_ v: NSTableRowView, forRow r: Int) { super.didAdd(v, forRow: r); (v as? LayerRow)?.hover = false; pointing.soon(); measureSoon() }
  override func layout() { super.layout(); pointing.soon(); measureSoon() }     // also after a layer got another name

  // MARK: Sideways
  /// "Now you can scroll horizontally in the layers panel, making it easier to read long or deeply-nested layer names": Figma's release notes, December 2024.
  private var measuring = false, watched: NSObjectProtocol?, sideways: CGFloat = 0
  deinit { watched.map(NotificationCenter.default.removeObserver) }
  /// Where the part of the list that is in view ends.
  var sightEnd: CGFloat { enclosingScrollView.map { min($0.contentView.bounds.maxX, bounds.width) } ?? bounds.width }
  var sightStart: CGFloat { max(enclosingScrollView?.contentView.bounds.minX ?? 0, 0) }
  func wide() { guard let c = enclosingScrollView?.contentView else { return }; c.postsBoundsChangedNotifications = true; c.postsFrameChangedNotifications = true
    watched = NotificationCenter.default.addObserver(forName: NSView.boundsDidChangeNotification, object: c, queue: nil) { [weak self, weak c] _ in guard let self, let c else { return }
      if c.bounds.minX != sideways || c.bounds.width != lastWide { sideways = c.bounds.minX; lastWide = c.bounds.width; enumerateAvailableRowViews { v, _ in (v as? LayerRow)?.sighted() } }; measureSoon() } }
  private var lastWide: CGFloat = 0
  private func measureSoon() { guard !measuring else { return }; measuring = true; DispatchQueue.main.async { [weak self] in self?.measuring = false; self?.measure() } }
  /// As wide as the widest row in view, but never narrower than the panel. While it is scrolled sideways nothing in view goes away.
  private func measure() {
    guard let c = enclosingScrollView?.contentView, c.bounds.width > 0, let col = tableColumns.first else { return }; let l = rows(in: visibleRect); var w = c.bounds.width
    if l.length > 0 { for r in l.location..<l.location + l.length { guard let v = view(atColumn: 0, row: r, makeIfNecessary: false) as? NSTableCellView, let t = v.textField else { continue }; let tag = v.subviews.lazy.compactMap { $0 as? ModeTag }.first?.intrinsicContentSize.width ?? 0; w = max(w, start(r) + 39 + t.intrinsicContentSize.width + (tag > 0 ? tag + 8 : 0) + max(v.subviews.first { $0.identifier == Weigher.id }?.intrinsicContentSize.width ?? 0, 0) + 60) } }
    // What is in view stays there, but the list never gets wider by this, or it would grow with every look.
    if c.bounds.minX > 0 { w = max(w, min(c.bounds.maxX, col.width)) }; if abs(col.width - w) > 0.5 { col.width = w; tile(); enumerateAvailableRowViews { v, _ in (v as? LayerRow)?.sighted() } }
    // Rows that are there already keep their old room for the name until they are told.
    enumerateAvailableRowViews { [self] v, r in guard r >= 0, let c = v.view(atColumn: 0) as? NSView else { return }; let f = frameOfCell(atColumn: 0, row: r); if abs(c.frame.width - f.width) > 0.5 || abs(c.frame.minX - f.minX) > 0.5 { c.frame = NSRect(x: f.minX, y: c.frame.minY, width: f.width, height: c.frame.height); c.needsLayout = true } } }
  /// A layer so deep in others that nothing of its name shows is brought into view sideways too. Otherwise the names of what it is in stay in sight.
  override func scrollRowToVisible(_ r: Int) {
    guard let s = enclosingScrollView else { super.scrollRowToVisible(r); return }; let x = s.contentView.bounds.minX; super.scrollRowToVisible(r); guard r >= 0 else { return }
    let b = s.contentView.bounds, at = start(r) + 16; var to = x; if at < x { to = max(at - 40, 0) } else if at > x + b.width - 48 { to = max(at - b.width / 2, 0) }; if to > 0, let c = tableColumns.first, c.width < to + b.width { c.width = to + b.width }
    if to != b.minX { s.contentView.scroll(to: NSPoint(x: to, y: b.minY)); s.reflectScrolledClipView(s.contentView) } }
  var drags: LayerDrag?
  // The arrow stands before the lit part of the row, the picture 16 points after it.
  private func start(_ r: Int) -> CGFloat { CGFloat(max(level(forRow: r), 0)) * indentationPerLevel }
  override func frameOfOutlineCell(atRow r: Int) -> NSRect { guard r >= 0, let i = item(atRow: r), isExpandable(i) else { return .zero }; let q = rect(ofRow: r); return NSRect(x: start(r), y: q.minY, width: 16, height: q.height) }
  override func frameOfCell(atColumn c: Int, row r: Int) -> NSRect { let q = rect(ofRow: r), x = start(r) + 16; return NSRect(x: x, y: q.minY, width: max(0, max(q.width, tableColumns.first?.width ?? 0) - x), height: q.height) }     // the column is wider at once, the rows only after the next layout
  override func makeView(withIdentifier id: NSUserInterfaceItemIdentifier, owner: Any?) -> NSView? {
    let v = super.makeView(withIdentifier: id, owner: owner); if id == NSOutlineView.disclosureButtonIdentifier, let b = v as? NSButton { b.image = LayerIcon.image("chevron.right"); b.alternateImage = LayerIcon.image("chevron.down"); b.imagePosition = .imageOnly; b.isBordered = false; b.contentTintColor = UI.faint }; return v }
  /// Layers inside a selected one are lit too, more softly.
  func holds(_ r: Int) -> Bool { guard selectedRow >= 0, var i = item(atRow: r) else { return false }; while let p = parent(forItem: i) { let k = row(forItem: p); if k >= 0, isRowSelected(k) { return true }; i = p }; return false }
  private func relight() { enumerateAvailableRowViews { v, _ in v.needsDisplay = true } }
  override func selectRowIndexes(_ l: IndexSet, byExtendingSelection e: Bool) { super.selectRowIndexes(l, byExtendingSelection: e); relight() }
  override func deselectAll(_ s: Any?) { super.deselectAll(s); relight() }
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
  /// The editor of the window in front.
  var editor: Editor! { Desk.front }
  var waiting: [URL] = [], driver: Driver?
  func applicationDidFinishLaunching(_ n: Notification) {
    Theme.apply(); ColorProfile.preferred = Prefs.profile; Painter.showsRims = Prefs.maskLines; if Gallery.start() { return }
    let last = Prefs.tabs, pins = Prefs.pins, groups = Prefs.groups, more = Prefs.windows, split = Prefs.split, first = Editor()
    KeyMap.start(); Desk.came(first); first.agents.start(); if !Driver.hidden { first.window.makeKeyAndOrderFront(nil); NSApp.activate(ignoringOtherApps: true) }
    first.updates.start(); driver = Driver()
    if let s = first.shot, waiting.isEmpty { first.capture(s) } else {
      // A double-clicked design comes to the front of the ones from last time.
      let again = Updates.reopens(); if Prefs.reopens || again { Desk.restore(last, pins, groups, more, split, front: waiting.isEmpty) }; waiting.forEach(first.open); waiting = [] }
  }
  /// The menu bar of a window. Its commands go to that window's editor.
  static func bar(_ editor: Editor) -> NSMenu {
    let bar = NSMenu()
    func menu(_ t: String, _ items: [(String, Selector, String, NSEvent.ModifierFlags, AnyObject?)]) { let m = NSMenu(title: t); for i in items { let x = m.addItem(withTitle: i.0, action: i.1, keyEquivalent: i.2); x.keyEquivalentModifierMask = i.3; x.target = i.4 }; let h = NSMenuItem(); h.submenu = m; bar.addItem(h) }
    menu(appName, [("About \(appName)", #selector(NSApplication.orderFrontStandardAboutPanel(_:)), "", .command, NSApp), ("Check for Updates…", #selector(Editor.lookForUpdates), "", .command, editor), ("Settings…", #selector(Browser.openSettings), ",", .command, editor.browser), ("Hide \(appName)", #selector(NSApplication.hide(_:)), "h", .command, NSApp), ("Quit \(appName)", #selector(NSApplication.terminate(_:)), "q", .command, NSApp)])
    menu("File", [("New design file", #selector(Editor.newDesign), "n", .command, editor), ("Open…", #selector(Editor.browse), "o", .command, editor), ("Save", #selector(Editor.save as (Editor) -> () -> Void), "s", .command, editor), ("Place image…", #selector(Editor.placeImages), "k", [.command, .shift], editor), ("Export .fig…", #selector(Editor.export), "", .command, editor), ("Export selected…", #selector(Editor.exportLayers), "", .command, editor)])
    bar.items.last?.submenu?.addItem(withTitle: "New from Sketch file…", action: #selector(Editor.newFromSketch), keyEquivalent: "").target = editor
    menu("Edit", [("Undo", #selector(Editor.undoEdit), "z", .command, editor), ("Redo", #selector(Editor.redoEdit), "z", [.command, .shift], editor), ("Duplicate", #selector(Editor.duplicateLayer), "d", .command, editor), ("Select all", #selector(NSText.selectAll(_:)), "a", .command, nil), ("Cut", #selector(NSText.cut(_:)), "x", .command, nil), ("Copy", #selector(NSText.copy(_:)), "c", .command, nil), ("Paste", #selector(NSText.paste(_:)), "v", .command, nil)])
    menu("Arrange", [("Group selection", #selector(Editor.groupLayers), "g", .command, editor), ("Ungroup", #selector(Editor.ungroupLayers), "g", [.command, .shift], editor), ("Frame selection", #selector(Editor.frameLayers), "g", [.command, .option], editor), ("Add auto layout", #selector(Editor.autoLayout), "", .command, editor), ("Wrap in new section", #selector(Editor.wrapInSection), "", .command, editor), ("Mark as ready for dev", #selector(Editor.markReady), "", .command, editor),
      ("Bring to front", #selector(Editor.toFront), "]", [.command, .option], editor), ("Bring forward", #selector(Editor.bringForward), "]", .command, editor), ("Send backward", #selector(Editor.sendBackward), "[", .command, editor), ("Send to back", #selector(Editor.toBack), "[", [.command, .option], editor),
      ("Align left", #selector(Editor.alignLeft), "", .command, editor), ("Align horizontal centers", #selector(Editor.alignMiddleAcross), "", .command, editor), ("Align right", #selector(Editor.alignRight), "", .command, editor), ("Align top", #selector(Editor.alignTop), "", .command, editor), ("Align vertical centers", #selector(Editor.alignMiddleDown), "", .command, editor), ("Align bottom", #selector(Editor.alignBottom), "", .command, editor),
      ("Distribute horizontal spacing", #selector(Editor.spaceAcross), "", .command, editor), ("Distribute vertical spacing", #selector(Editor.spaceDown), "", .command, editor), ("Show/Hide selection", #selector(Editor.toggleShown), "h", [.command, .shift], editor)])
    menu("Component", [("Create component", #selector(Editor.makeComponent), "k", [.command, .option], editor), ("Combine as variants", #selector(Editor.combineVariants), "", .command, editor), ("Add variant", #selector(Editor.addVariant), "", .command, editor), ("Go to main component", #selector(Editor.goToMain), "k", [.command, .control, .option], editor), ("Return to instance", #selector(Editor.backToCopy), "", .command, editor), ("Push changes to main component", #selector(Editor.pushToMain), "", .command, editor), ("Select matching layers", #selector(Editor.selectMatching), "a", [.command, .option], editor), ("Replace every use…", #selector(Editor.replaceEveryUse), "", .command, editor), ("Reset all changes", #selector(Editor.resetCopies), "", .command, editor), ("Detach instance", #selector(Editor.detachCopies), "b", [.command, .option], editor)])
    menu("Page", [("Add new page", #selector(Editor.newPage), "", .command, editor), ("Add page divider", #selector(Editor.newDivider), "", .command, editor), ("Rename page", #selector(Editor.renameThisPage), "", .command, editor), ("Duplicate page", #selector(Editor.copyThisPage), "", .command, editor), ("Delete page", #selector(Editor.removeThisPage), "", .command, editor)])
    menu("View", [("Zoom in", #selector(Editor.zoomIn), "=", .command, editor), ("Zoom out", #selector(Editor.zoomOut), "-", .command, editor), ("Zoom to 100%", #selector(Editor.actual), "0", .command, editor), ("Make Larger", #selector(Editor.largerInterface), "=", [.command, .option, .shift], editor), ("Make Smaller", #selector(Editor.smallerInterface), "-", [.command, .option, .shift], editor), ("Reset to Default", #selector(Editor.usualInterface), "0", [.command, .option, .shift], editor), ("Memory usage", #selector(Editor.flipMemory), "", .command, editor), ("Light", #selector(Editor.light), "", .command, editor), ("Dark", #selector(Editor.dark), "", .command, editor), ("System theme", #selector(Editor.system), "", .command, editor)])
    editor.browser.menus(bar); editor.commandMenus(bar); bar.insertItem(editor.agents.menuItem(), at: bar.numberOfItems - 1)
    CompareMenu.add(to: bar, editor); editor.shapeMenus(bar); editor.handMenus(bar); Extras.add(to: bar, editor); editor.helpers.menus(bar)
    MenuBar.arrange(bar, editor); return bar
  }
  func application(_ a: NSApplication, open urls: [URL]) { if editor == nil { waiting += urls } else { urls.forEach { Desk.front.open($0) } } }
  func applicationShouldTerminate(_ s: NSApplication) -> NSApplication.TerminateReply { Desk.mayQuit() ? .terminateNow : .terminateCancel }
  func applicationWillTerminate(_ n: Notification) { if editor != nil { Desk.updates.finish() } }
}
let app = Driver.hidden ? QuietApp.shared : NSApplication.shared, delegate = App()
Kept.folder = FileManager.default.urls(for: .cachesDirectory, in: .userDomainMask).first?.appendingPathComponent("Tern/Designs")
app.setActivationPolicy(Driver.hidden ? .accessory : .regular); app.delegate = delegate; app.run()
