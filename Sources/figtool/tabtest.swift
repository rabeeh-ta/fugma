import Foundation
import FigCodec

/// Groups of tabs: who stands where, what a drag does, and which file comes to the front. Needs no design.
func tabtest() -> Bool {
  var good = 0, bad = 0; func check(_ w: String, _ ok: Bool, _ more: @autoclosure () -> String = "") { if ok { good += 1 } else { bad += 1; print("WRONG \(w) \(more())") } }
  /// "1 2p 3a 4a": numbers, p for pinned, another letter for the group.
  func plan(_ s: String, folded: String = "") -> TabPlan { let l = s.split(separator: " ").map { w -> TabPlan.Item in let id = Int(w.prefix { $0.isNumber })!, c = w.drop { $0.isNumber }; return .init(id, pinned: c == "p", group: c.isEmpty || c == "p" ? nil : String(c)) }
    return TabPlan(l, Set(l.compactMap(\.group)).sorted().map { TabGroup(id: $0, name: $0, folded: folded.contains($0)) }) }
  func say(_ p: TabPlan) -> String { p.items.map { "\($0.id)" + ($0.pinned ? "p" : $0.group ?? "") }.joined(separator: " ") }
  func after(_ s: String, folded: String = "", _ f: (inout TabPlan) -> Void) -> String { var p = plan(s, folded: folded); f(&p); return say(p) }
  func same(_ w: String, _ a: String, _ b: String) { check(w, a == b, "\(a) instead of \(b)") }

  same("pinned first, groups together", say(plan("1a 2 3a 4p 5b 6 7b")), "4p 1a 3a 2 5b 7b 6")
  check("a group nobody is in goes", TabPlan([.init(1)], [TabGroup(id: "x")]).groups.isEmpty); check("an unknown group is none", say(TabPlan([.init(1, group: "x")])) == "1")
  same("a new group where the tab stands", after("1 2 3") { $0.found(TabGroup(id: "n"), with: 2) }, "1 2n 3"); same("from a pinned tab", after("1p 2p 3") { $0.found(TabGroup(id: "n"), with: 1) }, "2p 1n 3")
  same("from another group, behind it", after("1a 2a 3a 4") { $0.found(TabGroup(id: "n"), with: 1) }, "2a 3a 1n 4"); same("the only one of a group", after("1 2a 3") { $0.found(TabGroup(id: "n"), with: 2) }, "1 2n 3")
  same("joins at the end", after("1 2a 3a 4") { $0.join(1, "a") }, "2a 3a 1a 4"); same("from behind", after("1a 2a 3 4") { $0.join(4, "a") }, "1a 2a 4a 3"); same("a pinned one joins", after("1p 2 3a") { $0.join(1, "a") }, "2 3a 1a")
  same("from one group to another", after("1a 2a 3b") { $0.join(1, "b") }, "2a 3b 1b"); same("no such group", after("1 2a") { $0.join(1, "z") }, "1 2a"); same("already in it", after("1a 2a") { $0.join(1, "a") }, "1a 2a")
  same("leaves to behind the group", after("1a 2a 3a 4") { $0.leave(1) }, "2a 3a 1 4"); same("the last one leaves", after("1a 2") { $0.leave(1) }, "1 2"); var p = plan("1a 2"); p.leave(1); check("and the group is gone", p.groups.isEmpty)
  same("ungrouping keeps all open", after("1 2a 3a 4b") { $0.ungroup("a") }, "1 2 3 4b"); same("pinning takes out of the group", after("1p 2a 3a") { $0.pin(3, true) }, "1p 3p 2a"); same("let go", after("1p 2p 3") { $0.pin(1, false) }, "2p 1 3")
  same("a tab that is there already is only moved", after("1a 2a 3 4") { $0.add(4, after: 1) }, "1a 2a 4 3"); same("a file opened from a group", after("1a 2a 3") { $0.add(9, after: 1) }, "1a 2a 9 3"); same("from a pinned one", after("1p 2p 3") { $0.add(9, after: 1) }, "1p 2p 9 3"); same("from Home", after("1 2") { $0.add(9, after: nil) }, "1 2 9"); same("beside a plain one", after("1 2 3a") { $0.add(9, after: 1) }, "1 9 2 3a")
  p = plan("1a 2a 3"); p.change("a") { $0.name = "Work"; $0.color = 4; $0.id = "zz" }; check("name and color, never the id", p.groups == [TabGroup(id: "a", name: "Work", color: 4)] && p.members("a") == [1, 2])

  // In front
  let f = plan("1 2a 3a 4 5b", folded: "ab"); check("folded ones are passed over", f.turn(1, 1) == 4 && f.turn(4, 1) == 1 && f.turn(1, -1) == 4, "\(String(describing: f.turn(1, 1)))"); check("from Home", f.turn(nil, 1) == 1 && f.turn(nil, -1) == 4); check("all folded", plan("1a 2a", folded: "a").turn(nil, 1) == nil)
  check("who takes over", f.heir(2) == 4 && f.heir(5) == 4 && plan("1a 2a", folded: "a").heir(1) == nil); check("the next one first", plan("1 2 3").heir(2) == 3 && plan("1 2 3").heir(3) == 2)

  // Where things stand
  let names: (TabGroup) -> CGFloat = { _ in 60 }; var l = TabLayout(plan("1p 2a 3a 4"), room: 2000, names: names)
  check("places", l.parts.map(\.x) == [0, 40, 100, 290, 480] && l.whole == 670 && l.lead == 40, "\(l.parts.map(\.x))"); check("reach of a group", l.reach("a") == 40...480); l = TabLayout(plan("1p 2a 3a 4", folded: "a"), room: 2000, names: names); check("folded", l.reach("a") == 40...100 && l.whole == 290 && l.tab(1)?.wide == 0)
  l = TabLayout(plan("1a 2a 3"), room: 460, names: names); check("they share the room", abs(l.each - 400 / 3) < 0.01 && abs(l.whole - 460) < 0.01); l = TabLayout(plan("1a 2a 3"), room: 200, names: names); check("but not below the least", l.each == 92 && l.whole == 336); l = TabLayout(plan("1a 2a 3"), room: 2000, names: names, open: { _ in 0.5 }); check("half open", l.whole == 60 + 190 + 190, "\(l.whole)")

  // Dragging a tab: 1 at 0, the name of a at 190, 2 at 250, 3 at 440, 4 at 630
  func drag(_ s: String, _ id: Int, _ x: CGFloat, folded: String = "") -> String { var p = plan(s, folded: folded); let r = TabLayout.spot(id, at: x, p, room: 5000, names: names); p.move(id, to: r.to, r.group); return say(p) }
  let s = "1 2a 3a 4"     // without 4: 1 to 190, name to 250, 2 to 440, 3 to 630
  same("stays", drag(s, 4, 700), s); same("into the end of the group", drag(s, 4, 600), "1 2a 3a 4a"); same("between two of them", drag(s, 4, 500), "1 2a 4a 3a"); same("first in the group", drag(s, 4, 230), "1 4a 2a 3a"); same("before the group", drag(s, 4, 200), "1 4 2a 3a"); same("to the front", drag(s, 4, 20), "4 1 2a 3a")
  same("out of the group", drag(s, 3, 500), "1 2a 3 4"); same("over the end", drag(s, 3, 900), "1 2a 4 3"); same("the only one stays in", drag("1 2a 3", 2, 200), "1 2 3"); same("never before a pinned one", drag("1p 2p 3 4a", 3, 5), "1p 2p 3 4a"); same("pinned among pinned", drag("1p 2p 3p 4", 1, 700), "2p 3p 1p 4")
  same("past a folded group", drag("1a 2a 3", 3, 20, folded: "a"), "3 1a 2a"); same("not into it", drag("3 1a 2a", 3, 50, folded: "a"), "1a 2a 3")
  // A tab that has moved stays where it is as long as the pointer does.
  for x in stride(from: CGFloat(0), through: 1100, by: 7) { for id in 1...6 { let a = drag("1 2a 3a 4 5b 6b", id, x); if id == 2, a.contains("3 ") && !a.contains("a") { continue }; check("steady at \(x) with \(id)", drag(a, id, x) == a || !a.contains("a") || !a.contains("b"), "\(a) then \(drag(a, id, x))") } }

  // Dragging a group
  func pull(_ s: String, _ g: String, _ x: CGFloat) -> String { var p = plan(s); p.move(group: g, to: TabLayout.spot(group: g, at: x, p, room: 5000, names: names)); return say(p) }
  same("a group to the front", pull("1 2a 3a 4", "a", 10), "2a 3a 1 4"); same("to the end", pull("1 2a 3a 4", "a", 900), "1 4 2a 3a"); same("never into another", pull("1a 2b 3b 4b", "a", 200), "1a 2b 3b 4b"); same("past the middle of another", pull("1a 2b 3b 4b", "a", 330), "2b 3b 4b 1a"); same("behind the pinned ones", pull("1p 2 3a", "a", 0), "1p 3a 2")
  same("a place inside another is moved behind it", after("1a 2b 3b 4") { $0.move(group: "a", to: 1) }, "2b 3b 1a 4")
  // Kept from run to run
  let g = [TabGroup(id: "a", name: "Müller & co", color: 3, folded: true)]; check("written and read", (try? JSONDecoder().decode([TabGroup].self, from: JSONEncoder().encode(g))) == g)
  print("tabs: \(good) right, \(bad) wrong"); return bad == 0
}
