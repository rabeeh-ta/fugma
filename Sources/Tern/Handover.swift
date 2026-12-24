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
  private(set) var mode = 0 { didSet { tabs.isHidden = mode == 1; title.isHidden = mode != 1; tabs.index = mode == 2 ? 1 : 0; ways.index = mode == 1 ? 1 : 0 } }
  let head = NSStackView(), panel = NSStackView()
  var inspecting: Bool { mode == 1 }
  var linking: Bool { mode == 2 }
  private var language: Specs.Code { get { Specs.Code(rawValue: Share.store.string(forKey: "code") ?? "") ?? .css } set { Share.store.set(newValue.rawValue, forKey: "code") } }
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
    mode = i; Share.store.set(i == 1, forKey: "inspecting"); let e = editor
    e.texting?.finish(); if i != 1 { panel.isHidden = true; clear() }; e.canvas.inspecting = i == 1; e.fill(e.canvas.selected); (panel.enclosingScrollView?.documentView)?.scroll(.zero)
  }
  @objc func toggle() { guard editor.ready else { return }; choose(inspecting ? 0 : 1) }
  func clear() { panel.arrangedSubviews.forEach { $0.removeFromSuperview() }; specs = nil; code = nil }

  /// Shows the selected layers when inspecting. False when the panel is for editing.
  func fill(_ n: Node?) -> Bool {
    editor.linker.set(linking); editor.canvas.inspecting = inspecting; panel.isHidden = !inspecting && !linking; guard inspecting || linking else { return false }
    editor.groups.forEach { $0.isHidden = true }
    if linking { editor.work.knobs?.clear(); editor.linker.fill(); return true }
    // Shown a moment later, after the selection itself, so moving through layers never waits for this panel.
    turn += 1; Later.cancel("code"); Later.run("inspect") { [weak self] in self?.editor.steady("inspect") { if let self, self.inspecting, self.editor.ready { let at = self.editor.focused(in: self.panel); self.show(self.editor.canvas.selected); self.editor.focus(at, in: self.panel) } } }
    return true
  }
  private var turn = 0
  func show(_ n: Node?) {
    let t0 = CACurrentMediaTime(); defer { filled = (CACurrentMediaTime() - t0) * 1000 }
    clear()
    guard let g = editor.engine, let n else { add(Group("Inspect", [words("Select a layer to see its size, spacing, colors and code.\n\nPoint at another layer to measure the distance to it.\nDouble-click or ⌘ click to reach layers inside.")])); return }
    if editor.picked.count > 1 { many(editor.picked, g) } else if let s = try? g.sync({ try g.scene.specs(n) }) { read = (CACurrentMediaTime() - t0) * 1000; specs = s; one(s); editor.extras.inspect(n, add) } else { add(Group("Inspect", [words("This layer can’t be read.")])) }
  }
  func add(_ v: NSView) { panel.addArrangedSubview(v); v.widthAnchor.constraint(equalTo: panel.widthAnchor).isActive = true }
  private func add(_ t: String, _ rows: [NSView], _ accessory: NSView? = nil) {
    guard !rows.isEmpty else { return }; let g = Group(t, rows, accessory: accessory)
    // Values sit close together, like a table; anything larger keeps its room.
    g.spacing = 0; for (a, b) in zip(rows, rows.dropFirst()) where !(a is ValueRow && b is ValueRow) { g.setCustomSpacing(8, after: a) }; if !(rows[0] is ValueRow) { g.setCustomSpacing(6, after: g.arrangedSubviews[0]) }; add(g) }
  private func words(_ s: String) -> NSTextField { let t = label(s, 12); t.lineBreakMode = .byWordWrapping; t.maximumNumberOfLines = 0; t.preferredMaxLayoutWidth = 230; return t }
  private func num(_ v: CGFloat) -> String { Specs.num(v) }
  private func colour(_ c: [CGFloat], _ a: CGFloat = 1) -> NSColor { NSColor(srgbRed: c[0], green: c[1], blue: c[2], alpha: a) }

  private func many(_ l: [Node], _ g: Engine) {
    let f = l.reduce(CGRect.null) { $0.union($1.pageFrame) }
    add("\(l.count) layers", [ValueRow("Width", num(f.width)), ValueRow("Height", num(f.height)), ValueRow("X on page", num(f.minX)), ValueRow("Y on page", num(f.minY))])
    // Every colour used, once.
    let all = g.sync { l.prefix(200).compactMap { try? g.scene.specs($0) } }; var seen = Set<String>(), rows: [NSView] = []
    for t in all.flatMap({ $0.fills + $0.strokes }) where t.kind == 0 { let h = Specs.hex(t.color) + num(t.opacity * 100) + (t.token?.name ?? ""); if seen.insert(h).inserted, seen.count <= 24 { rows += tint("", t) } }
    add("Colors", rows)
  }
  /// A colour, and under it the variable it comes from.
  private func tint(_ name: String, _ t: Specs.Tint) -> [NSView] {
    let pct = t.opacity < 0.995 ? "  \(num(t.opacity * 100))%" : ""
    if t.kind == 0 { let h = Specs.hex(t.color); return [ValueRow(name.isEmpty ? "Color" : name, h + pct, tint: colour(t.color, t.opacity), copy: h)] + (t.token.map { [ValueRow("Variable", $0.name)] } ?? []) }
    if t.stops.isEmpty { return [ValueRow(name, t.kind == 5 ? "Image" + pct : "Other")] }
    let kinds = [1: "Linear gradient", 2: "Radial gradient", 3: "Angular gradient", 4: "Diamond gradient"]
    return [ValueRow(name, (kinds[t.kind] ?? "Gradient") + pct)] + t.stops.map { s in let h = Specs.hex(s.0); return ValueRow("At \(num(s.1 * 100))%", h + (s.0[3] < 0.995 ? "  \(num(s.0[3] * 100))%" : ""), tint: colour(s.0, s.0[3]), copy: h) }
  }
  private func bound(_ s: Specs, _ name: String, _ v: CGFloat, _ fields: String...) -> [NSView] { [ValueRow(name, num(v))] + (fields.lazy.compactMap { s.bound[$0] }.first.map { [ValueRow("Variable", $0.name)] } ?? []) }

  private func one(_ s: Specs) {
    let kinds = ["FRAME": "Frame", "TEXT": "Text", "INSTANCE": "Instance", "SYMBOL": "Main component", "SECTION": "Section", "ROUNDED_RECTANGLE": "Rectangle", "RECTANGLE": "Rectangle", "ELLIPSE": "Ellipse", "VECTOR": "Vector", "LINE": "Line", "STAR": "Star", "REGULAR_POLYGON": "Polygon", "BOOLEAN_OPERATION": "Boolean group"]
    add(s.isGroup ? "Group" : kinds[s.type] ?? "Layer", [ValueRow("Name", s.name)] + (s.component.map { [ValueRow("Component", $0)] } ?? []) + (s.opacity < 0.995 ? [ValueRow("Opacity", num(s.opacity * 100) + "%")] : []) + (s.blend != "NORMAL" ? [ValueRow("Blend", s.blend.replacingOccurrences(of: "_", with: " ").capitalized)] : []))
    var size = bound(s, "Width", s.size.width, "WIDTH") + bound(s, "Height", s.size.height, "HEIGHT") + [ValueRow("X", num(s.place.x)), ValueRow("Y", num(s.place.y))]
    if s.turn != 0 { size.append(ValueRow("Rotation", num(CGFloat(s.turn)) + "°")) }
    if s.radii.contains(where: { $0 > 0 }) { size += Set(s.radii.map(num)).count == 1 ? bound(s, "Corner radius", s.radii[0], "CORNER_RADIUS", "RECTANGLE_TOP_LEFT_CORNER_RADIUS") : zip(["Top left", "Top right", "Bottom right", "Bottom left"], zip(s.radii, ["RECTANGLE_TOP_LEFT_CORNER_RADIUS", "RECTANGLE_TOP_RIGHT_CORNER_RADIUS", "RECTANGLE_BOTTOM_RIGHT_CORNER_RADIUS", "RECTANGLE_BOTTOM_LEFT_CORNER_RADIUS"])).flatMap { bound(s, $0, $1.0, $1.1) } }
    add("Size and position", size)

    var space: [NSView] = []; if let i = s.insets { space.append(SpacingMap(i, parent: s.parent ?? "", size: s.size)) }
    space += s.beside.map { b in ValueRow("\(b.side)", "\(num(b.gap))  to  \(b.name.prefix(40))", copy: num(b.gap)) }
    add("Spacing", space)
    if let k = s.stack {
      let way = ["", "Across", "Down", "Grid"][k.axis], ends = ["MIN": "Start", "CENTER": "Center", "MAX": "End", "BASELINE": "Baseline", "SPACE_BETWEEN": "Spread out", "SPACE_EVENLY": "Spread out"]
      var r: [NSView] = [ValueRow("Direction", way + (k.wraps ? ", wraps" : ""))]; if k.main.hasPrefix("SPACE") { r.append(ValueRow("Gap", "Automatic")) } else { r += bound(s, k.axis == 3 ? "Column gap" : "Gap", k.gap, "STACK_SPACING", "GRID_COLUMN_GAP") }
      if k.wraps || k.axis == 3 { r += bound(s, k.axis == 3 ? "Row gap" : "Gap between rows", k.crossGap, "STACK_COUNTER_SPACING", "GRID_ROW_GAP") }
      if k.axis < 3 { r.append(ValueRow("Align", "\(ends[k.main] ?? k.main), \((ends[k.cross] ?? k.cross).lowercased())")) }
      let p = k.padding.map(num), names = ["STACK_PADDING_TOP", "STACK_PADDING_RIGHT", "STACK_PADDING_BOTTOM", "STACK_PADDING_LEFT"]
      if Set(p).count == 1 { r += k.padding[0] == 0 ? [] : bound(s, "Padding", k.padding[0], names[0], names[3]) } else if p[0] == p[2], p[1] == p[3] { r += bound(s, "Padding sides", k.padding[1], names[3], names[1]) + bound(s, "Padding top, bottom", k.padding[0], names[0], names[2]) }
      else if k.padding.contains(where: { $0 != 0 }) { r += zip(["Padding top", "Padding right", "Padding bottom", "Padding left"], zip(k.padding, names)).flatMap { bound(s, $0, $1.0, $1.1) } }
      add("Layout", r) }
    if let w = s.words {
      var r: [NSView] = w.style.map { [ValueRow("Style", $0.name)] } ?? []; r += [ValueRow("Font", w.family), ValueRow("Weight", "\(w.face)  \(w.weight)", copy: "\(w.weight)")] + bound(s, "Size", w.size, "FONT_SIZE") + [ValueRow("Line height", w.lineHeight.map(num) ?? "Automatic")]
      if abs(w.tracking) > 0.004 { r.append(ValueRow("Letter spacing", num(w.tracking))) }; r.append(ValueRow("Align", w.align.capitalized)); if w.mixed { r.append(words("Parts of this text look different. These are the values of its main style.")) }
      r.append(ValueRow("Content", w.text.split(whereSeparator: \.isNewline).joined(separator: " "), copy: w.text)); add("Text", r) }
    func style(_ t: Specs.Token?) -> [NSView] { t.map { [ValueRow("Style", $0.name)] } ?? [] }
    add(s.words == nil ? "Fill" : "Color", style(s.fillStyle) + s.fills.reversed().flatMap { tint($0.kind == 0 ? "Color" : "Fill", $0) })
    if !s.strokes.isEmpty { let w = s.strokeWidths, side = ["INSIDE": "Inside", "OUTSIDE": "Outside", "CENTER": "Center"][s.strokeAlign] ?? ""
      add("Border", style(s.strokeStyle) + s.strokes.reversed().flatMap { tint($0.kind == 0 ? "Color" : "Border", $0) } + [ValueRow("Width", Set(w.map(num)).count == 1 ? num(w[0]) : w.map(num).joined(separator: ", ")), ValueRow("Position", side)] + (s.dash.isEmpty ? [] : [ValueRow("Dashes", s.dash.map(num).joined(separator: ", "))])) }
    let names = [0: "Inner shadow", 1: "Drop shadow", 2: "Layer blur", 3: "Background blur"]
    add("Shadows and blur", style(s.effectStyle) + s.shades.reversed().flatMap { e -> [NSView] in
      guard e.type < 2 else { return [ValueRow(names[e.type] ?? "Effect", num(e.radius))] }; let h = Specs.hex(e.color)
      return [ValueRow(names[e.type]!, h + "  \(num(e.color[3] * 100))%", tint: colour(e.color, e.color[3]), copy: h)] + (e.token.map { [ValueRow("Variable", $0.name)] } ?? []) + [ValueRow("X, Y", "\(num(e.offset.x)), \(num(e.offset.y))"), ValueRow("Blur, spread", "\(num(e.radius)), \(num(e.spread))")] })
    let t = turn; Later.run("code") { [weak self] in if let self, self.turn == t, self.specs != nil { self.codes(s) } }
  }
  private func codes(_ s: Specs) {
    let all = Specs.Code.allCases, pick = Segmented(all.map { .init($0.rawValue, help: $0 == .compose ? "Android, Jetpack Compose" : $0.rawValue) }, index: all.firstIndex(of: language) ?? 0, help: "Kind of code"), box = CodeBox(s.code(language)); code = box
    pick.pick = { [weak self] i in self?.language = all[i]; box.text = s.code(all[i]) }
    add("Code", [pick, box], Button("Copy", icon: "doc.on.doc", .ghost, size: .compact, help: "Copy this code") { [weak box] in box?.copyAll() })
  }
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
    write("\(Specs.num(size2.width)) × \(Specs.num(size2.height))", UI.font(11, .medium), UI.accent, in: inner.insetBy(dx: 4, dy: 0), .center)
    for i in 0..<4 { let q = zone(i); if hot == i { UI.raisedHover.setFill(); let w = min(q.width, 48); NSBezierPath(roundedRect: NSRect(x: q.midX - w / 2, y: q.midY - 10, width: w, height: 20), xRadius: 5, yRadius: 5).fill() }
      write(copied == i ? "Copied" : Specs.num(v[i]), UI.font(11, .medium), copied == i ? UI.accent : UI.ink, in: q, .center) }
  }
  private func at(_ e: NSEvent) -> Int? { let p = convert(e.locationInWindow, from: nil); return (0..<4).first { zone($0).contains(p) } }
  override func mouseEntered(with e: NSEvent) { mouseMoved(with: e) }
  override func mouseMoved(with e: NSEvent) { let h = at(e); if h != hot { hot = h; if let h { Tooltip.schedule("\(Self.names[h]). Click to copy", for: zone(h), in: self) } } }
  override func mouseExited(with e: NSEvent) { hot = nil; Tooltip.hide() }
  private func press(_ i: Int) { Share.copy(Specs.num(v[i])); copied = i; needsDisplay = true; DispatchQueue.main.asyncAfter(deadline: .now() + 0.9) { [weak self] in self?.copied = nil; self?.needsDisplay = true } }
  override func mouseDown(with e: NSEvent) { if let i = at(e) { press(i) } }
  // The arrows go to the side they point at. Return or Space copies.
  override var acceptsFirstResponder: Bool { takesFocus }
  override func becomeFirstResponder() -> Bool { if hot == nil { hot = 0 }; return super.becomeFirstResponder() }
  override func resignFirstResponder() -> Bool { hot = nil; return super.resignFirstResponder() }
  override func keyDown(with e: NSEvent) {
    switch e.keyCode { case 126: hot = 0; case 124: hot = 1; case 125: hot = 2; case 123: hot = 3; case 36, 49, 76: if let i = hot { press(i) }; default: super.keyDown(with: e) } }
  override func accessibilityChildren() -> [Any]? { kept((0..<4).map { i in Part(self, .button, "\(Self.names[i]) \(Specs.num(v[i])), copy", { [weak self] in self?.zone(i) ?? .zero }) { [weak self] in self?.press(i) } }) }
}

/// Code in a box. The text can be selected; the whole of it is copied with one click on the button above.
final class CodeBox: NSView {
  private let field = NSTextField(wrappingLabelWithString: "")
  override var isFlipped: Bool { true }
  var text: String { didSet { show() } }
  init(_ s: String) {
    text = s; super.init(frame: .zero); field.isSelectable = true; field.font = .monospacedSystemFont(ofSize: 11, weight: .regular); field.textColor = UI.ink; field.preferredMaxLayoutWidth = 214; field.translatesAutoresizingMaskIntoConstraints = false; addSubview(field); field.setAccessibilityLabel("Code")
    NSLayoutConstraint.activate([field.topAnchor.constraint(equalTo: topAnchor, constant: 9), field.leadingAnchor.constraint(equalTo: leadingAnchor, constant: 9), field.trailingAnchor.constraint(equalTo: trailingAnchor, constant: -9), field.bottomAnchor.constraint(equalTo: bottomAnchor, constant: -9)]); show()
  }
  required init?(coder: NSCoder) { nil }
  private func show() {
    // Long lines continue a little to the right, so each start is easy to find.
    let st = NSMutableParagraphStyle(); st.headIndent = 14; st.lineBreakMode = .byWordWrapping; st.lineSpacing = 2
    field.attributedStringValue = NSAttributedString(string: String(text.prefix(6000)), attributes: [.font: NSFont.monospacedSystemFont(ofSize: 11, weight: .regular), .foregroundColor: UI.ink, .paragraphStyle: st]) }
  override func draw(_ r: NSRect) { let p = NSBezierPath(roundedRect: bounds.insetBy(dx: 0.5, dy: 0.5), xRadius: UI.radius, yRadius: UI.radius); UI.field.setFill(); p.fill(); UI.line.setStroke(); p.stroke() }
  func copyAll() { Share.copy(text); if let v = window?.contentView { Toast.show("Code copied", .done, in: v) } }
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
        let t = CACurrentMediaTime(); editor.window.contentView?.layoutSubtreeIfNeeded(); let l = CACurrentMediaTime(); h.show(editor.canvas.selected); let f = CACurrentMediaTime(); editor.window.contentView?.layoutSubtreeIfNeeded(); let m = CACurrentMediaTime(); editor.window.displayIfNeeded(); let d = CACurrentMediaTime()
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
