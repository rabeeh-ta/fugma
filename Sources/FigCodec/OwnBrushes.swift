import Foundation
import CoreGraphics

/// The brushes that come with the app. Every shape is made from numbers here, not taken from anywhere, and has a name of its own.
public struct OwnBrush {
  public let name: String; let scatter: Rough.Scatter?, draw: (Pen) -> Void
  public var scatters: Bool { scatter != nil }
  /// Made of strands or drawn off its middle, so that its middle is not painted everywhere.
  public var open: Bool { ["Dry ink", "Bristle", "Crayon", "Rope", "Wave"].contains(name) }
  /// Its shape, starting at 0, 0. The stretched ones are 256 long and about 16 high.
  func path(_ k: Int) -> CGPath { let p = Pen(UInt64(k + 11)); draw(p); let b = p.out.boundingBoxOfPath; var t = CGAffineTransform(translationX: -b.minX, y: -b.minY); return p.out.copy(using: &t) ?? p.out }

  /// Draws closed areas that all turn the same way, so that they add up where they lie over each other.
  final class Pen {
    let out = CGMutablePath(); private var dice: Dice; init(_ s: UInt64) { dice = Dice(s) }
    /// Between -1 and 1, the same each time for the same brush.
    func chance() -> CGFloat { dice.next() }
    func area(_ p: [CGPoint]) { guard p.count > 2 else { return }; var a: CGFloat = 0; for i in p.indices { let u = p[i], v = p[(i + 1) % p.count]; a += u.x * v.y - v.x * u.y }; out.addLines(between: a < 0 ? p.reversed() : p); out.closeSubpath() }
    /// A strip from `a` to `b` of the length. `half`: half its height, `mid`: how far its middle is from the middle of the brush. Both at a place between 0 and 1 of the strip.
    func strip(_ n: Int, from a: CGFloat = 0, to b: CGFloat = 1, rough: CGFloat = 0, mid: (CGFloat) -> CGFloat = { _ in 0 }, _ half: (CGFloat) -> CGFloat) {
      func edge(_ s: CGFloat) -> [CGPoint] { (0...n).map { i in let t = CGFloat(i) / CGFloat(n); return CGPoint(x: (a + (b - a) * t) * 256, y: 8 + mid(t) + s * max(half(t) * (1 + chance() * rough), 0)) } }
      let u = edge(-1); area(u + edge(1).reversed()) }
    func dot(_ x: CGFloat, _ y: CGFloat, _ r: CGFloat, flat: CGFloat = 1, turn: CGFloat = 0, corners n: Int = 12) { area((0..<n).map { i in let a = CGFloat(i) * 2 * .pi / CGFloat(n), u = cos(a) * r, v = sin(a) * r * flat; return CGPoint(x: x + u * cos(turn) - v * sin(turn), y: y + u * sin(turn) + v * cos(turn)) }) }
  }
  /// Rises from 0 at both ends within `a` and `b` of the length.
  private static func ends(_ t: CGFloat, _ a: CGFloat, _ b: CGFloat) -> CGFloat { min(t / a, (1 - t) / b, 1) }
  private static func round(_ t: CGFloat, _ a: CGFloat) -> CGFloat { let x = min(ends(t, a, a), 1); return max(1 - (1 - x) * (1 - x), 0).squareRoot() }
  private static func stretched(_ n: String, _ f: @escaping (Pen) -> Void) -> OwnBrush { .init(name: n, scatter: nil, draw: f) }
  private static func stamped(_ n: String, gap: CGFloat, wiggle: CGFloat = 0, turn: CGFloat = 0, rotation: CGFloat = 0, sizes: CGFloat = 0, _ f: @escaping (Pen) -> Void) -> OwnBrush {
    var s = Rough.Scatter(); s.gap = gap; s.wiggle = wiggle; s.turn = turn; s.rotation = rotation; s.sizes = sizes; return .init(name: n, scatter: s, draw: f) }

  public static let all: [OwnBrush] = [
    // Stretched along the line
    stretched("Pencil") { p in p.strip(96, rough: 0.3) { min($0 * 12, (1 - $0) * 8, 1) * 6 } },
    stretched("Marker") { p in p.strip(48, rough: 0.06) { 7 + min($0, 1 - $0) } },
    stretched("Leaf") { p in p.strip(64) { 8 * sin(.pi * $0) } },
    stretched("Ink") { p in p.strip(80) { t in round(t, 0.03) * (5 + 2 * cos(t * 2 * .pi) + 0.7 * sin(t * 19)) } },
    stretched("Dry ink") { p in
      p.strip(72, to: 0.52, rough: 0.12) { t in round(t, 0.06) * 7.5 * (t > 0.75 ? 1 - (t - 0.75) * 1.6 : 1) }
      for i in 0..<8 { let y = CGFloat(i) * 2 - 7, w = 0.75 + abs(p.chance()) * 0.35, e = 0.72 + abs(p.chance()) * 0.28; p.strip(24, from: 0.3, to: e, rough: 0.35, mid: { _ in y }) { ends($0, 0.05, 0.25) * w } } },
    stretched("Bristle") { p in for i in 0..<9 { let y = CGFloat(i) * 1.75 - 7, w = 0.45 + abs(p.chance()) * 0.45, a = abs(p.chance()) * 0.08, b = 1 - abs(p.chance()) * 0.2, s = p.chance() * 6; p.strip(40, from: a, to: b, rough: 0.25, mid: { y + sin($0 * 5 + s) * 0.35 }) { ends($0, 0.04, 0.12) * w } } },
    stretched("Charcoal") { p in
      p.strip(150, rough: 0.5) { t in round(t, 0.015) * 5.8 }
      for _ in 0..<70 { let t = 0.02 + abs(p.chance()) * 0.96, up: CGFloat = p.chance() < 0 ? -1 : 1; p.dot(t * 256, 8 + up * (5.2 + abs(p.chance()) * 2.6), 0.35 + abs(p.chance()) * 0.7, flat: 0.8, turn: t * 9, corners: 5) } },
    stretched("Crayon") { p in for (y, w) in [(-4.6, 2.3), (0.2, 2.5), (4.8, 2.2)] as [(CGFloat, CGFloat)] { let s = p.chance() * 3; p.strip(110, from: abs(p.chance()) * 0.02, to: 1 - abs(p.chance()) * 0.03, rough: 0.42, mid: { y + sin($0 * 9 + s) * 0.5 }) { round($0, 0.03) * w } } },
    stretched("Reed") { p in p.area([CGPoint(x: 10, y: 0), CGPoint(x: 128, y: 1.6), CGPoint(x: 256, y: 0), CGPoint(x: 246, y: 16), CGPoint(x: 128, y: 14.4), CGPoint(x: 0, y: 16)]) },
    stretched("Comet") { p in p.strip(80) { t in 8 * (t < 0.06 ? (1 - (1 - t / 0.06) * (1 - t / 0.06)).squareRoot() : pow(1 - (t - 0.06) / 0.94, 1.4)) } },
    stretched("Thorn") { p in
      p.strip(48) { ends($0, 0.02, 0.1) * 2.2 }
      for i in 0..<14 { let x = 14 + CGFloat(i) * 17, up: CGFloat = i % 2 == 0 ? -1 : 1; p.area([CGPoint(x: x - 5, y: 8 + up * 1.4), CGPoint(x: x + 6, y: 8 + up * 8), CGPoint(x: x + 4, y: 8 + up * 1.4)]) } },
    stretched("Rope") { p in for s in [0, CGFloat.pi] { p.strip(150, mid: { sin($0 * 14 * .pi + s) * 5.2 }) { _ in 2.4 } } },
    stretched("Wave") { p in p.strip(130, mid: { sin($0 * 12 * .pi) * 5 }) { 0.6 + 2.2 * sin(.pi * $0) } },
    stretched("Ribbon") { p in p.strip(140) { 1.1 + 6.9 * abs(cos($0 * 4 * .pi)) } },
    stretched("Splash") { p in
      p.strip(90, rough: 0.1) { t in round(t, 0.04) * (3.4 + 1.6 * sin(t * 23) + 1.1 * sin(t * 41)) }
      for _ in 0..<26 { let t = 0.03 + abs(p.chance()) * 0.94, r = 0.5 + abs(p.chance()) * 1.3; p.dot(t * 256, 8 + p.chance() * (8 - r), r, corners: 10) } },
    // Repeated along the line
    stamped("Dots", gap: 1.4) { p in p.out.addEllipse(in: CGRect(x: 0, y: 0, width: 16, height: 16)) },
    stamped("Chalk", gap: 0.3, wiggle: 0.08, turn: 180, sizes: 0.4) { p in
      for _ in 0..<26 { let a = p.chance() * .pi, r = abs(p.chance()).squareRoot() * 7, s = 0.5 + abs(p.chance()) * 1.4; p.dot(8 + cos(a) * r, 8 + sin(a) * r, s, flat: 0.8, turn: a, corners: 5) } },
    stamped("Spray", gap: 0.45, wiggle: 0.15, turn: 180, sizes: 0.3) { p in for _ in 0..<34 { let a = p.chance() * .pi, r = abs(p.chance()) * 8; p.dot(8 + cos(a) * r, 8 + sin(a) * r, 0.25 + abs(p.chance()) * 0.45, corners: 6) } },
    stamped("Sand", gap: 0.8, wiggle: 0.5, turn: 180, sizes: 0.8) { p in for (x, y, r) in [(3, 4, 1.7), (11, 2.5, 1.2), (7.5, 9, 2.1), (14, 11, 1.5), (2.5, 14, 1.3)] as [(CGFloat, CGFloat, CGFloat)] { p.dot(x, y, r, flat: 0.75, turn: x, corners: 6) } },
    stamped("Confetti", gap: 1.1, wiggle: 0.6, turn: 180, sizes: 0.5) { p in p.area([CGPoint(x: 0, y: 5), CGPoint(x: 15, y: 3), CGPoint(x: 16, y: 10), CGPoint(x: 1, y: 12)]) },
    stamped("Petals", gap: 1.05, turn: 25, rotation: 35, sizes: 0.25) { p in
      let n = 16, u = (0...n).map { i -> CGPoint in let t = CGFloat(i) / CGFloat(n); return CGPoint(x: t * 16, y: 8 - 5.5 * pow(sin(.pi * t), 0.8) * (1 - t * 0.45)) }; p.area(u + u.dropFirst().dropLast().reversed().map { CGPoint(x: $0.x, y: 16 - $0.y) }) },
    stamped("Stars", gap: 1.5, turn: 30, sizes: 0.35) { p in p.area((0..<10).map { i in let a = CGFloat(i) * .pi / 5 - .pi / 2, r: CGFloat = i % 2 == 0 ? 8 : 3.4; return CGPoint(x: 8 + cos(a) * r, y: 8 + sin(a) * r) }) },
    stamped("Dashes", gap: 1.25) { p in let r: CGFloat = 2.6; p.area((0...8).map { let a = .pi / 2 + CGFloat($0) * .pi / 8; return CGPoint(x: r + cos(a) * r, y: 8 + sin(a) * r) } + (0...8).map { let a = -.pi / 2 + CGFloat($0) * .pi / 8; return CGPoint(x: 16 - r + cos(a) * r, y: 8 + sin(a) * r) }) },
    stamped("Rings", gap: 1.2, sizes: 0.2) { p in p.dot(8, 8, 8, corners: 32); p.out.addLines(between: (0..<32).map { let a = -CGFloat($0) * .pi / 16; return CGPoint(x: 8 + cos(a) * 5.6, y: 8 + sin(a) * 5.6) }); p.out.closeSubpath() },
    stamped("Grass", gap: 0.55, wiggle: 0.05, turn: 14, sizes: 0.4) { p in for (x, l, h) in [(5, -4, 11), (8, 0.5, 16), (11, 4.5, 12)] as [(CGFloat, CGFloat, CGFloat)] { p.area([CGPoint(x: x - 1.3, y: 16), CGPoint(x: x - 0.9 + l * 0.35, y: 16 - h * 0.55), CGPoint(x: x + l, y: 16 - h), CGPoint(x: x + 0.9 + l * 0.35, y: 16 - h * 0.5), CGPoint(x: x + 1.3, y: 16)]) } }]
}

/// A brush to choose: one the file has, or one that comes with the app and is put in the file once it is used.
public struct BrushChoice { public let name: String, id: GUID?, own: Int?, scatters: Bool; var lies: Rough.Scatter? = nil
  /// Gap, wiggle, turn, rotation and sizes of its marks. nil when it is stretched.
  public var marks: [CGFloat]? { lies.map { [$0.gap, $0.wiggle, $0.turn, $0.rotation, $0.sizes] } } }
extension Scene {
  /// Stretched ones first, then those that repeat. The file's own come before the ones of the app.
  public func brushChoices() -> [BrushChoice] {
    let here = allBrushes(), names = Set(here.map(\.name)), all = here.map { BrushChoice(name: $0.name, id: $0.id, own: nil, scatters: $0.scatters, lies: $0.scatters ? scatter(of: $0.id) : nil) } + OwnBrush.all.enumerated().filter { !names.contains($0.element.name) }.map { BrushChoice(name: $0.element.name, id: nil, own: $0.offset, scatters: $0.element.scatters, lies: $0.element.scatter) }
    return all.filter { !$0.scatters } + all.filter(\.scatters) }
  /// What a line of this size looks like with the brush, for a list: a slight bend from left to right.
  public func picture(of c: BrushChoice, _ z: CGSize) -> CGPath {
    let r = Rough(); if let k = c.own { r.art = Rough.Brush(OwnBrush.all[k].path(k), scatters: c.scatters); r.scatter = OwnBrush.all[k].scatter } else if let g = c.id { r.art = brush(g); if c.scatters { r.scatter = scatter(of: g) } }
    guard r.art != nil else { return CGMutablePath() }; r.brush = c.id ?? 1; r.seed = 5
    let w = z.height * 0.5, a = z.height * 0.28, line = CGMutablePath(); line.move(to: CGPoint(x: w / 2, y: z.height / 2 + a)); line.addCurve(to: CGPoint(x: z.width - w / 2, y: z.height / 2 - a), control1: CGPoint(x: z.width * 0.4, y: z.height / 2 + a), control2: CGPoint(x: z.width * 0.6, y: z.height / 2 - a))
    return r.outline(line, w, cap: .butt, join: .miter, miter: 4) }
  func scatter(of g: GUID) -> Rough.Scatter { byGUID[g].flatMap { try? fields("NodeChange", doc.bytes($0))["scatterStrokeSettings"] }.flatMap { d in try? rough(["scatterStrokeSettings": d])?.scatter } ?? .init() }
}
