import Foundation
import FigCodec

/// The order of the menus: what the plan names comes in its order, and nothing gets lost.
func menusTest(_ tern: URL) throws {
  var good = 0, bad = 0
  func check(_ s: String, _ ok: Bool) { if ok { good += 1 } else { bad += 1; print("FAILED", s) } }
  func plan(_ l: [String], _ p: [MenuSlot]) -> (String, [String]) { let r = MenuPlan.arrange(l.map { ($0, $0) }, p); return (MenuPlan.words(r.rows).joined(separator: " "), r.rest.map(\.title)) }
  let p: [MenuSlot] = ["", "a", "b", "", "c", "", .more("m", ["d", "", "e"]), "", "f", ""]
  check("order", plan(["f", "e", "d", "c", "b", "a"], p) == ("a b | c | m> d | e < | f", []))
  check("no line at an end or twice", plan(["b", "f"], p) == ("b | f", [])); check("no empty menu", plan(["a"], p) == ("a", []))
  check("the rest comes back", plan(["x", "a", "y"], p) == ("a", ["x", "y"])); check("a word twice", plan(["a", "a"], p) == ("a a", [])); check("nothing", plan([], p) == ("", []))
  func words(_ l: [MenuSlot]) -> [String] { l.flatMap { s -> [String] in switch s { case .item(let t): t.isEmpty ? [] : [t]; case .more(_, let q): words(q) } } }
  let all = MenuPlan.bar.flatMap { words($0.slots) }; check("a word has one place in the bar", Set(all).count == all.count)
  check("the bar", MenuPlan.bar.map(\.title) == ["File", "Edit", "View", "Object", "Text", "Arrange", "Vector", "Window", "Help"])
  // A word nobody uses is a slip of the pen.
  let code = try FileManager.default.contentsOfDirectory(at: tern, includingPropertiesForKeys: nil).filter { $0.pathExtension == "swift" }.map { try String(contentsOf: $0, encoding: .utf8) }.joined()
  for t in Set(all + words(MenuPlan.layer)).sorted() where !code.contains("\"\(t)\"") { check("no item “\(t)”", false) }
  print("\(good) good, \(bad) bad"); if bad > 0 { exit(1) }
}
