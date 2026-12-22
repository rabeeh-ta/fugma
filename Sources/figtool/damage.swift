import Foundation
import CoreGraphics
import ImageIO
import Compression
import FigCodec

// figtool damage <folder>    small files made here, damaged in every way we could think of. Each must be refused or opened: no crash, no hang, no runaway memory.

/// Writes numbers and text the way the format does.
private struct Pen {
  var d: [UInt8] = []
  mutating func n(_ v: Int) { var v = v; repeat { let b = UInt8(v & 127); v >>= 7; d.append(v > 0 ? b | 128 : b) } while v > 0 }
  mutating func s(_ t: String) { d += Array(t.utf8) + [0] }
  mutating func f(_ v: Float) { if v == 0 { d.append(0); return }; let b = v.bitPattern, r = b >> 23 | b << 9; for k in 0..<4 { d.append(UInt8(truncatingIfNeeded: r >> (8 * k))) } }
}
/// A small schema with the same names as real files. Field numbers count from 1 in the order given.
private struct Kit {
  static let enums: [(String, [(String, Int)])] = [("NodeType", [("NONE", 0), ("DOCUMENT", 1), ("CANVAS", 2), ("FRAME", 3), ("INSTANCE", 4), ("SYMBOL", 5), ("TEXT", 6), ("RECTANGLE", 7), ("VECTOR", 8), ("VARIABLE", 9)])]
  static let structs: [(String, [(String, String)])] = [("GUID", [("sessionID", "uint"), ("localID", "uint")]), ("Vector", [("x", "float"), ("y", "float")]), ("Color", [("r", "float"), ("g", "float"), ("b", "float"), ("a", "float")]),
    ("Matrix", [("m00", "float"), ("m01", "float"), ("m02", "float"), ("m10", "float"), ("m11", "float"), ("m12", "float")]), ("ParentIndex", [("guid", "GUID"), ("position", "string")]),
    ("Hollow0", []), ("Hollow1", [("a", "Hollow0"), ("b", "Hollow0")])] + (2..<60).map { k in ("Hollow\(k)", [("a", "Hollow\(k - 1)"), ("b", "Hollow\(k - 1)")]) }
  static let messages: [(String, [(String, String)])] = [
    ("NodeChange", [("guid", "GUID"), ("type", "NodeType"), ("parentIndex", "ParentIndex"), ("name", "string"), ("size", "Vector"), ("transform", "Matrix"), ("fillPaints", "Paint[]"), ("symbolData", "SymbolData"), ("fillGeometry", "Path[]"), ("effects", "Effect[]"), ("textData", "TextData"), ("strokeWeight", "float"), ("strokePaints", "Paint[]"), ("cornerRadius", "float"), ("extra", "Hollow59"), ("derivedTextData", "DerivedTextData"), ("dashPattern", "float[]"), ("opacity", "float"), ("guidPath", "GUIDPath"), ("frameMaskDisabled", "bool")]),
    ("Paint", [("type", "uint"), ("color", "Color"), ("opacity", "float"), ("visible", "bool"), ("image", "Image"), ("transform", "Matrix"), ("imageScaleMode", "uint"), ("originalImageWidth", "uint"), ("scale", "float")]), ("Image", [("hash", "byte[]")]), ("Path", [("windingRule", "uint"), ("commandsBlob", "uint")]),
    ("SymbolData", [("symbolID", "GUID"), ("symbolOverrides", "NodeChange[]"), ("uniformScaleFactor", "float")]), ("Effect", [("type", "uint"), ("color", "Color"), ("offset", "Vector"), ("radius", "float"), ("visible", "bool"), ("spread", "float")]),
    ("TextData", [("characters", "string"), ("styleOverrideTable", "NodeChange[]")]), ("DerivedTextData", [("glyphs", "Glyph[]")]), ("Glyph", [("commandsBlob", "uint"), ("position", "Vector"), ("fontSize", "float"), ("firstCharacter", "uint")]), ("GUIDPath", [("guids", "GUID[]")]),
    ("Blob", [("bytes", "byte[]")]), ("Message", [("nodeChanges", "NodeChange[]"), ("blobs", "Blob[]")])]
  static func field(_ m: String, _ f: String) -> Int { messages.first { $0.0 == m }!.1.firstIndex { $0.0 == f }! + 1 }
  static func schema(_ skip: String = "", more: (inout Pen, Int) -> Int = { _, _ in 0 }) -> [UInt8] {
    let names = enums.map(\.0) + structs.map(\.0) + messages.map(\.0), basic = ["bool": 0, "byte": 1, "int": 2, "uint": 3, "float": 4, "string": 5]
    func type(_ t: String) -> (Int, Bool) { let a = t.hasSuffix("[]"), b = a ? String(t.dropLast(2)) : t; let v = basic[b].map { -1 - $0 } ?? names.firstIndex(of: b)!; return (v < 0 ? (-v * 2 - 1) : v * 2, a) }
    var p = Pen(), body = Pen()
    for e in enums { body.s(e.0 == skip ? "Gone" : e.0); body.d.append(0); body.n(e.1.count); for v in e.1 { body.s(v.0); body.n(0); body.d.append(0); body.n(v.1) } }
    for (kind, list) in [(UInt8(1), structs), (2, messages)] { for m in list { body.s(m.0 == skip ? "Gone" : m.0); body.d.append(kind); body.n(m.1.count); for (i, f) in m.1.enumerated() { let t = type(f.1); body.s(f.0); body.n(t.0); body.d.append(t.1 ? 1 : 0); body.n(i + 1) } } }
    let extra = more(&body, names.count); p.n(names.count + extra); return p.d + body.d }
}
private struct Layer { var id: Int, type: Int, parent: Int, name = "Layer", size: (Float, Float)? = (100, 100), at: [Float] = [1, 0, 0, 0, 1, 0], more: (inout Pen) -> Void = { _ in }
  func write(_ p: inout Pen) {
    p.n(1); p.n(0); p.n(id); p.n(2); p.n(type); if parent >= 0 { p.n(3); p.n(0); p.n(parent); p.s("a\(id)") }; p.n(4); p.s(name)
    if let s = size { p.n(5); p.f(s.0); p.f(s.1) }; p.n(6); for v in at { p.f(v) }; more(&p); p.n(0) } }

private func f(_ n: String) -> Int { Kit.field("NodeChange", n) }
private func fill(_ p: inout Pen, _ color: [Float] = [1, 0, 0, 1], image: [UInt8]? = nil, scale: Float = 1) {
  p.n(f("fillPaints")); p.n(1); p.n(1); p.n(image == nil ? 0 : 5); p.n(2); for v in color { p.f(v) }; p.n(3); p.f(1); p.n(4); p.d.append(1)
  if let h = image { p.n(5); p.n(1); p.n(h.count); p.d += h; p.n(0); p.n(9); p.f(scale) }; p.n(0) }
private func shows(_ symbol: Int) -> (inout Pen) -> Void { { p in p.n(f("symbolData")); p.n(1); p.n(0); p.n(symbol); p.n(0) } }

private func message(_ l: [Layer], blobs: [[UInt8]] = [], count: Int? = nil) -> [UInt8] {
  var p = Pen(); p.n(1); p.n(count ?? l.count); for x in l { x.write(&p) }; p.n(2); p.n(blobs.count); for b in blobs { p.n(1); p.n(b.count); p.d += b; p.n(0) }; p.n(0); return p.d }
private func deflate(_ b: [UInt8]) -> [UInt8] {
  var out = [UInt8](repeating: 0, count: b.count + b.count / 8 + 1024); let n = compression_encode_buffer(&out, out.count, b, b.count, nil, COMPRESSION_ZLIB); return Array(out[..<n]) }
private func canvas(_ schema: [UInt8], _ msg: [UInt8], packed: (Bool, Bool) = (false, false)) -> [UInt8] {
  var o = Array("fig-kiwi".utf8); func u(_ v: Int) { for s in 0..<4 { o.append(UInt8(truncatingIfNeeded: v >> (8 * s))) } }
  let a = packed.0 ? schema : deflate(schema), b = packed.1 ? msg : deflate(msg); u(101); u(a.count); o += a; u(b.count); o += b; return o }
/// A stored archive. Checksums are left out: Tern does not look at them.
private func pack(_ files: [(String, [UInt8])]) -> Data {
  var o = Data(), dir = Data(); func u(_ d: inout Data, _ v: Int, _ n: Int) { for s in 0..<n { d.append(UInt8(truncatingIfNeeded: v >> (8 * s))) } }
  for (name, body) in files { let at = o.count
    func common(_ d: inout Data) { u(&d, 20, 2); u(&d, 0, 2); u(&d, 0, 2); u(&d, 0, 4); u(&d, 0, 4); u(&d, body.count, 4); u(&d, body.count, 4); u(&d, name.utf8.count, 2); u(&d, 0, 2) }
    u(&o, 0x04034b50, 4); common(&o); o.append(Data(name.utf8)); o.append(contentsOf: body)
    u(&dir, 0x02014b50, 4); u(&dir, 20, 2); common(&dir); u(&dir, 0, 2); u(&dir, 0, 2); u(&dir, 0, 2); u(&dir, 0, 4); u(&dir, at, 4); dir.append(Data(name.utf8)) }
  let at = o.count; o.append(dir); u(&o, 0x06054b50, 4); u(&o, 0, 4); u(&o, files.count, 2); u(&o, files.count, 2); u(&o, dir.count, 4); u(&o, at, 4); u(&o, 0, 2); return o }
private func fig(_ msg: [UInt8], _ schema: [UInt8] = Kit.schema(), images: [(String, [UInt8])] = []) -> Data { pack([("canvas.fig", canvas(schema, msg))] + images.map { ("images/" + $0.0, $0.1) }) }

private func memory() -> Int { var i = task_vm_info_data_t(), c = mach_msg_type_number_t(MemoryLayout<task_vm_info_data_t>.size / 4)
  _ = withUnsafeMutablePointer(to: &i) { $0.withMemoryRebound(to: integer_t.self, capacity: Int(c)) { task_info(mach_task_self_, task_flavor_t(TASK_VM_INFO), $0, &c) } }; return Int(i.phys_footprint) >> 20 }

func damage(_ folder: String, _ real: String? = nil) throws -> Never {
  if let real {     // how many layers a sound file needs at once, to choose the limit
    let z = try Archive(URL(fileURLWithPath: real)), s = try Scene(FigDocument(canvas: try z.view("canvas.fig")!)), p = Painter(s, z); var most: [Int] = []
    for n in s.pages.indices { autoreleasepool { s.trim(); if let g = try? s.page(n) { let b = Painter.bounds(g), side = max(b.width, b.height); if side.isFinite, side > 0 { _ = p.render(g, CGRect(x: b.minX, y: b.minY, width: side, height: side), scale: 4000 / side) }; most.append(s.made) } } }
    print("layers built for each page, largest first:", most.sorted(by: >).prefix(8), "memory", memory(), "MB"); exit(0) }
  let dir = URL(fileURLWithPath: folder); try FileManager.default.createDirectory(at: dir, withIntermediateDirectories: true)
  setvbuf(stdout, nil, _IOLBF, 0)
  // A step that takes too long or too much memory ends the test with its name.
  let lock = NSLock(); var name = "", since = Date(), peak = 0
  Thread.detachNewThread { while true { usleep(5000); let m = memory(); lock.lock(); peak = max(peak, m); let n = name, t = Date().timeIntervalSince(since); lock.unlock()
    if t > 20 { print("HANG", n); exit(2) }; if m > 3000 { print("MEMORY", n, m, "MB"); exit(3) } } }
  func begin(_ n: String) { lock.lock(); name = n; since = Date(); peak = memory(); lock.unlock() }
  /// Opens on a thread with as little stack as the app has there, then draws the first pages.
  func open(_ d: Data, at u: URL? = nil) -> String {
    let u = u ?? dir.appendingPathComponent("try.fig"); try! d.write(to: u); var out = "", done = false; let c = NSCondition()
    let t = Thread { let r: String
      do {
        let z = try Archive(u); guard let v = try z.view("canvas.fig") else { throw FigError.badHeader }
        let s = try Scene(FigDocument(canvas: v)), p = Painter(s, z); var layers = 0, late = 0
        let draw = Thread { for n in s.pages.indices.prefix(3) { do { let g = try s.page(n); layers += g.children.count; let b = Painter.bounds(g); _ = p.render(g, CGRect(x: -200, y: -200, width: 1000, height: 1000), scale: 1); if b.width.isFinite, b.width > 0 { _ = p.render(g, CGRect(x: b.minX, y: b.minY, width: b.width, height: b.width), scale: 600 / b.width) } } catch { late += 1 } }; c.lock(); done = true; c.broadcast(); c.unlock() }
        draw.stackSize = 16 << 20; draw.start(); c.lock(); while !done { c.wait() }; c.unlock(); r = "opened, \(s.pages.count) pages, \(layers) layers, \(s.made) built" + (late > 0 ? ", \(late) pages refused" : "")
      } catch { r = "refused: \(error)" }
      c.lock(); out = r; done = true; c.broadcast(); c.unlock() }
    t.stackSize = 512 << 10; t.start(); c.lock(); while out.isEmpty { c.wait() }; c.unlock(); return out }
  var bad = 0
  func check(_ n: String, _ want: String, _ d: Data, keep: Bool = false) {
    begin(n); let was = memory(), r = open(d, at: keep ? dir.appendingPathComponent(n.replacingOccurrences(of: " ", with: "-") + ".fig") : nil), ok = want.isEmpty || r.hasPrefix(want)
    lock.lock(); let took = Date().timeIntervalSince(since), up = peak - was; lock.unlock(); if !ok { bad += 1 }
    print(ok ? "ok   " : "WRONG", n.padding(toLength: 44, withPad: " ", startingAt: 0), String(format: "%6.0f ms %5d MB  ", took * 1000, up), r) }

  let page = [Layer(id: 0, type: 1, parent: -1, name: "Document"), Layer(id: 1, type: 2, parent: 0, name: "Page")]
  func red(_ i: Int, _ p: Int = 1) -> Layer { Layer(id: i, type: 7, parent: p, more: { fill(&$0) }) }
  func one(_ f: @escaping (inout Pen) -> Void) -> [Layer] { page + [Layer(id: 2, type: 7, parent: 1, more: f), red(3)] }
  let good = fig(message(page + [Layer(id: 2, type: 3, parent: 1, size: (400, 300), more: { fill(&$0, [0.9, 0.9, 0.9, 1]) }), red(3, 2)]))
  check("sound file", "opened, 1 pages, 1 layers", good)

  // Cut short, scrambled
  begin("cut at every length"); var opened = 0, refused = 0; for n in 0..<good.count { since = Date(); if open(good.prefix(n)).hasPrefix("opened") { opened += 1 } else { refused += 1 } }; print("ok    cut at every length:", refused, "refused,", opened, "opened"); if opened > 0 { bad += 1 }
  begin("cut inside the canvas"); let raw = canvas(Kit.schema(), message(page + [red(2)])); opened = 0; refused = 0
  for n in 0..<raw.count { since = Date(); if open(pack([("canvas.fig", Array(raw[..<n]))])).hasPrefix("opened") { opened += 1 } else { refused += 1 } }; print("ok    cut inside the canvas:", refused, "refused,", opened, "opened"); if opened > 0 { bad += 1 }
  // The unpacked parts, so that damage gets past the compression.
  let square: [UInt8] = [1, 0, 0, 0, 0, 0, 0, 0, 0, 2, 0, 0, 200, 66, 0, 0, 0, 0, 2, 0, 0, 200, 66, 0, 0, 200, 66, 0]
  let sch = Kit.schema(), msg = message(page + [Layer(id: 2, type: 5, parent: 1, name: "Part"), red(3, 2), Layer(id: 4, type: 4, parent: 1, more: shows(2)), Layer(id: 5, type: 6, parent: 1, more: { p in p.n(f("textData")); p.n(1); p.s("Words"); p.n(2); p.n(1); fill(&p); p.n(0); p.n(0) }),
    Layer(id: 6, type: 8, parent: 1, more: { p in fill(&p); p.n(f("fillGeometry")); p.n(1); p.n(1); p.n(0); p.n(2); p.n(0); p.n(0) })], blobs: [square])
  for (what, body) in [("message", msg), ("schema", sch)] {
    begin("every byte of the \(what)"); opened = 0; refused = 0
    let ways = { (b: UInt8, i: Int) -> [UInt8] in let w = [b ^ 1, b ^ 0x80, 0, 255, b &+ 1]; return what == "schema" ? [w[i % 5]] : w }     // the schema is long, so one way per byte
    for i in body.indices { for v in ways(body[i], i) where v != body[i] { var b = body; b[i] = v; since = Date(); name = "byte \(i) of the \(what) as \(v)"
      if open(what == "schema" ? fig(msg, b) : fig(b)).hasPrefix("opened") { opened += 1 } else { refused += 1 } } }
    print("ok    every byte of the \(what):", refused, "refused,", opened, "opened") }

  // Wrong sizes, huge counts
  check("count far too large", "refused", fig(message(page, count: 1 << 33)), keep: true)
  check("count slightly too large", "refused", fig(message(page + [red(2)], count: 4)))
  check("a list of 4 billion fills", "refused", fig(message(one { p in p.n(f("fillPaints")); p.n(1 << 32) })))
  check("a list of 4 billion glyphs", "refused", fig(message(one { p in p.n(f("derivedTextData")); p.n(1); p.n(1 << 32) })))
  var c = raw; c[12] = 255; c[13] = 255; c[14] = 255; c[15] = 255; check("part longer than the file", "refused", pack([("canvas.fig", c)]))
  func claim(_ size: UInt64) -> [UInt8] { [0x28, 0xb5, 0x2f, 0xfd, 0xe0] + (0..<8).map { UInt8(truncatingIfNeeded: size >> (8 * $0)) } + [1, 0, 0] }
  for (n, s) in [("4 GB", UInt64(4 << 30) - 1), ("1 GB", 1 << 30), ("no size", UInt64.max), ("wrong size", 200)] { check("message claims \(n)", "refused", pack([("canvas.fig", canvas(sch, claim(s), packed: (false, true)))])) }
  check("schema claims 1 GB", "refused", pack([("canvas.fig", canvas(claim(1 << 30), msg, packed: (true, false)))]))
  check("schema unpacks to 100 MB", "refused", pack([("canvas.fig", canvas([UInt8](repeating: 0, count: 100 << 20), msg))]))
  check("message unpacks to 300 MB", "refused", pack([("canvas.fig", canvas(sch, [UInt8](repeating: 0, count: 300 << 20)))]))
  check("huge field numbers in the schema", "refused", fig(msg, Kit.schema(more: { p, _ in for k in 0..<4000 { p.s("M\(k)"); p.d.append(2); p.n(1); p.s("x"); p.n(1); p.d.append(0); p.n(65000) }; return 4000 })), keep: true)
  check("unknown types in the schema", "refused", fig(msg, Kit.schema(more: { p, _ in p.s("M"); p.d.append(2); p.n(1); p.s("x"); p.n(99998); p.d.append(0); p.n(1); return 1 })))
  check("no list of layer types", "refused", fig(msg, Kit.schema("NodeType"))); check("no layers in the schema", "refused", fig(msg, Kit.schema("NodeChange"))); check("no message in the schema", "refused", fig(msg, Kit.schema("Message")))

  // Nesting
  func nested(_ n: Int, _ field: String, _ inner: Int) -> [UInt8] { let a = { () -> [UInt8] in var p = Pen(); p.n(f(field)); p.n(inner); p.n(1); return p.d }(); return message(page + [Layer(id: 2, type: 7, parent: 1, more: { p in for _ in 0..<n { p.d += a }; p.n(0); for _ in 0..<n { p.d += [0, 0] }; p.d.removeLast(1) }), red(3)]) }
  for n in [10, 25, 31, 40, 300, 100_000] { check("changes inside changes, \(n) deep", n < 20 ? "opened" : n > 32 ? "refused" : "", fig(nested(n, "symbolData", 2)), keep: n == 300); check("text styles inside text styles, \(n) deep", n < 20 ? "opened" : n > 32 ? "refused" : "", fig(nested(n, "textData", 2))) }
  check("page with deeply nested styles", "", fig(message([page[0], Layer(id: 1, type: 2, parent: 0, more: { p in for _ in 0..<31 { p.n(f("textData")); p.n(2); p.n(1) }; for _ in 0..<31 { p.d += [0, 0] } })])))
  check("structures that hold nothing, 2^59 times", "opened", fig(message(one { p in p.n(f("extra")) })))
  check("layers 5000 deep", "opened", fig(message(page + (2..<5000).map { red($0, $0 - 1) })))

  // Layers that contain themselves
  func part(_ i: Int) -> Layer { Layer(id: i, type: 5, parent: 1) }
  func copy(_ i: Int, of: Int, _ p: Int) -> Layer { Layer(id: i, type: 4, parent: p, more: shows(of)) }
  var own = page, both = page, double = page
  own.append(part(2)); for i in 3..<7 { own.append(copy(i, of: 2, 2)) }
  both += [part(2), part(3)]; for i in 4..<8 { both.append(copy(i, of: 3 - i % 2, 2 + i % 2)) }
  for k in 0..<40 { let i = 10 + k * 3; double.append(part(i)); if k == 0 { double.append(red(11, 10)) } else { double.append(copy(i + 1, of: i - 3, i)); double.append(copy(i + 2, of: i - 3, i)) } }
  double.append(copy(500, of: 10 + 39 * 3, 1))
  check("component inside itself", "opened", fig(message(own)), keep: true)
  check("two components inside each other", "opened", fig(message(both)))
  check("components doubling 40 times", "opened", fig(message(double)))
  check("layers in a circle", "opened", fig(message(page + [red(2, 3), red(3, 2), red(4)]))); check("page inside its own layer", "opened", fig(message([page[0], Layer(id: 1, type: 2, parent: 2), Layer(id: 2, type: 3, parent: 1), Layer(id: 3, type: 3, parent: 1)])))
  check("every id the same", "", fig(message((0..<50).map { Layer(id: 1, type: $0 == 0 ? 2 : 3, parent: 1) }))); check("no pages", "opened, 0 pages", fig(message([page[0]])), keep: true); check("a component that is not there", "opened", fig(message(page + [Layer(id: 2, type: 4, parent: 1, more: shows(77))])))

  // Numbers
  let dot: [UInt8] = [1, 0, 0, 0, 0, 0, 0, 0, 0, 2, 0, 0, 128, 63, 0, 0, 128, 63]
  for (n, v) in [("not a number", Float.nan), ("endless", .infinity), ("3e38", 3e38), ("-3e38", -3e38), ("1e11", 1e11), ("1e-30", 1e-30)] {
    check("place and size \(n)", "opened", fig(message(page + [Layer(id: 2, type: 7, parent: 1, size: (v, v), at: [1, 0, v, 0, 1, v], more: { fill(&$0) }), Layer(id: 3, type: 7, parent: 1, at: [v, v, 0, v, v, 0], more: { fill(&$0) }), red(4)])), keep: n == "1e11")
    let much: (inout Pen) -> Void = { p in fill(&p, [v, v, v, v]); p.n(f("strokeWeight")); p.f(v); p.n(f("strokePaints")); p.n(1); p.n(1); p.n(0); p.n(2); for _ in 0..<4 { p.f(v) }; p.n(0); p.n(f("cornerRadius")); p.f(v); p.n(f("dashPattern")); p.n(2); p.f(v); p.f(v); p.n(f("opacity")); p.f(v)
      p.n(f("effects")); p.n(4); for t in 0..<4 { p.n(1); p.n(t); p.n(2); for _ in 0..<4 { p.f(1) }; p.n(3); p.f(v); p.f(v); p.n(4); p.f(v); p.n(5); p.d.append(1); p.n(6); p.f(v); p.n(0) } }
    check("strokes, corners, effects \(n)", "opened", fig(message(one(much))))
    let words: (inout Pen) -> Void = { p in fill(&p); p.n(f("derivedTextData")); p.n(1); p.n(1); p.n(1); p.n(0); p.n(2); p.f(v); p.f(v); p.n(3); p.f(v); p.n(0); p.n(0) }
    check("glyphs \(n)", "opened", fig(message(one(words), blobs: [dot]))) }
  check("outline that is not there", "opened", fig(message(one { p in fill(&p); p.n(f("fillGeometry")); p.n(1); p.n(2); p.n(4_000_000_000); p.n(0) })))
  check("outline full of nonsense", "opened", fig(message(one { p in fill(&p); p.n(f("fillGeometry")); p.n(1); p.n(2); p.n(0); p.n(0) }, blobs: [(0..<400).map { UInt8(truncatingIfNeeded: $0 &* 37) }])))
  let dash: (inout Pen) -> Void = { p in p.n(f("strokeWeight")); p.f(1); p.n(f("strokePaints")); p.n(1); p.n(1); p.n(0); p.n(2); for _ in 0..<4 { p.f(1) }; p.n(3); p.f(1); p.n(4); p.d.append(1); p.n(0); p.n(f("dashPattern")); p.n(2); p.f(0.0001); p.f(0.0001) }
  check("a dash of 0.0001 around a large box", "opened", fig(message(page + [Layer(id: 2, type: 7, parent: 1, size: (5000, 5000), more: dash)])))

  // Images
  func png(_ w: Int, _ h: Int) -> [UInt8] { let c = CGContext(data: nil, width: w, height: h, bitsPerComponent: 8, bytesPerRow: 0, space: CGColorSpaceCreateDeviceGray(), bitmapInfo: 0)!; let d = NSMutableData(), o = CGImageDestinationCreateWithData(d, "public.png" as CFString, 1, nil)!; CGImageDestinationAddImage(o, c.makeImage()!, nil); CGImageDestinationFinalize(o); return [UInt8](d as Data) }
  let small = png(64, 64), key: [UInt8] = [0xab, 0xcd], pic = message(one { fill(&$0, image: key) })
  for (n, b) in [("missing", nil), ("empty", []), ("nonsense", (0..<5000).map { UInt8(truncatingIfNeeded: $0 &* 31) }), ("cut short", Array(small.prefix(small.count / 2))), ("only its first bytes", Array(small.prefix(20))), ("sound", small)] as [(String, [UInt8]?)] { check("image \(n)", "opened", fig(pic, images: b.map { [("abcd", $0)] } ?? []), keep: n == "missing") }
  check("image with a name of 1 MB", "opened", fig(message(one { fill(&$0, image: [UInt8](repeating: 7, count: 1 << 20)) })))
  check("image with a name of ../..", "opened", fig(message(one { fill(&$0, image: Array("../../x".utf8)) })))
  begin("making a very large image"); let large = png(30000, 30000); check("image of 30000 x 30000 in \(large.count >> 10) KB", "opened", fig(pic, images: [("abcd", large)]))

  // Archives
  var z = [UInt8](good); let end = z.count - 22; z[end + 16] = 255; z[end + 17] = 255; z[end + 18] = 255; z[end + 19] = 255; check("archive list out of reach", "refused", Data(z))
  z = [UInt8](good); z[end + 10] = 255; z[end + 11] = 255; check("archive claims 65535 files", "refused", Data(z)); check("archive without a design", "refused", pack([("other.txt", [1, 2, 3])]), keep: true); check("archive with an empty design", "refused", pack([("canvas.fig", [])]))
  check("nothing", "refused", Data()); check("only text", "refused", Data(String(repeating: "hello ", count: 20000).utf8)); try? good.prefix(good.count / 2).write(to: dir.appendingPathComponent("cut-short.fig")); try? Data().write(to: dir.appendingPathComponent("empty.fig"))
  print(bad == 0 ? "ALL AS EXPECTED" : "\(bad) WRONG"); exit(bad == 0 ? 0 : 1)
}
