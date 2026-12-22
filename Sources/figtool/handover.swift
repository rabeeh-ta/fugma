import Foundation
import CoreGraphics
import FigCodec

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
  default: return false }
}
func zip2<A, B>(_ a: [A], _ b: [B]) -> [(A, B)] { Array(Swift.zip(a, b)) }
/// Memory this process uses, and the most it has used, in MB.
func memoryUse() -> (now: Int, peak: Int) {
  var i = task_vm_info_data_t(), n = mach_msg_type_number_t(MemoryLayout<task_vm_info_data_t>.size / 4); _ = withUnsafeMutablePointer(to: &i) { $0.withMemoryRebound(to: integer_t.self, capacity: Int(n)) { task_info(mach_task_self_, task_flavor_t(TASK_VM_INFO), $0, &n) } }
  return (Int(i.phys_footprint >> 20), Int(i.ledger_phys_footprint_peak >> 20)) }
