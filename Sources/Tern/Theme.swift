import AppKit
import ObjectiveC

/// Design tokens. Every colour follows the appearance of the view it is drawn in.
/// Figma's sizes and colors: 24 pt controls, 5 pt corners, neutral grays, blue for what is chosen, one thickness for all icons.
enum UI {
  static let height: CGFloat = 24, compact: CGFloat = 24, radius: CGFloat = 5, big: CGFloat = 13
  static func c(_ r: CGFloat, _ g: CGFloat, _ b: CGFloat, _ a: CGFloat = 1) -> NSColor { NSColor(srgbRed: r / 255, green: g / 255, blue: b / 255, alpha: a) }
  static func pair(_ light: NSColor, _ dark: NSColor) -> NSColor { NSColor(name: nil) { $0.isDark ? dark : light } }

  // Surfaces
  static let ground = pair(c(229, 229, 229), c(30, 30, 30))
  static let panel = pair(c(255, 255, 255), c(44, 44, 44))
  static let popover = pair(c(255, 255, 255), c(44, 44, 44))
  static let popoverEdge = pair(c(0, 0, 0, 0.1), c(255, 255, 255, 0.12))
  // Menus are dark in both looks. What lies in them is drawn as in the dark look.
  static let menu = c(30, 30, 30), menuLine = c(56, 56, 56), menuEdge = c(56, 56, 56), menuHot = c(13, 153, 255)
  // Inputs: no outline until the pointer is on them.
  static let field = pair(c(245, 245, 245), c(56, 56, 56)), fieldHover = field, fieldDown = pair(c(240, 240, 240), c(64, 64, 64))
  static let line = pair(c(230, 230, 230), c(68, 68, 68)), lineHover = pair(c(196, 196, 196), c(100, 100, 100))
  // Buttons
  static let raised = pair(c(245, 245, 245), c(56, 56, 56)), raisedHover = pair(c(240, 240, 240), c(62, 62, 62)), raisedDown = pair(c(230, 230, 230), c(74, 74, 74))
  static let thumb = pair(c(255, 255, 255), c(44, 44, 44))
  // Switches that are off
  static let track = pair(c(150, 150, 150), c(110, 110, 110)), trackHover = pair(c(135, 135, 135), c(125, 125, 125)), trackDown = pair(c(120, 120, 120), c(140, 140, 140)), knob = pair(.white, c(236, 236, 236))
  // Accent: for words, icons and lines on the panel. `brand` is the ground of the main button, the tool in use and what is switched on.
  static let accent = pair(c(0, 116, 217), c(124, 196, 248)), accentHover = pair(c(0, 104, 196), c(150, 208, 250)), accentDown = pair(c(0, 92, 173), c(104, 180, 236))
  static let brand = pair(c(13, 153, 255), c(12, 140, 233)), brandHover = pair(c(0, 138, 238), c(10, 128, 214)), brandDown = pair(c(0, 123, 229), c(10, 109, 194))
  static let onAccent = c(255, 255, 255)
  static let tint = pair(c(229, 244, 255), c(57, 66, 95)), tintDown = pair(c(214, 236, 255), c(66, 78, 112))
  /// Components, their copies and what is in them.
  static let part = pair(c(134, 56, 229), c(209, 168, 255))
  static let danger = pair(c(208, 45, 14), c(252, 163, 151))
  /// Values in code.
  static let codeValue = pair(c(186, 28, 132), c(255, 148, 214))
  // Text
  static let ink = pair(c(26, 26, 26), c(255, 255, 255)), dim = pair(c(108, 108, 108), c(179, 179, 179)), faint = pair(c(166, 166, 166), c(130, 130, 130))
  // Tooltips
  static let bubble = c(30, 30, 30), onBubble = c(255, 255, 255), onBubbleDim = c(190, 190, 190)

  static func font(_ s: CGFloat = 11, _ w: NSFont.Weight = .regular) -> NSFont { Typeface.font(s, w) }
  /// The narrowest width that needs no more lines than `most` does, so no word is left alone on the last line.
  static func balanced(_ s: NSAttributedString, _ most: CGFloat) -> CGFloat {
    let one = ceil(s.size().width); if one <= most { return one }
    func tall(_ w: CGFloat) -> CGFloat { s.boundingRect(with: NSSize(width: w, height: 2000), options: [.usesLineFragmentOrigin]).height }
    let h = tall(most) + 0.5; var lo = most / 2, hi = most
    for _ in 0..<6 { let m = (lo + hi) / 2; if tall(m) <= h { hi = m } else { lo = m } }
    return ceil(hi) }
  static var calm: Bool { NSWorkspace.shared.accessibilityDisplayShouldReduceMotion }

  private static var images: [String: NSImage] = [:]
  /// One of Fugma's own icons, see Icons.swift, or the system symbol of that name where there is none.
  static func symbol(_ name: String, _ size: CGFloat, _ color: NSColor) -> NSImage? {
    let flat = NSColor(cgColor: color.cgColor) ?? color, key = "\(name)|\(size)|\(flat.cgColor.components ?? [])"
    if let i = images[key] { return i }
    let im = Icons.image(name, size, flat)
      ?? NSImage(systemSymbolName: name, accessibilityDescription: nil)?.withSymbolConfiguration(.init(pointSize: size, weight: .regular).applying(.init(paletteColors: [flat])))
    if images.count > 400 { images.removeAll() }
    let out = im.map(pixels); images[key] = out; return out
  }
}

extension NSAppearance { var isDark: Bool { bestMatch(from: [.aqua, .darkAqua]) == .darkAqua } }
extension NSView {
  /// Runs `body` now and again whenever this view's appearance changes. Use it for layer colours, which do not follow the theme alone.
  func themed(_ body: @escaping (NSView) -> Void) {
    let paint: (NSView) -> Void = { v in v.effectiveAppearance.performAsCurrentDrawingAppearance { body(v) } }
    let o = observe(\.effectiveAppearance) { v, _ in paint(v) }
    var all = objc_getAssociatedObject(self, &Theme.key) as? [NSKeyValueObservation] ?? []; all.append(o)
    objc_setAssociatedObject(self, &Theme.key, all, .OBJC_ASSOCIATION_RETAIN); paint(self)
  }
  /// Themed layer background.
  func fill(_ c: NSColor) { wantsLayer = true; themed { $0.layer?.backgroundColor = c.cgColor } }
}

enum Theme: String, CaseIterable {
  case system, light, dark
  fileprivate static var key: UInt8 = 0
  /// Light until the user picks something else.
  static var current: Theme {
    get { Share.store.string(forKey: "theme").flatMap(Theme.init) ?? .light }
    set { Share.store.set(newValue.rawValue, forKey: "theme"); apply() }
  }
  static func apply() { NSApp.appearance = current == .system ? nil : NSAppearance(named: current == .dark ? .darkAqua : .aqua) }
  /// WCAG contrast of two colours in one appearance, with the first laid over the second.
  static func contrast(_ a: NSColor, _ b: NSColor, dark: Bool) -> Double {
    var out = 0.0
    NSAppearance(named: dark ? .darkAqua : .aqua)!.performAsCurrentDrawingAppearance {
      let x = a.usingColorSpace(.sRGB)!, y = b.usingColorSpace(.sRGB)!, k = x.alphaComponent
      func lum(_ f: (CGFloat, CGFloat, CGFloat)) -> Double { func l(_ v: CGFloat) -> Double { v <= 0.04045 ? Double(v) / 12.92 : pow((Double(v) + 0.055) / 1.055, 2.4) }; return 0.2126 * l(f.0) + 0.7152 * l(f.1) + 0.0722 * l(f.2) }
      let p = lum((x.redComponent * k + y.redComponent * (1 - k), x.greenComponent * k + y.greenComponent * (1 - k), x.blueComponent * k + y.blueComponent * (1 - k))), q = lum((y.redComponent, y.greenComponent, y.blueComponent))
      out = (max(p, q) + 0.05) / (min(p, q) + 0.05)
    }
    return out
  }
}
