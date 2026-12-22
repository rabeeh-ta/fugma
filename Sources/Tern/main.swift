import AppKit
import UniformTypeIdentifiers
import CryptoKit
import FigCodec

let figType = UTType(filenameExtension: "fig") ?? .data
func label(_ s: String, _ size: CGFloat = 12, _ c: NSColor = Look.dim, _ w: NSFont.Weight = .regular) -> NSTextField {
  let l = NSTextField(labelWithString: s); l.font = .systemFont(ofSize: size, weight: w); l.textColor = c; l.lineBreakMode = .byTruncatingTail; return l }

/// The last view of each file, shown immediately on reopening.
struct LastView: Codable { var page: Int, x, y, zoom: Double
  static func base(_ u: URL) -> URL? {
    guard let a = try? FileManager.default.attributesOfItem(atPath: u.path), let dir = FileManager.default.urls(for: .cachesDirectory, in: .userDomainMask).first?.appendingPathComponent("Tern") else { return nil }
    try? FileManager.default.createDirectory(at: dir, withIntermediateDirectories: true)
    let key = "\(u.path)|\(a[.size] ?? 0)|\((a[.modificationDate] as? Date)?.timeIntervalSince1970 ?? 0)"
    return dir.appendingPathComponent(SHA256.hash(data: Data(key.utf8)).prefix(12).map { String(format: "%02x", $0) }.joined())
  }
}

/// Recent designs, newest first.
enum Recent {
  static var all: [URL] { (UserDefaults.standard.stringArray(forKey: "recent") ?? []).map { URL(fileURLWithPath: $0) }.filter { FileManager.default.fileExists(atPath: $0.path) } }
  static func add(_ u: URL) { UserDefaults.standard.set(Array(([u.path] + all.map(\.path).filter { $0 != u.path }).prefix(8)), forKey: "recent") }
}
final class FileCard: Control {
  let url: URL, run: () -> Void; private var picture: NSImage?
  private var detail = ""
  init(_ u: URL, run: @escaping () -> Void) {
    url = u; self.run = run; super.init(frame: .zero); toolTip = u.path
    setAccessibilityElement(true); setAccessibilityRole(.button); setAccessibilityLabel("Open " + u.deletingPathExtension().lastPathComponent)
    if let v = try? u.resourceValues(forKeys: [.fileSizeKey, .contentModificationDateKey]) {
      let f = RelativeDateTimeFormatter(); f.dateTimeStyle = .named
      detail = [v.contentModificationDate.map { "Edited " + f.localizedString(for: min($0, Date()), relativeTo: Date()) }, v.fileSize.map { ByteCountFormatter.string(fromByteCount: Int64($0), countStyle: .file) }].compactMap { $0 }.joined(separator: "  ·  ") }
    DispatchQueue.global(qos: .userInitiated).async {
      let last = LastView.base(u).flatMap { NSImage(contentsOf: $0.appendingPathExtension("png")) }
      let im = last ?? (try? Archive(u).read("thumbnail.png")).flatMap { $0 }.flatMap { NSImage(data: $0) }
      DispatchQueue.main.async { self.picture = im; self.needsDisplay = true } }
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
    (hovering || window?.firstResponder === self ? UI.accent : UI.line).setStroke(); whole.lineWidth = hovering ? 1.5 : 1; whole.stroke()
    let st = NSMutableParagraphStyle(); st.lineBreakMode = .byTruncatingTail
    NSAttributedString(string: url.deletingPathExtension().lastPathComponent, attributes: [.font: NSFont.systemFont(ofSize: 13, weight: .semibold), .foregroundColor: UI.ink, .paragraphStyle: st]).draw(in: NSRect(x: 14, y: 163, width: bounds.width - 28, height: 18))
    NSAttributedString(string: detail, attributes: [.font: NSFont.systemFont(ofSize: 11), .foregroundColor: UI.dim, .paragraphStyle: st]).draw(in: NSRect(x: 14, y: 184, width: bounds.width - 28, height: 16))
  }
  override func mouseUp(with e: NSEvent) { if bounds.contains(convert(e.locationInWindow, from: nil)) { run() } }
  override func mouseDown(with e: NSEvent) {}
  override func keyDown(with e: NSEvent) { if [36, 49].contains(e.keyCode) { run() } else { super.keyDown(with: e) } }
  override func accessibilityPerformPress() -> Bool { run(); return true }
}
final class StartView: NSView {
  var open: (URL) -> Void = { _ in }, browse: () -> Void = {}
  private var over = false { didSet { layer?.borderWidth = over ? 3 : 0 } }
  override init(frame: NSRect) {
    super.init(frame: frame); fill(UI.ground); themed { $0.layer?.borderColor = UI.accent.cgColor }; registerForDraggedTypes([.fileURL])
    let mark = NSTextField(labelWithString: "Tern"); mark.font = NSFont(name: "NewYork-Semibold", size: 30) ?? .systemFont(ofSize: 30, weight: .bold); mark.textColor = UI.accent
    let b = Button("Open .fig file…", icon: "folder", .primary, help: "Open a design (⌘O)") { [weak self] in self?.browse() }
    let head = NSStackView(views: [mark, NSView(), b])
    let files = Array(Recent.all.prefix(6)), body = NSStackView(); body.orientation = .vertical; body.alignment = .leading; body.spacing = 20
    if files.isEmpty {
      let t = label("Drop a .fig file here to open it", 20, UI.ink, .semibold), d = label("Your original is never changed. Edits are exported as a new file.", 13)
      let s = NSStackView(views: [t, d]); s.orientation = .vertical; s.spacing = 8; body.addArrangedSubview(s); body.alignment = .centerX
    } else {
      body.addArrangedSubview(label("Recent designs", 13, UI.ink, .semibold))
      for i in stride(from: 0, to: files.count, by: 3) { let row = NSStackView(views: files[i..<min(i + 3, files.count)].map { u in FileCard(u) { [weak self] in self?.open(u) } }); row.spacing = 20; body.addArrangedSubview(row) }
      body.addArrangedSubview(label("You can also drop a .fig file anywhere in this window."))
    }
    for v in [head, body] { v.translatesAutoresizingMaskIntoConstraints = false; addSubview(v) }
    NSLayoutConstraint.activate([head.topAnchor.constraint(equalTo: topAnchor, constant: 60), head.centerXAnchor.constraint(equalTo: centerXAnchor), head.widthAnchor.constraint(equalToConstant: 844),
      files.isEmpty ? body.centerYAnchor.constraint(equalTo: centerYAnchor) : body.topAnchor.constraint(equalTo: head.bottomAnchor, constant: 40),
      files.isEmpty ? body.centerXAnchor.constraint(equalTo: centerXAnchor) : body.leadingAnchor.constraint(equalTo: head.leadingAnchor)])
  }
  required init?(coder: NSCoder) { nil }
  override func draggingEntered(_ s: NSDraggingInfo) -> NSDragOperation { over = true; return .copy }
  override func draggingExited(_ s: NSDraggingInfo?) { over = false }
  override func performDragOperation(_ s: NSDraggingInfo) -> Bool {
    over = false
    guard let u = (s.draggingPasteboard.readObjects(forClasses: [NSURL.self]) as? [URL])?.first, u.pathExtension.lowercased() == "fig" else { return false }
    open(u); return true }
}

/// A value you can click to copy.
final class ValueRow: Control {
  let name: String, value: String, tint: NSColor?, copy: String; private var copied = false
  init(_ name: String, _ value: String, tint: NSColor? = nil, copy: String? = nil) { self.name = name; self.value = value; self.tint = tint; self.copy = copy ?? value; super.init(frame: .zero); toolTip = "Click to copy"; setAccessibilityElement(true); setAccessibilityRole(.button); setAccessibilityLabel("\(name) \(value), copy") }
  required init?(coder: NSCoder) { nil }
  override func draw(_ r: NSRect) {
    if hovering { UI.raised.setFill(); NSBezierPath(roundedRect: bounds.insetBy(dx: -4, dy: 0), xRadius: 6, yRadius: 6).fill() }
    var x: CGFloat = 0
    if let t = tint { let p = NSBezierPath(roundedRect: NSRect(x: 0.5, y: 6, width: 16, height: 16), xRadius: 4, yRadius: 4); t.setFill(); p.fill(); UI.lineHover.setStroke(); p.stroke(); x = 24 }
    let st = NSMutableParagraphStyle(); st.lineBreakMode = .byTruncatingTail
    let right = NSMutableParagraphStyle(); right.lineBreakMode = .byTruncatingTail; right.alignment = .right
    NSAttributedString(string: name, attributes: [.font: UI.font(), .foregroundColor: tint == nil ? UI.dim : UI.ink, .paragraphStyle: st]).draw(in: NSRect(x: x, y: 6, width: 96, height: 17))
    NSAttributedString(string: copied ? "Copied" : value, attributes: [.font: UI.font(12, .medium), .foregroundColor: copied ? UI.accent : UI.ink, .paragraphStyle: right]).draw(in: NSRect(x: 84, y: 6, width: bounds.width - 84, height: 17))
  }
  override func mouseDown(with e: NSEvent) { press() }
  private func press() { NSPasteboard.general.clearContents(); NSPasteboard.general.setString(copy, forType: .string); copied = true; needsDisplay = true
    DispatchQueue.main.asyncAfter(deadline: .now() + 0.9) { [weak self] in self?.copied = false; self?.needsDisplay = true } }
  override func accessibilityPerformPress() -> Bool { press(); return true }
}
final class Bar: NSView { override var mouseDownCanMoveWindow: Bool { true }
  override func draw(_ r: NSRect) { UI.panel.setFill(); bounds.fill(); UI.line.setFill(); NSRect(x: 0, y: 0, width: bounds.width, height: 1).fill() } }

final class Editor: NSObject, NSWindowDelegate, NSOutlineViewDataSource, NSOutlineViewDelegate {
  let window: NSWindow, canvas = Canvas(frame: .zero), layers = LayerList(), pages = Dropdown(help: "Page"), status = label("", 11)
  var url: URL?, engine: Engine?, pageIndex = 0, revision = 0, exported = false, quiet = false, started = Date()
  let undo = UndoManager()
  var unsaved = false { didSet { revision += 1 } }
  var root: NSView?, colours: [NSColor] = [], coloursOf: Node?, trial: (node: Node, old: Snapshot)?, trials: [(node: Node, old: Snapshot)] = [], nextTry: (node: Node, edits: [Edit])?
  let fields = ["Name": Field("", numeric: false, help: "Layer name"), "X": Field("X", help: "Horizontal position"), "Y": Field("Y", help: "Vertical position"),
    "Width": Field("W", range: 0.01...1e6, help: "Width"), "Height": Field("H", range: 0.01...1e6, help: "Height"),
    "Rotation": Field("R", suffix: "°", range: -360...360, help: "Rotation"), "Opacity": Field(icon: "tern.opacity", suffix: "%", range: 0...100, help: "Layer opacity"), "Radius": Field(icon: "tern.corner", range: 0...1e5, help: "Corner radius")]
  let note = label("", 11), empty = label("Select a layer to see its properties.", 12)
  var eye: Button!, groups: [NSView] = [], ready = false
  let extra = NSStackView(), kind = label("", 11, UI.dim, .medium), fileName = label("", 13, UI.ink, .semibold), edited = label("Edited", 11, UI.accent, .medium), count = label("", 11), search = Field(icon: "magnifyingglass", numeric: false, help: "Find a screen or section")
  var moveTool: Button!, handTool: Button!, shapeTools: [(type: String, button: Button)] = [], aligns: NSStackView!, spaces: NSStackView!, found: [Node]?

  override init() {
    window = NSWindow(contentRect: NSRect(x: 0, y: 0, width: 1320, height: 820), styleMask: [.titled, .closable, .miniaturizable, .resizable, .fullSizeContentView], backing: .buffered, defer: false)
    super.init()
    window.title = "Tern"; window.titlebarAppearsTransparent = true; window.titleVisibility = .hidden; window.minSize = NSSize(width: 980, height: 600); window.delegate = self; window.isReleasedWhenClosed = false; window.center()
    canvas.onSelect = { [weak self] n in self?.reveal(n); self?.fill(n) }
    wireSelection()
    canvas.onView = { [weak self] in self?.showStatus() }
    // Shortcuts work wherever the focus is, except while typing. Lists and buttons keep the keys they use themselves.
    NSEvent.addLocalMonitorForEvents(matching: .keyDown) { [weak self] e in
      guard let self, self.ready, e.window === self.window, let r = self.window.firstResponder, !(r is NSText), r !== self.canvas else { return e }
      if e.modifierFlags.contains(.command) { return self.key(e) ? nil : e }
      if r === self.layers, [123, 124, 125, 126].contains(e.keyCode) { return e }
      if r is Control, [36, 48, 49, 76, 125].contains(e.keyCode) { return e }
      self.window.makeFirstResponder(self.canvas); self.canvas.keyDown(with: e); return nil
    }
    Field.returnFocus = canvas; ColorPicker.documentColors = { [weak self] in self?.colours ?? [] }
    canvas.onSharp = { [weak self] in self?.sharp() }
    home()
  }
  func home() { ready = false; let s = StartView(frame: .zero); s.open = { [weak self] in self?.open($0) }; s.browse = { [weak self] in self?.browse() }; window.contentView = s }
  @objc func browse() { let p = NSOpenPanel(); p.allowedContentTypes = [figType]; if p.runModal() == .OK, let u = p.url { open(u) } }

  func layout() {
    if let r = root { window.contentView = r; ready = true; return }
    // Top bar
    let bar = Bar(), home = Button("", icon: "square.grid.2x2", .ghost, help: "All designs") { [weak self] in self?.goHome() }
    moveTool = Button("", icon: "cursorarrow", .ghost, help: "Move (V)") { [weak self] in self?.tool(hand: false) }
    handTool = Button("", icon: "hand.raised", .ghost, help: "Hand (H, or hold Space)") { [weak self] in self?.tool(hand: true) }
    let titles = NSStackView(views: [home, fileName, edited]); titles.spacing = 8; fileName.widthAnchor.constraint(lessThanOrEqualToConstant: 260).isActive = true
    shapeTools = [("FRAME", "square.dashed", "Frame (F)"), ("ROUNDED_RECTANGLE", "rectangle", "Rectangle (R)"), ("ELLIPSE", "circle", "Ellipse (O)")].map { i in (i.0, Button("", icon: i.1, .ghost, help: i.2) { [weak self] in self?.tool(shape: i.0) }) }
    let tools = NSStackView(views: [moveTool, handTool, rule()] + shapeTools.map(\.button) + [rule(), Button("", icon: "arrow.uturn.backward", .ghost, help: "Undo (⌘Z)") { [weak self] in self?.undoEdit() }, Button("", icon: "arrow.uturn.forward", .ghost, help: "Redo (⇧⌘Z)") { [weak self] in self?.redoEdit() }]); tools.spacing = 4
    let actions = NSStackView(views: [Button("", icon: "minus.magnifyingglass", .ghost, help: "Zoom out (⌘−)") { [weak self] in self?.zoomOut() }, status, Button("", icon: "plus.magnifyingglass", .ghost, help: "Zoom in (⌘+)") { [weak self] in self?.zoomIn() },
      Button("Fit", .secondary, help: "Show the whole page (⇧1)") { [weak self] in guard let self, let p = self.canvas.page else { return }; self.canvas.fit(Painter.bounds(p)) }, Button("Export .fig", icon: "square.and.arrow.up", .primary, help: "Export a new .fig file (⇧⌘E)") { [weak self] in self?.export() }])
    actions.spacing = 4; actions.setCustomSpacing(8, after: actions.views[3]); status.alignment = .center; status.font = UI.font(12, .medium); status.textColor = UI.ink; status.widthAnchor.constraint(equalToConstant: 48).isActive = true
    for v in [titles, tools, actions] { v.translatesAutoresizingMaskIntoConstraints = false; bar.addSubview(v); v.centerYAnchor.constraint(equalTo: bar.centerYAnchor).isActive = true }
    NSLayoutConstraint.activate([titles.leadingAnchor.constraint(equalTo: bar.leadingAnchor, constant: 84), tools.centerXAnchor.constraint(equalTo: bar.centerXAnchor), actions.trailingAnchor.constraint(equalTo: bar.trailingAnchor, constant: -12)])
    // Pages and layers
    let col = NSTableColumn(identifier: .init("name")); layers.addTableColumn(col); layers.outlineTableColumn = col; layers.headerView = nil; layers.dataSource = self; layers.delegate = self
    layers.backgroundColor = UI.panel; layers.rowHeight = 28; layers.indentationPerLevel = 14; layers.target = self; layers.doubleAction = #selector(zoomToLayer); layers.intercellSpacing = .zero; layers.focusRingType = .none; layers.style = .plain; layers.setAccessibilityLabel("Layers")
    let scroll = PanelScroll(); scroll.documentView = layers; scroll.hasVerticalScroller = true; scroll.drawsBackground = false; scroll.verticalScroller = SlimScroller(); scroll.scrollerStyle = .overlay; scroll.automaticallyAdjustsContentInsets = false
    pages.pick = { [weak self] in self?.changePage($0) }; search.placeholder = "Find a screen"; search.typed = { [weak self] in self?.find($0) }
    let head = NSStackView(views: [label("Layers", 11, UI.ink, .semibold), NSView(), count])
    let left = NSStackView(views: [pages, search, head, scroll]); left.orientation = .vertical; left.spacing = 8; left.setCustomSpacing(14, after: search); left.edgeInsets = NSEdgeInsets(top: 12, left: 0, bottom: 0, right: 0)
    for v in [pages, search, head] as [NSView] { v.widthAnchor.constraint(equalToConstant: 236).isActive = true }; scroll.widthAnchor.constraint(equalTo: left.widthAnchor).isActive = true
    // Properties
    for (k, f) in fields { f.commit = { [weak self] in self?.commit(k, $0) }; f.scrubbed = { [weak self] in self?.commit(k, Field.text($0)) } }
    eye = Button("", icon: "eye", .ghost, help: "Show or hide layer") { [weak self] in self?.toggleShown() }
    aligns = NSStackView(views: [("align.horizontal.left", "Align left", 0, -1), ("align.horizontal.center", "Align centre", 1, -1), ("align.horizontal.right", "Align right", 2, -1), ("align.vertical.top", "Align top", -1, 0), ("align.vertical.center", "Align middle", -1, 1), ("align.vertical.bottom", "Align bottom", -1, 2)].map { i in Button("", icon: i.0, .ghost, help: i.1) { [weak self] in self?.alignPicked(i.2, i.3) } })
    aligns.distribution = .equalSpacing
    spaces = NSStackView(views: [Button("Space across", icon: "distribute.horizontal.center", .secondary, help: "Equal gaps across (⌃⌥H)") { [weak self] in self?.distribute(across: true) }, Button("Space down", icon: "distribute.vertical.center", .secondary, help: "Equal gaps down (⌃⌥V)") { [weak self] in self?.distribute(across: false) }]); spaces.distribution = .fillEqually; spaces.spacing = 8
    let flips = NSStackView(views: [Button("", icon: "arrow.left.and.right.righttriangle.left.righttriangle.right", .ghost, help: "Flip horizontally") { [weak self] in self?.flip(true) }, Button("", icon: "arrow.up.and.down.righttriangle.up.righttriangle.down", .ghost, help: "Flip vertically") { [weak self] in self?.flip(false) }, NSView()]); flips.spacing = 4
    note.maximumNumberOfLines = 0; note.lineBreakMode = .byWordWrapping; note.preferredMaxLayoutWidth = 230; empty.maximumNumberOfLines = 0; empty.lineBreakMode = .byWordWrapping; empty.preferredMaxLayoutWidth = 230
    extra.orientation = .vertical; extra.alignment = .leading; extra.spacing = 0
    groups = [Group("Layer", [kind, fields["Name"]!, note], accessory: eye), Group("Position", [aligns, spaces, Group.pair(fields["X"]!, fields["Y"]!), Group.pair(fields["Width"]!, fields["Height"]!), Group.pair(fields["Rotation"]!, flips)]), Group("Appearance", [Group.pair(fields["Opacity"]!, fields["Radius"]!)]), extra, Group("Page", [empty])]
    let stack = NSStackView(views: groups); stack.orientation = .vertical; stack.alignment = .leading; stack.spacing = 0; stack.translatesAutoresizingMaskIntoConstraints = false
    for v in groups { v.widthAnchor.constraint(equalTo: stack.widthAnchor).isActive = true }
    let doc = TopView(); doc.translatesAutoresizingMaskIntoConstraints = false; doc.addSubview(stack)
    let right = PanelScroll(); right.documentView = doc; right.hasVerticalScroller = true; right.verticalScroller = SlimScroller(); right.scrollerStyle = .overlay; right.drawsBackground = true; right.backgroundColor = UI.panel; right.automaticallyAdjustsContentInsets = false
    for v in [left, right] as [NSView] { v.fill(UI.panel) }
    let root = NSView(), e1 = edge(), e2 = edge(); self.root = root
    for v in [bar, left, canvas, right, e1, e2] as [NSView] { v.translatesAutoresizingMaskIntoConstraints = false; root.addSubview(v) }
    for v in [left, canvas, right, e1, e2] as [NSView] { NSLayoutConstraint.activate([v.topAnchor.constraint(equalTo: bar.bottomAnchor), v.bottomAnchor.constraint(equalTo: root.bottomAnchor)]) }
    NSLayoutConstraint.activate([bar.topAnchor.constraint(equalTo: root.topAnchor), bar.leadingAnchor.constraint(equalTo: root.leadingAnchor), bar.trailingAnchor.constraint(equalTo: root.trailingAnchor), bar.heightAnchor.constraint(equalToConstant: 48),
      left.leadingAnchor.constraint(equalTo: root.leadingAnchor), left.widthAnchor.constraint(equalToConstant: 260), e1.leadingAnchor.constraint(equalTo: left.trailingAnchor), canvas.leadingAnchor.constraint(equalTo: e1.trailingAnchor), canvas.trailingAnchor.constraint(equalTo: e2.leadingAnchor),
      e2.trailingAnchor.constraint(equalTo: right.leadingAnchor), right.widthAnchor.constraint(equalToConstant: 260), right.trailingAnchor.constraint(equalTo: root.trailingAnchor),
      stack.topAnchor.constraint(equalTo: doc.topAnchor), stack.leadingAnchor.constraint(equalTo: doc.leadingAnchor), stack.trailingAnchor.constraint(equalTo: doc.trailingAnchor), stack.bottomAnchor.constraint(equalTo: doc.bottomAnchor),
      doc.widthAnchor.constraint(equalTo: right.contentView.widthAnchor), doc.topAnchor.constraint(equalTo: right.contentView.topAnchor), doc.leadingAnchor.constraint(equalTo: right.contentView.leadingAnchor)])
    canvas.menuFor = { [weak self] in self?.menu($0) }
    canvas.onDraw = { [weak self] in self?.draw($0, $1, $2) }; canvas.onKey = { [weak self] in self?.key($0) ?? false }; canvas.onShape = { [weak self] in self?.tool(shape: $0) }
    canvas.onTool = { [weak self] in self?.tool(hand: $0) }
    window.contentView = root; root.layoutSubtreeIfNeeded(); ready = true; tool(hand: false); fill(nil)
  }
  func rule() -> NSView { let v = edge(); v.heightAnchor.constraint(equalToConstant: 18).isActive = true; return v }
  func edge() -> NSView { let v = NSView(); v.fill(UI.line); v.widthAnchor.constraint(equalToConstant: 1).isActive = true; return v }
  func tool(hand: Bool = false, shape: String? = nil) { canvas.hand = hand; canvas.shape = shape; moveTool.chosen = !hand && shape == nil; handTool.chosen = hand; for t in shapeTools { t.button.chosen = t.type == shape } }

  // Adding, copying, removing and ordering layers
  func changed(_ r: CGRect, select n: Node?, list: (() -> Void)? = nil) {
    unsaved = exported || (engine?.scene.doc.hasChanges ?? false); window.isDocumentEdited = unsaved
    let searching = found != nil; found = nil; search.value = ""
    quiet = true; if let list, !searching { list() } else { layers.reloadData() }; quiet = false
   ; canvas.selected = n; reveal(n); fill(n); canvas.invalidate(r); showStatus(); showCount()
  }
  func attempt(_ f: () throws -> Void) { do { try f() } catch { NSSound.beep() } }
  func draw(_ type: String, _ f: CGRect, _ parent: Node) {
    endTrial()
    guard let g = engine else { return }
    let r = f.applying(parent.p.type == "CANVAS" ? .identity : parent.toPage.inverted()), name = ["FRAME": "Frame", "ELLIPSE": "Ellipse"][type] ?? "Rectangle"
    attempt { let n = try g.sync { try g.scene.create(type, name: name, in: parent, frame: r) }; added(n) }; tool()
  }
  func added(_ n: Node) { undo.registerUndo(withTarget: self) { $0.removeLayer(n) }
    changed(area(n), select: n) { [self] in
      guard let p = n.parent, let i = kids(p).firstIndex(where: { $0 === n }) else { return }
      if let row = shelf(p) { layers.insertItems(at: [kids(p).count - 1 - i], inParent: row.item, withAnimation: []) } else { layers.reloadItem(p) } } }
  /// Where a layer's contents show in the list: nil if they are folded away. The page itself is the top level.
  func shelf(_ p: Node) -> (item: Any?, Void)? { p === canvas.page ? (nil, ()) : layers.isItemExpanded(p) ? (p, ()) : nil }
  func removeLayer(_ n: Node) {
    endTrial()
    guard let g = engine else { return }; let r = area(n), p = n.parent, row = p.flatMap { q in kids(q).firstIndex { $0 === n }.map { kids(q).count - 1 - $0 } }
    attempt { let old = try g.sync { try g.scene.remove(n) }; undo.registerUndo(withTarget: self) { me in g.sync { g.scene.putBack(n, old) }; me.added(n) }
      changed(r, select: nil) { [self] in
        guard let p, let row else { return }
        if let s = shelf(p) { layers.removeItems(at: [row], inParent: s.item, withAnimation: []); if s.item != nil { layers.reloadItem(p) } } else { layers.reloadItem(p) } } }
  }
  func key(_ e: NSEvent) -> Bool {
    let cmd = e.modifierFlags.contains(.command), alt = e.modifierFlags.contains(.option), shift = e.modifierFlags.contains(.shift), c = e.charactersIgnoringModifiers?.lowercased() ?? "", n = canvas.selected
    if !cmd, !alt, !shift, let t = ["f": "FRAME", "r": "ROUNDED_RECTANGLE", "o": "ELLIPSE"][c] { tool(shape: t); return true }
    if alt, !cmd, !shift {
      let ctrl = e.modifierFlags.contains(.control)
      if ctrl { switch e.keyCode { case 4: distribute(across: true); return true; case 9: distribute(across: false); return true; default: return false } }
      if let (h, v) = [0: (0, -1), 4: (1, -1), 2: (2, -1), 13: (-1, 0), 9: (-1, 1), 1: (-1, 2)][Int(e.keyCode)] { alignPicked(h, v); return true }
    }
    guard let n else { return false }
    switch e.keyCode {
    case 51, 117: deletePicked(); return true
    case 36: let to = shift ? n.parent : kids(n).last; if let to, to.p.type != "CANVAS" { canvas.selected = to; reveal(to); fill(to) }; return true
    case 48: if let s = n.parent.map({ kids($0) }), let i = s.firstIndex(where: { $0 === n }) { let to = s[(i + (shift ? 1 : s.count - 1)) % s.count]; canvas.selected = to; reveal(to); fill(to) }; return true
    case 30 where cmd: orderPicked(up: true, all: alt); return true
    case 33 where cmd: orderPicked(up: false, all: alt); return true
    default: return false }
  }
  // Getting things out
  func menu(_ n: Node) -> NSMenu {
    let m = NSMenu(); m.autoenablesItems = false; let own = !n.insideInstance
    func item(_ t: String, _ a: Selector, _ k: String = "", _ f: NSEvent.ModifierFlags = .command, on: Bool = true) { let i = m.addItem(withTitle: t, action: a, keyEquivalent: k); i.keyEquivalentModifierMask = f; i.target = self; i.isEnabled = on }
    if n.p.text != nil { item("Copy Text", #selector(copyText)) }
    item("Copy", #selector(copy(_:)), "c", on: own); item("Cut", #selector(cut(_:)), "x", on: own); item("Paste", #selector(paste(_:)), "v", on: Clip.ready != nil); m.addItem(.separator())
    item("Copy as PNG", #selector(copyPicture), "c", [.command, .shift]); item("Save as PNG…", #selector(savePicture)); m.addItem(.separator())
    item("Bring to Front", #selector(toFront), "]", [.command, .option], on: own); item("Send to Back", #selector(toBack), "[", [.command, .option], on: own); m.addItem(.separator())
    item(n.p.visible == false ? "Show" : "Hide", #selector(toggleShown), on: own); item("Duplicate", #selector(duplicateLayer), "d", on: own); item("Delete", #selector(deleteLayer), "\u{8}", [], on: own)
    m.addItem(.separator()); item("Group", #selector(groupLayers), "g", on: own); item("Frame Selection", #selector(frameLayers), "g", [.command, .option], on: own); item("Ungroup", #selector(ungroupLayers), "g", [.command, .shift], on: own && picked.contains { $0.p.type == "FRAME" && $0.hasChildren })
    m.addItem(.separator()); item("Zoom to Layer", #selector(zoomToSelection), "2", .shift); return m
  }
  func picture(_ scale: CGFloat) -> Data? { guard let g = engine, let n = canvas.selected else { return nil }; return g.sync { g.painter.picture(n, scale: scale) }.flatMap(Painter.png) }
  @objc func copyText() { if let t = canvas.selected?.p.text { NSPasteboard.general.clearContents(); NSPasteboard.general.setString(t, forType: .string) } }
  @objc func copyPicture() { guard let d = picture(2) else { NSSound.beep(); return }; NSPasteboard.general.clearContents(); NSPasteboard.general.setData(d, forType: .png) }
  @objc func savePicture() {
    guard let n = canvas.selected else { NSSound.beep(); return }
    let p = NSSavePanel(), size = NSPopUpButton(); size.addItems(withTitles: ["1x", "2x", "3x"]); size.selectItem(at: 1); size.sizeToFit()
    let row = NSStackView(views: [NSTextField(labelWithString: "Size:"), size]); row.edgeInsets = NSEdgeInsets(top: 8, left: 20, bottom: 8, right: 20); row.frame.size = NSSize(width: 160, height: 44)
    p.accessoryView = row; p.allowedContentTypes = [.png]; p.nameFieldStringValue = (n.p.name ?? "Layer").replacingOccurrences(of: "/", with: "-").replacingOccurrences(of: ":", with: "-") + ".png"
    guard p.runModal() == .OK, let u = p.url else { return }
    guard let d = picture(CGFloat(size.indexOfSelectedItem + 1)) else { let a = NSAlert(); a.messageText = "This layer is too large to save at that size"; a.informativeText = "Try a smaller size, or pick a layer inside it."; a.runModal(); return }
    do { try d.write(to: u, options: .atomic) } catch { NSAlert(error: error).runModal() }
  }
  @objc func toFront() { orderPicked(up: true, all: true) }
  @objc func toBack() { orderPicked(up: false, all: true) }
  @objc func toggleShown() { let hide = picked.contains { $0.p.visible != false }; if !picked.isEmpty { change { _ in [.visible(!hide)] } } }
  @objc func deleteLayer() { deletePicked() }
  @objc func zoomToSelection() { if let f = canvas.selectionFrame { canvas.fit(f) } }
  @objc func duplicateLayer() { duplicatePicked(.zero) }
  func goHome() { guard leave() else { return }; Clip.ready?.pack(); engine?.stop(); engine = nil; canvas.engine = nil; canvas.reset(); canvas.page = nil; found = nil; layers.reloadData(); url = nil; unsaved = false; window.isDocumentEdited = false; undo.removeAllActions(); home() }
  /// Matches top-level layers and the screens directly inside them.
  func find(_ q: String) {
    let t = q.trimmingCharacters(in: .whitespaces)
    if t.isEmpty { found = nil } else if let p = canvas.page { let all = p.children.flatMap { [$0] + ($0.p.type == "SECTION" ? kids($0).flatMap { [$0] + ($0.p.type == "SECTION" ? kids($0) : []) } : []) }; found = all.filter { ($0.p.name ?? "").localizedCaseInsensitiveContains(t) } }
    layers.reloadData(); showCount()
  }
  func showCount() { count.stringValue = found.map { $0.count == 1 ? "1 match" : "\($0.count) matches" } ?? "\(canvas.page?.children.count ?? 0)" }
  func canAlign(_ n: Node) -> Bool { !n.insideInstance && n.parent != nil && !["CANVAS", "SECTION"].contains(n.parent!.p.type ?? "") }

  func open(_ u: URL) {
    guard leave() else { return }
    Clip.ready?.pack(); started = Date(); url = u; engine?.stop(); engine = nil; canvas.reset(); canvas.page = nil; undo.removeAllActions(); unsaved = false; exported = false; window.isDocumentEdited = false
    window.title = u.deletingPathExtension().lastPathComponent; fileName.stringValue = window.title; found = nil; search.value = ""; if !ready { layout() } else { layers.reloadData() }
    var last: LastView?
    if let b = LastView.base(u), let d = try? Data(contentsOf: b.appendingPathExtension("json")) {
      last = try? JSONDecoder().decode(LastView.self, from: d)
      if let s = CGImageSourceCreateWithURL(b.appendingPathExtension("png") as CFURL, nil) { canvas.show(preview: CGImageSourceCreateImageAtIndex(s, 0, nil)); mark("last view shown") }
    }
    status.stringValue = "Reading…"
    DispatchQueue.global(qos: .userInteractive).async {
      let r = Result { try Engine(u) }
      DispatchQueue.main.async {
        guard self.url == u else { return }
        switch r {
        case .failure(let e): let a = NSAlert(); a.messageText = "This file couldn't be opened"; a.informativeText = "\(e)"; a.runModal(); self.url = nil; self.window.title = "Tern"; self.home()
        case .success(let e):
          self.mark("file read")
          self.engine = e; self.canvas.engine = e; Recent.add(u)
          self.pages.items = e.scene.pages.map { e.scene.heads[$0].name }
          self.load(min(max(last?.page ?? 0, 0), max(e.scene.pages.count - 1, 0)), last)
        }
      }
    }
  }
  func load(_ i: Int, _ view: LastView? = nil) {
    guard let e = engine, i < e.scene.pages.count else { return }
    e.dropBackground(); pageIndex = i; pages.index = i; canvas.reset(); fill(nil)
    guard let (page, ids) = try? e.sync({ e.scene.trim(); e.painter.trim(); return try e.scene.emptyPage(i) }) else { return }
    window.makeFirstResponder(canvas)
    canvas.page = page; found = nil; search.value = ""; layers.reloadData()
    if let v = view { canvas.origin = CGPoint(x: v.x, y: v.y); canvas.zoom = v.zoom }
    var left = ids.count, placed = view != nil
    if ids.isEmpty { complete = true; showStatus() }          // an empty page has nothing to wait for
    // Fit using layer sizes alone, before any layer contents are built.
    e.run(urgent: true) {
      let boxes = ids.map { (try? e.scene.frame($0)) ?? .null }, all = boxes.reduce(CGRect.null) { $0.union($1) }
      DispatchQueue.main.async {
        guard self.canvas.page === page else { return }
        if !placed { placed = true; self.canvas.fit(all) }
        let v = self.canvas.visiblePage
        let order = ids.indices.sorted { hypot(boxes[$0].midX - v.midX, boxes[$0].midY - v.midY) < hypot(boxes[$1].midX - v.midX, boxes[$1].midY - v.midY) }
        var built: [Int: Node] = [:]
        for k in order { e.run(urgent: false) {
          let n = try? e.scene.layer(ids[k])
          DispatchQueue.main.async {
            guard self.canvas.page === page else { return }
            left -= 1; if let n { built[k] = n }
            e.sync { page.children = built.sorted { $0.key < $1.key }.map(\.value) }
            if let n { self.canvas.invalidate(e.sync { n.extent.applying(n.p.transform ?? .identity) }) }
            if left == 0 { self.layers.reloadData(); self.showCount(); self.complete = true; self.mark("layers ready"); if self.canvas.idle { self.sharp() } }
            self.showStatus()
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
    e.run(urgent: false) {
      var uses: [String: Int] = [:], todo = [p], seen = 0
      while let n = todo.popLast(), seen < 20000 { seen += 1
        for x in (n.p.fills ?? []) + (n.p.strokes ?? []) where x.type == 0 && x.visible && x.color.count > 2 { uses[ColorField.hex(NSColor(srgbRed: x.color[0], green: x.color[1], blue: x.color[2], alpha: 1)), default: 0] += 1 }
        if n.loaded { todo += n.children } }
      let top = uses.sorted { ($0.value, $1.key) > ($1.value, $0.key) }.prefix(24).map(\.key)
      DispatchQueue.main.async { if self.canvas.page === p { self.colours = top.compactMap(ColorField.parse) } } }
  }
  func sharp() {
    if let t = nextTry { nextTry = nil; DispatchQueue.main.async { if self.canvas.selected === t.node { self.tryOut(t.node, t.edits) } } }
    collectColours()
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
  func changePage(_ i: Int) { remember(); started = Date(); undo.removeAllActions(); load(i) }
  @objc func zoomToLayer() { if let n = layers.item(atRow: layers.clickedRow) as? Node { canvas.fit(n.pageFrame) } }

  func remember() {
    guard let u = url, let e = engine, let p = canvas.page, canvas.bounds.width > 10, let b = LastView.base(u) else { return }
    let v = LastView(page: pageIndex, x: canvas.origin.x, y: canvas.origin.y, zoom: canvas.zoom)
    try? JSONEncoder().encode(v).write(to: b.appendingPathExtension("json"))
    guard let im = e.sync({ e.painter.render(p, canvas.visiblePage, scale: canvas.zoom) }), let d = CGImageDestinationCreateWithURL(b.appendingPathExtension("png") as CFURL, "public.png" as CFString, 1, nil) else { return }
    CGImageDestinationAddImage(d, im, nil); CGImageDestinationFinalize(d)
  }

  // Editing
  func area(_ n: Node) -> CGRect { engine?.sync { n.extent.applying(n.toPage) } ?? n.pageFrame }
  /// Draws an edit while a colour is being dragged. Nothing is recorded: `endTrial` puts the layer back, then the final edit is applied once.
  func tryOut(_ n: Node, _ edits: [Edit]) {
    guard let g = engine, !n.insideInstance else { return }
    // One drawing at a time. While it is busy only the newest colour is kept, so the pointer never waits.
    if !canvas.idle { nextTry = (n, edits); return }
    // With several layers selected, a colour is tried on all of them.
    let l = picked.count > 1 && picked.contains { $0 === n } ? picked.filter { !$0.insideInstance } : [n]
    if trial?.node !== n { endTrial(); trial = (n, g.sync { g.scene.state(n) }); trials = g.sync { l.filter { $0 !== n }.map { ($0, g.scene.state($0)) } } }
    let before = l.map(area); g.sync { for m in l { for e in edits { _ = try? g.scene.edit(m, e) } } }; canvas.invalidate(before + l.map(area))
  }
  func endTrial() {
    nextTry = nil
    guard let t = trial, let g = engine else { trial = nil; return }; trial = nil
    let all = [t] + trials; trials = []; let before = all.map { area($0.node) }; g.sync { for x in all { g.scene.restore(x.node, x.old) } }; canvas.invalidate(before + all.map { area($0.node) })
  }
  func apply(_ n: Node, _ e: Edit) {
    endTrial()
    // The rows for fills and strokes speak for everything selected.
    var all = false; if case .paint = e { all = picked.count > 1 && picked.contains { $0 === n } }
    act { g in (try g.scene.change((all ? picked : [n]).map { ($0, [e]) }), nil) }
  }
  func register(_ n: Node, _ s: Snapshot) {
    undo.registerUndo(withTarget: self) { me in guard let g = me.engine else { return }
      let before = me.area(n), now = g.sync { () -> Snapshot in let now = g.scene.state(n); g.scene.restore(n, s); return now }
      me.register(n, now); me.done(n, before) }
  }
  func done(_ n: Node, _ before: CGRect) { unsaved = exported || (engine?.scene.doc.hasChanges ?? false); window.isDocumentEdited = unsaved; canvas.invalidate(before.union(area(n))); layers.reloadItem(n); if canvas.selected === n { fill(n) }; canvas.drawSelection(); showStatus() }
  func fill(_ n: Node?) {
    endTrial()
    guard ready else { return }
    for (i, g) in groups.enumerated() { g.isHidden = (n == nil) != (i == groups.count - 1) }
    guard let n else { empty.stringValue = "Select a layer to see and edit its properties.\n\nDouble-click to select inside a frame.\n⌘ scroll to zoom, Space to pan.\n⇧1 fits the page, ⇧2 fits the selection."; return }
    if picked.count > 1 { fillMany(); return }
    details(n); aligns.isHidden = !canAlign(n)
    kind.stringValue = n.isGroup ? "Group" : ["FRAME": "Frame", "TEXT": "Text", "INSTANCE": "Component instance", "SYMBOL": "Main component", "SECTION": "Section", "ROUNDED_RECTANGLE": "Rectangle", "ELLIPSE": "Ellipse", "VECTOR": "Vector", "LINE": "Line", "STAR": "Star", "BOOLEAN_OPERATION": "Combined shape"][n.p.type ?? ""] ?? "Layer"
    let ok = !n.insideInstance, s = n.p.size ?? .zero, t = n.p.transform ?? .identity
    let v = ["Name": n.p.name ?? "", "X": Field.text(t.tx), "Y": Field.text(t.ty), "Width": Field.text(s.width), "Height": Field.text(s.height), "Rotation": Field.text(angle(t)), "Opacity": Field.text(Double(n.p.opacity ?? 1) * 100), "Radius": Field.text(Double(n.p.radii?.max() ?? 0))]
    let isBox = Painter.boxes.contains(n.p.type ?? "") && !["SECTION", "ELLIPSE"].contains(n.p.type ?? "")
    for (k, f) in fields { f.value = v[k]!; f.isEnabled = ok && (!["Width", "Height"].contains(k) || canvas.canResize(n)) && (k != "Radius" || isBox) }
    eye.isEnabled = ok; eye.isOn = n.p.visible != false
    note.stringValue = "Part of a component. You can view it, but not edit it yet."; note.isHidden = ok; limit(n)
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
    if let f = n.p.font, n.p.type == "TEXT" { add("Text", [ValueRow("Font", f[0]), ValueRow("Style", f[1])] + (n.p.fontSize.map { [ValueRow("Size", num($0))] } ?? []) + (n.p.text.map { [ValueRow("Content", $0)] } ?? [])) }
    if let m = n.p.stack, m > 0 { add("Auto layout", [ValueRow("Direction", ["", "Horizontal", "Vertical", "Grid"][min(m, 3)]), ValueRow("Gap", num(n.p.gap ?? 0))]) }
    if let r = n.p.radii, Set(r).count > 1 { add("Separate corners", [ValueRow("Radius", r.map(num).joined(separator: ", "))]) }
    let canEdit = !n.insideInstance && n.p.type != "SECTION"
    func paints(_ title: String, _ list: PaintList, _ ps: [Paint], _ more: [NSView]) {
      if !canEdit { add(title, ps.reversed().map(paint) + (ps.isEmpty ? [] : more)); return }
      let plus = Button("", icon: "plus", .ghost, help: "Add " + title.lowercased()) { [weak self] in self?.apply(n, .paint(list, .add)) }
      let g = Group(title, ps.enumerated().reversed().map { paintRow(n, list, $0, $1, paint($1)) } + (ps.isEmpty ? [] : more), accessory: plus); extra.addArrangedSubview(g); g.widthAnchor.constraint(equalTo: extra.widthAnchor).isActive = true }
    paints("Fill", .fills, n.p.fills ?? [], [])
    let width: NSView
    if canEdit, Painter.boxes.contains(n.p.type ?? "") { let f = Field("W", range: 0...1000, help: "Stroke width"); f.value = num(n.p.strokeWeight ?? 1); f.commit = { [weak self] t in if let v = Double(t) { self?.apply(n, .strokeWeight(CGFloat(v))) } }; f.scrubbed = { [weak self] v in self?.apply(n, .strokeWeight(CGFloat(v))) }; width = f } else { width = ValueRow("Width", num(n.p.strokeWeight ?? 1)) }
    paints("Stroke", .strokes, n.p.strokes ?? [], [width])
    let names = [0: "Inner shadow", 1: "Drop shadow", 2: "Layer blur", 3: "Background blur"]
    add("Effects", (n.p.effects ?? []).filter(\.visible).map { e in ValueRow(names[e.type] ?? "Effect", e.type < 2 ? "\(num(e.offset.x)), \(num(e.offset.y)), \(num(e.radius))" : num(e.radius), tint: e.type < 2 ? NSColor(srgbRed: e.color[0], green: e.color[1], blue: e.color[2], alpha: e.color[3]) : nil) })
  }
  func commit(_ k: String, _ text: String) {
    guard let one = canvas.selected, !one.insideInstance else { return }
    if k == "Name" { apply(one, .rename(text)); return }
    guard let d = Double(text) else { fill(one); return }
    let v = CGFloat(d)
    change { [self] n in let t = n.p.transform ?? .identity, s = n.p.size ?? .zero; switch k {
    case "X": return [.move(CGPoint(x: v, y: t.ty))]
    case "Y": return [.move(CGPoint(x: t.tx, y: v))]
    case "Width": return [.resize(CGSize(width: v, height: s.height))]
    case "Height": return [.resize(CGSize(width: s.width, height: v))]
    case "Rotation": return [.transform(turned(t, s, v - CGFloat(angle(t))))]
    case "Radius": return [.radius(v)]
    default: return [.opacity(v / 100)] } }
  }
func angle(_ t: CGAffineTransform) -> Double { let d = -atan2(Double(t.b), Double(t.a)) * 180 / .pi; return abs(d) < 0.005 ? 0 : d }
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
  func paintRow(_ n: Node, _ list: PaintList, _ i: Int, _ p: Paint, _ readOnly: NSView) -> NSView {
    let see = Button("", icon: p.visible ? "eye" : "eye.slash", .ghost, help: "Show or hide") { [weak self] in self?.apply(n, .paint(list, .visible(i, !p.visible))) }
    let gone = Button("", icon: "minus", .ghost, help: "Remove") { [weak self] in self?.apply(n, .paint(list, .remove(i))) }
    var main: NSView = readOnly
    if p.type == 0 { let c = ColorField(); c.set(NSColor(srgbRed: p.color[0], green: p.color[1], blue: p.color[2], alpha: 1), enabled: true); c.alpha.value = Field.text(Double(p.opacity) * 100); c.alpha.toolTip = "Opacity"
      c.pick = { [weak self] x in if let q = x.usingColorSpace(.sRGB) { self?.apply(n, .paint(list, .color(i, [q.redComponent, q.greenComponent, q.blueComponent]))) } }
      c.preview = { [weak self] x in if let q = x.usingColorSpace(.sRGB) { self?.tryOut(n, [.paint(list, .color(i, [q.redComponent, q.greenComponent, q.blueComponent])), .paint(list, .opacity(i, q.alphaComponent))]) } }
      c.alpha.commit = { [weak self] t in if let v = Double(t) { self?.apply(n, .paint(list, .opacity(i, CGFloat(v) / 100))) } }; main = c }
    main.setContentHuggingPriority(.init(1), for: .horizontal)
    let row = NSStackView(views: [main, see, gone]); row.distribution = .fill; row.spacing = 2; row.setCustomSpacing(6, after: main); return row
  }
  @objc func undoEdit() { endTrial(); undo.undo() }
  @objc func redoEdit() { endTrial(); undo.redo() }
  @objc func zoomIn() { canvas.setZoom(canvas.zoom * 1.5, at: CGPoint(x: canvas.bounds.midX, y: canvas.bounds.midY)) }
  @objc func zoomOut() { canvas.setZoom(canvas.zoom / 1.5, at: CGPoint(x: canvas.bounds.midX, y: canvas.bounds.midY)) }
  @objc func actual() { canvas.setZoom(1, at: CGPoint(x: canvas.bounds.midX, y: canvas.bounds.midY)) }
  @objc func export() {
    guard let e = engine, let u = url else { return }
    let p = NSSavePanel(); p.allowedContentTypes = [figType]; p.nameFieldStringValue = u.deletingPathExtension().lastPathComponent + " edited.fig"
    guard p.runModal() == .OK, let out = p.url else { return }
    guard out.resolvingSymlinksInPath().path.lowercased() != u.resolvingSymlinksInPath().path.lowercased() else { let a = NSAlert(); a.messageText = "Choose a different name"; a.informativeText = "Tern never replaces the original file."; a.runModal(); return }
    write(to: out)
  }
  func write(to out: URL) {
    endTrial()
    guard let e = engine else { return }
    status.stringValue = "Exporting…"
    let now = e.sync { e.scene.doc.changes }, at = revision
    DispatchQueue.global(qos: .userInitiated).async { let r = Result { try e.scene.export(from: e.archive, to: out, changes: now) }
      DispatchQueue.main.async { if case .failure(let x) = r { NSAlert(error: x).runModal() } else { self.exported = true; if self.engine === e, self.revision == at { self.unsaved = false; self.window.isDocumentEdited = false }
        if let r = self.root { Toast.show("Exported " + out.deletingPathExtension().lastPathComponent, .done, in: r, action: ("Show in Finder", { NSWorkspace.shared.activateFileViewerSelecting([out]) })) } }; self.showStatus() } }
  }
  func leave() -> Bool {
    remember(); guard unsaved else { return true }
    let a = NSAlert(); a.messageText = "You have changes that aren't exported"; a.informativeText = "They will be lost if you continue."; a.addButton(withTitle: "Keep Editing"); a.addButton(withTitle: "Discard Changes")
    return a.runModal() == .alertSecondButtonReturn
  }
  func windowShouldClose(_ w: NSWindow) -> Bool { NSApp.terminate(nil); return false }

  // Layer list
  func kids(_ i: Any?) -> [Node] {
    if i == nil, let f = found { return f.reversed() }
    guard let n = i as? Node ?? canvas.page else { return [] }; return engine?.sync { n.children } ?? [] }
  func outlineView(_ o: NSOutlineView, numberOfChildrenOfItem i: Any?) -> Int { kids(i).count }
  func outlineView(_ o: NSOutlineView, child x: Int, ofItem i: Any?) -> Any { let k = kids(i); return k[k.count - 1 - x] }
  func outlineView(_ o: NSOutlineView, isItemExpandable i: Any) -> Bool { (i as? Node)?.hasChildren ?? false }
  func outlineView(_ o: NSOutlineView, viewFor c: NSTableColumn?, item: Any) -> NSView? {
    let n = item as! Node, id = NSUserInterfaceItemIdentifier("cell"), v = o.makeView(withIdentifier: id, owner: nil) as? NSTableCellView ?? { let v = NSTableCellView(); v.identifier = id; let t = label(""), i = NSImageView(); v.addSubview(t); v.addSubview(i); v.textField = t; v.imageView = i
      for q in [t, i] as [NSView] { q.translatesAutoresizingMaskIntoConstraints = false; q.centerYAnchor.constraint(equalTo: v.centerYAnchor).isActive = true }
      NSLayoutConstraint.activate([i.leadingAnchor.constraint(equalTo: v.leadingAnchor), i.widthAnchor.constraint(equalToConstant: 14), t.leadingAnchor.constraint(equalTo: i.trailingAnchor, constant: 6), t.trailingAnchor.constraint(equalTo: v.trailingAnchor, constant: -34)]); return v }()
    let icon = ["TEXT": "character", "INSTANCE": "shippingbox", "SYMBOL": "shippingbox.fill", "SECTION": "rectangle.dashed", "FRAME": "rectangle.split.2x1", "ELLIPSE": "circle", "VECTOR": "scribble", "LINE": "line.diagonal"][n.p.type ?? ""] ?? "square"
    v.textField!.stringValue = (n.p.name ?? "").split(whereSeparator: \.isNewline).joined(separator: " "); v.textField!.textColor = n.p.visible == false ? Look.dim.withAlphaComponent(0.5) : Look.ink
    v.imageView!.image = NSImage(systemSymbolName: icon, accessibilityDescription: n.p.type); v.imageView!.contentTintColor = Look.dim; return v
  }
  func outlineView(_ o: NSOutlineView, rowViewForItem item: Any) -> NSTableRowView? {
    let n = item as! Node, r = LayerRow()
    guard !n.insideInstance else { return r }
    let b = Button("", icon: n.p.visible == false ? "eye.slash" : "eye", .ghost, help: "Show or hide layer") { [weak self] in self?.apply(n, .visible(n.p.visible == false)) }
    b.translatesAutoresizingMaskIntoConstraints = false; r.addSubview(b); r.eye = b; r.forced = n.p.visible == false
    NSLayoutConstraint.activate([b.trailingAnchor.constraint(equalTo: r.trailingAnchor, constant: -8), b.centerYAnchor.constraint(equalTo: r.centerYAnchor), b.heightAnchor.constraint(equalToConstant: 24), b.widthAnchor.constraint(equalToConstant: 24)])
    return r
  }
  func outlineViewSelectionDidChange(_ o: Notification) { guard !quiet else { return }; let n = layers.item(atRow: layers.selectedRow) as? Node; canvas.select(layers.selectedRowIndexes.compactMap { layers.item(atRow: $0) as? Node }.filter { $0 !== n } + (n.map { [$0] } ?? [])); fill(n)
    // Picking a layer you can't see, or a search result, takes you to it.
    if let n, found != nil || !canvas.visiblePage.intersects(n.pageFrame) { canvas.fit(n.pageFrame) }
  }
  func reveal(_ n: Node?) {
    quiet = true; defer { quiet = false }
    guard let n else { layers.deselectAll(nil); return }
    var opened = Set<ObjectIdentifier>(); let l = n === canvas.selected ? picked : [n]
    for m in l { var chain: [Node] = [], k = m.parent; while let q = k, !opened.contains(ObjectIdentifier(q)) { chain.append(q); opened.insert(ObjectIdentifier(q)); k = q.parent }
      for q in chain.reversed() where q !== canvas.page { layers.expandItem(q) } }
    let rows = IndexSet(l.map { layers.row(forItem: $0) }.filter { $0 >= 0 }); if rows != layers.selectedRowIndexes { layers.selectRowIndexes(rows, byExtendingSelection: false) }
    let r = layers.row(forItem: n); if r >= 0 { layers.scrollRowToVisible(r) }
  }
}

extension Editor: NSMenuItemValidation {
  @objc func light() { Theme.current = .light }
  @objc func dark() { Theme.current = .dark }
  @objc func system() { Theme.current = .system }
  func validateMenuItem(_ i: NSMenuItem) -> Bool {
    let t: [Selector: Theme] = [#selector(light): .light, #selector(dark): .dark, #selector(system): .system]
    if let a = i.action, let v = t[a] { i.state = Theme.current == v ? .on : .off }
    return true
  }
}

final class LayerList: NSOutlineView {
  var drags: LayerDrag?
  override func acceptsFirstMouse(for e: NSEvent?) -> Bool { true }
  /// AppKit ignores a click on a row while the window is not in front. Here it selects, like everywhere else in Tern.
  override func mouseDown(with e: NSEvent) {
    let p = convert(e.locationInWindow, from: nil), r = row(at: p)
    if r >= 0, let d = drags, !frameOfOutlineCell(atRow: r).contains(p) { d.down(e, r) } else { super.mouseDown(with: e) }
  }
}
final class TopView: NSView { override var isFlipped: Bool { true }
  override func draw(_ r: NSRect) { UI.panel.setFill(); r.fill() } }
/// Keeps the slim scroller floating over the content, whatever the system mouse setting is.
final class PanelScroll: NSScrollView {
  override var scrollerStyle: NSScroller.Style { get { .overlay } set { super.scrollerStyle = .overlay } }
}

final class App: NSObject, NSApplicationDelegate {
  var editor: Editor!, waiting: URL?, driver: Driver?
  func applicationDidFinishLaunching(_ n: Notification) {
    Theme.apply(); if Gallery.start() { return }
    editor = Editor(); let bar = NSMenu()
    func menu(_ t: String, _ items: [(String, Selector, String, NSEvent.ModifierFlags, AnyObject?)]) { let m = NSMenu(title: t); for i in items { let x = m.addItem(withTitle: i.0, action: i.1, keyEquivalent: i.2); x.keyEquivalentModifierMask = i.3; x.target = i.4 }; let h = NSMenuItem(); h.submenu = m; bar.addItem(h) }
    menu("Tern", [("Quit Tern", #selector(NSApplication.terminate(_:)), "q", .command, NSApp)])
    menu("File", [("Open…", #selector(Editor.browse), "o", .command, editor), ("Export .fig…", #selector(Editor.export), "e", [.command, .shift], editor), ("Save Layer as PNG…", #selector(Editor.savePicture), "", .command, editor)])
    menu("Edit", [("Undo", #selector(Editor.undoEdit), "z", .command, editor), ("Redo", #selector(Editor.redoEdit), "z", [.command, .shift], editor), ("Duplicate", #selector(Editor.duplicateLayer), "d", .command, editor), ("Select All", #selector(NSText.selectAll(_:)), "a", .command, nil), ("Cut", #selector(NSText.cut(_:)), "x", .command, nil), ("Copy", #selector(NSText.copy(_:)), "c", .command, nil), ("Paste", #selector(NSText.paste(_:)), "v", .command, nil), ("Copy as PNG", #selector(Editor.copyPicture), "c", [.command, .shift], editor)])
    menu("Arrange", [("Group", #selector(Editor.groupLayers), "g", .command, editor), ("Ungroup", #selector(Editor.ungroupLayers), "g", [.command, .shift], editor), ("Frame Selection", #selector(Editor.frameLayers), "g", [.command, .option], editor),
      ("Bring to Front", #selector(Editor.toFront), "]", [.command, .option], editor), ("Bring Forward", #selector(Editor.bringForward), "]", .command, editor), ("Send Backward", #selector(Editor.sendBackward), "[", .command, editor), ("Send to Back", #selector(Editor.toBack), "[", [.command, .option], editor),
      ("Align Left", #selector(Editor.alignLeft), "a", .option, editor), ("Align Centre", #selector(Editor.alignMiddleAcross), "h", .option, editor), ("Align Right", #selector(Editor.alignRight), "d", .option, editor), ("Align Top", #selector(Editor.alignTop), "w", .option, editor), ("Align Middle", #selector(Editor.alignMiddleDown), "v", .option, editor), ("Align Bottom", #selector(Editor.alignBottom), "s", .option, editor),
      ("Space Evenly Across", #selector(Editor.spaceAcross), "h", [.control, .option], editor), ("Space Evenly Down", #selector(Editor.spaceDown), "v", [.control, .option], editor), ("Show or Hide", #selector(Editor.toggleShown), "h", [.command, .shift], editor)])
    menu("View", [("Zoom In", #selector(Editor.zoomIn), "=", .command, editor), ("Zoom Out", #selector(Editor.zoomOut), "-", .command, editor), ("Actual Size", #selector(Editor.actual), "0", .command, editor), ("Light", #selector(Editor.light), "", .command, editor), ("Dark", #selector(Editor.dark), "", .command, editor), ("Match System", #selector(Editor.system), "", .command, editor)])
    NSApp.mainMenu = bar; editor.window.makeKeyAndOrderFront(nil); NSApp.activate(ignoringOtherApps: true)
    driver = Driver(editor)
    if let u = waiting { editor.open(u) } else if let s = editor.shot { editor.capture(s) }
  }
  func application(_ a: NSApplication, open urls: [URL]) { guard let u = urls.first else { return }; if editor == nil { waiting = u } else { editor.open(u) } }
  func applicationShouldTerminate(_ s: NSApplication) -> NSApplication.TerminateReply { editor.leave() ? .terminateNow : .terminateCancel }
}
let app = NSApplication.shared, delegate = App()
app.setActivationPolicy(.regular); app.delegate = delegate; app.run()
