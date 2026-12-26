import CoreGraphics

extension Scene {
  /// For tests: the largest width and height as they are written on a layer, where "none" is endless and not 0. Empty when nothing is.
  public func limitsForTests(_ n: Node) -> [CGFloat] {
    guard let d = try? own(n.index)["maxSize"], let v = try? fields("OptionalVector", d)["value"] else { return [] }; var o: [CGFloat] = []
    _ = try? read(v) { r in for _ in 0..<2 { let a = r.pos, x = try r.float(); o.append(x == 0 && r.pos - a > 1 ? .infinity : x) } }; return o }
}
