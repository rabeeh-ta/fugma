import Foundation
import CoreGraphics
import FigCodec

/// Runs a look at `picks` as the window does, and tells whether anything in `view` is drawn in another way.
private func looked(_ g: Engine, _ p: Node, _ picks: [GUID: GUID], _ view: CGRect) -> Bool { sight(g, p, picks, view).changed > 0 }
private func sight(_ g: Engine, _ p: Node, _ picks: [GUID: GUID], _ view: CGRect, _ only: [Node]? = nil) -> InView {
  g.sync { g.scene.modes.show(picks) }; let r = Relook(g, p, nodes: only, view: view); r.compares = true; var end = false; r.done = { end = true }; r.start()
  let until = Date().addingTimeInterval(60); while !end, Date() < until { RunLoop.main.run(mode: .default, before: Date().addingTimeInterval(0.01)) }; if !end { print("FAIL the look didn't end"); exit(1) }; return r.sight }
private let everywhere = CGRect(x: -1e7, y: -1e7, width: 2e7, height: 2e7)

/// figtool folder modeusetest : on which pages another mode makes a difference, what is said where it makes none, and the colours of a selection in another mode
func modeUseTest(_ dir: URL) throws {
  var ok = 0, bad = 0; func check(_ w: String, _ b: Bool, _ more: @autoclosure () -> String = "") { if b { ok += 1 } else { bad += 1; print("FAIL", w, more()) } }
  try FileManager.default.createDirectory(at: dir, withIntermediateDirectories: true); let u = dir.appendingPathComponent("modeuse-\(UUID().uuidString).fig"); defer { try? FileManager.default.removeItem(at: u) }; try Blank.write(to: u); let g = try Engine(u), s = g.scene, m = s.modes; defer { g.stop() }
  check("a file without variables", ModeUse.read(g).sets.isEmpty)
  _ = try s.addPage("Second", at: 1); _ = try s.addPage("Third", at: 2); let p = try s.pages.indices.map { try s.page($0) }; s.shown = p[0]
  let own = try m.addSet("Own", modes: ["Light"]).1, theme = try m.addSet("Theme", modes: ["Light", "Dark"]).1, size = try m.addSet("Size", modes: ["Small", "Large"]).1, modes = m.modes(of: theme)
  let t = try m.add([.init("ground", .color, [.color([1, 1, 1, 1]), .color([0, 0, 0, 1])]), .init("same", .color, [.color([1, 0, 0, 1]), .color([1, 0, 0, 1])])], to: theme).1, o = try m.add([.init("ink", .color, [.color([0, 0, 1, 1])]), .init("through", .color, [.link(t[0])])], to: own).1
  _ = try m.add([.init("gap", .number, [.number(1), .number(2)])], to: size)
  func box(_ q: Node, _ x: CGFloat, _ v: GUID) throws -> Node { s.shown = q; let n = try s.create("FRAME", name: "Box", in: q, frame: CGRect(x: x, y: 0, width: 50, height: 50)); _ = try s.edit(n, .paint(.fills, .follow(0, v))); return n }
  let first = try box(p[0], 0, o[0]); var use = ModeUse.read(g); check("no page follows several modes", use.sets.isEmpty, "\(use.pages)"); check("what is said", use.words("Dark", [theme], on: p[0].index) == "Nothing on this page has a Dark version. The colours here have one mode, Light.", use.words("Dark", [theme], on: p[0].index))
  check("no colours", use.words("Evening", [theme], on: p[1].index) == "Nothing on this page has an Evening version. The colours here don’t follow variables.", use.words("Evening", [theme], on: p[1].index))
  _ = try box(p[0], 100, t[1]); check("another mode of the same colour is none", ModeUse.read(g).sets.isEmpty); check("and nothing is drawn in another way", !looked(g, p[0], [theme: modes[1].id], everywhere)); _ = looked(g, p[0], [:], everywhere)
  // A component on one page, in another one, shown on a third page.
  let inner = try box(p[1], 0, t[0]); let main = try s.makeComponent([inner]).1; let shell = try s.create("FRAME", name: "Shell", in: p[1], frame: CGRect(x: 200, y: 0, width: 300, height: 100)); _ = try s.placeCopy(of: main.index, in: shell, at: CGPoint(x: 250, y: 50)); let outer = try s.makeComponent([shell]).1
  use = ModeUse.read(g); check("where the component is", use.sets == [theme] && use.pages[p[1].index]?.turns == [theme] && use.pages[p[2].index]?.turns.isEmpty == true && use.pages[p[0].index]?.turns.isEmpty == true, "\(use.pages)")
  s.shown = p[2]; let copy = try s.placeCopy(of: outer.index, in: p[2], at: CGPoint(x: 150, y: 50)).1; use = ModeUse.read(g); check("a copy two components deep", use.pages[p[2].index]?.turns == [theme], "\(use.pages)"); check("the other set isn't followed", !use.sets.contains(size))
  func shown() -> [[CGFloat]] { (s.colours(in: [copy], apart: true) { true }?.colours ?? []).filter { $0.source == .variable(t[0]) }.map(\.rgb) }
  check("colours of the selection", shown() == [[1, 1, 1]], "\(shown())"); check("drawn in another way", looked(g, p[2], [theme: modes[1].id], everywhere)); check("the selection's colours in the other mode", shown() == [[0, 0, 0]], "\(shown())")
  check("and back", looked(g, p[2], [:], everywhere)); check("not where nobody looks", !looked(g, p[2], [theme: modes[1].id], CGRect(x: 9000, y: 9000, width: 100, height: 100))); _ = looked(g, p[2], [:], everywhere)
  check("not in view", use.words("Dark", [theme], on: p[2].index) == "Nothing in view looks different in Dark.", use.words("Dark", [theme], on: p[2].index))
  s.shown = p[0]; _ = try s.edit(first, .paint(.fills, .follow(0, o[1]))); use = ModeUse.read(g); check("through a variable of one mode", use.pages[p[0].index]?.turns == [theme]); check("which is drawn", looked(g, p[0], [theme: modes[1].id], everywhere)); _ = looked(g, p[0], [:], everywhere)
  // One small layer among many: said, and only for what is in view.
  let many = try s.addPage("Fourth", at: 3); _ = many; let q = try s.page(3); s.shown = q; let screen = try s.create("FRAME", name: "Screen", in: q, frame: CGRect(x: 0, y: 0, width: 400, height: 400))
  func dot(_ x: CGFloat, _ y: CGFloat, _ v: GUID) throws { let n = try s.create("ROUNDED_RECTANGLE", name: "Dot", in: screen, frame: CGRect(x: x, y: y, width: 10, height: 10)); _ = try s.edit(n, .paint(.fills, .follow(0, v))) }
  _ = try s.edit(screen, .paint(.fills, .follow(0, o[0]))); for k in 0..<8 { try dot(CGFloat(k) * 20, 0, o[0]) }; try dot(0, 100, t[0]); try dot(600, 0, t[0]); try dot(0, 300, t[0])
  let near = CGRect(x: 0, y: 0, width: 400, height: 200), one = sight(g, q, [theme: modes[1].id], near); check("one of ten, without what is cut off or out of view", one.changed == 1 && one.coloured == 10 && one.isFew && !one.unsure, "\(one)"); _ = looked(g, q, [:], everywhere)
  let half = sight(g, q, [theme: modes[1].id], CGRect(x: 0, y: 90, width: 400, height: 50)); check("one of two is not few", half.changed == 1 && half.coloured == 2 && !half.isFew, "\(half)"); _ = looked(g, q, [:], everywhere)
  use = ModeUse.read(g); check("one layer", use.words("Dark", [theme], on: q.index, few: 1) == "Only 1 layer in view has a Dark version. Most colours here have one mode, Light.", use.words("Dark", [theme], on: q.index, few: 1)); check("some layers", use.words("Dark", [theme], on: q.index, few: 12).hasPrefix("Only 12 layers in view have a Dark version."))
  check("when it is few", !InView(changed: 0, of: 50).isFew && InView(changed: 3, of: 7).isFew && !InView(changed: 3, of: 3).isFew && !InView(changed: 4, of: 40).isFew && InView(changed: 4, of: 41).isFew)
  print("modeusetest:", ok, "right,", bad, "wrong"); if bad > 0 { exit(1) }
}
/// figtool file modeusereal : on a real design, how long it takes, how many pages each set matters to, and whether pages said to have no other version are drawn the same. Numbers only.
func modeUseReal(_ file: URL) throws {
  let g = try Engine(file), s = g.scene, m = s.modes; defer { g.stop() }; let l = m.groups(items: false); var bad = 0
  for _ in 0..<2 { let t = Date(); _ = ModeUse.read(g); print(String(format: "read in %.0f ms", Date().timeIntervalSince(t) * 1000)) }; let use = ModeUse.read(g)
  for (i, x) in l.enumerated() { print("set", i, x.modes.count, "modes, makes a difference on", s.pages.filter { use.pages[$0]?.turns.contains(x.id) == true }.count, "of", s.pages.count, "pages") }
  guard !l.isEmpty else { print("no set with several modes"); return }; let picks = Dictionary(uniqueKeysWithValues: l.map { ($0.id, $0.modes[1].id) }), all = Set(picks.keys)
  for k in s.pages.indices where s.everything(in: s.pages[k]).count < 20_000 { let p = try s.page(k); s.shown = p; g.sync { m.show([:]) }; func open(_ n: Node, _ d: Int) { if d < 12 { n.children.forEach { open($0, d + 1) } } }; open(p, 0)
    let t = Date(), c = sight(g, p, picks, everywhere), d = c.changed > 0, said = use.pages[s.pages[k]]?.turns.isDisjoint(with: all) == false; print("page", k, said ? "has other versions," : "has none,", d ? "drawn in another way," : "drawn the same,", "\(c.changed) of \(c.coloured) layers,", String(format: "%.0f ms", Date().timeIntervalSince(t) * 1000)); if d, !said { bad += 1; print("FAIL") }
    // Each screen of the page by itself, as somebody who zoomed to it sees it.
    if d { let screens = p.children.flatMap { ["SECTION", "FRAME", "SYMBOL"].contains($0.p.type ?? "") ? [$0] + $0.children : [$0] }.filter { ["FRAME", "INSTANCE", "SYMBOL"].contains($0.p.type ?? "") && min($0.pageFrame.width, $0.pageFrame.height) > 200 }.prefix(60); var few = 0, more = 0, none = 0, slow = 0.0
      for n in screens { let r = n.pageFrame; _ = sight(g, p, [:], r, [n]); let t = Date(), x = sight(g, p, picks, r, [n]); slow = max(slow, Date().timeIntervalSince(t) * 1000); if x.changed == 0 { none += 1 } else if x.isFew { few += 1; if few < 6 { print("     ", x.changed, "of", x.coloured, use.words(l[0].modes[1].name, all, on: p.index, few: x.changed).components(separatedBy: ".").first ?? "") } } else { more += 1 } }
      print("   of", screens.count, "screens:", none, "nothing,", few, "a few layers,", more, "more,", String(format: "the slowest %.0f ms", slow)) } }
  g.sync { m.show([:]) }; print("modeusereal:", bad, "wrong"); if bad > 0 { exit(1) }
}
