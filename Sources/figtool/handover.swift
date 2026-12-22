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
  default: return false }
}
/// Memory this process uses, and the most it has used, in MB.
func memoryUse() -> (now: Int, peak: Int) {
  var i = task_vm_info_data_t(), n = mach_msg_type_number_t(MemoryLayout<task_vm_info_data_t>.size / 4); _ = withUnsafeMutablePointer(to: &i) { $0.withMemoryRebound(to: integer_t.self, capacity: Int(n)) { task_info(mach_task_self_, task_flavor_t(TASK_VM_INFO), $0, &n) } }
  return (Int(i.phys_footprint >> 20), Int(i.ledger_phys_footprint_peak >> 20)) }
