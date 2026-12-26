import AppKit
import FigCodec

/// The body around a prototype that is shown in a device. Drawn here, for any size of screen: a phone, a tablet, a watch, or a screen on a desk.
extension PlayDevice {
  private var small: CGFloat { min(size.width, size.height) }; private var long: CGFloat { max(size.width, size.height) }
  enum Shape { case phone, tablet, watch, desk }
  var shape: Shape { small < 260 ? .watch : small < 560 ? .phone : small < 1100 && long / small < 1.55 ? .tablet : .desk }
  /// How wide the body is around the screen, and how round the corners of the screen are.
  var rim: CGFloat { switch shape { case .watch: return 14; case .phone: return 12; case .tablet: return 28; case .desk: return 18 } }
  var round: CGFloat { switch shape { case .watch: return small * 0.24; case .phone: return long / small > 1.9 ? small * 0.13 : 4; case .tablet: return 18; case .desk: return 8 } }
  /// The model is a color, as far as it is known. The others are dark.
  var tone: NSColor { switch model.lowercased() { case "white", "silver", "starlight": return UI.c(222, 224, 228); case "ultramarine", "blue": return UI.c(134, 146, 206); case "natural titanium": return UI.c(150, 148, 146); case "pink": return UI.c(232, 190, 206); case "green", "teal": return UI.c(150, 190, 182); default: return UI.c(52, 54, 60) } }
}
final class DeviceView: NSView {
  var device: PlayDevice? { didSet { if device != oldValue { needsDisplay = true; setAccessibilityLabel(device.map { "\($0.name) \($0.model)" } ?? "") } } }
  /// With an empty screen, for the picture in the panel.
  var blank = false
  override var isFlipped: Bool { true }
  override func hitTest(_ p: NSPoint) -> NSView? { nil }
  override func setFrameSize(_ s: NSSize) { super.setFrameSize(s); needsDisplay = true }
  override func draw(_ r: NSRect) {
    guard let d = device, bounds.width > 2 else { return }; let k = bounds.width / (d.size.width + 2 * d.rim), rim = d.rim * k, round = d.round * k, all = bounds.insetBy(dx: 0.5, dy: 0.5)
    let body = NSBezierPath(roundedRect: all, xRadius: round + rim, yRadius: round + rim); d.tone.setFill(); body.fill(); NSColor.white.withAlphaComponent(0.18).setStroke(); body.lineWidth = 1; body.stroke()
    let glass = NSBezierPath(roundedRect: bounds.insetBy(dx: rim * 0.32, dy: rim * 0.32), xRadius: round + rim * 0.68, yRadius: round + rim * 0.68); UI.c(10, 10, 12).setFill(); glass.fill()
    if blank { let s = NSBezierPath(roundedRect: bounds.insetBy(dx: rim, dy: rim), xRadius: round, yRadius: round); UI.c(245, 245, 247).setFill(); s.fill() } }
}

/// How large a device is shown, with the names of Figma. https://help.figma.com/hc/en-us/articles/360040318013 (Scaling options with a device frame)
enum DeviceScale: CaseIterable { case fit, fill, actual
  var name: String { switch self { case .fit: return "Fit device on screen"; case .fill: return "Zoom device to fill screen"; case .actual: return "Show device at 100%" } }
  /// `z` is the device with its body, `b` the room for it. Only the first keeps a little distance from the edges.
  func zoom(_ z: CGSize, in b: CGSize, air: CGFloat = 48) -> CGFloat { let k = min(b.width / z.width, b.height / z.height); switch self { case .fit: return max(min(1, (b.width - air) / z.width, (b.height - air) / z.height), 0.05); case .fill: return max(k, 0.05); case .actual: return 1 } }
}
extension Player {
  /// Puts the screens where they belong: over all there is, or on the glass of a device.
  func place() {
    let b = yard.bounds; guard b.width > 10 else { return }; shell.isHidden = device == nil || !framed; guard let d = device else { area.frame = b; area.layer?.cornerRadius = 0; return }
    let rim = framed ? d.rim : 0, z = CGSize(width: d.size.width + 2 * rim, height: d.size.height + 2 * rim), k = deviceScale.zoom(z, in: b.size, air: inline ? 2 * Preview.air : 48), at = CGPoint(x: ((b.width - z.width * k) / 2).rounded(), y: max((b.height - z.height * k) / 2, 0).rounded())
    deviceZoom = k; shell.device = d; shell.frame = CGRect(x: at.x, y: at.y, width: z.width * k, height: z.height * k); area.frame = CGRect(x: at.x + rim * k, y: at.y + rim * k, width: d.size.width * k, height: d.size.height * k); area.layer?.cornerRadius = framed ? d.round * k : 0 }
  func change(_ f: () -> Void) { f(); motion.settle(); dim(); place(); refit() }
  func pick(device s: DeviceScale) { if s != deviceScale { change { deviceScale = s } } }
  /// The options for a page with a device: what its contents do, how large it is, and whether its body shows.
  func deviceOptions(_ key: (String) -> String) -> [MenuEntry] {
    let l = DeviceScale.allCases, next = l[(l.firstIndex(of: deviceScale)! + 1) % l.count]
    return [.header("Content"), MenuEntry("Responsive", checked: scale == .responsive) { [weak self] in self?.pick(.responsive) }, MenuEntry("Fixed size", checked: scale != .responsive) { [weak self] in self?.pick(.actual) }, .header("Device")]
      + l.map { s in MenuEntry(s.name, shortcut: s == next ? key("Z") : "", checked: s == deviceScale) { [weak self] in self?.pick(device: s) } } + [MenuEntry("Show device frame", checked: framed) { [weak self] in guard let self else { return }; change { self.framed.toggle() } }, .separator] }
  func nextDeviceScale() { let l = DeviceScale.allCases; pick(device: l[(l.firstIndex(of: deviceScale)! + 1) % l.count]); say(deviceScale.name) }
}

/// The device of a page, in the Prototype tab when nothing is selected.
final class DeviceRow {
  private unowned let editor: Editor; init(_ e: Editor) { editor = e }
  func group(_ g: Engine) -> Group {
    let s = g.sync { g.scene.playSetting(editor.pageIndex) }, now = s.shown, d = Dropdown(help: "Device"); var l: [(String, () -> Void)] = [("No device", { [weak self] in self?.write { try $0.scene.changePlay(page: $1, device: nil) } }), ("", {})]     // an empty one is the place of a line
    let i: Int; for k in PlayDevice.known { l.append((k.name, { [weak self] in self?.write { try $0.scene.changePlay(page: $1, device: k) } })) }; l.append(("", {})); l.append(("Presentation (Full)", { [weak self] in self?.write { try $0.scene.changePlayPresentation(page: $1) } }))
    // What the file has stays there and is named, also when it can't be chosen here.
    if let now { if let k = PlayDevice.known.firstIndex(where: { $0.name == now.name }) { i = k + 2 } else { l.insert((now.name, {}), at: 2); i = 2 } } else if s.device == .presentation { i = l.count - 1 } else if s.device == .custom { l.insert(("Custom size (Fit)", {}), at: l.count - 1); i = l.count - 2 } else { i = 0 }
    d.items = l.map(\.0); d.index = i; d.dividers = Set(l.indices.filter { l[$0].0.isEmpty }); d.pick = { v in if v != i, l.indices.contains(v) { l[v].1() } }
    var rows: [NSView] = [d]; if let now { if !now.model.isEmpty { let w = label("Model", 11), t = label(now.model, 11, UI.ink); w.setAccessibilityElement(false); t.setAccessibilityLabel("Model: \(now.model)"); rows.append(Group.pair(w, t)) }
      let v = DeviceView(), box = NSView(); v.blank = true; v.device = now; let z = CGSize(width: now.size.width + 2 * now.rim, height: now.size.height + 2 * now.rim), k = min(120 / z.height, 180 / z.width); box.addSubview(v); v.translatesAutoresizingMaskIntoConstraints = false; box.setAccessibilityElement(false)
      NSLayoutConstraint.activate([box.heightAnchor.constraint(equalToConstant: 128), v.widthAnchor.constraint(equalToConstant: (z.width * k).rounded()), v.heightAnchor.constraint(equalToConstant: (z.height * k).rounded()), v.centerXAnchor.constraint(equalTo: box.centerXAnchor), v.centerYAnchor.constraint(equalTo: box.centerYAnchor)]); rows.append(box) }
    return Group("Device", rows) }
  private func write(_ f: @escaping (Engine, Int) throws -> Step) { let i = editor.pageIndex; editor.act { g in (try f(g, i), nil) }; editor.fill(editor.canvas.selected) }
}
