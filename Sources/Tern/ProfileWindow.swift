import AppKit
import FigCodec

/// One of a few ways, of which one is chosen, with a line about what it does.
final class WayRow: Control {
  let title: String, note: String; var picked: () -> Void = {}, step: (Int) -> Void = { _ in }
  var isOn = false { didSet { needsDisplay = true; setAccessibilityValue(isOn ? 1 : 0) } }
  init(_ title: String, _ note: String) { self.title = title; self.note = note; super.init(frame: .zero); setAccessibilityElement(true); setAccessibilityRole(.radioButton); setAccessibilityLabel(note.isEmpty ? title : title + ". " + note); setAccessibilityValue(0) }
  required init?(coder: NSCoder) { nil }
  override var isFlipped: Bool { true }
  override var acceptsFirstResponder: Bool { takesFocus }
  /// How high it is when it is as wide as this.
  func tall(_ w: CGFloat) -> CGFloat { note.isEmpty ? 24 : 24 + ceil(words.boundingRect(with: NSSize(width: w - 24, height: 400), options: .usesLineFragmentOrigin).height) }
  private var words: NSAttributedString { NSAttributedString(string: note, attributes: [.font: UI.font(11), .foregroundColor: UI.dim]) }
  override func draw(_ r: NSRect) {
    let q = NSRect(x: 0, y: 4, width: 16, height: 16), o = NSBezierPath(ovalIn: q.insetBy(dx: 0.5, dy: 0.5))
    if isOn { (pressed ? UI.brandDown : hovering ? UI.brandHover : UI.brand).setFill(); NSBezierPath(ovalIn: q).fill(); UI.onAccent.setFill(); NSBezierPath(ovalIn: q.insetBy(dx: 5, dy: 5)).fill() }
    else { (pressed ? UI.raisedDown : hovering ? UI.raisedHover : UI.field).setFill(); o.fill(); (hovering ? UI.lineHover : UI.line).setStroke(); o.stroke() }
    if focused { let f = NSBezierPath(ovalIn: q.insetBy(dx: -1.5, dy: -1.5)); f.lineWidth = 1.5; UI.brand.setStroke(); f.stroke() }
    write(title, UI.font(11, .medium), UI.ink, in: NSRect(x: 24, y: 0, width: bounds.width - 24, height: 24)); if !note.isEmpty { words.draw(with: NSRect(x: 24, y: 22, width: bounds.width - 24, height: bounds.height - 22), options: .usesLineFragmentOrigin) } }
  private func choose() { guard isEnabled, !isOn else { return }; picked() }
  override func mouseDown(with e: NSEvent) { guard isEnabled else { return }; settle(); if press(in: bounds, { pressed = $0 }) { choose() } }
  override func keyDown(with e: NSEvent) { switch e.keyCode { case 49: choose(); case 123, 126: step(-1); case 124, 125: step(1); default: super.keyDown(with: e) } }
  override func accessibilityPerformPress() -> Bool { guard isEnabled else { return false }; choose(); return true }
}

/// Several `WayRow`s below each other.
final class Ways: NSView {
  let rows: [WayRow]; var index: Int { didSet { show() } }; var changed: (Int) -> Void = { _ in }
  var isEnabled = true { didSet { rows.forEach { $0.isEnabled = isEnabled } } }
  override var isFlipped: Bool { true }
  init(_ l: [(String, String)], index i: Int, width w: CGFloat, name: String) {
    rows = l.map { WayRow($0.0, $0.1) }; index = i; super.init(frame: .zero); var y: CGFloat = 0
    for (k, r) in rows.enumerated() { let h = r.tall(w); r.translatesAutoresizingMaskIntoConstraints = true; r.frame = NSRect(x: 0, y: y, width: w, height: h); y += h + 8; addSubview(r); r.picked = { [weak self] in self?.pick(k) }; r.step = { [weak self] d in guard let self else { return }; let n = (k + d + rows.count) % rows.count; pick(n); window?.makeFirstResponder(rows[n]) } }
    setFrameSize(NSSize(width: w, height: y - 8)); setAccessibilityElement(true); setAccessibilityRole(.radioGroup); setAccessibilityLabel(name); show() }
  required init?(coder: NSCoder) { nil }
  private func pick(_ i: Int) { guard i != index else { return }; index = i; changed(i) }
  private func show() { for (k, r) in rows.enumerated() { r.isOn = k == index } }
}

/// Which profile new files get.
final class ProfileSettings: NSView {
  let ways: Ways; override var isFlipped: Bool { true }
  init(changed: @escaping () -> Void) {
    ways = Ways([("sRGB", "What most screens and browsers show. The usual choice for the web."), ("Display P3", "Stronger colors, for newer screens such as those of iPhones and Macs.")], index: ColorProfile.preferred == .p3 ? 1 : 0, width: 272, name: "Color profile")
    super.init(frame: NSRect(x: 0, y: 0, width: 300, height: 10)); setAccessibilityRole(.group); setAccessibilityLabel("Color profile settings")
    let l = NSTextField(wrappingLabelWithString: "New design files get this color profile. Files from before there were color profiles are shown in it."); l.font = UI.font(11); l.textColor = UI.ink; l.frame = NSRect(x: 12, y: 14, width: 276, height: 10); l.frame.size.height = ceil(l.sizeThatFits(NSSize(width: 276, height: 400)).height); addSubview(l)
    ways.setFrameOrigin(NSPoint(x: 14, y: l.frame.maxY + 12)); addSubview(ways); frame.size.height = ways.frame.maxY + 16; ways.changed = { Prefs.profile = $0 == 1 ? .p3 : .srgb; changed() } }
  required init?(coder: NSCoder) { nil }
}

/// How a file gets the other profile: its numbers stay, or its look.
final class ProfileSheet: NSView {
  let ways: Ways, run: (Bool) -> Void; private(set) var go: Button!; private let to: ColorProfile; override var isFlipped: Bool { true }
  init(to p: ColorProfile, run: @escaping (_ keepsLook: Bool) -> Void) {
    to = p; self.run = run; ways = Ways([("Keep color values (Assign)", "The numbers of all colors stay the same, but they look different."), ("Keep appearance (Convert)", "Colors look the same or as close as possible, with other numbers. Color styles and color variables stay as they are.")], index: 0, width: 292, name: "Change to " + p.title)
    super.init(frame: NSRect(x: 0, y: 0, width: 320, height: 10)); go = Button("Assign " + p.title, .primary, size: .large) { [weak self] in self?.start() }; setAccessibilityRole(.group); setAccessibilityLabel("Change to " + p.title)
    ways.setFrameOrigin(NSPoint(x: 14, y: 14)); addSubview(ways); addSubview(go); ways.changed = { [weak self] _ in self?.show() }; frame.size.height = ways.frame.maxY + 64; show() }
  required init?(coder: NSCoder) { nil }
  func start() { guard !busy else { return }; busy = true; run(ways.index == 1) }
  /// While a large file is turned.
  var busy = false { didSet { ways.isEnabled = !busy; go.isEnabled = !busy; show() } }
  private func show() { go.title = busy ? (ways.index == 1 ? "Converting…" : "Assigning…") : (ways.index == 1 ? "Convert to " : "Assign ") + to.title; let w = go.intrinsicContentSize.width; go.frame = NSRect(x: 306 - w, y: bounds.height - 48, width: w, height: 32); go.setAccessibilityLabel(go.title) }
  override func keyDown(with e: NSEvent) { if [36, 76].contains(e.keyCode), !busy { start() } else { super.keyDown(with: e) } }
}

extension Editor {
  /// What can be done about the profile of the file, for the menu beside its name.
  func profileEntries() -> [MenuEntry] {
    guard let g = engine else { return [] }; let (own, can) = g.sync { (g.scene.ownProfile, g.scene.canHaveProfile) }
    if let p = own { return [MenuEntry("Change to " + p.other.title, enabled: complete) { [weak self] in self?.profileWindow(to: p.other) }] }
    return [MenuEntry("Same as preferred profile (\(ColorProfile.preferred.title))", checked: true) {}] + ColorProfile.allCases.map { p in MenuEntry("Assign to " + p.title, enabled: can && complete) { [weak self] in self?.change(profile: p, keepsLook: false) } } }
  func profileWindow(to p: ColorProfile) {
    guard let r = window.stage else { return }; Popup.current?.close(); weak var held: ProfileSheet?; let s = ProfileSheet(to: p) { [weak self] k in self?.change(profile: p, keepsLook: k, wanted: { held?.window != nil }) { ok in if ok { if let h = held, h.window != nil { Popup.current?.close() } } else { held?.busy = false } } }; held = s; middle("Change to " + p.title, s, in: r, focus: s.ways.rows[0]) }
  @objc func profileSettings() {
    guard let r = window.stage else { return }; Popup.current?.close(); let s = ProfileSettings { Desk.editors.forEach { $0.lookAtProfile() } }; middle("Color profile settings", s, in: r, focus: s.ways.rows[s.ways.index]) }
  private func middle(_ t: String, _ s: NSView, in r: NSView, focus f: NSView) {
    let v = TitledPanel(t, s), h = v.frame.height, b = r.bounds, y = b.midY + h / 2; Popup.show(v, from: NSRect(x: b.midX - v.frame.width / 2, y: r.isFlipped ? b.height - y : y, width: v.frame.width, height: 0), in: r, focus: f) }

  /// Gives the file another profile. New numbers are worked out beside everything else, so the app goes on.
  /// `wanted`: closing the window while a large file is turned calls it off.
  func change(profile p: ColorProfile, keepsLook k: Bool, wanted: @escaping () -> Bool = { true }, then: ((Bool) -> Void)? = nil) {
    guard let e = engine else { then?(false); return }
    let t = Thread { let r = Result { let w = try e.shared { _ in try ProfileChange(e.scene, to: p, keepsLook: k) }; try w.run(); return w }
      DispatchQueue.main.async { [weak self] in guard let self, engine === e, wanted() else { then?(false); return }
        switch r { case .failure(let x as Refusal): say(x); then?(false); case .failure(let x): NSAlert(error: x).ask(); then?(false)
        case .success(let w): var done = false; act(sizes: false) { g in let s = try g.scene.apply(w); done = true; return (s, nil) }; then?(done); guard done, let v = root else { return }; undo.setActionName(k ? "Convert to " + p.title : "Assign " + p.title)
          Toast.show(k ? "Converted to \(p.title)" + (w.colors > 0 ? ". \(w.colors.formatted()) color\(w.colors == 1 ? " has" : "s have") new values" : "") : "Assigned \(p.title). Color values stay the same", .done, in: v, action: ("Undo", { [weak self] in self?.undoEdit() })) } } }
    t.stackSize = 16 << 20; t.qualityOfService = .userInitiated; t.start() }
}
