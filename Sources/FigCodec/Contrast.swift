import Foundation
import CoreGraphics

/// How well text stands out from what lies behind it, by the rules of the Web Content Accessibility Guidelines.
public struct Contrast: Equatable, Sendable {
  /// From 1 to 21. Over a picture or gradient, where the text is hardest to read.
  public let ratio: Double
  /// Large text may have less contrast: from 24 points, or from 18.66 when it is bold.
  public let large: Bool
  /// Not the same everywhere behind the text.
  public let varies: Bool
  public var aa: Bool { shown >= (large ? 3 : 4.5) }
  public var aaa: Bool { shown >= (large ? 4.5 : 7) }
  /// Cut off, not rounded, so that 4.499 never reads as 4.5.
  public var shown: Double { (ratio * 100 + 1e-6).rounded(.down) / 100 }
  public init(_ r: Double, large: Bool, varies: Bool = false) { ratio = r; self.large = large; self.varies = varies }

  static func light(_ c: [Double]) -> Double { func l(_ v: Double) -> Double { v <= 0.04045 ? v / 12.92 : pow((v + 0.055) / 1.055, 2.4) }; return 0.2126 * l(c[0]) + 0.7152 * l(c[1]) + 0.0722 * l(c[2]) }
  /// Between two colours nothing shines through.
  public static func between(_ a: [Double], _ b: [Double]) -> Double { let x = light(a), y = light(b); return (max(x, y) + 0.05) / (min(x, y) + 0.05) }
  static func step(_ v: CGFloat) -> Double { (Double(v) * 255).rounded() / 255 }
  static func isLarge(_ size: CGFloat, _ style: String) -> Bool { let s = style.lowercased(); return size >= 24 || size >= 18.66 && !s.contains("semi") && !s.contains("demi") && ["bold", "black", "heavy"].contains(where: s.contains) }
}

extension Painter {
  /// Draws what lies behind a text and compares. nil for text without a plain colour, or if `pause` ended it. Use a painter of its own, through `Engine.shared`.
  public func contrast(_ n: Node, _ pause: @escaping () -> Bool) -> Contrast? {
    guard n.p.type == "TEXT", let glyphs = n.p.glyphs, !glyphs.isEmpty else { return nil }
    let base = n.p.fills ?? [], table = n.p.styleTable ?? [:], ids = n.p.charStyles ?? [], fade = Double(n.p.opacity ?? 1)
    // Every colour the text has. Words may have their own.
    var inks: [[Paint]] = []; for k in Set(glyphs.map { g in g.char < ids.count && table[ids[g.char]] != nil ? ids[g.char] : 0 }).sorted() { let l = (table[k] ?? base).filter { $0.visible && $0.opacity > 0 }; if l.isEmpty { continue }; guard l.allSatisfy({ $0.type < 5 && (1...4).contains($0.type) == !$0.stops.isEmpty }) else { return nil }; inks.append(l) }
    guard !inks.isEmpty else { return nil }
    let shape = letters(n).boundingBoxOfPath, own = CGRect(origin: .zero, size: n.p.size ?? .zero), box = (shape.isNull || shape.isEmpty ? own : shape).applying(n.toPage)
    guard box.width > 0, box.height > 0, box.width.isFinite, box.height.isFinite else { return nil }
    // The middle of a long text is enough. Small text is drawn larger, so that nothing small behind it is left out.
    let area = CGRect(x: box.midX - min(box.width, 360) / 2, y: box.midY - min(box.height, 200) / 2, width: min(box.width, 360), height: min(box.height, 200)), k = min(max(24 / min(area.width, area.height), 1), 4)
    var top = n; while let u = top.parent { top = u }
    var held: Decoded = [:], im: CGImage?
    while true { var j = Job(held: held, pause: pause); j.stop = n; guard let r = pass(top, area, k, j) else { return nil }; if r.missing.isEmpty { im = r.image; break }; held.merge(r.held) { $1 }; held.merge(decode(r.missing)) { $1 } }
    guard let im, let data = im.dataProvider?.data as Data? else { return nil }
    var tones: [Int: Int] = [:], n1 = 0
    data.withUnsafeBytes { p in for y in 0..<im.height { for x in 0..<im.width { let i = y * im.bytesPerRow + x * 4; tones[Int(p[i + 2]) << 16 | Int(p[i + 1]) << 8 | Int(p[i]), default: 0] += 1; n1 += 1 } } }
    var worst = 22.0, best = 0.0
    for l in inks {
      // As the screen and the colour's code have it, in whole steps, or this and the colour window would disagree at the border.
      // Of a gradient, each of its colours.
      let kinds = l.contains { $0.type != 0 } ? l.last!.type == 0 ? [l] : l.last!.stops.map { s in var p = Paint(); p.color = s.0; p.opacity = l.last!.opacity * s.0[3]; return [p] } : [l]
      for paints in kinds {
        var all: [(Double, Int)] = tones.map { t, count in
          let under = [Double(t >> 16) / 255, Double(t >> 8 & 255) / 255, Double(t & 255) / 255]; var c = under
          for p in paints where p.type == 0 { let a = Double(p.opacity); c = (0..<3).map { c[$0] * (1 - a) + Contrast.step(p.color[$0]) * a } }
          return (Contrast.between((0..<3).map { under[$0] * (1 - fade) + c[$0] * fade }, under), count) }
        all.sort { $0.0 < $1.0 }
        // A few stray pixels at an edge don't count.
        var seen = 0; let least = n1 / 50; for (r, count) in all { seen += count; if seen > least { worst = min(worst, r); break } }
        seen = 0; for (r, count) in all.reversed() { seen += count; if seen > least { best = max(best, r); break } } } }
    guard worst <= 21.5 else { return nil }
    let style = n.p.font.map { $0.count > 1 ? $0[1] : "" } ?? "", least = glyphs.map(\.size).min() ?? 0
    return Contrast(worst, large: Contrast.isLarge(min(n.p.fontSize ?? least, least > 0 ? least : .infinity), style), varies: best - worst > 0.3)
  }
}
