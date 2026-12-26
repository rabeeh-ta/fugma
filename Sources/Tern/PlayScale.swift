import AppKit
import FigCodec

/// How large a prototype is shown while it plays, with the names and rules of Figma.
/// https://help.figma.com/hc/en-us/articles/360040318013 (Scaling options without a device frame)
enum PlayScale: CaseIterable {
  case actual, responsive, width, both, fill
  var name: String { switch self { case .actual: return "Actual size (100%)"; case .responsive: return "Responsive"; case .width: return "Fit width"; case .both: return "Fit width and height"; case .fill: return "Fill screen" } }
  /// `z` is the screen of the prototype, `b` the room for it.
  func zoom(_ z: CGSize, in b: CGSize) -> CGFloat {
    let w = b.width / z.width, h = b.height / z.height; switch self { case .actual, .responsive: return 1; case .width: return w; case .both: return min(1, w, h); case .fill: return min(w, h) } }
  /// Those there are for a page. Fit width is only for a page without a device, or with slides.
  static func all(_ d: PlaySetting) -> [PlayScale] { d.device == .custom || d.device == .preset ? [.actual, .responsive, .both, .fill] : allCases }
  /// The one it starts with, and those that are recommended with it.
  static func first(_ d: PlaySetting, screen: CGSize) -> (start: PlayScale, good: [PlayScale]) {
    if d.device == .custom { return (.both, [.both, .fill, .actual]) }; if d.device == .presentation || d.wide { return (.fill, [.fill, .actual]) }
    return (.actual, screen.width > 1024 ? [.actual, .responsive] : [.actual, .both]) }
}

extension Player {
  /// Z goes on to the next one.
  func nextScale() { if device != nil { nextDeviceScale(); return }; let l = ways; pick(l[(l.firstIndex(of: scale)! + 1) % l.count]); say(scale.name) }
  func pick(_ s: PlayScale) { guard s != scale else { return }; scale = s; motion.settle(); refit() }
  /// The whole screen of the Mac, and back.
  func fullScreen() { if Driver.hidden { tell("full screen") } else { window?.toggleFullScreen(nil) } }
  func scales(_ key: (String) -> String) -> [MenuEntry] {
    func entry(_ s: PlayScale) -> MenuEntry { MenuEntry(s.name, shortcut: s == scale ? "" : s == next ? key("Z") : "", checked: s == scale) { [weak self] in self?.pick(s) } }; let l = ways, rest = l.filter { !good.contains($0) }, next = l[(l.firstIndex(of: scale)! + 1) % l.count]
    return [.header("Recommended")] + good.map(entry) + (rest.isEmpty ? [] : [.header("Other scaling options")] + rest.map(entry)) + [.separator] }
}
