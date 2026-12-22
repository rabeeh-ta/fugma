import Foundation
import CoreGraphics
import FigCodec
import ImageIO

/// Checks for looking at designs, handing them over and keeping work safe.
func handover(_ a: [String], _ zip: Archive, _ scene: Scene) throws -> Bool {
  switch a[2] {
  case "specs":       // figtool file specs page [out-folder] : reads every layer on a page, inside copies too, and writes its code
    let page = try scene.page(Int(a[3])!); var all = 0, inside = 0, worst = 0.0, named = 0, kinds: [String: Int] = [:], swift: [String] = [], picked: [String: Specs] = [:]
    func go(_ n: Node) throws {
      for k in n.children { let t = Date(), s = try scene.specs(k); worst = max(worst, -t.timeIntervalSinceNow); all += 1; if s.inside { inside += 1 }; if !s.bound.isEmpty || (s.fills + s.strokes).contains(where: { $0.token != nil }) || s.words?.style != nil || s.effectStyle != nil { named += 1 }
        kinds[s.type, default: 0] += 1; for c in Specs.Code.allCases { let q = s.code(c); if q.isEmpty || q.contains("nan") && !s.name.contains("nan") && s.words?.text.contains("nan") != true { print("BAD", s.name, q) } }
        let key = "\(s.type)\(s.inside)\(s.stack?.axis ?? 0)\(s.fills.map(\.kind))\(s.shades.map(\.type))\(s.strokes.count)\(s.strokeAlign)\(Set(s.radii).count)\(s.words?.style != nil)"; if picked[key] == nil { picked[key] = s; if swift.count < 400 { swift.append(s.code(.swiftUI)) } }
        if all < 60_000 { try go(k) } } }
    try go(page)
    print("layers read:", all, "| inside copies:", inside, "| with a style or variable:", named, "| slowest:", String(format: "%.2f ms", worst * 1000), "|", kinds)
    if a.count > 4 { let d = URL(fileURLWithPath: a[4]); try FileManager.default.createDirectory(at: d, withIntermediateDirectories: true)
      try ("import SwiftUI\n" + swift.enumerated().map { "@available(macOS 15, *) struct V\($0): View { var body: some View {\n\($1)\n} }" }.joined(separator: "\n")).write(to: d.appendingPathComponent("all.swift"), atomically: true, encoding: .utf8)
      try picked.values.map { s in Specs.Code.allCases.map { s.code($0) }.joined(separator: "\n\n") }.joined(separator: "\n\n==========\n\n").write(to: d.appendingPathComponent("codes.txt"), atomically: true, encoding: .utf8); print("different kinds of layer:", picked.count) }
    return true
  case "exporttest":  // figtool file exporttest node out.fig : memory and time of one export, before anything else is read
    let i = Int(a[3])!, n = try scene.layer(i), out = URL(fileURLWithPath: a[4]); try scene.edit(n, .opacity(0.5)); try scene.edit(n, .rename("Exported")); let before = memoryUse(), t = Date()
    try scene.export(from: zip, to: out); let took = -t.timeIntervalSinceNow, after = memoryUse()
    print(String(format: "export: %.2f s | memory in use before %d MB, highest %d MB, after %d MB", took, before.now, after.peak, after.now))
    return true
  case "savetest":    // figtool file savetest page out-folder [other.fig] : change, save as it goes, stop without tidying up, open again, restore, compare
    let dir = URL(fileURLWithPath: a[4]), design = URL(fileURLWithPath: a[1]).resolvingSymlinksInPath(); SavedWork.folder = dir.appendingPathComponent("work"); try? FileManager.default.removeItem(at: SavedWork.folder); try FileManager.default.createDirectory(at: dir, withIntermediateDirectories: true)
    var work: SavedWork? = SavedWork(design, zip); setvbuf(stdout, nil, _IOLBF, 0); let page = try scene.page(Int(a[3])!); var slow = 0.0
    func screens(_ n: Node) -> [Node] { n.children.flatMap { $0.p.type == "SECTION" ? screens($0) : [$0] } }
    let kids = screens(page).filter { scene.canCopy($0) && $0.p.type == "FRAME" }; print("screens:", kids.count); guard kids.count > 2 else { print("needs three screens"); return true }
    func save(_ what: String) throws { let t = Date(), n = try work!.save(scene.doc.changes, images: zip.added); slow = max(slow, -t.timeIntervalSinceNow); print("  \(what): \(n) bytes") }
    try scene.edit(kids[0], .rename("Saved name")); try save("rename")
    _ = try scene.create("ELLIPSE", name: "Saved oval", in: page, frame: CGRect(x: 5, y: 6, width: 70, height: 80)); try save("new layer")
    let c = try scene.duplicate(kids[1], offset: CGPoint(x: 9, y: 9)); try save("copy with contents")
    _ = try scene.reorder(kids[0], up: true, all: true); try save("to front")
    _ = try scene.remove(kids[2]); try save("delete")
    _ = try scene.createText(TextModel(), in: page, at: CGPoint(x: 3, y: 4)); try save("new text")
    if let f = kids.first(where: { scene.obstacle(into: $0) == nil && $0.p.type == "FRAME" && !$0.isGroup && $0 !== kids[2] }), let m = try? scene.move([c], into: f, at: 0) { _ = m; try save("into a frame") }
    try save("nothing new")
    if a.count > 5 { let z = try Archive(URL(fileURLWithPath: a[5])), s2 = try Scene(FigDocument(canvas: z.view("canvas.fig")!)); var from: Node?, held: Node?
      for i in s2.pages.indices { let q = try s2.page(i); if let k = screens(q).first(where: { k in func has(_ n: Node, _ d: Int) -> Bool { (n.p.fills ?? []).contains { $0.image != nil } || d < 4 && n.children.contains { has($0, d + 1) } }; return k.p.type == "FRAME" && s2.canCopy(k) && has(k, 0) }) { from = k; held = q; break } }
      if let from, held != nil { _ = try scene.paste(try s2.parcel(s2.copied([from]), z), into: page, above: nil, zip) { $0 }; try save("pasted from another file, \(zip.added.count) images") } }
    let first = dir.appendingPathComponent("direct.fig"), second = dir.appendingPathComponent("restored.fig"); try scene.export(from: zip, to: first)
    let file = work!.file; print("offered while still open:", SavedWork.find(design, zip).count); work = nil      // as after a crash: nothing was cleaned up
    let h = try FileHandle(forWritingTo: file); try h.seekToEnd(); try h.write(contentsOf: Data([9, 0, 0, 0, 1, 2, 3, 4, 5])); try h.close()     // and the last write was cut short
    let z = try Archive(design), s = try Scene(FigDocument(canvas: z.view("canvas.fig")!)), l = SavedWork.find(design, z); print("found:", l.count, "fits:", l.first?.fits ?? false, "layers:", l.first?.layers ?? 0, "kept a copy of the original:", l.first?.original != nil)
    let t = Date(); try s.restore(l[0], z); print(String(format: "restored in %.1f ms", -t.timeIntervalSinceNow * 1000)); try s.export(from: z, to: second)
    var told = 0
    func same(_ a: Node, _ b: Node, _ up: String) -> Bool {
      let ok = a.p.name == b.p.name && "\(String(describing: a.p.size))" == "\(String(describing: b.p.size))" && a.p.transform == b.p.transform && a.p.text == b.p.text && a.children.count == b.children.count
      if !ok, told < 5 { told += 1; print("   differs at", up, a.p.type ?? "", "#\(a.index) #\(b.index)", a.p.name == b.p.name, a.p.size ?? .zero, b.p.size ?? .zero, a.p.transform == b.p.transform, a.children.count, b.children.count) }
      return ok && zip2(a.children, b.children).allSatisfy { same($0, $1, up + "/\(a.p.type ?? "")") } }
    let again = try s.page(Int(a[3])!), z3 = try Archive(first), s3 = try Scene(FigDocument(canvas: z3.view("canvas.fig")!)), third = try s3.page(Int(a[3])!)
    print("restored page same as the live one:", same(again, page, "")); print("restored page same as the export opened again:", same(again, third, "")); print("live page same as the export opened again:", same(page, third, ""))
    print("exports identical:", try Data(contentsOf: first) == Data(contentsOf: second)); var w2: SavedWork? = try SavedWork(l[0]); print("carrying on writes:", try w2!.save(s.doc.changes, images: z.added), "bytes")
    _ = try s.create("ELLIPSE", name: "After", in: again, frame: CGRect(x: 0, y: 0, width: 9, height: 9)); let ids = s.heads.map(\.guid).filter { $0 != 0 }; print("ids stay unique:", Set(ids).count == ids.count, "| one more:", try w2!.save(s.doc.changes, images: z.added), "bytes")
    let other = try Archive(first); w2 = nil; print("another version of the file: found", SavedWork.find(design, other).count, "fits:", SavedWork.find(design, other).first?.fits ?? true); w2 = try SavedWork(l[0]); w2!.discard(); print("left after discarding:", try FileManager.default.contentsOfDirectory(atPath: SavedWork.folder.path).count, String(format: "| slowest save %.1f ms", slow * 1000))
    return true
  case "settings":    // figtool file settings : export settings, guides and grids kept in the file
    var kinds: [String: Int] = [:], shown = 0; let want: Set<String> = ["exportSettings", "guides", "layoutGrids", "exportContentsOnly", "exportBackgroundDisabled"]
    for i in 0..<scene.heads.count { let f = (try? scene.fields(i, want)) ?? [:]; for (k, v) in f { if let l = v as? [Any], l.isEmpty { continue }; kinds["\(k) on \(scene.heads[i].type)", default: 0] += 1; if k != "guides" || shown < 8, kinds["\(k) on \(scene.heads[i].type)"]! < 4 { shown += 1; print("#\(i)", k, "\(v)".replacingOccurrences(of: "\n", with: " ").prefix(500)) } } }
    print(kinds); return true
  case "outtest":     // figtool file outtest page out-folder [every] : exports screens in every format, draws the PDF again and compares it with the PNG
    let dir = URL(fileURLWithPath: a[4]); try FileManager.default.createDirectory(at: dir, withIntermediateDirectories: true); let page = try scene.page(Int(a[3])!), every = a.count > 5 ? Int(a[5])! : 1, p = Painter(scene, zip)
    func screens(_ n: Node) -> [Node] { n.children.flatMap { $0.p.type == "SECTION" ? screens($0) : [$0] } }
    let l = screens(page).filter { $0.p.visible != false && min($0.p.size?.width ?? 0, $0.p.size?.height ?? 0) > 8 && max($0.p.size!.width, $0.p.size!.height) < 5000 }.enumerated().filter { $0.offset % every == 0 }.map(\.element); var worst: [(Double, String)] = [], pics: [String: Int] = [:], odd: [String: Int] = [:]
    for (i, n) in l.enumerated() { try autoreleasepool {
      let name = String(format: "%03d", i); var took: [Double] = []
      func make(_ f: ExportSpec.Format) throws -> Exported { let t = Date(), e = try p.export(n, ExportSpec(f)); took.append(-t.timeIntervalSinceNow * 1000); try e.data.write(to: dir.appendingPathComponent(name + "." + f.ending)); return e }
      let png = try make(.png), svg = try make(.svg), pdf = try make(.pdf); _ = try make(.jpg); pics.merge(svg.pictures) { $0 + $1 }; odd.merge(svg.different) { $0 + $1 }
      let q = CGPDFDocument(CGDataProvider(data: pdf.data as CFData)!)!.page(at: 1)!, w = Int(png.size.width), h = Int(png.size.height)
      let c = CGContext(data: nil, width: w, height: h, bitsPerComponent: 8, bytesPerRow: 0, space: CGColorSpace(name: CGColorSpace.sRGB)!, bitmapInfo: CGImageAlphaInfo.premultipliedFirst.rawValue | CGBitmapInfo.byteOrder32Little.rawValue)!; c.drawPDFPage(q)
      let was = CGImageSourceCreateImageAtIndex(CGImageSourceCreateWithData(png.data as CFData, nil)!, 0, nil), d = farApart(was, c.makeImage())
      worst.append((d.map { Double($0.0) } ?? 1, name + " " + (n.p.name ?? ""))); print(name, w, h, "ms", took.map { Int($0) }, "KB", png.data.count / 1024, svg.data.count / 1024, pdf.data.count / 1024, "pdf difference", d.map { "\($0)" } ?? "size", svg.pictures, svg.different) } }
    print("worst:", worst.sorted { $0.0 > $1.0 }.prefix(5)); print("pictures:", pics, "different:", odd); return true
  case "outone":      // figtool file outone node out-folder : one layer in every format, with times and memory
    let dir = URL(fileURLWithPath: a[4]), n = try scene.layer(Int(a[3])!), p = Painter(scene, zip); try FileManager.default.createDirectory(at: dir, withIntermediateDirectories: true)
    for f in ExportSpec.Format.allCases { let t = Date(), e = try p.export(n, ExportSpec(f)); try e.data.write(to: dir.appendingPathComponent("one." + f.ending)); print(f.rawValue, String(format: "%.2f s", -t.timeIntervalSinceNow), e.data.count / 1024, "KB", e.size, e.pictures, e.different, "memory peak", memoryUse().peak, "MB") }
    return true
  case "outcheck":    // figtool file outcheck out-folder : made-up layers with the paints and effects that are hardest to keep
    let dir = URL(fileURLWithPath: a[3]); try FileManager.default.createDirectory(at: dir, withIntermediateDirectories: true); let page = try scene.page(0), p = Painter(scene, zip)
    let sheet = try scene.create("FRAME", name: "Sheet", in: page, frame: CGRect(x: 90_000, y: 90_000, width: 640, height: 480)); var white = Paint.plain; white.color = [1, 0.97, 0.94, 1]; sheet.p.fills = [white]
    func paint(_ t: Int, _ s: [([CGFloat], CGFloat)], _ m: CGAffineTransform = .identity, _ blend: Int = 1, _ o: CGFloat = 1) -> Paint { var q = Paint.plain; q.type = t; q.stops = s; q.transform = m; q.blend = blend; q.opacity = o; if t == 0 { q.color = s[0].0 }; return q }
    let red: [CGFloat] = [0.9, 0.1, 0.2, 1], clear: [CGFloat] = [0.9, 0.1, 0.2, 0], blue: [CGFloat] = [0.1, 0.3, 0.9, 1], half: [CGFloat] = [0, 0, 0, 0.3], turn = CGAffineTransform(a: 0, b: 1, c: -1, d: 0, tx: 1, ty: 0)
    let list: [(String, [Paint], [Effect], CGFloat, Int)] = [
      ("fade across", [paint(1, [(red, 0), (clear, 1)])], [], 1, 1), ("fade down", [paint(1, [(clear, 0.2), (blue, 0.8)], turn)], [], 1, 1), ("even fade", [paint(1, [(half, 0), (half, 1)])], [], 1, 1), ("radial", [paint(2, [(red, 0), (blue, 1)])], [], 1, 1), ("radial fade", [paint(2, [(blue, 0), (clear, 1)])], [], 1, 1),
      ("angular", [paint(3, [(red, 0), (blue, 1)])], [], 1, 1), ("diamond", [paint(4, [(red, 0), (blue, 1)])], [], 1, 1), ("multiply", [paint(0, [(blue, 0)])], [], 1, 3), ("lighter", [paint(0, [([0, 0, 0, 1], 0)])], [], 1, 8), ("see-through", [paint(0, [(red, 0)]), paint(1, [(blue, 0), (red, 1)], turn, 1, 0.4)], [], 0.5, 1),
      ("shadow", [paint(0, [(blue, 0)])], [{ var e = Effect.plain; e.type = 1; e.radius = 14; e.offset = CGPoint(x: 0, y: 6); e.color = [0, 0, 0, 0.5]; return e }()], 1, 1), ("inner", [paint(0, [([1, 1, 1, 1], 0)])], [{ var e = Effect.plain; e.type = 0; e.radius = 10; e.offset = CGPoint(x: 3, y: 3); e.color = [0, 0, 0, 0.6]; return e }()], 1, 1),
      ("blur", [paint(0, [(red, 0)])], [{ var e = Effect.plain; e.type = 2; e.radius = 12; return e }()], 1, 1), ("glass", [paint(0, [([1, 1, 1, 0.3], 0)])], [{ var e = Effect.plain; e.type = 3; e.radius = 12; return e }()], 1, 1), ("turned", [paint(1, [(red, 0), (blue, 1)])], [], 1, 1)]
    for (i, l) in list.enumerated() { let n = try scene.create(i % 2 == 0 ? "ROUNDED_RECTANGLE" : "ELLIPSE", name: l.0, in: sheet, frame: CGRect(x: 20 + i % 5 * 122, y: 20 + i / 5 * 150, width: 100, height: 110)); n.p.fills = l.1; n.p.effects = l.2; n.p.opacity = l.3; n.p.blend = l.4; n.p.radii = [18, 4, 30, 0]; if l.0 == "turned" { n.p.transform = n.p.transform!.rotated(by: 0.3) }; n.dirty() }
    for k in [1, 2] as [CGFloat] { let png = try p.export(sheet, ExportSpec(.png, .times(k))), pdf = try p.export(sheet, ExportSpec(.pdf, .times(k))), svg = try p.export(sheet, ExportSpec(.svg, .times(k))); for (e, d) in [("png", png), ("pdf", pdf), ("svg", svg)] { try d.data.write(to: dir.appendingPathComponent("sheet\(Int(k)).\(e)")) }; print("size", png.size, "PDF pictures", pdf.pictures, "different", pdf.different, "| SVG pictures", svg.pictures, "different", svg.different) }
    let wide = try p.export(sheet, ExportSpec(.png, .width(1000))), tall = try p.export(sheet, ExportSpec(.jpg, .height(120))); print("1000 wide:", wide.size, "120 high:", tall.size); do { _ = try p.export(sheet, ExportSpec(.png, .times(60))); print("BAD: too large was made") } catch { print("too large:", (error as? ExportProblem)?.message ?? "\(error)") }
    return true
  default: return false }
}
func zip2<A, B>(_ a: [A], _ b: [B]) -> [(A, B)] { Array(Swift.zip(a, b)) }
/// Memory this process uses, and the most it has used, in MB.
func memoryUse() -> (now: Int, peak: Int) {
  var i = task_vm_info_data_t(), n = mach_msg_type_number_t(MemoryLayout<task_vm_info_data_t>.size / 4); _ = withUnsafeMutablePointer(to: &i) { $0.withMemoryRebound(to: integer_t.self, capacity: Int(n)) { task_info(mach_task_self_, task_flavor_t(TASK_VM_INFO), $0, &n) } }
  return (Int(i.phys_footprint >> 20), Int(i.ledger_phys_footprint_peak >> 20)) }
/// Average difference of two pictures over white, and the share of pixels that are clearly different. nil when the sizes differ.
func farApart(_ a: CGImage?, _ b: CGImage?) -> (Double, Double)? {
  guard let a, let b, a.width == b.width, a.height == b.height else { return nil }
  func bytes(_ i: CGImage) -> [UInt8] {
    var d = [UInt8](repeating: 0, count: i.width * i.height * 4); let r = CGRect(x: 0, y: 0, width: i.width, height: i.height)
    d.withUnsafeMutableBytes { let c = CGContext(data: $0.baseAddress, width: i.width, height: i.height, bitsPerComponent: 8, bytesPerRow: i.width * 4, space: CGColorSpace(name: CGColorSpace.sRGB)!, bitmapInfo: CGImageAlphaInfo.noneSkipLast.rawValue)!
      c.setFillColor(CGColor(gray: 1, alpha: 1)); c.fill(r); c.draw(i, in: r) }
    return d }
  let x = bytes(a), y = bytes(b); var sum = 0, far = 0
  for i in stride(from: 0, to: x.count, by: 4) { let d = max(abs(Int(x[i]) - Int(y[i])), abs(Int(x[i + 1]) - Int(y[i + 1])), abs(Int(x[i + 2]) - Int(y[i + 2]))); sum += d; if d > 64 { far += 1 } }
  let n = Double(x.count / 4); return ((Double(sum) / n / 255 * 1e5).rounded() / 1e5, (Double(far) / n * 1e5).rounded() / 1e5)
}
