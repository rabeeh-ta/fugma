import CoreGraphics
import Foundation

/// Reads the path language of SVG: every command, large and small, with repeated and glued numbers.
public enum SVGPath {
  public static func read(_ text: String) throws -> CGPath {
    let b = Array(text.utf8), p = CGMutablePath(); var i = 0, now = CGPoint.zero, start = CGPoint.zero, lastCube: CGPoint?, lastQuad: CGPoint?, open = false
    func bad(_ why: String) -> Refusal { Refusal(message: "The path can't be read: \(why) at character \(i + 1)") }
    func gap() { while i < b.count, b[i] == 44 || b[i] <= 32 { i += 1 } }
    func more() -> Bool { gap(); return i < b.count && (b[i] == 43 || b[i] == 45 || b[i] == 46 || (48...57).contains(b[i])) }
    func digits() -> Int { let s = i; while i < b.count, (48...57).contains(b[i]) { i += 1 }; return i - s }
    func number() throws -> CGFloat {
      gap(); let s = i; if i < b.count, b[i] == 43 || b[i] == 45 { i += 1 }
      var n = digits(); if i < b.count, b[i] == 46 { i += 1; n += digits() }; guard n > 0 else { i = s; throw bad("a number is missing") }
      if i < b.count, b[i] == 101 || b[i] == 69 { let e = i; i += 1; if i < b.count, b[i] == 43 || b[i] == 45 { i += 1 }; if digits() == 0 { i = e } }
      guard let v = Double(String(decoding: b[s..<i], as: UTF8.self)), abs(v) < 1e7 else { throw bad("a number is too large") }; return CGFloat(v) }
    /// The two switches of an arc may stand together without a space.
    func flag() throws -> Bool { gap(); guard i < b.count, b[i] == 48 || b[i] == 49 else { throw bad("an arc needs 0 or 1") }; i += 1; return b[i - 1] == 49 }
    func begin() { if !open { p.move(to: now); start = now; open = true } }
    while true {
      gap(); guard i < b.count else { break }
      let c = b[i], small = c >= 97; guard let kind = Character(UnicodeScalar(c)).uppercased().first, "MLHVCSQTAZ".contains(kind) else { throw bad("“\(Character(UnicodeScalar(c)))” is not a command") }
      if now == .zero, p.isEmpty, kind != "M" { throw bad("it has to start with M") }; i += 1
      if kind == "Z" { if open { p.closeSubpath(); open = false }; now = start; lastCube = nil; lastQuad = nil; continue }
      var first = true
      repeat {
        func spot() throws -> CGPoint { let x = try number(), y = try number(); return small ? CGPoint(x: now.x + x, y: now.y + y) : CGPoint(x: x, y: y) }
        var cube: CGPoint?, quad: CGPoint?
        switch kind {
        case "M": let q = try spot(); if first { now = q; start = q; p.move(to: q); open = true } else { begin(); p.addLine(to: q); now = q }
        case "L": let q = try spot(); begin(); p.addLine(to: q); now = q
        case "H": let x = try number(); begin(); now.x = small ? now.x + x : x; p.addLine(to: now)
        case "V": let y = try number(); begin(); now.y = small ? now.y + y : y; p.addLine(to: now)
        case "C", "S":
          let a = kind == "C" ? try spot() : lastCube.map { CGPoint(x: 2 * now.x - $0.x, y: 2 * now.y - $0.y) } ?? now, d = try spot(), q = try spot(); begin(); p.addCurve(to: q, control1: a, control2: d); cube = d; now = q
        case "Q", "T":
          let a = kind == "Q" ? try spot() : lastQuad.map { CGPoint(x: 2 * now.x - $0.x, y: 2 * now.y - $0.y) } ?? now, q = try spot(); begin(); p.addQuadCurve(to: q, control: a); quad = a; now = q
        default:
          let rx = abs(try number()), ry = abs(try number()), turn = try number(), large = try flag(), sweep = try flag(), q = try spot(); begin(); arc(p, now, q, rx, ry, turn * .pi / 180, large, sweep); now = q }
        lastCube = cube; lastQuad = quad; first = false
      } while more()
    }
    guard !p.isEmpty else { throw Refusal(message: "The path is empty") }; return p
  }
  /// An arc between two points as curves of at most a quarter turn, the way the SVG standard works it out.
  private static func arc(_ p: CGMutablePath, _ a: CGPoint, _ b: CGPoint, _ rx: CGFloat, _ ry: CGFloat, _ turn: CGFloat, _ large: Bool, _ sweep: Bool) {
    if a == b { return }; guard rx > 0, ry > 0 else { p.addLine(to: b); return }
    let co = cos(turn), si = sin(turn), hx = (a.x - b.x) / 2, hy = (a.y - b.y) / 2, x = co * hx + si * hy, y = -si * hx + co * hy
    let grow = max(1, sqrt(x * x / (rx * rx) + y * y / (ry * ry))), rx = rx * grow, ry = ry * grow     // too small to reach: as large as it has to be
    let below = rx * rx * y * y + ry * ry * x * x, k = (large == sweep ? -1 : 1) * sqrt(max(0, (rx * rx * ry * ry - below) / below)), cx = k * rx * y / ry, cy = -k * ry * x / rx
    let from = atan2((y - cy) / ry, (x - cx) / rx); var by = atan2((-y - cy) / ry, (-x - cx) / rx) - from
    if sweep, by < 0 { by += 2 * .pi } else if !sweep, by > 0 { by -= 2 * .pi }
    let mx = co * cx - si * cy + (a.x + b.x) / 2, my = si * cx + co * cy + (a.y + b.y) / 2, n = max(1, Int((abs(by) / (.pi / 2) - 1e-6).rounded(.up))), step = by / CGFloat(n), t = 4 / 3 * tan(step / 4)
    func at(_ u: CGFloat, _ v: CGFloat) -> CGPoint { CGPoint(x: mx + co * rx * u - si * ry * v, y: my + si * rx * u + co * ry * v) }
    for i in 0..<n { let s = from + step * CGFloat(i), e = s + step
      p.addCurve(to: i == n - 1 ? b : at(cos(e), sin(e)), control1: at(cos(s) - t * sin(s), sin(s) + t * cos(s)), control2: at(cos(e) + t * sin(e), sin(e) - t * cos(e))) }
  }
}
