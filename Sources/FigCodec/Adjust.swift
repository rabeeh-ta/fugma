import Foundation
import CoreGraphics

/// Changes a picture's colours the way the program that made the file does. Temperature and tint move a colour in Lab, saturation goes as far as the colour has room,
/// contrast and shadows are curves over lightness, and exposure and highlights, which also fade colours to white, come from measured tables.
/// All of it is worked out once for 33 levels of red, green and blue. Pictures then only look their colours up.
final class Adjust: @unchecked Sendable {
  typealias V = SIMD3<Float>
  private static let side = 33, lock = NSLock()
  nonisolated(unsafe) private static var made: [(key: [Float], table: Adjust)] = []
  /// Tint, shadows, highlights, detail, exposure, vignette, temperature, vibrance, contrast, brightness. The last few are kept, for pictures drawn again at another size.
  static func table(_ v: [Float]) -> Adjust {
    lock.lock(); if let t = made.first(where: { $0.key == v })?.table { lock.unlock(); return t }; lock.unlock()
    let t = Adjust(v); lock.lock(); made.append((v, t)); if made.count > 24 { made.removeFirst() }; lock.unlock(); return t
  }
  private var grid: [SIMD4<Float>]
  private init(_ v: [Float]) {
    let n = Self.side, level = (0..<n).map { min(Float($0) * 8, 255) }
    var g = [SIMD4<Float>](repeating: .zero, count: n * n * n)
    g.withUnsafeMutableBufferPointer { o in nonisolated(unsafe) let o = o
      DispatchQueue.concurrentPerform(iterations: n) { r in for y in 0..<n { for b in 0..<n { let q = Self.change(V(level[r], level[y], level[b]), v); o[(r * n + y) * n + b] = SIMD4(q, 0) } } } }
    grid = g
  }

  // MARK: One colour, 0 to 255
  private static func change(_ start: V, _ v: [Float]) -> V {
    var p = start
    if v[8] != 0 || v[6] != 0 || v[0] != 0 { var q = lab(linear(p)); if v[8] != 0 { q.x = curve(q.x, AdjustTable.contrast, v[8]) }; q.y += 30 * v[0]; q.z += 30 * v[6]; p = coded(light(q)) }
    if v[1] != 0 { let l = linear(p), from = lab(l).x, a = back((from + 16) / 116), b = back((curve(from, AdjustTable.shadows, v[1]) + 16) / 116); if a > 1e-6 { p = coded(l * (b / a)) } }
    if v[2] != 0 { p = mixed(p, 8, v[2]) }
    if v[4] != 0 { p = mixed(p, 0, v[4]) }
    if v[7] != 0 { let l = linear(p), y = bright(l); var k = 1 + v[7]
      if v[7] > 0 { var room: Float = 99; for i in 0..<3 where abs(l[i] - y) > 1e-4 { room = min(room, l[i] > y ? (1 - y) / (l[i] - y) : y / (y - l[i])) }; k = min(2, 1 + v[7] * (room - 1)) }
      p = coded(V(repeating: y) + (l - V(repeating: y)) * k) }
    if v[9] != 0 { p += V(repeating: v[9] * 127.5) }
    return p.clamped(lowerBound: .zero, upperBound: V(repeating: 255))
  }
  private static func linear(_ p: V) -> V { V(powf(max(p.x, 0) / 255, 2.2), powf(max(p.y, 0) / 255, 2.2), powf(max(p.z, 0) / 255, 2.2)) }
  private static func coded(_ l: V) -> V { let q = l.clamped(lowerBound: .zero, upperBound: V(repeating: 1)); return V(powf(q.x, 1 / 2.2), powf(q.y, 1 / 2.2), powf(q.z, 1 / 2.2)) * 255 }
  private static func bright(_ l: V) -> Float { (l * V(0.2126, 0.7152, 0.0722)).sum() }
  private static func ahead(_ t: Float) -> Float { t > 0.008856 ? cbrtf(t) : 7.787 * t + 16 / 116 }
  private static func back(_ t: Float) -> Float { t > 0.2069 ? t * t * t : (t - 16 / 116) / 7.787 }
  private static func lab(_ l: V) -> V {
    let x = ahead((l * V(0.4124, 0.3576, 0.1805)).sum() / 0.9505), y = ahead(bright(l)), z = ahead((l * V(0.0193, 0.1192, 0.9505)).sum() / 1.089)
    return V(116 * y - 16, 500 * (x - y), 200 * (y - z))
  }
  private static func light(_ q: V) -> V {
    let y = (q.x + 16) / 116, w = V(back(y + q.y / 500) * 0.9505, back(y), back(y - q.z / 200) * 1.089)
    return V((w * V(3.24063, -1.53721, -0.49863)).sum(), (w * V(-0.96893, 1.87576, 0.04152)).sum(), (w * V(0.05571, -0.20402, 1.05700)).sum())
  }
  /// The two measured strengths around this one, and how far between them. Nothing at all is one of them.
  private static func between(_ steps: [Float], _ s: Float) -> (Int, Float) {
    let s = min(max(s, steps[0]), steps[steps.count - 1]); let i = max(steps.lastIndex { $0 <= s } ?? 0, 0), k = min(i, steps.count - 2); return (k, (s - steps[k]) / (steps[k + 1] - steps[k]))
  }
  private static func curve(_ x: Float, _ c: [(Float, [Float])], _ s: Float) -> Float {
    let (i, t) = between(c.map(\.0), s), g = AdjustTable.greys; var k = 0; while k < g.count - 2, x > g[k + 1] { k += 1 }; let u = min((x - g[k]) / (g[k + 1] - g[k]), 1)
    func at(_ l: [Float]) -> Float { l[k] + (l[k + 1] - l[k]) * u }; return at(c[i].1) * (1 - t) + at(c[i + 1].1) * t
  }
  private static let strengths = Array(AdjustTable.steps[..<4]) + [0] + Array(AdjustTable.steps[4...])
  private static func mixed(_ p: V, _ first: Int, _ s: Float) -> V {
    let (i, t) = between(strengths, s); return measured(p, first, i) * (1 - t) + measured(p, first, i + 1) * t
  }
  private static func measured(_ p: V, _ first: Int, _ k: Int) -> V {
    if k == 4 { return p }
    let chart: Int = first + (k < 4 ? k : k - 1), at = chart * 729; var o = V.zero, n = SIMD3<Int>.zero, u = V.zero
    for a in 0..<3 { let c = min(Int(p[a] / 32), 7), wide: Float = c == 7 ? 31 : 32; n[a] = c; u[a] = min((p[a] - Float(c * 32)) / wide, 1) }
    for m in 0..<8 {
      let r = m & 1, g = m >> 1 & 1, b = m >> 2 & 1
      let x: Float = r == 1 ? u.x : 1 - u.x, y: Float = g == 1 ? u.y : 1 - u.y, z: Float = b == 1 ? u.z : 1 - u.z, w: Float = x * y * z; if w == 0 { continue }
      let row: Int = (n.x + r) * 9 + n.y + g, q: Int = (at + row * 9 + n.z + b) * 3
      let c = V(Float(AdjustTable.mixes[q]), Float(AdjustTable.mixes[q + 1]), Float(AdjustTable.mixes[q + 2])); o += c * w
    }
    return o
  }

  // MARK: A whole picture
  /// Changes pixels in place: blue, green, red and how solid each is, already multiplied by that.
  func apply(_ d: UnsafeMutablePointer<UInt8>, width: Int, height: Int, row: Int) {
    let n = Self.side; nonisolated(unsafe) let d = d
    let cell: [(Int, Float)] = (0..<256).map { let i = min($0 / 8, n - 2); return (i, Float($0 - i * 8) / (i == n - 2 ? 7 : 8)) }
    grid.withUnsafeBufferPointer { g in cell.withUnsafeBufferPointer { cell in nonisolated(unsafe) let g = g, cell = cell
      let bands = max(height / 64, 1)
      DispatchQueue.concurrentPerform(iterations: bands) { band in
        var was: UInt32 = 0, now: UInt32 = 0
        for y in height * band / bands..<height * (band + 1) / bands { var p = d + y * row
          for _ in 0..<width { let a = Int(p[3]); if a > 0 {
            let word = UnsafeRawPointer(p).loadUnaligned(as: UInt32.self)
            // Neighbours are often the same.
            if word != was { was = word
              let (b, z) = cell[a == 255 ? Int(p[0]) : min(Int(p[0]) * 255 / a, 255)], (e, y) = cell[a == 255 ? Int(p[1]) : min(Int(p[1]) * 255 / a, 255)], (r, x) = cell[a == 255 ? Int(p[2]) : min(Int(p[2]) * 255 / a, 255)]
              let i = (r * n + e) * n + b, u = 1 - z, v = 1 - y
              typealias F = SIMD4<Float>; let j = i + n * n
              let n0: F = g[i] * u + g[i + 1] * z, n1: F = g[i + n] * u + g[i + n + 1] * z, f0: F = g[j] * u + g[j + 1] * z, f1: F = g[j + n] * u + g[j + n + 1] * z
              let near: F = n0 * v + n1 * y, far: F = f0 * v + f1 * y
              let mix: F = near * (1 - x) + far * x, solid = Float(a) / 255, q: F = mix * solid + F(repeating: 0.5)
              now = UInt32(q.z) | UInt32(q.y) << 8 | UInt32(q.x) << 16 | UInt32(a) << 24 }
            UnsafeMutableRawPointer(p).storeBytes(of: now, as: UInt32.self) }
            p += 4 } } } } }
  }
}
