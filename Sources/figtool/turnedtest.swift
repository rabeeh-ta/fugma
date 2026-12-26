import Foundation
import CoreGraphics
import FigCodec

/// figtool folder turnedtest : cutting, erasing, building, painting regions, widths, offset and outlining on layers that are turned or mirrored. Whatever is done to a layer that stands straight has to give the same, turned, when it is done in the same places of a turned one.
func turnedTest(_ dir: URL) throws -> Bool {
  setvbuf(stdout, nil, _IOLBF, 0); var ok = 0, bad = 0; func check(_ w: String, _ b: Bool, _ more: @autoclosure () -> String = "") { if b { ok += 1 } else { bad += 1; print("FAIL", w, more()) } }
  try FileManager.default.createDirectory(at: dir, withIntermediateDirectories: true); let u = dir.appendingPathComponent("turned.fig"); defer { try? FileManager.default.removeItem(at: u) }
  try Blank.write(to: u); let g = try Engine(u), s = g.scene, p = try s.page(0); defer { g.stop() }; s.shown = p
  func vector(_ closed: Bool) throws -> Node { let w = CGMutablePath(); w.move(to: CGPoint(x: 0, y: 40)); w.addCurve(to: CGPoint(x: 90, y: 10), control1: CGPoint(x: 20, y: -20), control2: CGPoint(x: 60, y: 60)); w.addLine(to: CGPoint(x: 70, y: 70)); if closed { w.closeSubpath() }; var q = Shape(); q.net = Network(w); return try s.create(Settled(q), in: p) }
  func made(_ kind: String) throws -> Node { var n: Node!; _ = try s.recorded { switch kind { case "STAR": n = try s.create(true, in: p, frame: CGRect(x: 0, y: 0, width: 90, height: 80)); case "closed": n = try vector(true); case "open": n = try vector(false); default: n = try s.create(kind, name: kind, in: p, frame: CGRect(x: 0, y: 0, width: 90, height: 70)) } }
    if n.p.strokes?.isEmpty != false { _ = try s.change([(n, [.paint(.strokes, .add)])]) }; _ = try s.change([(n, [.strokeWeight(4), .paint(.strokes, .color(0, [0, 0, 0, 1]))])]); if kind != "open" { _ = try s.change([(n, [.fill([0.2, 0.4, 1, 1])])]) }; return n }
  /// The colors of the page on a net of places, given for a layer that stands at the origin.
  func seen(_ m: CGAffineTransform) -> [[UInt8]] {
    let area = CGRect(x: -20, y: -20, width: 140, height: 120).applying(m).integral, k: CGFloat = 3, w = Int(area.width * k), h = Int(area.height * k); var d = [UInt8](repeating: 0, count: w * h * 4)
    if let i = g.painter.render(p, area, scale: k) { d.withUnsafeMutableBytes { q in CGContext(data: q.baseAddress, width: w, height: h, bitsPerComponent: 8, bytesPerRow: w * 4, space: CGColorSpace(name: CGColorSpace.sRGB)!, bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue)!.draw(i, in: CGRect(x: 0, y: 0, width: w, height: h)) } }
    var out: [[UInt8]] = []; for y in 0..<58 { for x in 0..<68 { let q = CGPoint(x: -18 + CGFloat(x) * 2 + 0.5, y: -18 + CGFloat(y) * 2 + 0.5).applying(m), a = Int((q.x - area.minX) * k), b = Int((q.y - area.minY) * k); guard a >= 0, b >= 0, a < w, b < h else { out.append([0, 0, 0]); continue }; let o = (b * w + a) * 4; out.append(Array(d[o..<o + 3])) } }; return out }
  func apart(_ a: [[UInt8]], _ b: [[UInt8]]) -> Int { var n = 0; for i in a.indices where i < b.count { for k in 0..<3 where abs(Int(a[i][k]) - Int(b[i][k])) > 90 { n += 1; break } }; return n }
  typealias Work = (Node, (CGPoint) -> CGPoint) throws -> Void
  var work: [(String, Set<String>, Work)] = []; func add(_ w: String, _ k: Set<String>, _ f: @escaping Work) { work.append((w, k, f)) }
  add("cut in two, one half taken away", ["ROUNDED_RECTANGLE", "ELLIPSE", "STAR", "closed", "open"], { n, at in guard let r = try s.cut(n, from: at(CGPoint(x: 50, y: -15)), to: at(CGPoint(x: 38, y: 95))) else { throw Refusal(message: "nothing cut") }; let halves = [r.left, r.loose].compactMap { $0 }, probe = at(CGPoint(x: 8, y: 40)); func far(_ k: Node) -> CGFloat { let b = s.covered(k).boundingBoxOfPath, c = CGPoint(x: b.midX, y: b.midY).applying(k.toPage); return hypot(c.x - probe.x, c.y - probe.y) }; if halves.count == 2 { _ = try s.delete([halves.max { far($0) < far($1) }!]) } else { throw Refusal(message: "one piece") } })
  add("erased", ["ROUNDED_RECTANGLE", "ELLIPSE", "STAR", "closed", "open"], { n, at in guard try s.erase([n], along: [CGPoint(x: -10, y: 20), CGPoint(x: 40, y: 35), CGPoint(x: 60, y: 90)].map(at), Eraser(weight: 12)) != nil else { throw Refusal(message: "nothing erased") } })
  add("a part taken out", ["ROUNDED_RECTANGLE", "ELLIPSE", "STAR", "closed"], { n, at in let t = n.p.transform!, k = try s.duplicate([n], by: .zero).1[0]; _ = try s.change([(k, [.transform(CGAffineTransform(translationX: 25, y: 18).concatenating(t))])]); let l = [n, k], b = Builder(try l.map { (try s.points(of: $0), $0.toPage) }); guard let i = b.part(at: at(CGPoint(x: 48, y: 42))), let r = b.take([i], keep: false) else { throw Refusal(message: "no part there") }; _ = try s.build(l, r) })
  add("a region painted", ["closed", "STAR"], { n, at in _ = n; var q = try s.points(of: n); let all = q.net.regions(q.look); guard let r = all.first, var f = s.looseFill(of: n) else { throw Refusal(message: "no region") }; f = try s.change(f, .color(0, [1, 0, 0, 1])); _ = try s.fill(&q, r, f, of: all, on: n); _ = try s.setPoints(n, Settled(q)) })
  add("widths", ["open", "closed"], { n, at in _ = at; _ = try s.setWidths([(n, [.init(at: 0.1, up: 9, down: 1), .init(at: 0.8, up: 1, down: 7)])]) })
  add("offset", ["closed", "STAR"], { n, at in _ = at; _ = try s.remake(n, .offset(7, round: true)) })
  add("simplified", ["closed"], { n, at in _ = at; _ = try s.remake(n, .simplify(4)) })
  add("flattened", ["ROUNDED_RECTANGLE", "ELLIPSE", "STAR"], { n, at in _ = at; _ = try s.flatten([n]) })
  add("outlined", ["ROUNDED_RECTANGLE", "ELLIPSE", "STAR", "closed", "open"], { n, at in _ = at; _ = try s.outlineStroke([n]) })
  add("a stroke outside", ["ROUNDED_RECTANGLE", "STAR", "closed"], { n, at in _ = at; _ = try s.change([(n, [.look(.side(2)), .strokeWeight(8)])]) })
  add("dashes and a round end", ["open", "closed"], { n, at in _ = at; _ = try s.change([(n, [.look(.dash([9, 6])), .shape(.dashCap(1))])]) })
  add("grown to the right", ["ROUNDED_RECTANGLE", "ELLIPSE", "STAR", "closed", "open"], { n, at in _ = at; let z = n.p.size!; _ = try s.change([(n, [.resize(CGSize(width: z.width * 1.15, height: z.height))])]) })
  let turns: [(String, CGAffineTransform)] = [("turned 30", CGAffineTransform(rotationAngle: .pi / 6)), ("mirrored", CGAffineTransform(scaleX: -1, y: 1)), ("upside down", CGAffineTransform(scaleX: 1, y: -1)), ("mirrored and turned 200", CGAffineTransform(scaleX: -1, y: 1).rotated(by: 3.49))]
  for kind in ["ROUNDED_RECTANGLE", "ELLIPSE", "STAR", "closed", "open"] { for (what, _, f) in work.filter({ $0.1.contains(kind) }) { try autoreleasepool {
    var clear = Step(); clear = try s.recorded { let n = try made(kind), t = n.p.transform ?? .identity; try f(n) { $0 }; _ = t }; let plain = seen(.identity); _ = s.revert(clear, g.archive); let empty = seen(.identity); check("\(what), \(kind): something is there", apart(plain, empty) > 60 || what == "", "\(apart(plain, empty))")
    for (how, turn) in turns { let m = turn.concatenating(CGAffineTransform(translationX: 600, y: 500)); let st = try s.recorded { let n = try made(kind); _ = try s.change([(n, [.transform((n.p.transform ?? .identity).concatenating(m))])]); try f(n) { $0.applying(m) } }
      let d = apart(plain, seen(m)); check("\(what), \(kind) \(how)", d <= 45, "\(d) of \(plain.count) places differ"); _ = s.revert(st, g.archive) } } } }
  print(ok, "passed,", bad, "failed"); return bad == 0
}
