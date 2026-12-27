import Foundation
import CoreGraphics
import ImageIO
import FigCodec

/// What the tests for components have in common: a file to work in, layers told as text, and every change checked with undo.
final class PartsKit {
  private(set) var ok = 0, bad = 0; let name: String, dir: URL, g: Engine, s: Scene, p: Node
  /// The format of empty designs, where it isn't the newest.
  nonisolated(unsafe) static var format = ProcessInfo.processInfo.environment["PARTS_FORMAT"].flatMap { UInt32($0) }
  /// `from`: a design to work in, instead of an empty one.
  init(_ name: String, _ dir: URL, from: URL? = nil) throws {
    setvbuf(stdout, nil, _IOLBF, 0); self.name = name; self.dir = dir; try FileManager.default.createDirectory(at: dir, withIntermediateDirectories: true); let u = dir.appendingPathComponent("in.fig"); if let from { try? FileManager.default.removeItem(at: u); try FileManager.default.copyItem(at: from, to: u) } else { try Blank.write(to: u); if let v = Self.format { try PartsCheck.format(u, v) } }; g = try Engine(u); s = g.scene; p = try s.page(0); s.shown = p }
  func check(_ w: String, _ b: Bool, _ more: @autoclosure () -> String = "") { if b { ok += 1 } else { bad += 1; print("FAIL", w, more()) } }
  func refused(_ w: String, _ f: () throws -> Void) { do { try f(); check(w + ": refused", false) } catch { check(w, error is Refusal, "\(error)") } }
  static func text(_ n: Node, _ e: Scene, _ d: Int = 0) -> String {
    func r(_ v: CGFloat) -> String { let x = (v * 100).rounded() / 100; return x == x.rounded() ? String(Int(x)) : "\(x)" }
    let z = n.p.size ?? .zero, t = n.p.transform ?? .identity, copy = n.p.type == "INSTANCE", main = copy ? e.component(of: n) : nil
    func say(_ v: Scene.Value) -> String { if case .component(let i) = v { return "component " + e.title(i) }; return "\(v)" }      // records get other numbers when a file is opened again
    let props = copy ? e.properties(n).map { "\($0.name):\($0.value.map { say($0) } ?? "-")\($0.changed ? "*" : "")" } : n.p.type == "SYMBOL" || e.isVariantSet(n) ? e.mainProperties(n).map { "\($0.name)(\($0.value.map { "\($0)" } ?? "-"))\($0.links)" } : []
    return String(repeating: " ", count: d) + "\(n.p.type ?? "") '\(n.p.name ?? "")' \(n.p.text ?? "") \(r(t.tx)),\(r(t.ty)) \(r(z.width))x\(r(z.height)) \(n.p.fills?.first?.color.map(r) ?? []) \(n.p.strokeWeight.map(r) ?? "") \(n.p.dash.map { $0.map(r).joined(separator: "/") } ?? "") \((n.p.effects ?? []).map { "\($0.type):\(r($0.radius))/\(r($0.spread))/\(r($0.offset.x))/\(r($0.offset.y))" }.joined(separator: ",")) \(n.p.opacity.map(r) ?? "") \(main.map { e.componentName($0) + "/" + e.title($0) } ?? "")\(props)\(e.isVariantSet(n) ? e.variantGrid(n).map { "\($0.name)\($0.values)" } : [])\n" + n.children.map { text($0, e, d + 1) }.joined() }
  var now: String { PartsKit.text(p, s) }
  /// A change does something, is written as it is shown, and one undo brings all of it back.
  func whole(_ w: String, _ f: () throws -> Step) throws {
    let was = now, st = try f(), new = now, wrote = try PartsKit.text(s.page(0), s); check(w + ": changes something", new != was); check(w + ": as written", wrote == new, "\n" + PartsKit.apart(wrote, new))
    let back = s.revert(st, g.archive), old = now; check(w + ": one undo", old == was, "\n" + PartsKit.apart(old, was)); _ = s.revert(back, g.archive); check(w + ": done again", now == new, "\n" + PartsKit.apart(now, new)) }
  static func apart(_ a: String, _ b: String) -> String { let x = a.split(separator: "\n"), y = b.split(separator: "\n"); 
    func line(_ l: [Substring], _ i: Int) -> String? { i < l.count ? String(l[i]) : nil }
    let off = (0..<max(x.count, y.count)).filter { i in guard let p = line(x, i), let q = line(y, i) else { return true }; return p != q }
    return off.prefix(4).map { i -> String in "  - \(line(x, i) ?? "nothing")\n  + \(line(y, i) ?? "nothing")" }.joined(separator: "\n") }
  func make(_ t: String, _ name: String, _ r: (Int, Int, Int, Int), in q: Node? = nil) throws -> Node { var n: Node!; _ = try s.recorded { n = try s.create(t, name: name, in: q ?? p, frame: CGRect(x: r.0, y: r.1, width: r.2, height: r.3)) }; return n }
  func words(_ t: String, _ name: String, in q: Node, at c: CGPoint = CGPoint(x: 8, y: 8), size: CGFloat = 14) throws -> Node { var m = TextModel(); m.base.size = size; m.autoSize = 1; m.replace(0..<0, with: t, style: 0); var n: Node!; _ = try s.recorded { n = try s.createText(m, in: q, at: c); _ = try s.change([(n, [.rename(name)])]) }; return n }
  func say(_ t: String, _ n: Node) throws -> Step { try s.changeText(n) { var m = try $0.textModel(n); m.replace(0..<m.chars.count, with: t, style: 0); try $0.write(n, m) } }
  /// The picture as the canvas draws it, as bytes.
  static func picture(_ g: Engine, _ page: Node, _ r: CGRect, scale: CGFloat = 1) -> Data {
    let done = DispatchSemaphore(value: 0); nonisolated(unsafe) var out: CGImage?; g.tile(page, r, scale: scale, live: { true }) { t in if case .final(let i) = t { out = i; done.signal() } }; _ = done.wait(timeout: .now() + 20)
    guard let i = out else { return Data() }; let c = CGContext(data: nil, width: i.width, height: i.height, bitsPerComponent: 8, bytesPerRow: i.width * 4, space: CGColorSpace(name: CGColorSpace.sRGB)!, bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue)!; c.draw(i, in: CGRect(x: 0, y: 0, width: i.width, height: i.height)); return Data(bytes: c.data!, count: i.width * i.height * 4) }
  func picture(_ r: CGRect, scale: CGFloat = 1) -> Data { PartsKit.picture(g, p, r, scale: scale) }
  /// For looking at what a test found different: a picture as a file. `wide`: how many dots a row has.
  static func save(_ d: Data, _ wide: Int, _ u: URL) {
    guard wide > 0, d.count >= wide * 4 else { return }; var d = d; let tall = d.count / wide / 4
    let im = d.withUnsafeMutableBytes { CGContext(data: $0.baseAddress, width: wide, height: tall, bitsPerComponent: 8, bytesPerRow: wide * 4, space: CGColorSpace(name: CGColorSpace.sRGB)!, bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue)?.makeImage() }
    if let im, let t = CGImageDestinationCreateWithURL(u as CFURL, "public.png" as CFString, 1, nil) { CGImageDestinationAddImage(t, im, nil); CGImageDestinationFinalize(t) } }
  /// How many bytes of two pictures are further apart than `by`.
  static func differs(_ a: Data, _ b: Data, by: Int = 24) -> Int { a.count != b.count ? max(a.count, b.count) : Swift.zip(a, b).reduce(0) { $0 + (abs(Int($1.0) - Int($1.1)) > by ? 1 : 0) } }
  /// Writes the file, opens it again and compares the layers and the picture.
  /// `slots`: what is in a slot has another number in the file that was written, so that isn't compared.
  func again(_ r: CGRect, slots: Bool = false, _ more: (Engine, Node) throws -> Void = { _, _ in }) throws {
    let v = dir.appendingPathComponent("out.fig"), t = now, seen = picture(r); try s.export(from: g.archive, to: v); let e = try Engine(v), q = try e.scene.page(0); e.scene.shown = q
    func bare(_ s: String) -> String { slots ? s.replacingOccurrences(of: #"component\(\d+\)"#, with: "component", options: .regularExpression) : s }
    // Modes are met while the page is read. The window then brings it up to date, and so does this.
    _ = PartsKit.text(q, e.scene); if e.scene.modes.on { try e.scene.rebuild(q) }
    let u = PartsKit.text(q, e.scene); check("written and opened again", bare(u) == bare(t), "\n" + PartsKit.apart(u, t)); let d = PartsKit.differs(seen, PartsKit.picture(e, q, r)); check("the picture after opening again", d == 0 && !seen.isEmpty, "\(d)"); try more(e, q); e.stop() }
  func end() -> Bool { if let f = ProcessInfo.processInfo.environment["KEEP"] { try? s.export(from: g.archive, to: URL(fileURLWithPath: f)) }     // for looking at it with other tools
    return finish() }
  private func finish() -> Bool { withExtendedLifetime(g) { g.stop() }; for x in ["in.fig", "out.fig"] { try? FileManager.default.removeItem(at: dir.appendingPathComponent(x)) }; print("\(name): \(ok) ok, \(bad) bad"); return bad == 0 }
}
