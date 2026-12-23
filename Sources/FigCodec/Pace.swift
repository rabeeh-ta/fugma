import CoreGraphics
import Foundation

/// How a movement runs from 0 to 1.
public struct Pace: Equatable {
  public enum Curve: Equatable { case bezier(CGFloat, CGFloat, CGFloat, CGFloat), spring(mass: CGFloat, stiffness: CGFloat, damping: CGFloat), hold }
  public var curve: Curve, time: Double
  public init(_ c: Curve, _ t: Double) { curve = c; time = t }
  /// The curves by the format's names, with what the format writes beside them.
  public static let curves: [String: [CGFloat]] = ["LINEAR": [0, 0, 1, 1], "IN_CUBIC": [0.42, 0, 1, 1], "EASE_IN": [0.42, 0, 1, 1], "OUT_CUBIC": [0, 0, 0.58, 1], "INOUT_CUBIC": [0.42, 0, 0.58, 1],
    "IN_BACK_CUBIC": [0.3, -0.05, 0.7, -0.5], "OUT_BACK_CUBIC": [0.45, 1.45, 0.8, 1], "INOUT_BACK_CUBIC": [0.7, -0.4, 0.4, 1.4]]
  /// Mass, stiffness, damping and the speed at the start.
  public static let springs: [String: [CGFloat]] = ["GENTLE_SPRING": [1, 100, 15, 0], "SPRING_PRESET_ONE": [1, 300, 20, 0], "SPRING_PRESET_TWO": [1, 600, 15, 0], "SPRING_PRESET_THREE": [1, 80, 20, 0]]
  public static func isSpring(_ name: String) -> Bool { name.contains("SPRING") }

  public init(_ a: Link.Action) {
    time = min(max(a.time, 0), 10); let v = a.bezier
    if a.curve == "HOLD" { curve = .hold; return }
    if Self.isSpring(a.curve) {
      var p = v.count >= 3 && v[0] > 0 && v[1] > 0 && v[2] >= 0 ? v : Self.springs[a.curve] ?? Self.springs["GENTLE_SPRING"]!
      // Older files give only the time: the same swing, stretched to it.
      if v.count < 3, time > 0.01 { let k = CGFloat(Self.rest(p[0], p[1], p[2]) / time); p[1] *= k * k; p[2] *= k }
      curve = .spring(mass: p[0], stiffness: p[1], damping: p[2]); return }
    let c = v.count == 4 ? v : Self.curves[a.curve] ?? Self.curves["OUT_CUBIC"]!
    curve = .bezier(min(max(c[0], 0), 1), c[1], min(max(c[2], 0), 1), c[3]) }

  /// How long a spring takes until it looks still.
  public static func rest(_ m: CGFloat, _ k: CGFloat, _ c: CGFloat) -> Double {
    guard m > 0, k > 0 else { return 0.3 }; let w = sqrt(k / m), z = c / (2 * sqrt(k * m)); guard z > 0.01 else { return 10 }
    if z < 0.999 { return min(Double(-log(0.00071 * sqrt(1 - z * z)) / (z * w)), 10) }
    let p = Pace(.spring(mass: m, stiffness: k, damping: c), 10); var lo = 0.0, hi = 10.0
    for _ in 0..<40 { let t = (lo + hi) / 2; if abs(1 - p.at(t)) > 0.00066 { lo = t } else { hi = t } }; return hi }
  /// The value `t` seconds after the start.
  public func at(_ t: Double) -> CGFloat {
    if t <= 0 { return 0 }; if t >= time { return 1 }
    switch curve {
    case .hold: return 0
    case .spring(let m, let k, let c):
      let w = sqrt(k / m), z = c / (2 * sqrt(k * m)), x = CGFloat(t)
      if z < 0.999 { let d = w * sqrt(1 - z * z); return 1 - exp(-z * w * x) * (cos(d * x) + z * w / d * sin(d * x)) }
      if z < 1.001 { return 1 - exp(-w * x) * (1 + w * x) }
      let r = w * sqrt(z * z - 1), a = -z * w + r, b = -z * w - r; return 1 - (b * exp(a * x) - a * exp(b * x)) / (b - a)
    case .bezier(let x1, let y1, let x2, let y2):
      let x = CGFloat(t / time); func f(_ a: CGFloat, _ b: CGFloat, _ s: CGFloat) -> CGFloat { let q = 1 - s; return 3 * q * q * s * a + 3 * q * s * s * b + s * s * s }
      var lo: CGFloat = 0, hi: CGFloat = 1; for _ in 0..<30 { let s = (lo + hi) / 2; if f(x1, x2, s) < x { lo = s } else { hi = s } }; return f(y1, y2, (lo + hi) / 2) } }
  /// How far it swings past the end, as a share of the way.
  public var over: CGFloat { (0...60).map { at(time * Double($0) / 60) }.map { max($0 - 1, -$0, 0) }.max() ?? 0 }
}
