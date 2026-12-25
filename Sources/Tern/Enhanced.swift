import AppKit

/// Enhanced contrast mode: stronger words, buttons, outlines and selections, in the light and the dark look.
/// It is on by itself while the Mac asks for more contrast, until someone chooses otherwise. When the Mac's own setting changes, that counts again.
enum Enhanced {
  static var system: Bool { NSWorkspace.shared.accessibilityDisplayShouldIncreaseContrast }
  private(set) static var on: Bool = own ?? system
  /// What was chosen in the app, or nil to go along with the Mac.
  private static var own: Bool? { get { Share.store.object(forKey: "strongContrast") as? Bool } set { if let newValue { Share.store.set(newValue, forKey: "strongContrast") } else { Share.store.removeObject(forKey: "strongContrast") } } }
  static func choose(_ v: Bool) { own = v == system ? nil : v; set(v) }
  private static var watching: Any?, last = false
  static func watch() {
    guard watching == nil else { return }; last = system
    watching = NSWorkspace.shared.notificationCenter.addObserver(forName: NSWorkspace.accessibilityDisplayOptionsDidChangeNotification, object: nil, queue: .main) { _ in
      guard system != last else { return }; last = system; own = nil; set(system) } }
  private static func set(_ v: Bool) {
    guard v != on else { return }; on = v
    // Colors follow the look of each view. Going to the other look and back makes all of them ask again, before anything is drawn.
    let dark = NSApp.effectiveAppearance.isDark; NSApp.appearance = NSAppearance(named: dark ? .aqua : .darkAqua); Theme.apply()
    for w in NSApp.windows { again(w.contentView) }; NotificationCenter.default.post(name: changed, object: nil) }
  static let changed = Notification.Name("tern.contrast")
  private static func again(_ v: NSView?) { guard let v else { return }; v.needsDisplay = true; (v as? Canvas)?.retone(); v.subviews.forEach { again($0) } }
}

extension Editor {
  func accessWindow() {
    guard let r = window.contentView else { return }; Popup.current?.close(); let s = AccessSheet(), v = TitledPanel("Accessibility settings", s), h = v.frame.height, b = r.bounds, y = b.midY + h / 2
    Popup.show(v, from: NSRect(x: b.midX - v.frame.width / 2, y: r.isFlipped ? b.height - y : y, width: v.frame.width, height: 0), in: r, focus: s.strong) }
}

final class AccessSheet: NSView {
  let strong = Toggle("Enhanced contrast mode", isOn: Enhanced.on)
  override var isFlipped: Bool { true }
  init() {
    super.init(frame: NSRect(x: 0, y: 0, width: 280, height: 148)); setAccessibilityRole(.group); setAccessibilityLabel("Accessibility settings")
    strong.translatesAutoresizingMaskIntoConstraints = true; strong.frame = NSRect(x: 14, y: 10, width: 252, height: 24); strong.changed = { Enhanced.choose($0) }; addSubview(strong)
    let l = NSTextField(wrappingLabelWithString: "Stronger colors for words, buttons, outlines and selections."); l.font = UI.font(11); l.textColor = UI.dim; l.frame = NSRect(x: 38, y: 36, width: 228, height: 32); addSubview(l)
    let r = Toggle("Adapt content for screen readers", isOn: ReaderContent.on); r.translatesAutoresizingMaskIntoConstraints = true; r.frame = NSRect(x: 14, y: 76, width: 252, height: 24); r.changed = { ReaderContent.on = $0 }; addSubview(r)
    let m = NSTextField(wrappingLabelWithString: "Layers on the canvas can be read out and selected by VoiceOver."); m.font = UI.font(11); m.textColor = UI.dim; m.frame = NSRect(x: 38, y: 102, width: 228, height: 32); addSubview(m) }
  required init?(coder: NSCoder) { nil }
}
