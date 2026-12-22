import Foundation
import FigCodec

/// figtool file findcheck words... checks them.
/// figtool file find words... : searches every page. figtool file library : components, styles and variables.
func browse(_ a: [String], _ scene: Scene) {
  func mem() -> Int { var i = task_vm_info_data_t(), n = mach_msg_type_number_t(MemoryLayout<task_vm_info_data_t>.size / 4); _ = withUnsafeMutablePointer(to: &i) { $0.withMemoryRebound(to: integer_t.self, capacity: Int(n)) { task_info(mach_task_self_, task_flavor_t(TASK_VM_INFO), $0, &n) } }; return Int(i.phys_footprint >> 20) }
  let m0 = mem(); var t = Date(); let s = FileSearch(scene); s.prepare(); print("prepared:", ms(t), "memory \(m0) -> \(mem()) MB")
  if a[2] == "findcheck" {   // figtool file findcheck words... : the same counts, worked out slowly another way
    let quick = a[3...].map { q in (s.find(q, first: 0) { true } ?? []).reduce(0) { $0 + $1.total } }; t = Date(); let slow = (try? scene.countSlowly(Array(a[3...]))) ?? []
    for (k, q) in a[3...].enumerated() { print("'\(q)': search \(quick[k]), slow count \(slow.indices.contains(k) ? slow[k] : -1)") }; print("slow count took", ms(t))
  } else if a[2] == "find" {
    for q in a[3...] { t = Date(); let g = s.find(q, first: 0) { true } ?? []; print("'\(q)':", ms(t), g.reduce(0) { $0 + $1.total }, "matches on", g.count, "pages")
      if a.count == 4 { for p in g.prefix(4) { print("  page", p.page, p.total); for h in p.hits.prefix(5) { print("    ", h.kind, s.type(h.node), s.title(h).prefix(60), "| in", s.screen(of: h.node) ?? "-", s.path(h.node).count) } } } }
    print("memory", mem(), "MB")
  } else {
    t = Date(); let c = scene.components(s); print("components:", c.count, "sets:", c.filter { $0.variants > 0 }.count, ms(t)); for x in c.prefix(8) { print("  ", x) }
    t = Date(); let l = scene.library(); print("library:", ms(t), "colours", l.colors.count, "texts", l.texts.count, "effects", l.effects.count)
    for x in l.colors.prefix(4) + l.texts.prefix(6) + l.effects.prefix(4) { print("  ", x.name, x.value) }
    for v in l.variables { print("  set", v.name, "mode", v.mode, v.modes, "items", v.items.count); for x in v.items.prefix(3) { print("     ", x.name, x.value) } }
  }
}
