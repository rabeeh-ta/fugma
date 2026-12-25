import AppKit
import FigCodec

/// The language and the units code is written in. They are the person's own choice, the same for every design.
extension Handover {
  static var language: Specs.Code { get { Specs.Code(rawValue: Share.store.string(forKey: "code") ?? "") ?? .css } set { Share.store.set(newValue.rawValue, forKey: "code") } }
  static func unit(_ c: Specs.Code) -> Specs.Unit {
    let n = Share.store.string(forKey: "unit " + c.rawValue).flatMap { c.units.contains($0) ? $0 : nil } ?? c.units[0]; return Specs.Unit(n, (Share.store.object(forKey: "scale " + n) as? Double).map { CGFloat($0) }) }
  static func choose(_ name: String, for c: Specs.Code) { Share.store.set(name, forKey: "unit " + c.rawValue) }
  /// How many pixels of the design one unit is.
  static func scale(_ u: Specs.Unit, _ v: CGFloat) { if v == Specs.Unit.usual(u.name) { Share.store.removeObject(forKey: "scale " + u.name) } else { Share.store.set(Double(v), forKey: "scale " + u.name) } }
  /// A length in the units of the language that is chosen, for lists and for the lines on the canvas.
  static func length(_ v: CGFloat) -> String { Specs.length(v, unit(language)) }

  /// The same where there is little room: two decimals, and the unit said once for all of them.
  static func brief(_ v: CGFloat) -> String { Specs.num(v / unit(language).per) }
  static var unitName: String { let u = unit(language); return u.name == "rem" || u.per != 1 ? " " + u.name : "" }

  static func title(_ c: Specs.Code) -> String { c == .compose || c == .xml ? "Android (\(c.rawValue))" : c == .swiftUI || c == .uiKit ? "iOS (\(c.rawValue))" : c.rawValue }
  static func title(unit u: String) -> String { u == "dp" ? "dp, and sp for text" : u }
  /// Languages, and under them the units of the one that is chosen.
  func languages() -> [MenuEntry] {
    let now = Self.language, u = Self.unit(now); return Specs.Code.allCases.map { c in MenuEntry(Self.title(c), checked: c == now) { [weak self] in Self.language = c; self?.retell() } } + [.separator, .header("Unit")] + now.units.map { n in MenuEntry(Self.title(unit: n), checked: n == u.name) { [weak self] in Self.choose(n, for: now); self?.retell() } } }
  /// The button beside the language.
  func inspectSettings() -> Button {
    weak var b: Button?; let u = Self.unit(Self.language), v = Button("", icon: "slider.horizontal.3", .ghost, help: "Inspect settings") { [weak self] in guard let self, let b else { return }
      var e = MenuEntry("Set unit scale…", enabled: u.scales) { [weak self] in if let self, let a = editor.asides["unitscale"] { SideWindow.open(a, editor) } }; if !u.scales { e.help = "A pixel is always a pixel. Choose another unit first" }; MenuList.show([e], from: b.bounds, in: b) }
    b = v; editor.asides["unitscale"] = u.scales ? Aside("unitscale", "Unit scale", from: v) { [weak self] in self?.scaleRows() ?? [] } : nil
    if SideWindow.current?.aside.key == "unitscale" { DispatchQueue.main.async { [weak self] in self?.editor.settle() } }; return v }
  private func scaleRows() -> [NSView] {
    let u = Self.unit(Self.language), f = Field(suffix: " px", range: 0.01...10_000, help: u.name == "rem" ? "Root font size" : "Pixels of the design in one \(u.name)"); f.value = Field.text(Double(u.per)); f.commit = { [weak self] t in if let v = Double(t), v > 0 { Self.scale(u, CGFloat(v)); self?.retell() } }
    let t = label(u.name == "rem" ? "The font size of the page that 1 rem stands for." : "For a design drawn larger than it will be: 2 when it is drawn at twice the size.", 11); t.lineBreakMode = .byWordWrapping; t.maximumNumberOfLines = 0; t.preferredMaxLayoutWidth = 208
    let back = Button("Reset to \(Field.text(Double(Specs.Unit.usual(u.name)))) px", .secondary) { [weak self] in Self.scale(u, Specs.Unit.usual(u.name)); self?.retell() }; back.isEnabled = u.per != Specs.Unit.usual(u.name); return [Setting("1 \(u.name)", f, wide: 96), t, back] }
  /// With nothing selected: what code is written in from now on.
  func preferences() -> Group {
    let now = Self.language, one = Dropdown(help: "Language"), two = Dropdown(help: "Unit"); one.items = Specs.Code.allCases.map(Self.title); one.index = Specs.Code.allCases.firstIndex(of: now) ?? 0; one.pick = { [weak self] i in Self.language = Specs.Code.allCases[i]; self?.retell() }
    two.items = now.units.map(Self.title(unit:)); two.index = now.units.firstIndex(of: Self.unit(now).name) ?? 0; two.pick = { [weak self] i in Self.choose(now.units[i], for: now); self?.retell() }; return Group("Code", [Setting("Language", one, wide: 128), Setting("Unit", two, wide: 128)], accessory: inspectSettings()) }
}
