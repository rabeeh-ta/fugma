import Foundation
import CoreGraphics

/// Checks reading, writing and drawing of vector shapes against what files hold.
public enum NetworkCheck {
  /// How much two outlines differ, as a share of what they cover together. Both are painted small.
  public static func apart(_ a: CGPath, _ ra: CGPathFillRule, _ b: CGPath, _ rb: CGPathFillRule) -> Double {
    let r = a.boundingBoxOfPath.union(b.boundingBoxOfPath); guard !r.isNull, r.width.isFinite, r.height.isFinite, max(r.width, r.height) > 0 else { return a.isEmpty == b.isEmpty ? 0 : 1 }
    let n = 160, k = CGFloat(n - 4) / max(r.width, r.height)
    func paint(_ p: CGPath, _ rule: CGPathFillRule) -> [UInt8] { var d = [UInt8](repeating: 0, count: n * n)
      d.withUnsafeMutableBytes { raw in let c = CGContext(data: raw.baseAddress, width: n, height: n, bitsPerComponent: 8, bytesPerRow: n, space: CGColorSpaceCreateDeviceGray(), bitmapInfo: CGImageAlphaInfo.none.rawValue)!
        c.setFillColor(gray: 1, alpha: 1); c.translateBy(x: 2, y: 2); c.scaleBy(x: k, y: k); c.translateBy(x: -r.minX, y: -r.minY); c.addPath(p); c.fillPath(using: rule) }; return d }
    let x = paint(a, ra), y = paint(b, rb); var off = 0, all = 0; for i in x.indices { off += abs(Int(x[i]) - Int(y[i])); all += max(Int(x[i]), Int(y[i])) }
    return all == 0 ? 0 : Double(off) / Double(all) }

  /// Shows one vector as it is kept, with the outline of its lines from the file and from here.
  public static func show(_ s: Scene, _ zip: Archive, _ i: Int) throws {
    let f = try s.fields("NodeChange", s.doc.bytes(i)), p = try s.load(i), q = try s.fields("VectorData", f["vectorData"] ?? Data([0])); print("#\(i)", "dash", p.dash ?? [], "size", p.size ?? .zero, "unit", q["normalizedSize"].flatMap { try? s.read($0) { try $0.point() } } ?? .zero)
    guard let b = s.number(int: q["vectorNetworkBlob"]), let d = s.doc.outlineBytes(b) else { return }
    if Network(d) == nil { print("bytes", d.withUnsafeBytes { r in stride(from: 0, to: d.count - 3, by: 4).map { let u = r.loadUnaligned(fromByteOffset: $0, as: UInt32.self); return u < 100_000 ? "\(u)" : String(format: "%.2f", Float(bitPattern: u)) } }.joined(separator: " ")) }
    func words(_ p: CGPath?) -> String { var o: [String] = []; p?.applyWithBlock { e in let n = e.pointee.type == .closeSubpath ? 0 : e.pointee.type == .addCurveToPoint ? 3 : e.pointee.type == .addQuadCurveToPoint ? 2 : 1; o.append(["M", "L", "Q", "C", "Z"][Int(e.pointee.type.rawValue)] + (0..<n).map { String(format: "%.2f,%.2f", e.pointee.points[$0].x, e.pointee.points[$0].y) }.joined(separator: " ")) }; return "\(o.count): " + o.prefix(28).joined(separator: " ") }
    guard let h = try s.shape(i) else { return }; let k = h.scale(p.size ?? .zero); print("points", h.net.points.prefix(12).map { "\($0.style):\($0.at.x),\($0.at.y)" }, "pieces", h.net.pieces.prefix(12).map { "\($0.a)-\($0.b)\($0.isStraight ? "" : " \($0.out) \($0.into)")" }, h.look)
    print("file lines", words(p.strokeGeo.map { s.outlines($0) })); print("made lines", words(h.net.stroke(k, h.look))); print("file fill", words(p.fillGeo.map { s.outlines($0) })); print("made fill", words(h.net.fills(k, h.look).first?.path)) }

  /// Hand-drawn lines keep their look when they are resized, and are put back exactly.
  public static func rough(_ s: Scene, _ zip: Archive) throws {
    var all = 0, off = 0, tried = 0, bad = 0
    for i in s.heads.indices where s.kind(i) == "VECTOR" { try autoreleasepool {
      let n = try s.layer(i); guard let g = n.p.strokeGeo, !g.isEmpty, let z = n.p.size, let h = try s.shape(i) else { return }
      let old = s.outlines(g), far = apart(h.net.stroke(h.scale(z), h.look) ?? CGMutablePath(), .winding, old, .winding) > 0.02, is_ = (try s.shape(i))?.look.rough != nil; if is_ { all += 1 } else if far { off += 1; if off < 9 { print("plain but differs #\(i)") } }
      guard is_, tried < 40, z.width > 0, z.height > 0, !n.insideInstance else { return }; tried += 1
      // The line made again has to stay a hand-drawn one: near what it was, and not the plain line.
      guard let st = try? s.change([(n, [.resize(CGSize(width: z.width * 2, height: z.height * 1.5))])]) else { tried -= 1; return }
      let now = s.outlines(n.p.strokeGeo ?? []); if now.isEmpty { bad += 1; print("line lost #\(i)") }
      if let look = try s.shape(i), look.look.rough == nil { bad += 1; print("look lost #\(i)") }
      _ = s.revert(st, zip); if apart(s.outlines(try s.layer(i).p.strokeGeo ?? []), .winding, old, .winding) > 0.001 { bad += 1; print("not put back #\(i)") } } }
    print(all, "hand-drawn,", off, "others differ,", tried, "tried,", bad, "failed") }

  /// Reads every vector of a file, writes it again and draws it, and compares both with the file.
  public static func survey(_ s: Scene, _ zip: Archive, quiet: Bool = false, each: (Double, String) -> Void = { _, _ in }) throws {
    let painter = Painter(s, zip); var sets: [String: (Int, Int)] = [:], trips = 0, off = 0, unread = 0, sizes: [Int] = []
    func note(_ k: String, _ i: Int) { sets[k] = (( sets[k]?.0 ?? 0) + 1, sets[k]?.1 ?? i) }
    var bools: [Int] = []; var fill: [(Double, Int, String)] = [], line: [(Double, Int, String)] = []
    for i in s.heads.indices { try autoreleasepool {
      let type = s.kind(i); guard ["VECTOR", "STAR", "REGULAR_POLYGON", "BOOLEAN_OPERATION", "ELLIPSE"].contains(type) else { return }
      let f = try s.fields("NodeChange", s.doc.bytes(i)), p = try s.load(i)
      if type == "ELLIPSE" { note("ellipse arc \(p.arc.map { $0.isEmpty ? "whole" : "part \($0.count)" } ?? "none") geometry \(p.fillGeo?.count ?? -1)", i); return }
      if type != "VECTOR" { note("\(type) {\(f.keys.sorted().joined(separator: " "))}", i) }
      if type == "BOOLEAN_OPERATION" { bools.append(i); note("operation \(f["booleanOperation"].map { [UInt8]($0) } ?? [])", i); return }
      // Width points: which of its lines they belong to, and how far along. The count of lines says whether that is one line or the whole way.
      if let d = f["variableWidthPoints"], let q = try s.shape(i) { let l = try s.items("VariableWidthPoint", d).map { try s.fields("VariableWidthPoint", $0) }
        note("widths on \(q.net.pieces.count) lines, \(q.net.runs().count) runs, closed \(q.net.runs().first?.closed == true): " + l.map { e in "\(e.keys.sorted().map { $0.prefix(3) }.joined(separator: "+")) line \(e["segmentId"].flatMap { try? s.read($0) { try $0.varint() } } ?? -1) at \(s.number(e["position"]).map { String(format: "%.3f", $0) } ?? "-") up \(s.number(e["ascent"]).map { String(format: "%.3f", $0) } ?? "-") down \(s.number(e["descent"]).map { String(format: "%.3f", $0) } ?? "-")" }.joined(separator: "; "), i)
        // Where its points lie along the whole way, and how far the outline made here is from the one in the file.
        let way = q.net.runs().first.map { r in r.pieces.enumerated().map { k, j in q.net.curve(j, q.scale(p.size ?? .zero), from: r.corners[k]).length } } ?? [], sum = max(way.reduce(0, +), 1e-9); var at: CGFloat = 0
        note("lines \(q.net.pieces.map { [$0.a, $0.b, Int($0.style)] }), in order \(q.net.runs().first?.pieces ?? []), points along the way \(way.map { at += $0; return String(format: "%.3f", at / sum) }), drawn alike \(try s.drawingForTests(s.layer(i)).map { String(format: "%.4f", $0.2) } ?? "-")", i) }
      note("\(type) fills \(p.fillGeo?.count ?? -1) lines \(p.strokeGeo?.count ?? -1) painted \(p.fills?.isEmpty == false) \(p.strokes?.isEmpty == false)", i)
      if type == "VECTOR" { for k in ["cornerRadius", "handleMirroring", "strokeCap", "strokeJoin", "dashPattern", "miterLimit", "vectorOperationVersion", "strokeAlign"] { if let v = f[k] { note("VECTOR \(k) \([UInt8](v.prefix(3)))", i) } } }
      guard let v = f["vectorData"] else { note("\(type) without points", i); return }
      let q = try s.fields("VectorData", v); note("vectorData {\(q.keys.sorted().joined(separator: " "))}", i)
      for e in try s.items("NodeChange", q["styleOverrideTable"]) { note("exception {\(try s.parts("NodeChange", e).map(\.name).joined(separator: " "))}", i) }
      guard let b = try q["vectorNetworkBlob"].map({ try s.read($0) { try $0.varuint() } }), let d = s.doc.outlineBytes(b) else { note("no network", i); return }
      guard let n = Network(d) else { unread += 1; print("unread #\(i)", d.count); return }
      trips += 1; if n.data != d { off += 1 }; sizes.append(n.points.count)
      guard let shape = try s.shape(i) else { note("no shape read", i); return }
      if n.runs().contains(where: { $0.closed && $0.pieces.count > 1 }) { note("closed, regions \(n.areas.isEmpty ? "none" : "named"), painted \(p.fills?.contains(where: \.visible) == true), fill outline \(p.fillGeo?.isEmpty == false)", i) }
      for a in n.areas where a.loops.count > 1 { note("region with \(a.loops.count > 3 ? "many" : "\(a.loops.count)") loops, odd \(a.evenOdd)", i) }
      let used = Set(n.areas.map(\.style)).subtracting([0]); if !used.isEmpty { note("regions with a style, fills \(p.fills?.count ?? 0), outlines \(p.fillGeo?.count ?? 0) of \(n.areas.count)", i) }
      let z = p.size ?? .zero; if abs(z.width - shape.unit.width) > 0.01 || abs(z.height - shape.unit.height) > 0.01 { note("size differs from the points' own", i) }
      let k = shape.scale(z), tag = "#\(i) \(n.points.count)p \(n.pieces.count)s \(n.areas.count)a r\(shape.look.radius) \(shape.look.radii.count) align\(shape.look.align) cap\(shape.look.cap) \(shape.look.caps) join\(shape.look.join) w\(shape.look.weight) closed\(n.runs().allSatisfy(\.closed)) \(Int(z.width))x\(Int(z.height))"
      let mine = n.fills(k, shape.look); if mine.count != p.fillGeo?.count ?? 0 { note("areas \(mine.count > 9 ? "many" : "\(mine.count)") outlines \(p.fillGeo.map { $0.count > 9 ? "many" : "\($0.count)" } ?? "none")", i) }
      let a = CGMutablePath(), c = CGMutablePath(); let there = Set((p.fillGeo ?? []).map(\.style)); for m in mine where p.fills?.isEmpty == false || there.contains(m.style) { a.addPath(m.path) }; for g in p.fillGeo ?? [] { if let x = painter.path(g.blob) { c.addPath(x) } }
      if p.fillGeo?.isEmpty == false { fill.append((apart(a, mine.contains { $0.evenOdd } ? .evenOdd : .winding, c, p.fillGeo?.contains { $0.evenOdd } == true ? .evenOdd : .winding), i, tag)) }
      if let g = p.strokeGeo, !g.isEmpty { let c = CGMutablePath(); for x in g { if let x = painter.path(x.blob) { c.addPath(x) } }; line.append((apart(n.stroke(k, shape.look) ?? CGMutablePath(), .winding, c, .winding), i, tag)) }
    } }
    // Combined shapes are made again from their layers.
    var made: [(Double, Int, String)] = []
    for i in bools { try autoreleasepool { let n = try s.layer(i); guard let z = n.p.size, let g = n.p.fillGeo else { note("combined without outline", i); return }
      let old = s.outlines(g), r = old.boundingBoxOfPath, inner = n.children.reduce(CGRect.null) { $0.union(CGRect(origin: .zero, size: $1.p.size ?? .zero).applying($1.p.transform ?? .identity)) }
      func same(_ a: CGRect, _ b: CGSize) -> Bool { abs(a.minX) < 0.02 && abs(a.minY) < 0.02 && abs(a.width - b.width) < 0.02 && abs(a.height - b.height) < 0.02 }
      note("combined: size is outline's \(same(r, z)), is its layers' \(same(inner, z))", i); note("combined of \(Set(n.children.map { $0.p.type ?? "" }).sorted())", i)
      let tag = "#\(i) \(s.operation(n)) \(n.children.map { "\($0.p.type ?? "")\($0.p.visible == false ? " hidden" : "") \($0.p.fills?.filter(\.visible).count ?? 0)/\($0.p.strokes?.filter(\.visible).count ?? 0)" }.prefix(4))"
      made.append((apart(s.combined(n), .winding, old, .winding), i, tag)) } }
    for l in [fill, line, made] { for x in l { each(x.0, x.2) } }; if quiet { return }
    print("read and written", trips, "different", off, "unread", unread, "points: middle", sizes.sorted()[max(sizes.count / 2, 0)], "most", sizes.max() ?? 0)
    for (n, l) in [("fills", fill), ("lines", line), ("combined", made)] { let v = l.map(\.0).sorted(); guard !v.isEmpty else { continue }; func q(_ x: Double) -> String { String(format: "%.4f", v[min(v.count - 1, Int(Double(v.count) * x))]) }
      print(n, v.count, "apart: middle", q(0.5), "90%", q(0.9), "99%", q(0.99), "most", q(1), "| over 2%:", v.filter { $0 > 0.02 }.count)
      var seen: [String: Int] = [:]; for x in l.sorted(by: { $0.0 > $1.0 }).prefix(400) { let k = x.2.split(separator: " ").dropFirst(4).joined(separator: " ").prefix(60); seen[String(k), default: 0] += 1; if seen[String(k)] == 1, seen.count < 26 { print(String(format: "  %.4f", x.0), x.2) } } }
    for (k, v) in sets.sorted(by: { $0.value.0 > $1.value.0 }).prefix(90) { print(v.0, "first #\(v.1)", k.prefix(900)) }
  }
}
