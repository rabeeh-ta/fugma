import Foundation
import CoreGraphics
import FigCodec

/// figtool folder findtest : the filters and the one page of the search in the panel at the left.
func findTest(_ dir: URL) throws -> Bool {
  setvbuf(stdout, nil, _IOLBF, 0); var ok = 0, bad = 0; func check(_ w: String, _ b: Bool, _ more: @autoclosure () -> String = "") { if b { ok += 1 } else { bad += 1; print("FAIL", w, more()) } }
  let fm = FileManager.default; try fm.createDirectory(at: dir, withIntermediateDirectories: true); let u = dir.appendingPathComponent("find.fig"), v = dir.appendingPathComponent("find-out.fig")
  try Blank.write(to: u); let g = try Engine(u), s = g.scene; defer { g.stop() }; _ = try s.addPage("Second", at: 1); let p = try s.page(0), q = try s.page(1)
  s.shown = p; func make(_ t: String, _ name: String, _ x: CGFloat, in home: Node) throws -> Node { var n: Node!; _ = try s.recorded { n = try s.create(t, name: name, in: home, frame: CGRect(x: x, y: 0, width: 80, height: 80)) }; return n }
  let box = try make("ROUNDED_RECTANGLE", "Card box", 0, in: p), pic = try make("ROUNDED_RECTANGLE", "Card picture", 100, in: p), frame = try make("FRAME", "Card frame", 200, in: p), section = try make("SECTION", "Card section", 300, in: p)
  let a = try make("ELLIPSE", "Dot", 600, in: p), b = try make("ELLIPSE", "Dot", 700, in: p); _ = try s.group([a, b], frame: false); var cut: Node!; _ = try s.recorded { cut = try s.createSlice(in: p, frame: CGRect(x: 800, y: 0, width: 50, height: 50)) }
  _ = try s.recorded { try s.edit(pic, .paint(.fills, .kind(0, 5))) }
  var words: Node!; _ = try s.recorded { var m = TextModel(); m.base.size = 14; m.autoSize = 1; m.replace(0..<0, with: "Buy this card now", style: 0); words = try s.createText(m, in: p, at: CGPoint(x: 0, y: 200)) }
  let main = try make("FRAME", "Card part", 1000, in: p); let (_, made) = try s.makeComponent([main]); _ = made; s.shown = q; let far = try make("FRAME", "Card far", 0, in: q); s.shown = p; _ = (box, frame, section, far)
  func names(_ s: Scene, _ word: String, _ kinds: Set<LayerKind> = [], page: Int? = nil, first: Int = 0) -> [String] { let f = FileSearch(s); f.prepare(); return (f.find(word, kinds: kinds, page: page, first: first, live: { true }) ?? []).flatMap { g in g.hits.map { "\(g.page):" + f.title($0) } } }
  func all(_ s: Scene, _ when: String) {
    let l = names(s, "card"); check(when + "every page", l.contains("0:Card box") && l.contains("1:Card far") && l.contains("0:Buy this card now"), "\(l)")
    check(when + "one page", !names(s, "card", page: 0).contains("1:Card far") && names(s, "card", page: 1) == ["1:Card far"], "\(names(s, "card", page: 1))"); check(when + "the open page first", names(s, "card", first: 1).first == "1:Card far")
    check(when + "only text", names(s, "card", [.text]) == ["0:Buy this card now"], "\(names(s, "card", [.text]))"); check(when + "only frames", Set(names(s, "card", [.frame])) == ["0:Card frame", "1:Card far"], "\(names(s, "card", [.frame]))")
    check(when + "a component is not a frame", names(s, "card", [.component]) == ["0:Card part"], "\(names(s, "card", [.component]))"); check(when + "sections", names(s, "", [.section]) == ["0:Card section"]); check(when + "pictures", names(s, "card", [.image]) == ["0:Card picture"], "\(names(s, "card", [.image]))")
    check(when + "shapes", Set(names(s, "card", [.shape])) == ["0:Card box", "0:Card picture"]); check(when + "two filters", Set(names(s, "card", [.section, .text])) == ["0:Card section", "0:Buy this card now"]); check(when + "groups without a word", names(s, "", [.group]).count == 1, "\(names(s, "", [.group]))")
    check(when + "a slice is something else", names(s, "", [.other]) == ["0:Slice 1"] || names(s, "", [.other]).count == 1, "\(names(s, "", [.other]))"); check(when + "nothing asked, nothing found", names(s, "").isEmpty); check(when + "no such word", names(s, "zebra", [.frame]).isEmpty) }
  all(s, "changed: "); try s.export(from: g.archive, to: v); let w = try Engine(v); defer { w.stop() }; withExtendedLifetime(w) { all(w.scene, "opened: ") }
  _ = try s.recorded { _ = try s.delete([words]) }; check("not what was deleted", names(s, "card", [.text]).isEmpty)
  print("findtest: \(ok) passed, \(bad) failed"); return bad == 0
}
