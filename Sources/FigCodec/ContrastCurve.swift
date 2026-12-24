import Foundation
import CoreGraphics

/// What a colour has to reach: AA or AAA, for small text, large text or graphics.
public struct ContrastRule: Equatable, Sendable {
  public enum Kind: Int, CaseIterable, Sendable { case auto, small, large, graphics
    public var title: String { ["Automatic", "Normal text", "Large text", "Graphics"][rawValue] } }
  public var strict: Bool, kind: Kind
  public init(strict: Bool = false, kind: Kind = .auto) { self.strict = strict; self.kind = kind }
  /// The kind meant for a layer when it is left to us.
  public func settled(_ n: Node?) -> Kind {
    guard kind == .auto else { return kind }; guard let n, n.p.type == "TEXT" else { return .graphics }
    let sizes = (n.p.glyphs ?? []).map(\.size).filter { $0 > 0 }; return Contrast.isLarge(min(n.p.fontSize ?? .infinity, sizes.min() ?? .infinity, 1000), n.p.font.map { $0.count > 1 ? $0[1] : "" } ?? "") ? .large : .small }
  /// Graphics have one level only.
  public func least(_ k: Kind) -> Double { switch k { case .small, .auto: return strict ? 7 : 4.5; case .large: return strict ? 4.5 : 3; case .graphics: return 3 } }
  public func level(_ k: Kind) -> String { strict && k != .graphics ? "AAA" : "AA" }
}

/// Which colours of one hue stand out enough from a background, over the square of saturation (across) and brightness (up).
public struct ContrastField: Equatable, Sendable {
  public let hue: CGFloat, alpha: CGFloat, ground: [CGFloat], least: Double
  public init(hue: CGFloat, alpha: CGFloat = 1, ground: [CGFloat], least: Double) { self.hue = hue; self.alpha = min(max(alpha, 0), 1); self.ground = Array(ground.prefix(3)); self.least = least }

  /// A colour as it looks on the background.
  public static func laid(_ c: [CGFloat], _ alpha: CGFloat, on g: [CGFloat]) -> [CGFloat] { (0..<3).map { c[$0] * alpha + g[$0] * (1 - alpha) } }
  public static func ratio(_ c: [CGFloat], _ alpha: CGFloat, on g: [CGFloat]) -> Double { Contrast.between(laid(c, alpha, on: g).map(Double.init), g.prefix(3).map(Double.init)) }
  /// Cut off like the number people see, so what reads 4.5 passes.
  public func passes(_ c: [CGFloat]) -> Bool { Contrast(Self.ratio(c, alpha, on: ground), large: false).shown >= least }
  public func ratio(_ s: CGFloat, _ b: CGFloat) -> Double { Self.ratio(ColourCode.rgb(hue, s, b), alpha, on: ground) }

  /// At one saturation: up to which brightness colours are dark enough, and from which they are light enough. nil where none is.
  /// Light only grows with brightness, so each side has one border.
  public func borders(_ s: CGFloat) -> (dark: CGFloat?, light: CGFloat?) {
    let g = Contrast.light(ground.map(Double.init)) + 0.05
    func light(_ b: CGFloat) -> Double { Contrast.light(Self.laid(ColourCode.rgb(hue, s, b), alpha, on: ground).map(Double.init)) + 0.05 }
    func border(_ want: Double) -> CGFloat { var lo: CGFloat = 0, hi: CGFloat = 1; for _ in 0..<22 { let m = (lo + hi) / 2; if light(m) < want { lo = m } else { hi = m } }; return (lo + hi) / 2 }
    let down = g / least, up = g * least
    return (light(0) > down ? nil : light(1) <= down ? 1 : border(down), light(1) < up ? nil : light(0) >= up ? 0 : border(up)) }

  /// The lines along which contrast is exactly enough, as saturation and brightness.
  public func curves(_ steps: Int = 64) -> [[CGPoint]] {
    let all = (0...steps).map { i -> (CGFloat, dark: CGFloat?, light: CGFloat?) in let s = CGFloat(i) / CGFloat(steps), b = borders(s); return (s, b.dark, b.light) }
    func runs(_ f: ((CGFloat, dark: CGFloat?, light: CGFloat?)) -> CGFloat?) -> [[CGPoint]] {
      var out: [[CGPoint]] = [], now: [CGPoint] = []; for q in all { if let b = f(q), b > 0, b < 1 { now.append(CGPoint(x: q.0, y: b)) } else if !now.isEmpty { out.append(now); now = [] } }
      if !now.isEmpty { out.append(now) }; return out.filter { $0.count > 1 } }
    return runs(\.dark) + runs(\.light) }

  /// The nearest place in the square that passes, also once it is rounded to a code. nil when this hue has none. A grey stays grey: any colour in it would be one nobody chose.
  public func nearest(_ s: CGFloat, _ b: CGFloat) -> (s: CGFloat, b: CGFloat)? {
    func whole(_ s: CGFloat, _ b: CGFloat) -> Bool { passes(ColourCode.rgb(hue, s, b).map { ($0 * 255).rounded() / 255 }) }
    if whole(s, b) { return (s, b) }; var best: (s: CGFloat, b: CGFloat, d: CGFloat)?
    for i in 0...(s < 0.004 ? 0 : 256) { let x = CGFloat(i) / 256, e = borders(x)
      for (edge, way) in [(e.dark, -1 as CGFloat), (e.light, 1)] { guard let edge else { continue }
        // From the border on, a little further until the rounded code passes as well.
        var y = way < 0 ? min(b, edge) : max(b, edge), n = 0; while !whole(x, y), n < 24 { y += way / 510; n += 1; if y < 0 || y > 1 { break } }
        guard y >= 0, y <= 1, whole(x, y) else { continue }; let d = (x - s) * (x - s) + (y - b) * (y - b); if best == nil || d < best!.d { best = (x, y, d) } } }
    return best.map { ($0.s, $0.b) } }
}

/// What lies behind a layer.
public struct Backdrop: Equatable, Sendable { public let rgb: [CGFloat]
  /// More than one colour, so the most common one is taken.
  public let varies: Bool
  public init(rgb: [CGFloat], varies: Bool) { self.rgb = rgb; self.varies = varies } }
extension Painter {
  /// Draws what lies behind a layer and takes its most common colour. Use a painter of its own, through `Engine.shared`. nil if `pause` ended it.
  public func backdrop(_ n: Node, _ pause: @escaping () -> Bool) -> Backdrop? {
    let own = CGRect(origin: .zero, size: n.p.size ?? .zero), shape = n.p.type == "TEXT" && n.p.glyphs?.isEmpty == false ? letters(n).boundingBoxOfPath : .null
    var box = (shape.isNull || shape.isEmpty ? own : shape).applying(n.toPage); if box.width < 1 { box = box.insetBy(dx: -0.5, dy: 0) }; if box.height < 1 { box = box.insetBy(dx: 0, dy: -0.5) }
    guard box.width.isFinite, box.height.isFinite, box.width > 0, box.height > 0 else { return nil }
    // A few hundred points across are enough to tell, however large the layer is.
    let k = min(240 / max(box.width, box.height), 2); var top = n; while let u = top.parent { top = u }
    var held: Decoded = [:], im: CGImage?
    while true { var j = Job(held: held, pause: pause); j.stop = n; guard let r = pass(top, box, k, j) else { return nil }; if r.missing.isEmpty { im = r.image; break }; held.merge(r.held) { $1 }; held.merge(decode(r.missing)) { $1 } }
    guard let im, let data = im.dataProvider?.data as Data? else { return nil }; var tones: [Int: Int] = [:], all = 0
    data.withUnsafeBytes { p in for y in 0..<im.height { for x in 0..<im.width { let i = y * im.bytesPerRow + x * 4; tones[Int(p[i + 2]) << 16 | Int(p[i + 1]) << 8 | Int(p[i]), default: 0] += 1; all += 1 } } }
    guard let t = tones.max(by: { ($0.value, $1.key) < ($1.value, $0.key) }) else { return nil }
    return Backdrop(rgb: [CGFloat(t.key >> 16) / 255, CGFloat(t.key >> 8 & 255) / 255, CGFloat(t.key & 255) / 255], varies: Double(t.value) < Double(all) * 0.9) }
}
