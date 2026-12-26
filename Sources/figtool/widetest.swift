import Foundation
import CoreGraphics
import FigCodec

/// figtool folder widetest : colors written as color(srgb …), color(display-p3 …), oklab() and oklch(), as a code field reads them, and a layer that takes one.
func wideTest(_ dir: URL) throws -> Bool {
  let x = try PaintLab(dir, "wide")
  func eight(_ s: String) -> String { ColourCode.parse(s).map { ColourCode.hex($0.rgb) + ($0.alpha.map { String(format: " %.2f", $0) } ?? "") } ?? "none" }
  /// Within one step of eight bits.
  func close(_ s: String, _ hex: String, _ alpha: CGFloat? = nil) { let f = ColourCode.parse(s), t = ColourCode.parse(hex)!.rgb; x.check(s, f != nil && Swift.zip(f!.rgb, t).allSatisfy { abs($0 - $1) < 1.6 / 255 } && f!.alpha.map { Int(($0 * 1000).rounded()) } == alpha.map { Int(($0 * 1000).rounded()) }, "\(eight(s)) not \(hex)") }
  func no(_ s: String) { x.check("“\(s)” is no color", ColourCode.parse(s) == nil, eight(s)) }

  // The corners of sRGB, whose OKLCH and OKLAB values are published with CSS Color 4.
  close("oklch(0.628 0.2577 29.23)", "FF0000"); close("oklch(86.644% 0.29483 142.495)", "00FF00"); close("oklch(0.45201 0.31321 264.052)", "0000FF"); close("oklch(1 0 0)", "FFFFFF"); close("oklch(0% 0 none)", "000000"); close("oklch(0.5999 0 0)", "808080")
  close("oklab(0.62796 0.22486 0.12585)", "FF0000"); close("oklab(0.86644 -0.23389 0.1795)", "00FF00"); close("oklab(0.45201 -0.03246 -0.31153)", "0000FF"); close("oklab(100% none none)", "FFFFFF"); close("oklab(0.62796 56.215% 31.4625%)", "FF0000")
  // Turned hues, other units, shares of 0.4, and more color than there is.
  close("oklch(0.628 0.2577 389.23deg)", "FF0000"); close("oklch(0.628 0.2577 -330.77)", "FF0000"); close("oklch(0.628 64.425% 0.0811944turn)", "FF0000"); close("oklch(0.628 0.2577 0.510160rad)", "FF0000"); close("oklch(1.4 -2 90)", "FFFFFF")
  x.check("more color than sRGB has stays a color", ColourCode.parse("oklch(0.7 0.4 150)").map { $0.rgb.allSatisfy { (0...1).contains($0) } } == true)
  // sRGB and Display P3 as numbers from 0 to 1.
  close("color(srgb 1 0.4 0)", "FF6600"); close("color(srgb 100% 40% 0%)", "FF6600"); close("color(srgb 1.5 -0.2 none)", "FF0000"); close("color(display-p3 1 1 1)", "FFFFFF"); close("color(display-p3 0.5 0.5 0.5)", "808080"); close("color(display-p3 1 0 0)", "FF0000"); close("color(display-p3 0.9175 0.2003 0.1386)", "FF0000")
  close("color(display-p3 0.4 0.6 0.8)", "559BD1"); close("color(display-p3 40% 60% 80%)", "559BD1"); close("color(display-p3 0 1 0)", "00FF00")
  // The system converts the same way.
  let p3 = CGColorSpace(name: CGColorSpace.displayP3)!, to = CGColorSpace(name: CGColorSpace.sRGB)!; var far: CGFloat = 0
  for i in 0..<125 { let c = [i % 5, i / 5 % 5, i / 25].map { CGFloat($0) / 4 }, m = CGColor(colorSpace: p3, components: c + [1])!.converted(to: to, intent: .defaultIntent, options: nil)!.components!, f = ColourCode.parse("color(display-p3 \(c[0]) \(c[1]) \(c[2]))")!; far = max(far, Swift.zip(m, f.rgb).map { abs(min(max($0, 0), 1) - $1) }.max()!) }
  x.check("as the system does it", far < 0.006, "\(far)")
  // Opacity, and how it may be typed.
  close("color(display-p3 1 1 1 / 0.5)", "FFFFFF", 0.5); close("color(srgb 0 0 0 / 25%)", "000000", 0.25); close("oklch(1 0 0/40%)", "FFFFFF", 0.4); close("oklab(0 0 0 / none)", "000000", 0); close("  OKLCH( 62.8%  0.2577  29.23 / 1.7 ) ; ", "FF0000", 1); close("color(srgb 1 0 0) 30%", "FF0000", 0.3); close("color(srgb 0.12345678901 0.98765432101 0.55555555555 / 0.33333333333)", "1FFC8E", 0.333)
  for s in ["color(1 0 0)", "color(rec2020 1 0 0)", "color(srgb 1 0)", "color(srgb 1 0 0 0)", "color(srgb 1 0 0 /)", "color(srgb 1 0 0 / 1 / 1)", "oklch(1 0)", "oklch(a b c)", "oklab()", "oklch(0.5 0.1 10px)", "color(srgb 1 0 nan)", "color(srgb inf 0 0)", "oklch 1 0 0", "oklch(1 0 0", "lab(50 10 10)", "color()"] { no(s) }
  // As CSS the opacity is always said, as RGB only when there is one.
  for (c, k, want) in [([1, 0.4, 0], 1, "rgba(255, 102, 0, 1)"), ([1, 0.4, 0], 0.5, "rgba(255, 102, 0, 0.5)")] as [([CGFloat], CGFloat, String)] { x.check("CSS of an opacity of \(k)", ColourCode.text(c, k, .css) == want, ColourCode.text(c, k, .css)) }
  x.check("RGB without one", ColourCode.text([1, 0.4, 0], 1, .rgb) == "rgb(255, 102, 0)")
  // What was there before reads as before.
  close("rgb(255 102 0)", "FF6600"); close("hsla(0, 100%, 50%, .5)", "FF0000", 0.5); close("#2a6", "22AA66"); close("tomato", "FF6347")

  // On a layer, back and forth, saved and opened again. The note of how a color was typed is left to files that have it.
  func look(_ n: Node) -> String { (n.p.fills ?? []).map { p in ColourCode.hex(p.color) + String(format: " %.2f", p.opacity) }.joined(separator: ", ") }
  let n = try x.box(CGRect(x: 0, y: 0, width: 60, height: 60), [1, 1, 1]), c = ColourCode.parse("oklch(0.7 0.15 200 / 60%)")!
  try x.whole("a layer takes it", n, look) { try x.s.change([(n, [.paint(.fills, .color(0, c.rgb)), .paint(.fills, .opacity(0, c.alpha!))])]) }; let was = look(n), seen = x.shot(n.pageFrame).at(30, 30)
  let under = x.shot(CGRect(x: 200, y: 200, width: 4, height: 4)).at(1, 1)
  x.check("and shows it, over the ground", (0..<3).allSatisfy { abs(Double(seen[$0]) - (Double(c.rgb[$0]) * 0.6 * 255 + Double(under[$0]) * 0.4)) < 1.6 }, "\(seen) \(under) \(c.rgb)")
  try x.again { _, p in x.check("kept", p.children.first.map(look) == was, p.children.first.map(look) ?? "gone") }
  return x.done("widetest") }
