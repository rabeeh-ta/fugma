import Foundation
import CoreGraphics
import FigCodec

/// Squares of a page that show something, in reading order.
func squares(_ page: Node, _ level: CGFloat) -> [CGRect] {
  let s = 512 / pow(2, level), boxes = page.children.filter { $0.p.visible != false }.map { $0.extent.applying($0.p.transform ?? .identity) }.filter { max(abs($0.minX), abs($0.minY), abs($0.maxX), abs($0.maxY)) < 1e7 }
  var out = Set<[Int]>()
  for b in boxes { for y in Int(floor(b.minY / s))...Int(floor(b.maxY / s)) { for x in Int(floor(b.minX / s))...Int(floor(b.maxX / s)) { out.insert([y, x]); if out.count > 400_000 { return [] } } } }
  return out.sorted { ($0[0], $0[1]) < ($1[0], $1[1]) }.map { CGRect(x: CGFloat($0[1]) * s, y: CGFloat($0[0]) * s, width: s, height: s) }
}
func spreadOut<T>(_ l: [T], _ n: Int) -> [T] { l.count <= n ? l : (0..<n).map { l[$0 * l.count / n] } }
func summary(_ v: [Double]) -> String { let q = v.sorted(); guard !q.isEmpty else { return "nothing" }
  return String(format: "%5d  median %.1f  90%% %.1f  99%% %.1f  worst %.1f  over 5 ms %.1f%%", q.count, q[q.count / 2], q[q.count * 9 / 10], q[q.count * 99 / 100], q.last!, 100 * Double(q.filter { $0 > 5 }.count) / Double(q.count)) }

/// figtool file tilesurvey from to [per level] [out.tsv] : squares spread over every page at seven zoom levels, each drawn twice.
func tileSurvey(_ u: URL, _ a: Int, _ b: Int, _ each: Int, _ out: String?) throws {
  let e = try Engine(u); var first: [Double] = [], again: [Double] = [], slow: [(Double, Double, String)] = [], rows = ""
  for n in a...min(b, e.scene.pages.count - 1) {
    let (page, ids) = try e.sync { e.scene.trim(); e.painter.trim(); return try e.scene.emptyPage(n) }; page.children = ids.compactMap { try? e.scene.layer($0) }
    var f: [Double] = [], g: [Double] = []
    for level in [-3, -1, 0, 1, -2, -4, -5] { for r in autoreleasepool(invoking: { spreadOut(squares(page, CGFloat(level)), each) }) {
      func time() -> Double { let t = Date(); autoreleasepool { _ = e.sync { e.painter.render(page, r.insetBy(dx: -r.width / 512, dy: -r.width / 512), scale: 512 / r.width) } }; return Date().timeIntervalSince(t) * 1000 }
      let x = time(), y = time(); f.append(x); g.append(y); let at = String(format: "page %d level %d at %.0f,%.0f", n, level, r.minX, r.minY); slow.append((x, y, at)); rows += String(format: "%d\t%d\t%.0f\t%.0f\t%.2f\t%.2f\n", n, level, r.minX, r.minY, x, y) } }
    print("page \(n): first \(summary(f))\n        again \(summary(g))  memory \(footprint() >> 20) MB"); first += f; again += g
  }
  print("ALL first \(summary(first))\nALL again \(summary(again))"); for s in slow.sorted(by: { $0.1 > $1.1 }).prefix(14) { print(String(format: "  %.0f / %.0f ms ", s.0, s.1), s.2) }
  if let out { try rows.write(toFile: out, atomically: true, encoding: .utf8) }
}

/// figtool file screens from to [per page] : whole windows of squares through the app's queue, at places spread over each page: a rough picture, then sharp, then the same again.
func screenSurvey(_ u: URL, _ a: Int, _ b: Int, _ each: Int) throws {
  let e = try Engine(u); var all: [String: [Double]] = [:]; var slow: [(Double, String)] = []
  for n in a...min(b, e.scene.pages.count - 1) {
    let (page, ids) = try e.sync { e.scene.trim(); e.painter.trim(); return try e.scene.emptyPage(n) }; page.children = ids.compactMap { try? e.scene.layer($0) }
    var mine: [String: [Double]] = [:]
    for zoom: CGFloat in [0.31, 1, 0.12] { let v = CGSize(width: 1320 / zoom, height: 800 / zoom), level = CanvasLevel.level(zoom * 2)
      for spot in spreadOut(squares(page, CGFloat(level)), each) {
        let r = CGRect(x: spot.midX - v.width / 2, y: spot.midY - v.height / 2, width: v.width, height: v.height)
        func keys(_ s: CGFloat) -> [CGRect] { (Int(floor(r.minY / s))...Int(floor(r.maxY / s))).flatMap { y in (Int(floor(r.minX / s))...Int(floor(r.maxX / s))).map { CGRect(x: CGFloat($0) * s, y: CGFloat(y) * s, width: s, height: s) } } }
        func go(_ l: [CGRect]) -> Double { let t = Date(), g = DispatchGroup()
          for k in l { g.enter(); e.tile(page, k.insetBy(dx: -k.width / 512, dy: -k.width / 512), scale: 512 / k.width, live: { true }) { if case .draft = $0 { return }; g.leave() } }
          g.wait(); return Date().timeIntervalSince(t) * 1000 }
        let s = CanvasLevel.size(level); for (what, l) in [("rough", keys(CanvasLevel.size(level - CanvasLevel.rough))), ("sharp first", keys(s)), ("sharp again", keys(s))] { let t = go(l); mine[what, default: []].append(t); slow.append((t, "\(what) page \(n) zoom \(zoom) at \(Int(r.midX)),\(Int(r.midY)), \(l.count) squares")) } } }
    print("page \(n)", mine.sorted { $0.key < $1.key }.map { k, v in let q = v.sorted(); return String(format: "%@ median %.0f worst %.0f", k, q[q.count / 2], q.last!) }.joined(separator: " | "), "| \(footprint() >> 20) MB"); all.merge(mine) { $0 + $1 }
  }
  for (k, v) in all.sorted(by: { $0.key < $1.key }) { print("ALL", k, summary(v)) }
  for k in ["rough", "sharp first", "sharp again"] { for s in slow.filter({ $0.1.hasPrefix(k) }).sorted(by: { $0.0 > $1.0 }).prefix(6) { print(String(format: "  %.0f ms", s.0), s.1) } }
}
