import Foundation
import CoreGraphics
import FigCodec

/// figtool file values name ... : which values a field has in a file and how often, by kind of layer. "effects.type" goes into messages and lists. Says what a design program itself writes.
func fieldValues(_ s: Scene, _ names: [String]) {
  var seen: [String: [String: Int]] = [:]; let tops = Array(Set(names.map { String($0.split(separator: ".")[0]) }))
  func short(_ v: Any) -> String { if let l = v as? [Any] { return "[\(l.count)]" }; if let d = v as? [String: Any] { return "{" + d.keys.sorted().joined(separator: " ") + "}" }; return String("\(v)".prefix(48)) }
  func go(_ v: Any, _ way: ArraySlice<String>, _ f: (String) -> Void) {
    if let l = v as? [Any], !way.isEmpty { for x in l { go(x, way, f) }; return }
    guard let k = way.first else { f(short(v)); return }; if let d = v as? [String: Any] { if let x = d[k] { go(x, way.dropFirst(), f) } else { f("(not there)") } } }
  for i in 0..<s.total() where !s.isGone(i) { guard let d = try? s.fields(i, Set(tops)), !d.isEmpty else { continue }; let kind = s.kind(i)
    for n in names { go(d, n.split(separator: ".").map(String.init)[...]) { v in if v != "(not there)" || d[String(n.split(separator: ".")[0])] != nil { seen["\(n)  \(kind)", default: [:]][v, default: 0] += 1 } } } }
  for (k, l) in seen.sorted(by: { $0.key < $1.key }) { print(k + ": " + l.sorted { $0.value > $1.value }.prefix(14).map { "\($0.key) x\($0.value)" }.joined(separator: ", ")) }
}

/// figtool file dashes x : how much the dashes a file has of its own differ from the ones drawn here, as a part of what is painted. Only numbers are told.
func dashSurvey(_ s: Scene, _ zip: Archive) {
  let eyes = Painter(s, zip); var seen: [String: [Double]] = [:], worst: [(Double, String)] = []
  func painted(_ p: CGPath, _ x: Node, _ r: CGRect, _ k: CGFloat, _ c: CGContext, own: Bool = false) -> [UInt8] {
    c.clear(CGRect(x: 0, y: 0, width: c.width, height: c.height)); c.saveGState(); c.scaleBy(x: k, y: k); c.translateBy(x: -r.minX, y: -r.minY); let z = CGRect(origin: .zero, size: x.p.size ?? .zero)
    if x.p.type != "LINE", !x.isShape, x.p.strokeSide == nil || x.p.strokeSide == 1 { c.clip(to: z) }; c.addPath(p); c.setFillColor(gray: 1, alpha: 1); c.fillPath(using: x.p.sided == true && own && !(x.p.radii ?? []).allSatisfy { $0 <= 0 } ? .evenOdd : .winding); c.restoreGState()
    return Array(UnsafeBufferPointer(start: c.data!.assumingMemoryBound(to: UInt8.self), count: c.bytesPerRow * c.height)) }
  for i in s.pages.indices { guard let page = try? s.page(i) else { continue }
    func go(_ x: Node) { if x.p.type == "INSTANCE" { return }
      if x.p.isDashed, let b = eyes.borders(x) { let r = b.stored.boundingBoxOfPath.insetBy(dx: -4, dy: -4), k = min(4, 1600 / max(r.width, r.height)), type = x.p.type ?? ""
        if let c = CGContext(data: nil, width: max(Int(r.width * k), 1), height: max(Int(r.height * k), 1), bitsPerComponent: 8, bytesPerRow: 0, space: CGColorSpaceCreateDeviceGray(), bitmapInfo: 0) {
          let was = painted(b.stored, x, r, k, c), now = painted(b.own, x, r, k, c, own: true); var off = 0, all = 0; for j in was.indices { off += abs(Int(was[j]) - Int(now[j])); all += Int(was[j]) }
          let d = Double(off) / Double(max(all, 1)), z = x.p.size ?? .zero; seen["\(type) cap \(x.p.strokeCap ?? 0)", default: []].append(d)
          worst.append((d, String(format: "%@ %.1fx%.1f weight %.2f side %d dash %@ cap %d radii %@", type, z.width, z.height, x.p.strokeWeight ?? 0, Int(x.p.strokeSide ?? 9), "\(x.p.dash ?? [])", Int(x.p.strokeCap ?? 0), "\(x.p.radii ?? [])") + (type == "LINE" ? " ends \(s.caps(x.index))" : "") + (x.p.sided == true ? " sides apart \(x.p.sides ?? []) stored \(b.stored.boundingBoxOfPath)" : ""))) } }
      x.children.forEach(go) }
    go(page) }
  for (k, v) in seen.sorted(by: { $0.key < $1.key }) { let l = v.sorted(); print("DASHES", k, "layers", l.count, String(format: "middle %.3f, worst %.3f", l[l.count / 2], l.last!)) }
  for w in worst.sorted(by: { $0.0 > $1.0 }).prefix(14) { print("DASHES", String(format: "%.3f", w.0), w.1) }
}
