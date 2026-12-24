import Foundation
import CoreGraphics

/// The colour behind everything on a page.
extension Node {
  /// The colour a page is drawn on. One that is hidden or partly clear lets the plain grey of a page without a colour through.
  public var ground: [CGFloat] {
    let plain: [CGFloat] = [0.9, 0.9, 0.9, 1]; guard let c = p.background, c.count > 2 else { return plain }; let a = c.count > 3 ? min(max(c[3], 0), 1) : 1
    return a >= 1 ? c.prefix(3) + [1] : (0..<3).map { c[$0] * a + plain[$0] * (1 - a) } + [1] }
}
extension Scene {
  static func veiled(_ c: [CGFloat]?, _ k: CGFloat) -> [CGFloat] { let v = c ?? [0.9, 0.9, 0.9, 1]; return v.prefix(3) + [(v.count > 3 ? v[3] : 1) * k] }
  /// A page's colour as the file has it: red, green and blue, how strong it is, and whether it shows.
  public func pageColor(_ page: Node) -> (rgb: [CGFloat], opacity: CGFloat, shown: Bool) {
    let f = (try? fields(page.index, ["backgroundOpacity", "backgroundEnabled"])) ?? [:]
    return (Array((page.p.background ?? [0.9, 0.9, 0.9]).prefix(3)), (f["backgroundOpacity"] as? NSNumber).map { CGFloat($0.doubleValue) } ?? 1, f["backgroundEnabled"] as? Bool ?? true) }
  /// Gives a page a background colour.
  public func setPageColor(_ page: Node, _ c: [CGFloat], opacity: CGFloat = 1, shown: Bool = true) throws {
    guard page.p.type == "CANVAS" else { throw Refusal(message: "That isn't a page") }; if let r = recorder { note(page, r) }
    let o = min(max(opacity, 0), 1), v = [c[0], c[1], c[2], 1]
    try patch(page.index, ["backgroundColor": encoded(v[0], v[1], v[2], 1), "backgroundOpacity": encoded(o), "backgroundEnabled": Data([shown ? 1 : 0])])
    page.p.background = shown && o == 1 ? v : Self.veiled(v, shown ? o : 0); page.dirty() }
}
