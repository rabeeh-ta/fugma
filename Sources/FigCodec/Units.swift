import Foundation
import CoreGraphics

extension Specs {
  /// What lengths are counted in, and how many units of the canvas go into one: 1 rem is 16 px unless a page says something else.
  public struct Unit: Equatable, Sendable {
    public let name: String; public var per: CGFloat
    public init(_ n: String, _ p: CGFloat? = nil) { name = n; let least = p ?? Self.usual(n); per = n != "px" && least.isFinite && least >= 0.01 && least <= 10_000 ? least : Self.usual(n) }
    public static func usual(_ n: String) -> CGFloat { n == "rem" ? 16 : 1 }
    /// A pixel is a pixel. Everything else can be told how large it is.
    public var scales: Bool { name != "px" } }
}
extension Specs.Code {
  /// The units a language has, the usual one first. Android writes text in sp and everything else in dp.
  public var units: [String] { switch self { case .css: ["px", "rem"]; case .swiftUI, .uiKit: ["pt", "px"]; case .compose, .xml: ["dp", "px"] } }
}
extension Specs {
  /// Code in units of someone's choice.
  public func code(_ c: Code, in u: Unit) -> String { var s = self; s.unit = u; return s.code(c) }
  /// A length as it stands in a list or on the canvas. Only units that aren't the usual ones are named, as everything is a pixel otherwise.
  public static func length(_ v: CGFloat, _ u: Unit?) -> String { guard let u, u.name == "rem" || u.per != 1 else { return num(v) }; return measure(v, u) + " " + u.name }
  /// The number alone. A rem is large, so it takes more decimals to say the same.
  static func measure(_ v: CGFloat, _ u: Unit) -> String { let x = v / u.per; if u.name != "rem" { return num(x) }; let r = (Double(x) * 10_000).rounded() / 10_000; return !r.isFinite ? "0" : r == r.rounded() && abs(r) < 1e15 ? String(Int(r)) : String(r) }
}
