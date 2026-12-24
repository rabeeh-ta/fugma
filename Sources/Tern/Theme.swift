import AppKit
import ObjectiveC

/// Design tokens. Every colour follows the appearance of the view it is drawn in.
/// 28 pt controls (22 compact), 6 pt corners, 4 pt grid, one icon weight.
enum UI {
  static let height: CGFloat = 28, compact: CGFloat = 22, radius: CGFloat = 6
  static func c(_ r: CGFloat, _ g: CGFloat, _ b: CGFloat, _ a: CGFloat = 1) -> NSColor { NSColor(srgbRed: r / 255, green: g / 255, blue: b / 255, alpha: a) }
  static func pair(_ light: NSColor, _ dark: NSColor) -> NSColor { NSColor(name: nil) { $0.isDark ? dark : light } }

  // Surfaces
  static let ground = pair(c(236, 236, 231), c(19, 22, 21))
  static let panel = pair(c(252, 252, 250), c(29, 33, 31))
  static let popover = pair(c(255, 255, 254), c(36, 41, 38))
  static let popoverEdge = pair(c(27, 30, 28, 0.13), c(255, 255, 255, 0.13))
  // Inputs
  static let field = pair(c(243, 243, 239), c(38, 43, 40)), fieldHover = pair(c(237, 238, 233), c(46, 53, 49)), fieldDown = pair(c(230, 232, 226), c(55, 63, 58))
  static let line = pair(c(224, 225, 219), c(52, 59, 55)), lineHover = pair(c(188, 190, 182), c(84, 94, 88))
  // Buttons
  static let raised = pair(c(239, 240, 235), c(46, 52, 49)), raisedHover = pair(c(230, 232, 225), c(58, 66, 61)), raisedDown = pair(c(219, 222, 213), c(75, 85, 79))
  static let thumb = pair(c(255, 255, 255), c(80, 91, 85))
  // Switches that are off
  static let track = pair(c(160, 167, 159), c(84, 94, 88)), trackHover = pair(c(146, 153, 145), c(98, 109, 102)), trackDown = pair(c(130, 138, 130), c(112, 124, 116)), knob = pair(.white, c(228, 233, 229))
  // Accent
  static let accent = pair(c(22, 92, 74), c(124, 204, 175)), accentHover = pair(c(28, 110, 89), c(146, 217, 191)), accentDown = pair(c(16, 74, 59), c(103, 183, 154))
  static let onAccent = pair(c(255, 255, 255), c(12, 36, 28))
  static let tint = pair(c(22, 92, 74, 0.12), c(124, 204, 175, 0.17)), tintDown = pair(c(22, 92, 74, 0.2), c(124, 204, 175, 0.26))
  /// Components, their copies and what is in them.
  static let part = pair(c(112, 74, 206), c(180, 160, 252))
  static let danger = pair(c(172, 45, 40), c(255, 145, 135))
  // Text
  static let ink = pair(c(27, 30, 28), c(236, 239, 236)), dim = pair(c(88, 95, 90), c(164, 173, 167)), faint = pair(c(126, 132, 126), c(118, 127, 121))
  // Tooltips
  static let bubble = pair(c(30, 35, 32), c(66, 75, 70)), onBubble = c(246, 248, 246), onBubbleDim = pair(c(178, 187, 181), c(204, 211, 206))

  static func font(_ s: CGFloat = 12, _ w: NSFont.Weight = .regular) -> NSFont { .monospacedDigitSystemFont(ofSize: s, weight: w) }
  /// The narrowest width that needs no more lines than `most` does, so no word is left alone on the last line.
  static func balanced(_ s: NSAttributedString, _ most: CGFloat) -> CGFloat {
    let one = ceil(s.size().width); if one <= most { return one }
    func tall(_ w: CGFloat) -> CGFloat { s.boundingRect(with: NSSize(width: w, height: 2000), options: [.usesLineFragmentOrigin]).height }
    let h = tall(most) + 0.5; var lo = most / 2, hi = most
    for _ in 0..<6 { let m = (lo + hi) / 2; if tall(m) <= h { hi = m } else { lo = m } }
    return ceil(hi) }
  static var calm: Bool { NSWorkspace.shared.accessibilityDisplayShouldReduceMotion }

  private static var images: [String: NSImage] = [:]
  /// An SF Symbol, or one of Tern's own shapes ("tern.corner", "tern.opacity"), in the shared weight.
  static func symbol(_ name: String, _ size: CGFloat, _ color: NSColor) -> NSImage? {
    let flat = NSColor(cgColor: color.cgColor) ?? color, key = "\(name)|\(size)|\(flat.cgColor.components ?? [])"
    if let i = images[key] { return i }
    let im = name.hasPrefix("tern.") ? drawn(name, size, flat)
      : NSImage(systemSymbolName: name, accessibilityDescription: nil)?.withSymbolConfiguration(.init(pointSize: size, weight: .medium).applying(.init(paletteColors: [flat])))
    if images.count > 400 { images.removeAll() }
    let out = im.map(pixels); images[key] = out; return out
  }
  private static func drawn(_ name: String, _ size: CGFloat, _ color: NSColor) -> NSImage {
    NSImage(size: NSSize(width: size, height: size), flipped: true) { r in
      let q = r.insetBy(dx: 1, dy: 1), p = NSBezierPath(); p.lineWidth = 1.4; p.lineCapStyle = .round; color.set()
      if name == "tern.corner" {
        p.move(to: NSPoint(x: q.minX, y: q.maxY)); p.line(to: NSPoint(x: q.minX, y: q.minY + q.height * 0.62))
        p.curve(to: NSPoint(x: q.minX + q.width * 0.62, y: q.minY), controlPoint1: NSPoint(x: q.minX, y: q.minY + q.height * 0.24), controlPoint2: NSPoint(x: q.minX + q.width * 0.24, y: q.minY))
        p.line(to: NSPoint(x: q.maxX, y: q.minY)); p.stroke()
      } else if name == "tern.detach" {
        // A hexagon pulled in two.
        let c = NSPoint(x: q.midX, y: q.midY), k = q.width / 2, at = (0..<6).map { NSPoint(x: c.x + k * cos(CGFloat($0) * .pi / 3 + .pi / 6), y: c.y + k * sin(CGFloat($0) * .pi / 3 + .pi / 6)) }
        for (l, d) in [([1, 0, 5], 1.0), ([4, 3, 2], -1.0)] as [([Int], CGFloat)] { for (i, a) in l.enumerated() { let o = NSPoint(x: at[a].x * 0.86 + c.x * 0.14 + d * 1.1, y: at[a].y * 0.86 + c.y * 0.14 - d * 1.1); if i == 0 { p.move(to: o) } else { p.line(to: o) } } }; p.lineWidth = 1.2; p.stroke()
      } else {
        let o = NSBezierPath(ovalIn: q); o.lineWidth = 1.4; o.stroke(); o.addClip()
        NSRect(x: q.midX, y: q.minY, width: q.width / 2, height: q.height).fill()
      }
      return true }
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
