import AppKit

/// Debug: TERN_GALLERY=/path/prefix draws every component in every state to <prefix>_light.png and <prefix>_dark.png,
/// runs behaviour checks into <prefix>_checks.txt, then quits. The window stays off screen.
enum Gallery {
  private static var window: NSWindow!
  static func start() -> Bool {
    guard let prefix = ProcessInfo.processInfo.environment["TERN_GALLERY"] else { return false }
    NSApp.setActivationPolicy(.accessory); Popup.silent = true
    ColorPicker.documentColors = { ["165C4A", "2F7D66", "8FC7B3", "DCEBE4", "1B1E1C", "5A615C", "A3A9A4", "ECECE7", "FFFFFF", "2F5D9B", "8DB1DE", "D8543F", "F2B8AC", "6B4FA0"].compactMap(ColorField.parse) + [UI.c(22, 92, 74, 0.4)] }
    let page = GalleryPage(); window = NSWindow(contentRect: page.frame, styleMask: [.borderless], backing: .buffered, defer: false)
    window.isReleasedWhenClosed = false; window.contentView = page; window.setFrameOrigin(NSPoint(x: -20000, y: -20000)); window.initialFirstResponder = page; window.orderBack(nil)
    func shoot(_ name: String, _ look: NSAppearance.Name, then: @escaping () -> Void) {
      window.appearance = NSAppearance(named: look); window.makeFirstResponder(nil); page.layoutSubtreeIfNeeded(); page.redraw()
      DispatchQueue.main.asyncAfter(deadline: .now() + 0.8) { save(page, prefix + name); then() } }
    shoot("_light.png", .aqua) { shoot("_dark.png", .darkAqua) {
      Checks.run(page) { try? $0.write(toFile: prefix + "_checks.txt", atomically: true, encoding: .utf8); exit(0) } } }
    return true
  }
  private static func save(_ v: NSView, _ path: String) {
    window.displayIfNeeded(); CATransaction.flush()
    guard let l = v.layer, let c = CGContext(data: nil, width: Int(v.bounds.width * 2), height: Int(v.bounds.height * 2), bitsPerComponent: 8, bytesPerRow: 0, space: CGColorSpace(name: CGColorSpace.sRGB)!, bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue) else { return }
    // A flipped root layer renders upside down in a bitmap context.
    if l.contentsAreFlipped() { c.translateBy(x: 0, y: v.bounds.height * 2); c.scaleBy(x: 2, y: -2) } else { c.scaleBy(x: 2, y: 2) }
    l.render(in: c)
    if let im = c.makeImage(), let d = CGImageDestinationCreateWithURL(URL(fileURLWithPath: path) as CFURL, "public.png" as CFString, 1, nil) { CGImageDestinationAddImage(d, im, nil); CGImageDestinationFinalize(d) }
  }
}

/// A painted card with a heading.
private final class Card: NSView {
  let title: String; override var isFlipped: Bool { true }
  init(_ t: String, _ r: NSRect) { title = t; super.init(frame: r) }
  required init?(coder: NSCoder) { nil }
  override func draw(_ r: NSRect) {
    UI.ground.setFill(); bounds.fill(); let p = NSBezierPath(roundedRect: bounds.insetBy(dx: 0.5, dy: 0.5), xRadius: 10, yRadius: 10); UI.panel.setFill(); p.fill(); UI.line.setStroke(); p.stroke()
    NSAttributedString(string: title, attributes: [.font: UI.font(12, .semibold), .foregroundColor: UI.ink]).draw(at: NSPoint(x: 16, y: 13))
  }
}
/// Popover look without a window, so its shadow is drawn here.
private final class Lifted: NSView {
  override var isFlipped: Bool { true }
  init(_ v: NSView, at p: NSPoint) { super.init(frame: NSRect(x: p.x - 20, y: p.y - 14, width: v.frame.width + 40, height: v.frame.height + 40)); let s = Surface(frame: NSRect(x: 20, y: 14, width: v.frame.width, height: v.frame.height)); v.frame.origin = .zero; s.addSubview(v); addSubview(s) }
  required init?(coder: NSCoder) { nil }
  override func draw(_ r: NSRect) { let s = NSShadow(); s.shadowBlurRadius = 18; s.shadowOffset = NSSize(width: 0, height: -6); s.shadowColor = NSColor.black.withAlphaComponent(0.24); s.set(); UI.popover.setFill(); NSBezierPath(roundedRect: subviews[0].frame.insetBy(dx: 1, dy: 1), xRadius: 10, yRadius: 10).fill() }
}

final class GalleryPage: NSView {
  override var isFlipped: Bool { true }
  override func draw(_ r: NSRect) { UI.ground.setFill(); bounds.fill() }
  func redraw() { func go(_ v: NSView) { v.needsDisplay = true; v.subviews.forEach(go) }; go(self); displayIfNeeded() }
  private func text(_ s: String, _ r: NSRect, in v: NSView, _ c: NSColor = UI.dim) { let t = NSTextField(labelWithString: s); t.font = UI.font(11); t.textColor = c; t.frame = r; v.addSubview(t) }
  private static let presets = { [MenuEntry("Small, 4"), MenuEntry("Medium, 8", checked: true), MenuEntry("Large, 16")] }

  init() {
    super.init(frame: NSRect(x: 0, y: 0, width: 1656, height: 1410)); wantsLayer = true
    states(); inspector(); popups(); feedback()
  }
  required init?(coder: NSCoder) { nil }

  private func states() {
    let card = Card("Controls", NSRect(x: 20, y: 20, width: 1040, height: 786)); addSubview(card)
    let cols = ["Normal", "Hover", "Pressed", "Focused", "Disabled", "Mixed or on"], x0: CGFloat = 146, step: CGFloat = 148; var y: CGFloat = 66
    for (i, c) in cols.enumerated() { text(c, NSRect(x: x0 + CGFloat(i) * step - 2, y: 42, width: 120, height: 15), in: card) }
    /// The last column is nil where a control has no mixed or on state.
    func row(_ name: String, width: CGFloat? = 132, height: CGFloat = 28, last: ((Control) -> Void)?, _ make: () -> Control) {
      text(name, NSRect(x: 16, y: y + (height - 15) / 2, width: 126, height: 15), in: card, UI.ink)
      for i in 0..<(last == nil ? 5 : 6) {
        let c = make(); c.frame = NSRect(x: x0 + CGFloat(i) * step, y: y, width: width ?? c.intrinsicContentSize.width, height: height)
        switch i { case 1: c.hovering = true; (c as? Segmented)?.hot = 1; case 2: c.hovering = true; c.pressed = true; (c as? Segmented)?.hot = 1; case 3: c.showsFocus = true; case 4: c.isEnabled = false; case 5: last?(c); default: break }
        card.addSubview(c) }
      y += height + 12
    }
    row("Main button", width: nil, last: nil) { Button("Export .fig", icon: "square.and.arrow.up", .primary, help: "Export") {} }
    row("Button", width: nil, last: { ($0 as? Button)?.chosen = true }) { Button("Fit page", .secondary, help: "Fit") {} }
    row("Compact button", width: nil, height: 22, last: { ($0 as? Button)?.chosen = true }) { Button("Reset", icon: "arrow.counterclockwise", .secondary, size: .compact, help: "Reset") {} }
    row("Icon button", width: nil, last: { ($0 as? Button)?.chosen = true }) { Button("", icon: "cursorarrow", .ghost, help: "Move (V)") {} }
    row("Compact icon", width: nil, height: 22, last: { ($0 as? Button)?.chosen = true }) { Button("", icon: "plus", .ghost, size: .compact, help: "Add") {} }
    row("Split, main", width: nil, last: nil) { SplitButton("Export", icon: "square.and.arrow.up", .primary, help: "Export", entries: { [] }) {} }
    row("Split", width: nil, last: nil) { SplitButton("", icon: "rectangle", .secondary, help: "Rectangle", entries: { [] }) {} }
    row("Segments", last: { ($0 as? Segmented)?.index = nil }) { Segmented([.init("Hex"), .init("RGB"), .init("HSL")], help: "Format") }
    row("Icon segments", last: { ($0 as? Segmented)?.index = nil }) { Segmented([.init(icon: "text.alignleft", help: "Left"), .init(icon: "text.aligncenter", help: "Centre"), .init(icon: "text.alignright", help: "Right")], help: "Alignment") }
    row("Switch", last: { ($0 as? Toggle)?.isOn = nil }) { Toggle("Clip content", isOn: true, help: "Clip") }
    row("Switch, off", last: nil) { Toggle("Snap to grid", isOn: false, help: "Snap") }
    row("Field, letter", last: { ($0 as? Field)?.isMixed = true }) { let f = Field("W", help: "Width"); f.value = "1440"; return f }
    row("Field, icon", last: { ($0 as? Field)?.isMixed = true }) { let f = Field(icon: "tern.opacity", suffix: "%", help: "Opacity"); f.value = "80"; return f }
    row("Field, presets", last: { ($0 as? Field)?.isMixed = true }) { let f = Field(icon: "tern.corner", help: "Corner radius"); f.options = Self.presets; f.value = "8"; return f }
    row("Field, text", last: { ($0 as? Field)?.isMixed = true }) { let f = Field(numeric: false, help: "Layer name"); f.value = "Primary button"; return f }
    row("Field, empty", last: nil) { let f = Field(icon: "magnifyingglass", numeric: false, help: "Find"); f.placeholder = "Find a screen"; return f }
    row("Dropdown", last: { ($0 as? Dropdown)?.isMixed = true }) { let d = Dropdown(help: "Page"); d.items = ["Onboarding and sign up", "Home"]; return d }
    row("Colour", width: 28, last: { ($0 as? Swatch)?.isMixed = true }) { let s = Swatch(); s.color = UI.c(47, 125, 102); return s }
    // The mixed swatch has no colour of its own.
    (card.subviews.last as? Swatch)?.color = nil
  }

  private func inspector() {
    let card = Card("In use", NSRect(x: 1080, y: 20, width: 240, height: 786)); addSubview(card)
    func field(_ c: String = "", _ icon: String? = nil, _ v: String, _ suffix: String = "", _ h: String) -> Field { let f = Field(c, icon: icon, suffix: suffix, help: h); f.value = v; return f }
    let align = NSStackView(views: ["align.horizontal.left", "align.horizontal.center", "align.horizontal.right", "align.vertical.top", "align.vertical.center", "align.vertical.bottom"].map { Button("", icon: $0, .ghost, help: "Align") {} }); align.distribution = .equalSpacing
    let radius = field("", "tern.corner", "12", "", "Corner radius"); radius.options = Self.presets
    func color(_ hex: String?, _ a: String) -> NSView { let c = ColorField(); if let hex { c.set(ColorField.parse(hex), enabled: true); c.alpha.value = a } else { c.setMixed() }
      c.setContentHuggingPriority(.init(1), for: .horizontal); let r = NSStackView(views: [c, Button("", icon: "eye", .ghost, size: .compact, help: "Hide") {}]); r.distribution = .fill; r.spacing = 4; return r }
    let dir = Segmented([.init(icon: "arrow.right", help: "Across"), .init(icon: "arrow.down", help: "Down"), .init(icon: "arrow.turn.down.left", help: "Wrap")], help: "Direction")
    let groups = [
      Group("Position", [align, Group.pair(field("X", nil, "120", "", "X"), field("Y", nil, "64", "", "Y")), Group.pair(field("W", nil, "1440", "", "Width"), field("H", nil, "900", "", "Height"))], accessory: Button("", icon: "eye", .ghost, size: .compact, help: "Hide") {}),
      Group("Layout", [dir, Toggle("Clip content", isOn: true)]),
      Group("Appearance", [Group.pair(field("", "tern.opacity", "100", "%", "Opacity"), radius)]),
      Group("Fill", [color("2F7D66", "100"), color("D8543F", "60"), color(nil, "")], accessory: Button("", icon: "plus", .ghost, size: .compact, help: "Add fill") {})]
    let s = NSStackView(views: groups); s.orientation = .vertical; s.alignment = .leading; s.spacing = 0; s.frame = NSRect(x: 1, y: 38, width: 238, height: 526); s.distribution = .gravityAreas; s.translatesAutoresizingMaskIntoConstraints = true; card.addSubview(s)
    for g in groups { g.widthAnchor.constraint(equalTo: s.widthAnchor).isActive = true }
    // Layer rows
    for (i, x) in [("tern.layer.frame", "Header", 0), ("tern.layer.text", "Welcome back", 1), ("tern.layer.component", "Primary button", 2), ("tern.layer.rectangle", "Background", 0)].enumerated() {
      let r = LayerRow(frame: NSRect(x: 1, y: 562 + CGFloat(i) * 28, width: 238, height: 28)); r.toggle = {}
      if x.2 == 1 { r.hover = true }; if x.2 == 2 { r.isSelected = true; r.isEmphasized = true }
      let icon = NSImageView(frame: NSRect(x: 14, y: 6, width: 16, height: 16)); icon.image = LayerIcon.image(x.0); icon.contentTintColor = UI.dim; r.addSubview(icon)
      let t = NSTextField(labelWithString: x.1); t.font = UI.font(11); t.textColor = UI.ink; t.frame = NSRect(x: 36, y: 6, width: 160, height: 16); r.addSubview(t); card.addSubview(r) }
  }

  private func popups() {
    let c = Card("Colour picker", NSRect(x: 1340, y: 20, width: 296, height: 786)); addSubview(c)
    ColorPicker.format = 0; c.addSubview(Lifted(ColorPicker(UI.c(47, 125, 102, 0.8)), at: NSPoint(x: 20, y: 46)))
    // Without opacity or file colours, in RGB, with the area focused
    let own = ColorPicker.documentColors; ColorPicker.documentColors = { [] }; ColorPicker.format = 1; let plain = ColorPicker(UI.c(216, 84, 63), alpha: false); plain.area.showsFocus = true; c.addSubview(Lifted(plain, at: NSPoint(x: 20, y: 472)))
    ColorPicker.format = 0; ColorPicker.documentColors = own

    let menus = Card("Menus", NSRect(x: 20, y: 826, width: 740, height: 440)); addSubview(menus)
    let long = MenuList((1...104).map { MenuEntry(["Cover", "Onboarding", "Home", "Search results", "Profile and settings", "Checkout"][$0 % 6] + " \($0)", checked: $0 == 3) }, search: true, minWidth: 212, maxHeight: 330); long.rows.hot = 4
    menus.addSubview(Lifted(long, at: NSPoint(x: 20, y: 46)))
    let none = MenuList((1...20).map { MenuEntry("Page \($0)") }, search: true, minWidth: 212, maxHeight: 330); none.input?.stringValue = "qqq"; none.filter("qqq"); none.setFrameSize(NSSize(width: 212, height: 84))
    menus.addSubview(Lifted(none, at: NSPoint(x: 256, y: 292)))
    let ctx = MenuList([MenuEntry("Copy", shortcut: "⌘C"), MenuEntry("Paste here", shortcut: "⇧⌘V", enabled: false), MenuEntry("Duplicate", shortcut: "⌘D"), .separator, MenuEntry("Bring forward", shortcut: "⌘]"), MenuEntry("Send backward", shortcut: "⌘["), .separator, MenuEntry("Delete", shortcut: "⌫", destructive: true)], minWidth: 212); ctx.rows.hot = 2
    menus.addSubview(Lifted(ctx, at: NSPoint(x: 256, y: 46)))
    let shapes = MenuList([.header("Shapes"), MenuEntry("Rectangle", icon: "rectangle", shortcut: "R", checked: true), MenuEntry("Ellipse", icon: "circle", shortcut: "O"), MenuEntry("Line", icon: "line.diagonal", shortcut: "L"), .separator, MenuEntry("Star", icon: "star", enabled: false)], minWidth: 212); shapes.rows.hot = 1
    menus.addSubview(Lifted(shapes, at: NSPoint(x: 492, y: 46)))
  }

  private func feedback() {
    let tabs = Card("Tabs", NSRect(x: 780, y: 826, width: 856, height: 196)); addSubview(tabs)
    for (i, n) in [3, 3, 9].enumerated() {
      let t = TabStrip(); t.add = {}; t.tabs = [TabStrip.Tab("Travel app"), .init("Design system", edited: true), .init("Checkout, second draft for review")] + (3..<max(n, 3)).map { .init("File \($0 + 1)") }
      t.frame = NSRect(x: 16, y: 42 + CGFloat(i) * 46, width: 824, height: 32); if i == 0 { t.showsHover = 2 }; if i == 1 { t.index = 1; t.showsFocus = true }; if i == 2 { t.index = 8 }; tabs.addSubview(t) }
    let tips = Card("Tooltips and messages", NSRect(x: 780, y: 1042, width: 500, height: 348)); addSubview(tips)
    var x: CGFloat = 16; for s in ["Move (V)", "Undo (⇧⌘Z)", "Hide layer"] { let t = TipView(s); t.setFrameOrigin(NSPoint(x: x, y: 44)); tips.addSubview(t); x += t.frame.width + 12 }
    let long = TipView("Part of a component. Open the main component to change it."); long.setFrameOrigin(NSPoint(x: 16, y: 80)); tips.addSubview(long)
    for (i, t) in [Toast("Exported Travel app"), Toast("Layer deleted", .info, action: ("Undo", {})), Toast("This file couldn't be opened", .problem, action: ("Try again", {})), Toast("Changed 12 texts. 3 stayed: they belong to a component from another file, which can only be changed there", .info)].enumerated() { t.setFrameOrigin(NSPoint(x: 16, y: 126 + CGFloat(i) * 48)); tips.addSubview(t) }
    let empty = Card("Empty state", NSRect(x: 1300, y: 1042, width: 336, height: 274)); addSubview(empty)
    let e = EmptyState(icon: "square.on.square.dashed", "Nothing selected", "Select a layer to see its size, colours and text.", action: Button("Fit page", .secondary, help: "Fit") {}); e.frame = NSRect(x: 30, y: 50, width: 276, height: 190); empty.addSubview(e)
  }
}

/// Behaviour checks with synthetic events, run in the gallery window.
private enum Checks {
  static func run(_ page: NSView, done: @escaping (String) -> Void) {
    var out: [String] = []; let w = page.window!
    func check(_ s: String, _ ok: Bool) { out.append((ok ? "pass  " : "FAIL  ") + s) }
    func mouse(_ t: NSEvent.EventType, _ v: NSView, _ p: NSPoint) -> NSEvent { NSEvent.mouseEvent(with: t, location: v.convert(p, to: nil), modifierFlags: [], timestamp: ProcessInfo.processInfo.systemUptime, windowNumber: v.window!.windowNumber, context: nil, eventNumber: 0, clickCount: 1, pressure: 1)! }
    func key(_ code: UInt16, _ s: String = "", up: Bool = false, _ v: NSView? = nil) -> NSEvent { NSEvent.keyEvent(with: up ? .keyUp : .keyDown, location: .zero, modifierFlags: [], timestamp: 0, windowNumber: (v?.window ?? w).windowNumber, context: nil, characters: s, charactersIgnoringModifiers: s, isARepeat: false, keyCode: code)! }
    func click(_ v: NSView, _ p: NSPoint, to q: NSPoint? = nil) { NSApp.postEvent(mouse(.leftMouseUp, v, q ?? p), atStart: false); if q != nil { NSApp.postEvent(mouse(.leftMouseDragged, v, q!), atStart: true) }; v.mouseDown(with: mouse(.leftMouseDown, v, p)) }
    let bench = NSView(frame: NSRect(x: 0, y: 0, width: 400, height: 300)); page.addSubview(bench)

    for dark in [false, true] {
      let m = dark ? "dark" : "light"
      for (n, a, b) in [("ink on panel", UI.ink, UI.panel), ("dim on panel", UI.dim, UI.panel), ("dim on field", UI.dim, UI.field), ("dim on field hover", UI.dim, UI.fieldHover), ("dim on pressed field", UI.dim, UI.fieldDown), ("dim on popover", UI.dim, UI.popover), ("ink on pressed button", UI.ink, UI.raisedDown), ("accent on panel", UI.accent, UI.panel), ("danger on popover", UI.danger, UI.popover), ("tooltip text", UI.onBubble, UI.bubble), ("tooltip key", UI.onBubbleDim, UI.bubble)] as [(String, NSColor, NSColor)] {
        let k = Theme.contrast(a, b, dark: dark); check(String(format: "contrast %@, %@: %.1f", n, m, k), k >= 4.5) }
      // White on this blue is what people know from Figma. It is only used for icons and short bold words.
      let k = Theme.contrast(UI.onAccent, UI.brand, dark: dark); check(String(format: "contrast on the main button, %@: %.1f", m, k), k >= 2.9) }

    // The same with enhanced contrast, where outlines of controls count too.
    let was = Enhanced.on; Enhanced.choose(true)
    for dark in [false, true] { let m = dark ? "dark" : "light"
      for (n, a, b, least) in [("dim on panel", UI.dim, UI.panel, 4.5), ("faint on panel", UI.faint, UI.panel, 4.5), ("faint on field", UI.faint, UI.field, 4.5), ("accent on panel", UI.accent, UI.panel, 4.5), ("on the main button", UI.onAccent, UI.brand, 4.5), ("on a menu row", UI.onAccent, UI.menuHot, 4.5), ("main button on panel", UI.brand, UI.panel, 3), ("outline on panel", UI.line, UI.panel, 3), ("outline on field", UI.line, UI.field, 3), ("switch that is off", UI.track, UI.panel, 3)] as [(String, NSColor, NSColor, Double)] {
        let k = Theme.contrast(a, b, dark: dark); check(String(format: "enhanced contrast %@, %@: %.1f", n, m, k), k >= least) } }
    Enhanced.choose(was)

    var hits = 0; let b = Button("A", help: "A") { hits += 1 }; b.frame = NSRect(x: 0, y: 0, width: 60, height: 28); bench.addSubview(b); b.toggles = true
    click(b, NSPoint(x: 10, y: 10)); check("button click runs once and flips a toggle", hits == 1 && b.chosen)
    click(b, NSPoint(x: 10, y: 10), to: NSPoint(x: 300, y: 200)); check("release outside a button does nothing", hits == 1)
    b.keyDown(with: key(49, " ")); check("Space presses a button", hits == 2)

    var got: [String] = [], steps = 0; let f = Field("X", range: 0...100, help: "X"); f.frame = NSRect(x: 0, y: 40, width: 100, height: 28); bench.addSubview(f); f.commit = { got.append($0) }; f.value = "10"
    func type(_ s: String) { w.makeFirstResponder(nil); f.window?.makeFirstResponder(f.subviews.first { ($0 as? NSTextField)?.isEditable == true }); (w.firstResponder as? NSTextView)?.string = s; w.makeFirstResponder(nil) }
    type("(2+3)*4"); check("sums are worked out", got == ["20"] && f.value == "20"); type("oops"); check("bad text is put back", got.count == 1 && f.value == "20"); type("900"); check("values stay in range", got.last == "100")
    for (t, v) in [("1,440", 1440.0), ("24 px", 24), ("3 × 8", 24), ("3x8", 24), ("+5", 5), ("45°", 45), ("0,5", 0.5), ("−4", -4)] { check("\(t) is understood", Field.evaluate(t) == v) }; check("a word is not a number", Field.evaluate("px") == nil && Field.evaluate("3x") == nil)
    for (t, v) in [("2^3", 8.0), ("2^3^2", 512), ("-2^2", -4), ("2^-1", 0.5), ("3*2^2", 12), ("x+1", 11), ("(x/2)+6", 11), ("2x", 20), ("x x x", 100), ("3x8", 24), ("3(2)", .nan)] { check("\(t) with 10", v.isNaN ? Field.evaluate(t, x: 10) == nil : Field.evaluate(t, x: 10) == v) }
    check("a sum about what stands there", Field.sum("^2", mixed: false) == "x^2" && Field.sum("Mixed+100", mixed: true) == "x+100" && Field.sum("+5", mixed: false) == nil && Field.sum("12", mixed: true) == nil && Field.sum("*", mixed: true) == nil)
    f.isMixed = true; type(""); check("mixed field left alone commits nothing", got.count == 2 && f.isMixed); type("7"); check("typing in a mixed field commits", got.last == "7" && !f.isMixed)
    var dropped: [Double] = []; f.scrubbed = { dropped.append($0) }; f.scrubbing = { _ in steps += 1 }; click(f, NSPoint(x: 8, y: 14), to: NSPoint(x: 48, y: 14)); check("scrubbing previews, then ends once", dropped == [27] && steps >= 1)

    dropped = []; var seenAt: [Double] = []; f.scrubbing = { seenAt.append($0) }; f.value = "10"; NSApp.postEvent(key(53), atStart: false); NSApp.postEvent(mouse(.leftMouseDragged, f, NSPoint(x: 48, y: 14)), atStart: true); f.mouseDown(with: mouse(.leftMouseDown, f, NSPoint(x: 8, y: 14))); check("Escape while dragging a label puts the number back", f.value == "10" && dropped.isEmpty && seenAt.last == 10)
    func arrows(_ s: [Selector]) { w.makeFirstResponder(nil); seenAt = []; got = []; w.makeFirstResponder(f.subviews.first { ($0 as? NSTextField)?.isEditable == true }); let e = w.firstResponder as! NSTextView, i = e.delegate as! NSTextField; s.forEach { _ = f.control(i, textView: e, doCommandBy: $0) }; w.makeFirstResponder(nil) }
    arrows([#selector(NSResponder.moveUp(_:)), #selector(NSResponder.moveUpAndModifySelection(_:))]); check("arrows show each step and commit once", seenAt == [11, 11 + Prefs.step] && got == [Field.text(11 + Prefs.step)])
    f.value = "10"; arrows([#selector(NSResponder.moveUp(_:)), #selector(NSResponder.cancelOperation(_:))]); check("Escape takes the steps back", seenAt == [11, 10] && got.isEmpty && f.value == "10")

    var picked: [Int] = []; let d = Dropdown(help: "Page"); d.frame = NSRect(x: 0, y: 80, width: 160, height: 28); bench.addSubview(d); d.items = (0..<104).map { "Page \($0)" }; d.dividers = [2]; d.pick = { picked.append($0) }
    d.keyDown(with: key(125)); let list = d.openMenu; check("Down opens the list with a search box", list?.input != nil && Popup.current != nil && list?.rows.hot == 0)
    list?.rows.step(1); list?.rows.step(1); check("arrows skip separators", list?.rows.hot == 3)
    list?.filter("page 77"); list?.rows.choose(list?.rows.hot); check("search and Return pick the page", picked == [77] && d.index == 77 && Popup.current == nil && !d.pressed)
    d.keyDown(with: key(125)); check("reopening marks the current page", d.openMenu?.rows.hot == 77); Popup.current?.close()
    let full = w.frame.size; w.setContentSize(NSSize(width: full.width, height: 420)); d.keyDown(with: key(125)); let low = Popup.current; check("a long list stays inside a low window and beside its control", low.map { w.frame.contains($0.frame) && !$0.frame.intersects($0.anchor) && $0.frame.height < 420 } ?? false); low?.close(); w.setContentSize(full)
    let tight = Segmented([.init("Layers"), .init("Components"), .init("Styles")], help: "S"); tight.frame = NSRect(x: 0, y: 0, width: 236, height: 28); check("a long word gets a wider segment", tight.rect(1).width > 85 && abs(tight.rect(2).maxX - 234) < 0.01)
    let s = Dropdown(help: "Short"); s.frame = d.frame; bench.addSubview(s); s.items = ["Apple", "Banana", "Cherry"]; s.keyDown(with: key(49)); s.openMenu?.rows.keyDown(with: key(8, "c")); check("typing a letter jumps in a short list", s.openMenu?.rows.hot == 2 && s.openMenu?.input == nil); s.openMenu?.rows.keyDown(with: key(53)); check("Escape closes a menu", Popup.current == nil && s.index == 0)

    var seg: [Int] = []; let g = Segmented([.init("A"), .init("B"), .init("C")], help: "S"); g.frame = NSRect(x: 0, y: 120, width: 120, height: 28); bench.addSubview(g); g.pick = { seg.append($0) }; g.keyDown(with: key(124)); click(g, NSPoint(x: 110, y: 10)); check("segments follow arrows and clicks", seg == [1, 2])
    var sw: [Bool] = []; let t = Toggle("T", isOn: nil); t.frame = NSRect(x: 0, y: 160, width: 120, height: 28); bench.addSubview(t); t.changed = { sw.append($0) }; t.keyDown(with: key(49)); check("a mixed switch turns on first", sw == [true])
    var tabs: [String] = []; let r = TabStrip(); r.frame = NSRect(x: 0, y: 200, width: 390, height: 32); bench.addSubview(r); r.tabs = [.init("A"), .init("B"), .init("C")]; r.pick = { tabs.append("pick \($0)") }; r.close = { tabs.append("close \($0)") }; r.keyDown(with: key(124)); r.keyDown(with: key(51)); click(r, NSPoint(x: 113, y: 16)); check("tabs switch and close", tabs == ["pick 1", "close 1", "close 0"])

    // Colour: one gesture, one commit
    var seen = 0, ends: [String] = []; let p = ColorPicker(UI.c(200, 40, 40)); p.setFrameOrigin(NSPoint(x: 0, y: 240)); bench.addSubview(p); p.preview = { _ in seen += 1 }; p.commit = { n, _ in ends.append(ColorField.hex(n)) }
    let a = p.area; a.mouseDown(with: mouse(.leftMouseDown, a, NSPoint(x: 20, y: 20))); for i in 2...9 { a.mouseDragged(with: mouse(.leftMouseDragged, a, NSPoint(x: Double(i) * 20, y: 40))) }; a.mouseUp(with: mouse(.leftMouseUp, a, NSPoint(x: 180, y: 40)))
    check("one drag: \(seen) previews, \(ends.count) commit", seen > 5 && ends.count == 1)
    for _ in 0..<5 { p.hue.keyDown(with: key(124)) }; p.hue.keyUp(with: key(124, up: true)); check("a held arrow key commits once", ends.count == 2)
    let h = p.value.h; a.changed(0, 0); p.finish(); a.changed(0.8, 0.8); p.finish(); check("hue survives black", abs(p.value.h - h) < 1e-6)
    var worst = 0; for v in stride(from: 0, to: 0xFFFFFF, by: 4099) { let c = UI.c(CGFloat(v >> 16), CGFloat(v >> 8 & 255), CGFloat(v & 255)), q = HSBA(c), l = q.hsl; if ColorField.hex(q.color) != ColorField.hex(c) || ColorField.hex(HSBA(h: l.0, sl: l.1, l: l.2, a: 1).color) != ColorField.hex(c) { worst += 1 } }; check("HSB and HSL round trips are exact (\(worst) wrong)", worst == 0)

    // The inspector rebuilds its rows after an edit. The open picker has to follow.
    var edits: [String] = []; let spot = NSRect(x: 100, y: 0, width: 200, height: 28)
    func make(_ hex: String) -> ColorField { let c = ColorField(); c.frame = spot; c.set(ColorField.parse(hex), enabled: true); c.alpha.value = "100"; c.pick = { edits.append(ColorField.hex($0)); rebuild(ColorField.hex($0)) }; c.alpha.commit = { edits.append("alpha " + $0) }; return c }
    var live: ColorField!; func rebuild(_ hex: String) { live?.removeFromSuperview(); live = make(hex); bench.addSubview(live); bench.layoutSubtreeIfNeeded() }
    rebuild("2F7D66"); live.swatch.keyDown(with: key(49)); let open = PaintWindow.current?.firstResponder as? ColorArea, pick = open?.superview as? ColorPicker
    pick?.area.changed(0.5, 0.5); pick?.finish(); let first = live!
    DispatchQueue.main.asyncAfter(deadline: .now() + 0.1) {
      check("the picker stays open after the rows are rebuilt", PaintWindow.current != nil && edits.count == 1)
      pick?.area.changed(0.9, 0.9); check("and previews in the new row", first.hex.value == ColorField.hex(pick!.value.color)); pick?.finish(); check("one commit each time", edits.count == 2)
      DispatchQueue.main.asyncAfter(deadline: .now() + 0.1) {
        pick?.fade.changed(0.5); pick?.finish(); check("opacity goes to alpha.commit", edits.last == "alpha 50")
        rebuild("112233")
        DispatchQueue.main.asyncAfter(deadline: .now() + 0.1) {
          check("the picker takes the colour after undo", pick.map { ColorField.hex($0.value.color) } == "112233"); live.removeFromSuperview()
          DispatchQueue.main.asyncAfter(deadline: .now() + 0.1) { check("the picker closes when its layer goes", PaintWindow.current == nil); done(out.joined(separator: "\n") + "\n") } } } }
  }
}
