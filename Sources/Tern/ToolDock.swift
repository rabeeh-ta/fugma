import AppKit
import FigCodec

/// One entry of the tool bar. Pictures and notes are not tools: they do something at once.
struct DockTool { let id: String, name: String, icon: String, key: String; var isAction: Bool { ["IMAGE", "NOTE", "ACTIONS"].contains(id) } }

/// Tools that belong together: the one used last, and a small arrow for the rest.
final class DockGroup: NSStackView {
  let tools: [DockTool]; private(set) var at = 0; private(set) var main: Button!, more: Button?; private let use: (String) -> Void
  init(_ name: String, _ l: [DockTool], use: @escaping (String) -> Void) {
    tools = l; self.use = use; super.init(frame: .zero); spacing = 0
    main = Button("", icon: l[0].icon, .ghost, size: .large, help: Self.help(l[0])) { [weak self] in self?.press() }; main.fills = true; main.widthAnchor.constraint(equalToConstant: 32).isActive = true; addArrangedSubview(main)
    if l.count > 1 { let b = Button("", icon: "chevron.down", .ghost, size: .compact, help: name) { [weak self] in self?.open() }; b.widthAnchor.constraint(equalToConstant: 16).isActive = true; more = b; addArrangedSubview(b) }
  }
  required init?(coder: NSCoder) { nil }
  private static func help(_ t: DockTool) -> String { t.key.isEmpty ? t.name : "\(t.name) (\(t.key))" }
  /// Tools that are away for now.
  var without: Set<String> = []
  /// In a narrow window the arrow is away. Then a second press on the tool in use shows the others.
  private func press() { if tools.count > 1, more?.isHidden == true, main.chosen { open() } else { use(tools[at].id) } }
  func open() { let from: NSView = more?.isHidden == false ? more! : main, now = main.chosen ? tools[at].id : ""
    MenuList.show(tools.filter { !without.contains($0.id) }.map { t in MenuEntry(t.name, icon: t.icon, shortcut: t.key, checked: t.id == now) { [weak self] in self?.use(t.id) } }, from: from.bounds, in: from) }
  override func rightMouseDown(with e: NSEvent) { if tools.count > 1 { open() } }
  /// Shows which tool is in use. The group keeps showing the last one it had.
  func show(_ id: String) {
    if let i = tools.firstIndex(where: { $0.id == id }) { if i != at { at = i; let t = tools[i]; main.icon = t.icon; main.toolTip = Self.help(t); main.setAccessibilityLabel(t.name) }; if !main.chosen { main.chosen = true } } else if main.chosen { main.chosen = false } }
}

/// The tools, floating over the lower edge of the canvas, and beside them the choice between designing and inspecting.
final class ToolDock: FloatingCard {
  static let sets: [(String, [DockTool])] = [
    ("Move tools", [DockTool(id: "MOVE", name: "Move", icon: "cursorarrow", key: "V"), DockTool(id: "HAND", name: "Hand", icon: "hand.raised", key: "H"), DockTool(id: "SCALE", name: "Scale", icon: "arrow.up.left.and.arrow.down.right", key: "K")]),
    ("Region tools", [DockTool(id: "FRAME", name: "Frame", icon: "square.dashed", key: "F"), DockTool(id: "SECTION", name: "Section", icon: "rectangle.dashed", key: "⇧S"), DockTool(id: "SLICE", name: "Slice", icon: "tern.layer.slice", key: "⌃⇧S")]),
    ("Shape tools", [DockTool(id: "ROUNDED_RECTANGLE", name: "Rectangle", icon: "rectangle", key: "R"), DockTool(id: "LINE", name: "Line", icon: "line.diagonal", key: "L"), DockTool(id: "ARROW", name: "Arrow", icon: "arrow.up.right", key: "⇧L"), DockTool(id: "ELLIPSE", name: "Ellipse", icon: "circle", key: "O"),
      DockTool(id: "REGULAR_POLYGON", name: "Polygon", icon: "triangle", key: ""), DockTool(id: "STAR", name: "Star", icon: "star", key: ""), DockTool(id: "IMAGE", name: "Image…", icon: "photo", key: "⇧⌘K")]),
    ("Creation tools", [DockTool(id: "PEN", name: "Pen", icon: "pencil.tip", key: "P"), DockTool(id: "PENCIL", name: "Pencil", icon: "pencil", key: "⇧P"), DockTool(id: "BRUSH", name: "Brush", icon: "paintbrush.pointed", key: "")]),
    ("Text", [DockTool(id: "TEXT", name: "Text", icon: "character.cursor.ibeam", key: "T")]),
    ("Annotations", [DockTool(id: "NOTE", name: "Annotation", icon: "text.bubble", key: "⇧T")]),
    ("Actions", [DockTool(id: "ACTIONS", name: "Actions", icon: "tern.actions", key: "⌘K")])]
  private static let gap: CGFloat = 12, tall: CGFloat = 48
  unowned let editor: Editor; private(set) var groups: [DockGroup] = []; private let row = NSStackView(); private var wide: [CGFloat] = [], step = 0, watch: NSObjectProtocol?; private let line: NSView
  init(_ e: Editor) {
    editor = e; line = e.edge(); super.init()
    groups = Self.sets.map { DockGroup($0.0, $0.1) { [weak self] in self?.use($0) } }
    line.heightAnchor.constraint(equalToConstant: Self.tall).isActive = true; e.handover.ways.tall = true
    row.spacing = 8; for g in groups { row.addArrangedSubview(g) }; row.addArrangedSubview(line); row.addArrangedSubview(e.handover.ways)
    row.translatesAutoresizingMaskIntoConstraints = false; addSubview(row)
    NSLayoutConstraint.activate([row.centerYAnchor.constraint(equalTo: centerYAnchor), row.leadingAnchor.constraint(equalTo: leadingAnchor, constant: 8), row.trailingAnchor.constraint(equalTo: trailingAnchor, constant: -8), heightAnchor.constraint(equalToConstant: Self.tall)])
    setAccessibilityElement(true); setAccessibilityRole(.toolbar); setAccessibilityLabel("Tools")
  }
  required init?(coder: NSCoder) { nil }
  deinit { watch.map(NotificationCenter.default.removeObserver) }
  /// Puts the bar over the middle of the canvas. It lies beside the canvas in the window, so the drawing of the design never waits for it.
  func attach(_ root: NSView, over c: NSView) {
    translatesAutoresizingMaskIntoConstraints = false; root.addSubview(self); cloth = c; widths()
    NSLayoutConstraint.activate([centerXAnchor.constraint(equalTo: c.centerXAnchor), bottomAnchor.constraint(equalTo: c.bottomAnchor, constant: -Self.gap)])
    c.postsFrameChangedNotifications = true; watch = NotificationCenter.default.addObserver(forName: NSView.frameDidChangeNotification, object: c, queue: .main) { [weak self, weak c] _ in if let c { self?.fit(c.bounds.width) } }; fit(c.bounds.width) }
  /// Between wide panels in a small window only the tools themselves are left. The rest is in the menus and on the keys.
  /// In half of a window even the switch for Dev Mode can be too much.
  private func fit(_ w: CGFloat) { guard w > 0 else { return }; let k = wide.firstIndex { w >= $0 + 2 * Self.gap } ?? wide.count; if k != step { step = k; lay(k) } }
  private weak var cloth: NSView?
  private func widths() { wide = [0, 1].map { lay($0); return row.fittingSize.width + 16 }; lay(0); step = 0 }
  /// In Dev Mode there is nothing to draw with: moving, annotations and actions are left.
  var looks = false { didSet { guard looks != oldValue else { return }; groups[0].without = looks ? ["SCALE"] : []; widths(); if let c = cloth { fit(c.bounds.width) } } }
  private static let kept: Set<String> = ["MOVE", "NOTE", "ACTIONS"]
  private func lay(_ k: Int) {
    for g in groups { g.more?.isHidden = k > 0; let id = g.tools[0].id; g.isHidden = looks && !Self.kept.contains(id) || k > 0 && ["NOTE", "ACTIONS"].contains(id) }; line.isHidden = k > 1; editor.handover.ways.isHidden = k > 1; row.spacing = k > 0 ? 2 : 8 }
  /// How far from the lower edge a message has to stay to be clear of the bar.
  static func room(in host: NSView) -> CGFloat { host.subviews.contains { $0 is ToolDock && !$0.isHidden || $0 is FocusView } ? gap + tall + 12 : 20 }

  func show(_ id: String) { for g in groups { g.show(id) } }
  /// ← and → go from tool to tool, ↑ and ↓ show the others of a group.
  override func keyDown(with e: NSEvent) {
    let l = groups.filter { !$0.isHidden }; guard let v = window?.firstResponder as? NSView, let i = l.firstIndex(where: { v.isDescendant(of: $0) }) else { return super.keyDown(with: e) }
    switch e.keyCode {
    case 123, 124: window?.makeFirstResponder(l[(i + (e.keyCode == 124 ? 1 : l.count - 1)) % l.count].main)
    case 125, 126: if l[i].tools.count > 1 { l[i].open() }
    default: super.keyDown(with: e) } }
  func use(_ id: String) {
    let byKey = (window?.firstResponder as? NSView)?.isDescendant(of: self) == true; defer { if byKey, window?.firstResponder is Button { window?.makeFirstResponder(editor.canvas); editor.canvas.byKey.showCross() } }
    switch id {
    case "MOVE": editor.tool(hand: false); case "HAND": editor.tool(hand: true); case "SCALE": editor.scaler.use(true); case "IMAGE": editor.placeImages(); case "ACTIONS": editor.commandPanel()
    case "NOTE": if let n = editor.canvas.selected, editor.picked.count == 1 { editor.extras.write(n, new: true) } else { editor.say(Refusal("Select one layer to annotate")) }
    default: editor.tool(shape: id) } }

  // Scrolling and pinching go on to the design.
  override func scrollWheel(with e: NSEvent) { editor.canvas.scrollWheel(with: e) }
  override func magnify(with e: NSEvent) { editor.canvas.magnify(with: e) }
  func covers(_ p: NSPoint) -> Bool { !isHidden && superview != nil && bounds.contains(convert(p, from: nil)) }
}
