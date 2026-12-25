import Foundation
import CoreGraphics
import FigCodec

/// figtool folder pixeltest : the canvas in pixels of the design, as an export at 1x or 2x would look.
func pixelTest(_ dir: URL) throws -> Bool {
  setvbuf(stdout, nil, _IOLBF, 0); var ok = 0, bad = 0; func check(_ w: String, _ b: Bool, _ more: @autoclosure () -> String = "") { if b { ok += 1 } else { bad += 1; print("FAIL", w, more()) } }
  let fm = FileManager.default; try fm.createDirectory(at: dir, withIntermediateDirectories: true); let u = dir.appendingPathComponent("pixels.fig"); defer { try? fm.removeItem(at: u) }
  try Blank.write(to: u); let g = try Engine(u), s = g.scene, p = try s.page(0); defer { g.stop() }; s.shown = p
  _ = try s.recorded { let n = try s.create("ELLIPSE", name: "Round", in: p, frame: CGRect(x: 2, y: 2, width: 12, height: 12)); _ = try s.change([(n, [.paint(.fills, .color(0, [0, 0, 0, 1]))])]) }
  let a = PixelLook.area(CGRect(x: 0.3, y: -0.3, width: 4, height: 4), dots: 1), b = PixelLook.area(CGRect(x: 0.3, y: 0.6, width: 1, height: 1), dots: 2)
  check("from whole pixel to whole pixel", a == CGRect(x: 0, y: -1, width: 5, height: 5), "\(a)"); check("halves at 2x", b == CGRect(x: 0, y: 0.5, width: 1.5, height: 1.5), "\(b)")

  func shot(_ r: CGRect, _ scale: CGFloat, _ w: Wires) -> [UInt8] {
    let done = DispatchSemaphore(value: 0); nonisolated(unsafe) var out: CGImage?; g.tile(p, r, scale: scale, wires: w, live: { true }) { t in if case .final(let i) = t { out = i; done.signal() } }; _ = done.wait(timeout: .now() + 20)
    guard let i = out else { return [] }; var d = [UInt8](repeating: 0, count: i.width * i.height); let c = CGContext(data: &d, width: i.width, height: i.height, bitsPerComponent: 8, bytesPerRow: i.width, space: CGColorSpaceCreateDeviceGray(), bitmapInfo: 0)!; c.interpolationQuality = .none; c.draw(i, in: CGRect(x: 0, y: 0, width: i.width, height: i.height)); return d }
  /// Whether every block of `n` screen pixels has one color, for squares that begin at a whole pixel.
  func blocks(_ d: [UInt8], _ side: Int, _ n: Int) -> Bool { guard d.count == side * side else { return false }; for y in 0..<side { for x in 0..<side where d[y * side + x] != d[(y / n * n) * side + x / n * n] { return false } }; return true }
  let view = CGRect(x: 0, y: 0, width: 16, height: 16), fine = shot(view, 16, []), one = shot(view, 16, .once), two = shot(view, 16, .twice)
  check("drawn", fine.count == 256 * 256 && one.count == fine.count && two.count == fine.count, "\(fine.count) \(one.count) \(two.count)")
  check("sharp without it", !blocks(fine, 256, 8)); check("1x: one color for each point", blocks(one, 256, 16)); check("2x: four for each point", blocks(two, 256, 8) && !blocks(two, 256, 16))
  if fine.count == one.count, one.count == 256 * 256 {
    // Along the middle line, away from the edges of the circle
    var same = true; for x in 64...192 { let a = Int(fine[128 * 256 + x]), b = Int(one[128 * 256 + x]); if abs(a - b) >= 40 { same = false } }; check("in the same place", same)
    let mid = one[128 * 256 + 128], corner = one[2 * 256 + 2]; check("dark in the middle, light in the corner", mid < 20 && corner > 200, "\(mid) \(corner)") }
  // A square that begins between two pixels shows the same ones as its neighbor
  let left = shot(CGRect(x: 0, y: 0, width: 8.25, height: 8), 32, .once), right = shot(CGRect(x: 8.25, y: 0, width: 7.75, height: 8), 32, .once); var fit = left.count == 264 * 256 && right.count == 248 * 256; if fit { for y in 0..<256 { let a = Int(left[y * 264 + 263]), b = Int(right[y * 248]); if abs(a - b) >= 3 { fit = false } } }; check("squares side by side fit", fit, "\(left.count) \(right.count)")
  check("nothing changes when zoomed out", shot(view, 1, []) == shot(view, 1, .once)); check("outlines stay outlines", shot(view, 16, [.on]) != shot(view, 16, [.on, .once]))
  print("pixeltest: \(ok) checks passed, \(bad) failed"); return withExtendedLifetime(g) { bad == 0 } }
