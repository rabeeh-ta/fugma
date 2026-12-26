import AppKit
import FigCodec

/// Everything Tern copies goes through here. The test driver has its own, so it never replaces what the user copied.
enum Share {
  static let board = ProcessInfo.processInfo.environment["TERN_DRIVE"] == nil ? NSPasteboard.general : NSPasteboard(name: .init("tern.test.share"))
  /// TERN_SETTINGS=<name> keeps test runs out of the person's own settings.
  static let store = ProcessInfo.processInfo.environment["TERN_SETTINGS"].flatMap(UserDefaults.init(suiteName:)) ?? .standard
  static func copy(_ s: String) { board.clearContents(); board.setString(s, forType: .string) }
}

/// Looking at layers and handing them over: designing, inspecting or linking, and what Inspect shows.
final class Handover: NSObject {
  unowned let editor: Editor
  let tabs = Segmented([.init("Design", help: "Change layers"), .init("Prototype", help: "Link screens and say how they move (⇧E)")], index: 0, help: "What this panel is for")
  /// In the bar with the tools.
  let ways = Segmented([.init(icon: "paintbrush.pointed", help: "Design"), .init(icon: "chevron.left.forwardslash.chevron.right", help: "Inspect (⇧D)")], index: 0, help: "Design or inspect")
  private let title = label("Inspect", 12, UI.ink, .semibold)
  /// 0 to change layers, 1 to inspect, 2 for the prototype.
  private(set) var mode = 0 { didSet { tabs.isHidden = mode == 1; title.isHidden = mode != 1; head.edgeInsets.left = mode == 1 ? 16 : 8; tabs.index = mode == 2 ? 1 : 0; ways.index = mode == 1 ? 1 : 0 } }
  let head = NSStackView(), panel = NSStackView()
  private(set) lazy var assets = AssetList(self)
  private(set) lazy var steps = FrameSteps(editor)
  /// Counts what was asked about variables, and the mode the open details show.
  var asked = 0, told: (id: GUID, mode: GUID?)?
  /// The layer a link is being written for.
  weak var linkFor: Node?; var linkWatch: NSObjectProtocol?
  var inspecting: Bool { mode == 1 }
  var linking: Bool { mode == 2 }
  private var language: Specs.Code { Self.language }
  /// Milliseconds the last fill took, for the test driver.
  private(set) var filled = 0.0, read = 0.0
  private(set) var specs: Specs?, code: CodeBox?
  init(_ e: Editor) {
    editor = e; super.init(); let was = Share.store.bool(forKey: "inspecting"); defer { mode = was ? 1 : 0 }
    head.edgeInsets = NSEdgeInsets(top: 8, left: 8, bottom: 8, right: 8); tabs.tabs = true; title.font = UI.font(11, .semibold); for v in [tabs, title, NSView(), e.status] { head.addArrangedSubview(v) }; head.heightAnchor.constraint(equalToConstant: UI.height + 16).isActive = true
    panel.orientation = .vertical; panel.alignment = .leading; panel.spacing = 0
    tabs.pick = { [weak self] in self?.choose($0 == 1 ? 2 : 0) }; ways.pick = { [weak self] in self?.choose($0) }
  }
  func choose(_ i: Int) {
    if i != mode { editor.putDown(for: i) }; defer { editor.showLooking() }
    mode = i; Share.store.set(i == 1, forKey: "inspecting"); let e = editor; e.modes.closeList()
    e.texting?.finish(); if i != 1 { panel.isHidden = true; clear() }; e.canvas.inspecting = i == 1; e.fill(e.canvas.selected); e.statusTags.place(); (panel.enclosingScrollView?.documentView)?.scroll(.zero)
  }
  @objc func toggle() { guard editor.ready else { return }; choose(inspecting ? 0 : 1) }
  func clear() { assets.clear(); panel.arrangedSubviews.forEach { $0.removeFromSuperview() }; specs = nil; code = nil }

  /// Shows the selected layers when inspecting. False when the panel is for editing.
  func fill(_ n: Node?) -> Bool {
    defer { editor.readyBoard.follow(n) }
    defer { editor.focusBoard.follow(n) }
    editor.linker.set(linking); editor.canvas.inspecting = inspecting; panel.isHidden = !inspecting && !linking; guard inspecting || linking else { return false }
    editor.groups.forEach { $0.isHidden = true }
    if linking { editor.work.knobs?.clear(); editor.linker.fill(); return true }
    // Shown a moment later, after the selection itself, so moving through layers never waits for this panel.
    turn += 1; Later.cancel("code", of: editor); Later.run("inspect", of: editor) { [weak self] in self?.editor.steady("inspect") { if let self, self.inspecting, self.editor.ready { let at = self.editor.focused(in: self.panel); self.show(self.editor.canvas.selected); self.editor.focus(at, in: self.panel) } } }
    return true
  }
  private var turn = 0
  func show(_ n: Node?) {
    let t0 = CACurrentMediaTime(); defer { filled = (CACurrentMediaTime() - t0) * 1000 }
    clear(); defer { steps.follow() }
    guard let g = editor.engine, let n else { add(Group("Inspect", [words("Select a layer to see its code, size, spacing and colors.\n\nPoint at another layer to measure the distance to it. Double-click or ⌘ click to reach layers inside.")])); if editor.engine != nil { add(preferences()); add(variablesGroup()) }; return }
    if editor.picked.count > 1 { many(editor.picked, g) } else if case let (h, l) = editor.focusBoard.tried([n], g), let s = try? h.sync({ try h.scene.specs(l[0]) }) { read = (CACurrentMediaTime() - t0) * 1000; specs = s; one(s); editor.extras.inspect(n, add) } else { add(Group("Inspect", [words("This layer can’t be read.")])) }
    assets.fill(editor.picked)
  }
  func add(_ v: NSView) { panel.addArrangedSubview(v); v.widthAnchor.constraint(equalTo: panel.widthAnchor).isActive = true }
  private func add(_ t: String, _ rows: [NSView], _ accessory: NSView? = nil) {
    guard !rows.isEmpty else { return }; let g = Group(t, rows, accessory: accessory)
    // Values sit close together, like a table; anything larger keeps its room.
    g.spacing = 0; for (a, b) in zip(rows, rows.dropFirst()) where !(a is ValueRow && b is ValueRow) { g.setCustomSpacing(8, after: a) }; if !(rows[0] is ValueRow) { g.setCustomSpacing(6, after: g.arrangedSubviews[0]) }; add(g) }
  private func words(_ s: String) -> NSTextField { let t = label(s, 11); t.lineBreakMode = .byWordWrapping; t.maximumNumberOfLines = 0; t.preferredMaxLayoutWidth = 184; return t }
  private func num(_ v: CGFloat) -> String { Specs.num(v) }
  /// A length in the unit that is chosen, and a row with one. It is copied the way code has it.
  private func len(_ v: CGFloat) -> String { Self.length(v) }
  private func row(_ name: String, _ v: [CGFloat]) -> ValueRow { let l = v.map(len); return ValueRow(name, l.joined(separator: ", "), copy: l.map { $0.replacingOccurrences(of: " ", with: "") }.joined(separator: " ")) }
  /// What code is written in changed: everything says it anew.
  func retell() { again(); editor.canvas.measure(false) }
  private func colour(_ c: [CGFloat], _ a: CGFloat = 1) -> NSColor { NSColor(srgbRed: c[0], green: c[1], blue: c[2], alpha: a) }

  private func options() -> Button? {
    guard let n = editor.canvas.selected else { return nil }; weak var b: Button?; let v = Button("", icon: "ellipsis", .ghost, help: "Layer options") { [weak self] in if let self, let b { MenuList.show(self.editor.layerOptions(n), from: b.bounds, in: b) } }; b = v; return v }
  private func many(_ l: [Node], _ g: Engine) {
    let (h, now) = editor.focusBoard.tried(l, g), f = now.reduce(CGRect.null) { $0.union($1.pageFrame) }
    add(NameHead("\(l.count) selected", nil, nil)); if let v = pairLine(l) { add(v) }; add("Layout", [row("Width", [f.width]), row("Height", [f.height]), row("X on page", [f.minX]), row("Y on page", [f.minY])])
    // Every colour used, once.
    let all = h.sync { now.prefix(200).compactMap { try? h.scene.specs($0) } }; var seen = Set<String>(), rows: [NSView] = []
    for t in all.flatMap({ $0.fills + $0.strokes }) where t.kind == 0 { let h = Specs.hex(t.color) + num(t.opacity * 100) + (t.token?.name ?? ""); if seen.insert(h).inserted, seen.count <= 24 { rows += tint("", t) } }
    add("Colors", rows)
  }
  /// A colour, and under it the variable it comes from.
  private func tint(_ name: String, _ t: Specs.Tint, _ use: String? = nil) -> [NSView] {
    let pct = t.opacity < 0.995 ? "  \(num(t.opacity * 100))%" : ""
    if t.kind == 0 { let h = Specs.hex(t.color); let r = ValueRow(name.isEmpty ? "Color" : name, h + pct, tint: colour(t.color, t.opacity), copy: h); if let k = t.token { return [r, token("Variable", k)] }; return [raw(r, .color(Array(t.color.prefix(3)) + [t.opacity]), use)] }
    if t.stops.isEmpty { return [ValueRow(name, t.kind == 5 ? "Image" + pct : "Other")] }
    let kinds = [1: "Linear gradient", 2: "Radial gradient", 3: "Angular gradient", 4: "Diamond gradient"]
    return [ValueRow(name, (kinds[t.kind] ?? "Gradient") + pct)] + t.stops.enumerated().flatMap { i, s -> [NSView] in let h = Specs.hex(s.0); return [ValueRow("At \(num(s.1 * 100))%", h + (s.0[3] < 0.995 ? "  \(num(s.0[3] * 100))%" : ""), tint: colour(s.0, s.0[3]), copy: h)] + (t.mark(i).map { [token("Variable", $0)] } ?? []) }
  }
  private func bound(_ s: Specs, _ name: String, _ v: CGFloat, _ fields: String...) -> [NSView] { let r = row(name, [v]); if let k = fields.lazy.compactMap({ s.bound[$0] }).first { return [r, token("Variable", k)] }; return [raw(r, .number(Double(v)), fields.first.flatMap(Modes.use(field:)))] }

  private func one(_ s: Specs) {
    let kinds = ["FRAME": "Frame", "TEXT": "Text", "TEXT_PATH": "Text", "INSTANCE": "Instance", "SYMBOL": "Main component", "SECTION": "Section", "ROUNDED_RECTANGLE": "Rectangle", "RECTANGLE": "Rectangle", "ELLIPSE": "Ellipse", "VECTOR": "Vector", "LINE": "Line", "STAR": "Star", "REGULAR_POLYGON": "Polygon", "BOOLEAN_OPERATION": "Boolean group"]
    let kind = s.isGroup ? "Group" : kinds[s.type] ?? "Layer"; add(NameHead(s.name, s.component.map { kind + " of " + $0 } ?? kind, SearchPanel.icon(s.type), more: options()))
    if let n = editor.canvas.selected, let v = playLine(n) { add(v) }
    if let n = editor.canvas.selected, let v = pairLine(n) { add(v) }
    if let n = editor.canvas.selected, let v = editor.markLines(n) { add(v) }
    if let n = editor.canvas.selected, let v = linkGroup(n) { add(v) }
    let how = WordMenu(listing ? "List" : "Code", bold: true, help: "Show code or a list of values") { [weak self] in ["Code", "List"].enumerated().map { i, t in MenuEntry(t, checked: (i == 1) == self?.listing) { self?.listing = i == 1; self?.again() } } }
    if !listing {
      let word = WordMenu(language.rawValue, help: "Language") { [weak self] in self?.languages() ?? [] }, tools = NSStackView(views: [word, inspectSettings()]), box = NSStackView(); box.orientation = .vertical; box.spacing = 8; box.alignment = .leading; hold = box
      tools.spacing = 8; add(CodeGroup(how, tools, (s.insets.map { [SpacingMap($0, parent: s.parent ?? "", size: s.size)] } ?? []) + [box])); if let w = s.words { let b = CodeBox(nil, w.text); add(Group("Content", [b], accessory: Button("", icon: "doc.on.doc", .ghost, help: "Copy text") { [weak b] in b?.copyAll() })) }
      let spot = editor.canvas.selected.map(Modes.fill(of:)), tints = s.fills.reversed().flatMap { tint($0.kind == 0 ? "" : "Fill", $0, spot) } + s.strokes.reversed().flatMap { tint($0.kind == 0 ? "" : "Stroke", $0, "STROKE") } + s.shades.filter { $0.type < 2 }.map { e in ValueRow("Shadow", Specs.hex(e.color) + "  \(num(e.color[3] * 100))%", tint: colour(e.color, e.color[3]), copy: Specs.hex(e.color)) }; add("Colors", tints); if let n = editor.canvas.selected, let v = interactions(n) { add(v) }
      let t = turn; Later.run("code", of: editor) { [weak self] in if let self, self.turn == t, self.specs != nil { self.codes(s) } }; return }
    let look = (s.opacity < 0.995 ? [ValueRow("Opacity", num(s.opacity * 100) + "%")] : []) + (s.blend != "NORMAL" ? [ValueRow("Blend", s.blend.replacingOccurrences(of: "_", with: " ").capitalized)] : [])
    var size = bound(s, "Width", s.size.width, "WIDTH") + bound(s, "Height", s.size.height, "HEIGHT") + [row("X", [s.place.x]), row("Y", [s.place.y])]
    if s.turn != 0 { size.append(ValueRow("Rotation", num(CGFloat(s.turn)) + "°")) }
    if s.radii.contains(where: { $0 > 0 }) { size += Set(s.radii.map(num)).count == 1 ? bound(s, "Corner radius", s.radii[0], "CORNER_RADIUS", "RECTANGLE_TOP_LEFT_CORNER_RADIUS") : zip(["Top left", "Top right", "Bottom right", "Bottom left"], zip(s.radii, ["RECTANGLE_TOP_LEFT_CORNER_RADIUS", "RECTANGLE_TOP_RIGHT_CORNER_RADIUS", "RECTANGLE_BOTTOM_RIGHT_CORNER_RADIUS", "RECTANGLE_BOTTOM_LEFT_CORNER_RADIUS"])).flatMap { bound(s, $0, $1.0, $1.1) } }
    var layout: [NSView] = s.insets.map { [SpacingMap($0, parent: s.parent ?? "", size: s.size)] } ?? []; layout += size + look

    layout += s.beside.map { b in ValueRow("\(b.side)", "\(len(b.gap))  to  \(b.name.prefix(40))", copy: len(b.gap).replacingOccurrences(of: " ", with: "")) }
    add(CodeGroup(how, inspectSettings(), layout))
    if let k = s.stack {
      let way = ["", "Horizontal", "Vertical", "Grid"][k.axis], ends = ["MIN": "Start", "CENTER": "Center", "MAX": "End", "BASELINE": "Baseline", "SPACE_BETWEEN": "Space between", "SPACE_EVENLY": "Space between", "SPACE_AROUND": "Space around", "SPACE_EVENLY_CSS": "Space evenly"]
      var r: [NSView] = [ValueRow("Flow", way + (k.wraps ? ", wraps" : ""))]; if k.main.hasPrefix("SPACE") { r.append(ValueRow("Gap", "Auto")) } else { r += bound(s, k.axis == 3 ? "Column gap" : "Gap", k.gap, "STACK_SPACING", "GRID_COLUMN_GAP") }
      if k.wraps || k.axis == 3 { r += bound(s, k.axis == 3 ? "Row gap" : k.axis == 2 ? "Gap between columns" : "Gap between rows", k.crossGap, "STACK_COUNTER_SPACING", "GRID_ROW_GAP") }
      if k.axis < 3 { r.append(ValueRow("Align", "\(ends[k.main] ?? k.main), \((ends[k.cross] ?? k.cross).lowercased())")) }
      let p = k.padding.map(num), names = ["STACK_PADDING_TOP", "STACK_PADDING_RIGHT", "STACK_PADDING_BOTTOM", "STACK_PADDING_LEFT"]
      if Set(p).count == 1 { r += k.padding[0] == 0 ? [] : bound(s, "Padding", k.padding[0], names[0], names[3]) } else if p[0] == p[2], p[1] == p[3] { r += bound(s, "Padding sides", k.padding[1], names[3], names[1]) + bound(s, "Padding top, bottom", k.padding[0], names[0], names[2]) }
      else if k.padding.contains(where: { $0 != 0 }) { r += zip(["Padding top", "Padding right", "Padding bottom", "Padding left"], zip(k.padding, names)).flatMap { bound(s, $0, $1.0, $1.1) } }
      add("Auto layout", r) }
    if let w = s.words {
      var r: [NSView] = w.style.map { [ValueRow("Style", $0.name)] } ?? []; r += [ValueRow("Font", w.family), ValueRow("Weight", "\(w.face)  \(w.weight)", copy: "\(w.weight)")] + bound(s, "Size", w.size, "FONT_SIZE") + (w.lineHeight.map { bound(s, "Line height", $0, "LINE_HEIGHT") } ?? [ValueRow("Line height", "Auto")])
      if abs(w.tracking) > 0.004 { r += bound(s, "Letter spacing", w.tracking, "LETTER_SPACING") }; r.append(ValueRow("Align", w.align.capitalized)); if w.mixed { r.append(words("Parts of this text look different. These are the values of its main style.")) }
      r.append(ValueRow("Content", w.text.split(whereSeparator: \.isNewline).joined(separator: " "), copy: w.text)); add("Typography", r) }
    func style(_ t: Specs.Token?) -> [NSView] { t.map { [ValueRow("Style", $0.name)] } ?? [] }
    add("Fill", style(s.fillStyle) + s.fills.reversed().flatMap { tint($0.kind == 0 ? "Color" : "Fill", $0, editor.canvas.selected.map(Modes.fill(of:))) })
    if !s.strokes.isEmpty { let w = s.strokeWidths, side = ["INSIDE": "Inside", "OUTSIDE": "Outside", "CENTER": "Center"][s.strokeAlign] ?? ""
      add("Stroke", style(s.strokeStyle) + s.strokes.reversed().flatMap { tint($0.kind == 0 ? "Color" : "Stroke", $0, "STROKE") } + [row("Weight", Set(w.map(num)).count == 1 ? [w[0]] : w), ValueRow("Position", side)] + (s.dash.isEmpty ? [] : [row("Dashes", s.dash)])) }
    let names = [0: "Inner shadow", 1: "Drop shadow", 2: "Layer blur", 3: "Background blur"]
    add("Effects", editor.inSpace(editor.canvas.selected.map { [$0] } ?? []) + style(s.effectStyle) + s.shades.reversed().flatMap { e -> [NSView] in
      guard e.type < 2 else { return [row(names[e.type] ?? "Effect", [e.radius])] }; let h = Specs.hex(e.color)
      return [ValueRow(names[e.type]!, h + "  \(num(e.color[3] * 100))%", tint: colour(e.color, e.color[3]), copy: h)] + (e.token.map { [token("Variable", $0)] } ?? []) + [row("X, Y", [e.offset.x, e.offset.y]), row("Blur, spread", [e.radius, e.spread])] })
    if let n = editor.canvas.selected, let v = interactions(n) { add(v) }
  }
  /// Values in a list in place of code, as it was last left.
  private var listing: Bool { get { Share.store.bool(forKey: "inspectList") } set { Share.store.set(newValue, forKey: "inspectList") } }
  private weak var hold: NSStackView?
  private func again() { turn += 1; show(editor.canvas.selected) }
  /// CSS in the parts a designer thinks in, each with its own button to copy it. Other languages come in one piece.
  private func codes(_ s: Specs) {
    guard let hold else { return }; let all = s.code(language, in: Self.unit(language)); var parts: [(String, String)] = [(language.rawValue, all)]
    if language == .css {
      let type = ["font", "text", "line-height", "letter-spacing", "white-space", "color"], place = ["position", "left", "top", "right", "bottom", "width", "height", "min-", "max-", "display", "flex", "grid", "gap", "row-gap", "column-gap", "padding", "align", "justify", "overflow", "transform", "box-sizing"], names = ["Layout", "Typography", "Style"]; var l = ["", "", ""], at = 0, plain = true
      for x in all.split(separator: "\n", omittingEmptySubsequences: true) {
        if x.hasPrefix("/*"), x.hasSuffix("*/") { continue }; if x.first?.isLetter != true && x.first != "-" { if x.contains("{") || x.contains("}") { plain = false }; l[at] += x + "\n"; continue }
        guard x.contains(":") else { plain = false; break }; at = type.contains(where: x.hasPrefix) ? 1 : place.contains(where: x.hasPrefix) ? 0 : 2; l[at] += x + "\n" }
      if plain { parts = zip(names, l).filter { !$0.1.isEmpty }.map { ($0, String($1.dropLast())) } } }
    hold.arrangedSubviews.forEach { $0.removeFromSuperview() }; let names = s.mentions(language); for (n, t) in parts { let b = CodeBox(n, t, names: names); b.opened = { [weak self, weak b] g, r in if let self, let b { self.tell(variable: g, from: b, spot: r) } }; hold.addArrangedSubview(b); b.widthAnchor.constraint(equalTo: hold.widthAnchor).isActive = true }; code = hold.arrangedSubviews.first as? CodeBox }
}

/// The space between a layer and the four sides of the frame it is in. Click a number to copy it.
final class SpacingMap: Control {
  private let v: [CGFloat], parent: String, size2: CGSize; private var hot: Int? { didSet { if hot != oldValue { needsDisplay = true } } }; private var copied: Int?
  private static let names = ["Top", "Right", "Bottom", "Left"]
  init(_ v: [CGFloat], parent: String, size: CGSize) { self.v = v; self.parent = parent; size2 = size; super.init(frame: .zero); setAccessibilityElement(true); setAccessibilityRole(.group); setAccessibilityLabel("Space to \(parent)") }
  required init?(coder: NSCoder) { nil }
  override var intrinsicContentSize: NSSize { NSSize(width: NSView.noIntrinsicMetric, height: 124) }
  private var outer: NSRect { NSRect(x: 0.5, y: 20.5, width: bounds.width - 1, height: bounds.height - 21) }
  private var inner: NSRect { outer.insetBy(dx: 58, dy: 28) }
  private func zone(_ i: Int) -> NSRect { let o = outer, n = inner; return [NSRect(x: n.minX, y: o.minY + 3, width: n.width, height: n.minY - o.minY - 6), NSRect(x: n.maxX + 3, y: n.midY - 12, width: o.maxX - n.maxX - 6, height: 24), NSRect(x: n.minX, y: n.maxY + 3, width: n.width, height: o.maxY - n.maxY - 6), NSRect(x: o.minX + 3, y: n.midY - 12, width: n.minX - o.minX - 6, height: 24)][i] }
  override func draw(_ r: NSRect) {
    write("Inside \(parent)", UI.font(11), UI.dim, in: NSRect(x: 0, y: 0, width: bounds.width, height: 16))
    let o = NSBezierPath(roundedRect: outer, xRadius: 6, yRadius: 6); UI.field.setFill(); o.fill(); (focused ? UI.accent : UI.line).setStroke(); o.lineWidth = focused ? 2 : 1; o.stroke()
    let n = NSBezierPath(roundedRect: inner, xRadius: 4, yRadius: 4); UI.tint.setFill(); n.fill(); UI.accent.withAlphaComponent(0.5).setStroke(); n.stroke()
    write("\(Handover.brief(size2.width)) × \(Handover.brief(size2.height))\(Handover.unitName)", UI.font(11, .medium), UI.accent, in: inner.insetBy(dx: 4, dy: 0), .center)
    for i in 0..<4 { let q = zone(i); if hot == i { UI.raisedHover.setFill(); let w = min(q.width, 48); NSBezierPath(roundedRect: NSRect(x: q.midX - w / 2, y: q.midY - 10, width: w, height: 20), xRadius: 5, yRadius: 5).fill() }
      write(copied == i ? "Copied" : Handover.brief(v[i]), UI.font(11, .medium), copied == i ? UI.accent : UI.ink, in: q, .center) }
  }
  private func at(_ e: NSEvent) -> Int? { let p = convert(e.locationInWindow, from: nil); return (0..<4).first { zone($0).contains(p) } }
  override func mouseEntered(with e: NSEvent) { mouseMoved(with: e) }
  override func mouseMoved(with e: NSEvent) { let h = at(e); if h != hot { hot = h; if let h { Tooltip.schedule("\(Self.names[h]). Click to copy", for: zone(h), in: self) } } }
  override func mouseExited(with e: NSEvent) { hot = nil; Tooltip.hide() }
  private func press(_ i: Int) { Share.copy(Handover.length(v[i]).replacingOccurrences(of: " ", with: "")); copied = i; needsDisplay = true; DispatchQueue.main.asyncAfter(deadline: .now() + 0.9) { [weak self] in self?.copied = nil; self?.needsDisplay = true } }
  override func mouseDown(with e: NSEvent) { if let i = at(e) { press(i) } }
  // The arrows go to the side they point at. Return or Space copies.
  override var acceptsFirstResponder: Bool { takesFocus }
  override func becomeFirstResponder() -> Bool { if hot == nil { hot = 0 }; return super.becomeFirstResponder() }
  override func resignFirstResponder() -> Bool { hot = nil; return super.resignFirstResponder() }
  override func keyDown(with e: NSEvent) {
    switch e.keyCode { case 126: hot = 0; case 124: hot = 1; case 125: hot = 2; case 123: hot = 3; case 36, 49, 76: if let i = hot { press(i) }; default: super.keyDown(with: e) } }
  override func accessibilityChildren() -> [Any]? { kept((0..<4).map { i in Part(self, .button, "\(Self.names[i]) \(Handover.length(v[i])), copy", { [weak self] in self?.zone(i) ?? .zero }) { [weak self] in self?.press(i) } }) }
}

/// Code in a box, under what it is about. The text can be selected; the button copies all of it.
final class CodeBox: NSView {
  /// Names of variables in it, and what a press on one does.
  var opened: ((GUID, NSRect) -> Void)?; private let names: [(text: String, id: GUID)]
  let text: String; private let title: String?, view = NSTextView(); private var tall: CGFloat = 0
  private static let mono = NSFont.monospacedSystemFont(ofSize: 11, weight: .regular)
  override var isFlipped: Bool { true }
  private var top: CGFloat { title == nil ? 0 : 32 }
  private var side: CGFloat { title == nil ? 8 : 32 }
  init(_ title: String?, _ s: String, names l: [(text: String, id: GUID)] = []) {
    names = l; self.title = title; text = s; super.init(frame: .zero); view.delegate = self; view.linkTextAttributes = [.foregroundColor: UI.accent, .cursor: NSCursor.pointingHand]; view.isEditable = false; view.isSelectable = true; view.drawsBackground = false; view.textContainerInset = .zero; view.textContainer?.lineFragmentPadding = 0; view.isVerticallyResizable = false; view.isHorizontallyResizable = false; view.setAccessibilityLabel(title.map { $0 + " code" } ?? "Text"); addSubview(view)
    if let title { let b = Button("", icon: "doc.on.doc", .ghost, help: "Copy \(title.lowercased() == title || title.count < 4 ? title : title.lowercased()) code") { [weak self] in self?.copyAll() }; b.frame = NSRect(x: 0, y: 4, width: 24, height: 24); b.autoresizingMask = [.minXMargin]; b.setFrameOrigin(NSPoint(x: -28, y: 4)); addSubview(b) }
    paint() }
  required init?(coder: NSCoder) { nil }
  /// Names in ink, values in pink.
  private func paint() {
    let st = NSMutableParagraphStyle(); st.headIndent = title == nil ? 0 : 12; st.lineBreakMode = .byWordWrapping; st.minimumLineHeight = 16; st.maximumLineHeight = 16; let s = String(text.prefix(6000)), all = NSMutableAttributedString(string: s, attributes: [.font: Self.mono, .foregroundColor: UI.ink, .paragraphStyle: st])
    if title != nil, let r = try? NSRegularExpression(pattern: "\"[^\"\\n]*\"|#[0-9A-Fa-f]{3,8}\\b|(?<![\\w-])-?[0-9]+(?:\\.[0-9]+)?(?:px|rem|deg|%|f|\\.dp|\\.sp|\\.px)?") { for m in r.matches(in: s, range: NSRange(location: 0, length: (s as NSString).length)) { all.addAttribute(.foregroundColor, value: UI.codeValue, range: m.range) } }
    if title != nil, let r = try? NSRegularExpression(pattern: "/\\*.*?\\*/|<!--.*?-->|(?<!:)//[^\\n]*") { for m in r.matches(in: s, range: NSRange(location: 0, length: (s as NSString).length)) { all.addAttribute(.foregroundColor, value: UI.dim, range: m.range) } }
    Self.mark(all, names); view.textStorage?.setAttributedString(all) }
  override func setFrameSize(_ z: NSSize) { let old = frame.width; super.setFrameSize(z); if old != z.width { measure() } }
  private func measure() {
    let w = bounds.width - side - 8; guard w > 20, let c = view.textContainer, let m = view.layoutManager else { return }; fold(w); c.containerSize = NSSize(width: w, height: 1e6); c.widthTracksTextView = false; m.ensureLayout(for: c); let h = ceil(m.usedRect(for: c).height); view.frame = NSRect(x: side, y: top + 8, width: w, height: h); if h != tall { tall = h; invalidateIntrinsicContentSize() }; needsDisplay = true }
  /// A line that begins with spaces and a long word would leave the row with the spaces empty: it is broken inside the word instead.
  private func fold(_ w: CGFloat) {
    guard title != nil, let t = view.textStorage else { return }; let s = t.string as NSString, one = (" " as NSString).size(withAttributes: [.font: Self.mono]).width; var i = 0; t.beginEditing()
    while i < s.length { let l = s.lineRange(for: NSRange(location: i, length: 0)), line = s.substring(with: l), lead = line.prefix { $0 == " " }.count; i = max(NSMaxRange(l), i + 1); guard lead > 0 else { continue }
      let word = line.dropFirst(lead).prefix { !$0.isWhitespace }.count, st = NSMutableParagraphStyle(), long = CGFloat(lead + word) * one > w; st.minimumLineHeight = 16; st.maximumLineHeight = 16; st.headIndent = min(CGFloat(lead) * one + 12, w / 2); st.lineBreakMode = long ? .byCharWrapping : .byWordWrapping; t.addAttribute(.paragraphStyle, value: st, range: l) }
    t.endEditing() }
  override var intrinsicContentSize: NSSize { NSSize(width: NSView.noIntrinsicMetric, height: top + tall + 16) }
  override func draw(_ r: NSRect) {
    UI.field.setFill(); NSBezierPath(roundedRect: bounds, xRadius: UI.radius, yRadius: UI.radius).fill(); guard let title else { return }
    UI.line.setFill(); NSRect(x: 0, y: top - 1, width: bounds.width, height: 1).fill(); NSRect(x: 24, y: top, width: 1, height: bounds.height - top).fill(); NSAttributedString(string: title, attributes: [.font: UI.font(11), .foregroundColor: UI.dim]).draw(at: NSPoint(x: 8, y: 9))
    // A number beside each line as it was written, also when it goes on below.
    guard let m = view.layoutManager, let t = view.textStorage else { return }; let right = NSMutableParagraphStyle(); right.alignment = .right; var k = 1, i = 0; let s = t.string as NSString
    while i < s.length { let l = s.lineRange(for: NSRange(location: i, length: 0)), y = m.lineFragmentRect(forGlyphAt: m.glyphIndexForCharacter(at: i), effectiveRange: nil).minY; NSAttributedString(string: "\(k)", attributes: [.font: NSFont.monospacedDigitSystemFont(ofSize: 9, weight: .regular), .foregroundColor: UI.faint, .paragraphStyle: right]).draw(in: NSRect(x: 0, y: top + 8 + y + 3, width: 19, height: 13)); k += 1; i = max(NSMaxRange(l), i + 1) } }
  func copyAll() { Share.copy(text); if let v = window?.stage { Toast.show(title == nil ? "Text copied" : "Code copied", .done, in: v) } }
}

/// The name of what is selected, and what kind of layer it is.
final class NameHead: NSView {
  private let name: String, kind: String?, icon: String?, end: CGFloat
  init(_ n: String, _ k: String?, _ i: String?, more: Button? = nil) { name = n; kind = k; icon = i; end = more == nil ? 32 : 56; super.init(frame: .zero)
    if let m = more { m.translatesAutoresizingMaskIntoConstraints = false; addSubview(m); NSLayoutConstraint.activate([m.trailingAnchor.constraint(equalTo: trailingAnchor, constant: -8), m.topAnchor.constraint(equalTo: topAnchor, constant: 11), m.widthAnchor.constraint(equalToConstant: 24), m.heightAnchor.constraint(equalToConstant: 24)]) }
    setAccessibilityElement(true); setAccessibilityRole(.staticText); setAccessibilityValue(k.map { "\(n), \($0)" } ?? n) }
  required init?(coder: NSCoder) { nil }
  override var isFlipped: Bool { true }
  override var intrinsicContentSize: NSSize { NSSize(width: NSView.noIntrinsicMetric, height: kind == nil ? 48 : 68) }
  override func draw(_ r: NSRect) {
    let cut = NSMutableParagraphStyle(); cut.lineBreakMode = .byTruncatingTail; NSAttributedString(string: name, attributes: [.font: UI.font(13, .semibold), .foregroundColor: UI.ink, .paragraphStyle: cut]).draw(in: NSRect(x: 16, y: 14, width: bounds.width - end - 8, height: 18)); guard let kind else { return }
    if let icon { UI.symbol(icon, 12, UI.dim)?.paint(in: NSRect(x: 12, y: 34, width: 24, height: 24)) }; NSAttributedString(string: kind, attributes: [.font: UI.font(11), .foregroundColor: UI.dim, .paragraphStyle: cut]).draw(in: NSRect(x: icon == nil ? 16 : 38, y: 39, width: bounds.width - 54, height: 15)) }
}

/// A section with a menu as its title, and another at the right.
final class CodeGroup: NSStackView {
  init(_ title: NSView, _ word: NSView?, _ rows: [NSView]) {
    super.init(frame: .zero); orientation = .vertical; alignment = .leading; spacing = 8; edgeInsets = NSEdgeInsets(top: 8, left: 16, bottom: 16, right: 16); let head = NSStackView(views: [title, NSView()] + (word.map { [$0] } ?? [])); head.distribution = .fill; head.heightAnchor.constraint(equalToConstant: 32).isActive = true
    for v in [head] + rows { addArrangedSubview(v); v.widthAnchor.constraint(equalTo: widthAnchor, constant: -32).isActive = true }; setCustomSpacing(5, after: head); for (a, b) in zip(rows, rows.dropFirst()) where a is ValueRow && b is ValueRow { setCustomSpacing(0, after: a) } }
  required init?(coder: NSCoder) { nil }
  override func draw(_ r: NSRect) { UI.line.setFill(); NSRect(x: 0, y: isFlipped ? 0 : bounds.height - 1, width: bounds.width, height: 1).fill() }
}

/// Words with a small arrow behind them that open a menu.
final class WordMenu: Control {
  private let title: String, face: NSFont, entries: () -> [MenuEntry]
  init(_ t: String, bold: Bool = false, help: String, _ e: @escaping () -> [MenuEntry]) { title = t; face = UI.font(11, bold ? .semibold : .medium); entries = e; super.init(frame: .zero); toolTip = help; setContentHuggingPriority(.required, for: .horizontal); setAccessibilityElement(true); setAccessibilityRole(.popUpButton); setAccessibilityLabel(help); setAccessibilityValue(t) }
  required init?(coder: NSCoder) { nil }
  override var acceptsFirstResponder: Bool { takesFocus }
  override var intrinsicContentSize: NSSize { NSSize(width: width(title, face) + 16, height: 24) }
  override func draw(_ r: NSRect) {
    if hovering || pressed || focused { let q = NSBezierPath(roundedRect: NSRect(x: 0, y: 0, width: bounds.width, height: bounds.height).insetBy(dx: -3.5, dy: 0.5), xRadius: UI.radius, yRadius: UI.radius); (pressed ? UI.fieldDown : UI.field).setFill(); if hovering || pressed { q.fill() }; if focused { UI.brand.setStroke(); q.stroke() } }
    write(title, face, UI.ink, in: NSRect(x: 0, y: 0, width: bounds.width - 12, height: bounds.height)); symbol("chevron.down", 7, UI.dim)?.paint(in: NSRect(x: bounds.width - 14, y: 0, width: 14, height: bounds.height)) }
  override var clipsToBounds: Bool { get { false } set {} }
  private func show() { pressed = true; openMenu = MenuList.show(entries(), from: bounds, in: self) { [weak self] in self?.pressed = false } }
  override func mouseDown(with e: NSEvent) { guard isEnabled else { return }; settle(); show() }
  override func keyDown(with e: NSEvent) { if [36, 49, 125, 126].contains(e.keyCode) { show() } else { super.keyDown(with: e) } }
  override func accessibilityPerformPress() -> Bool { show(); return true }
}

// For the test driver
extension Driver {
  /// Test commands for inspecting, exporting, saved work and rulers. False for a line it does not know.
  func handover(_ w: [String], _ line: String) -> Bool {
    let h = editor.handover
    switch w[0] {
    case "inspect": // what the panel shows, or a switch with "inspect on" and "inspect off"
      if w.count > 1 { if h.inspecting != (w[1] == "on") { h.toggle() } } else {
        func rows(_ v: NSView) -> [String] { v.subviews.flatMap { s -> [String] in (s as? ValueRow).map { ["\($0.name)=\($0.value)"] } ?? (s is SpacingMap ? ["[spacing map]"] : rows(s)) } }
        let t = CACurrentMediaTime(); editor.window.stage?.layoutSubtreeIfNeeded(); let l = CACurrentMediaTime(); h.show(editor.canvas.selected); let f = CACurrentMediaTime(); editor.window.stage?.layoutSubtreeIfNeeded(); let m = CACurrentMediaTime(); editor.window.displayIfNeeded(); let d = CACurrentMediaTime()
        log += String(format: "cost: before %.1f, fill %.1f (read %.1f), layout %.1f, draw %.1f ms\n", (l - t) * 1000, (f - l) * 1000, h.read, (m - f) * 1000, (d - m) * 1000)
        log += "inspect: \(h.inspecting ? "on" : "off") " + rows(h.panel).joined(separator: "; ") + "\n" }
    case "row!": // row! name : clicks the row of the panel with that name
      func find(_ v: NSView) -> ValueRow? { for s in v.subviews { if let r = s as? ValueRow, r.name == w.dropFirst().joined(separator: " ") { return r }; if let r = find(s) { return r } }; return nil }
      if let r = find(h.panel) { r.scrollToVisible(r.bounds); let p = r.convert(NSPoint(x: r.bounds.midX, y: r.bounds.midY), to: nil); mouse(.leftMouseDown, p, []); mouse(.leftMouseUp, p, []) } else { log += "no such row\n" }
    case "set": editor.commit(w[1], w[2])        // set Opacity 50
    case "saved": log += "saved work: \(editor.safety.saves) saves, last \(editor.safety.note)\n"
    case "crash": try? log.write(toFile: base + ".log", atomically: true, encoding: .utf8); kill(getpid(), SIGKILL)     // no goodbye, as in a real crash
    case "exportset": editor.shareOut.set(w.dropFirst().map { t in let p = t.split(separator: ":"); return ExportSpec(ExportSpec.Format(rawValue: String(p[0]))!, .times(CGFloat(Double(p[1])!))) })     // exportset PNG:1 SVG:1
    case "bottom": if let s = h.panel.enclosingScrollView, let d = s.documentView { d.layoutSubtreeIfNeeded(); s.contentView.scroll(to: NSPoint(x: 0, y: max(0, d.frame.height - s.contentView.bounds.height))); s.reflectScrolledClipView(s.contentView) }
    case "export!": editor.shareOut.run(to: URL(fileURLWithPath: w[1]))       // export! folder
    case "exports": log += "exports: \(editor.shareOut.specs.map { "\($0.format.rawValue) \($0.size)" }) from the file: \(editor.shareOut.stored) | \(editor.shareOut.report)\n"
    case "right": let p = at(w[1], w[2]); mouse(.rightMouseDown, p, []); mouse(.rightMouseUp, p, [])
    case "panel": // panel y : scrolls the right panel
      if let s = h.panel.enclosingScrollView { s.contentView.scroll(to: NSPoint(x: 0, y: Double(w[1])!)); s.reflectScrolledClipView(s.contentView) }
    default: return false }
    return true
  }
}
