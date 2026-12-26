import CoreGraphics
import Foundation
import FigCodec

/// Whose interaction counts when a main component and its instance both have one, and what stays after a swap and a reset.
/// https://help.figma.com/hc/en-us/articles/360061175334 (Same triggers), /4404380377367 and /8883757553943 (Overrides)
func linkOwners(_ dir: URL) throws -> Bool {
  let k = try PartsKit("linkowners", dir), s = k.s, p = k.p
  func shell(_ n: String, _ r: (Int, Int, Int, Int)) throws -> Node { let f = try k.make("FRAME", n, r); _ = try s.change([(f, [.fill([1, 1, 1])])]); return f }
  func find(_ q: Node, _ way: [String]) -> Node? { way.reduce(Optional(q)) { n, w in n?.children.first { $0.p.name == w } } }
  let one = try shell("One", (0, 0, 400, 600)), a = try shell("A", (450, 0, 400, 600)), b = try shell("B", (900, 0, 400, 600)), c = try shell("C", (1350, 0, 400, 600)), tip = try shell("Tip", (1800, 0, 80, 40)); _ = c
  let plain = try s.makeComponent([shell("Plain", (0, 700, 60, 30))]).1, other = try s.makeComponent([shell("Other", (0, 750, 60, 30))]).1, bare = try s.makeComponent([shell("Bare", (0, 800, 60, 30))]).1
  let set = try s.makeSet([s.makeComponent([shell("Off", (200, 700, 60, 30))]).1, s.makeComponent([shell("On", (200, 750, 60, 30))]).1]).1, off = set.children[0], on = set.children[1]
  let holder = try s.makeComponent([shell("Holder", (400, 700, 100, 60))]).1; _ = try s.change([(s.placeCopy(of: plain.index, in: holder, at: CGPoint(x: 440, y: 730)).1, [.rename("Inner")])])
  func does(_ q: Link.Kind, _ t: Node, _ e: Link.Event = .click, on n: Node) throws -> Data { let id = try s.changeLink(n, nil, .add(.init(kind: q, target: t.index))).id; if e != .click { _ = try s.changeLink(n, id, .when(e, wait: 0.5, keys: [])) }; return id }
  let first = try does(.go, a, on: plain); _ = try does(.go, b, on: other); _ = try does(.state, on, on: off); _ = try does(.state, off, on: on)
  func place(_ m: Node, _ n: String, _ y: Int) throws { _ = try s.change([(s.placeCopy(of: m.index, in: one, at: CGPoint(x: 100, y: y)).1, [.rename(n)])]) }
  func n(_ w: String...) -> Node { find(p, ["One"] + w)! }
  /// What a prototype does with it, in this scene or in the file once it is saved and opened again: "click go A, click over Tip".
  func plays(_ e: Scene, _ w: [String]) throws -> String { let q = e === s ? p : try e.page(0), st = try Stage(e, screen: find(q, ["One"])!.index, ground: e.pages[0]); var hit: Node? = st.screen; for x in w { hit = hit?.children.first { $0.p.name == x } }
    return hit.map { st.links($0).map { l in "\(l.event) " + l.actions.map { "\($0.kind) \($0.target.map(e.title) ?? "-")" }.joined(separator: " then ") }.joined(separator: ", ") } ?? "gone" }
  func check(_ what: String, _ w: [String], _ want: String) throws {
    let now = try plays(s, w); k.check(what, now == want, "\(now), not \(want)"); let u = dir.appendingPathComponent("o.fig"); try s.export(from: k.g.archive, to: u, changes: s.doc.changes); let e = try Engine(u), read = try e.sync { try plays(e.scene, w) }; k.check(what + ", opened again", read == want, "\(read), not \(want)"); e.stop() }

  // The instance leads somewhere else: only where to is its own, everything else follows the component.
  try place(plain, "Turned", 100); try check("inherited", ["Turned"], "click go A"); var go = Link.Action(kind: .go, target: b.index); _ = try s.changeLink(n("Turned"), first, .step(0, go)); try check("another goal on the instance", ["Turned"], "click go B"); let form = "actions id isDeleted stateManagementVersion | transitionNodeID"; let said = try s.saidLinks(n("Turned")); k.check("written as in real files", said == [form], "\(said)")
  go = .init(kind: .go, target: c.index); _ = try s.changeLink(plain, first, .step(0, go)); try check("it stays when the component leads elsewhere", ["Turned"], "click go B"); _ = try s.changeLink(plain, first, .when(.press, wait: 0, keys: [])); try check("and follows its trigger", ["Turned"], "press go B")
  _ = try s.changeLink(plain, first, .when(.click, wait: 0, keys: [])); go.target = a.index; _ = try s.changeLink(plain, first, .step(0, go))
  // One of its own beside the component's: another trigger, both count. With a variant the same trigger is the instance's alone.
  try place(plain, "Both", 150); _ = try does(.over, tip, .hover, on: n("Both")); try check("different triggers both count", ["Both"], "hover over Tip, click go A")
  try place(off, "Switch", 200); _ = try does(.go, b, on: n("Switch")); try check("the same trigger as the variant's: the instance's counts", ["Switch"], "click go B"); _ = try s.changeLink(n("Switch"), s.linkItems(n("Switch"))[0].id, .when(.hover, wait: 0, keys: [])); try check("another one: both", ["Switch"], "hover go B, click state Property 1=On")
  // Taken away on the instance, and in one that holds it.
  try place(plain, "Without", 250); _ = try s.changeLink(n("Without"), first, .remove); try check("taken away here", ["Without"], ""); try place(holder, "Outer", 350); try check("inherited through another component", ["Outer", "Inner"], "click go A"); _ = try s.changeLink(n("Outer", "Inner"), first, .remove); try check("taken away in an instance in one", ["Outer", "Inner"], "")

  try place(holder, "Deep", 550); _ = try s.changeLink(n("Deep", "Inner"), first, .step(0, Link.Action(kind: .go, target: b.index))); try check("another goal in an instance in one", ["Deep", "Inner"], "click go B"); let there = try s.saidLinks(n("Deep", "Inner")); k.check("written the same there", there == [form], "\(there)")
  var slow = Link.Action(kind: .go, target: b.index); slow.move = "DISSOLVE"; slow.time = 0.4; _ = try s.changeLink(n("Deep", "Inner"), first, .step(0, slow)); let deep = try s.saidLinks(n("Deep", "Inner")); k.check("more than the goal: all of it", deep.count == 1 && deep[0].contains("event") && deep[0].contains("transitionType"), "\(deep)")

  // Swapped: what the instance says itself goes along, what it had from the component gives way to that of the new one.
  func swap(_ w: String..., to m: Node) throws -> Step { try s.swap(n(w[0]), to: m.index) }
  let was = [try plays(s, ["Both"]), try plays(s, ["Turned"]), try plays(s, ["Without"])]; var steps = [try swap("Both", to: other), try swap("Turned", to: other), try swap("Without", to: other)]
  try check("its own goes along in a swap", ["Both"], "hover over Tip, click go B"); try check("where the old one led doesn't count for the new one", ["Turned"], "click go B"); try check("what was taken away from the old one neither", ["Without"], "click go B")
  steps += [try swap("Both", to: bare), try swap("Turned", to: bare)]; try check("without one in the component only its own", ["Both"], "hover over Tip"); try check("and none", ["Turned"], "")
  steps += [try swap("Both", to: plain), try swap("Turned", to: plain), try swap("Without", to: plain)]; print("  back to the first component: \(try plays(s, ["Both"])) | \(try plays(s, ["Turned"])) | \(try plays(s, ["Without"]))")
  for x in steps.reversed() { _ = s.revert(x, k.g.archive) }; k.check("undone, all as before", try [plays(s, ["Both"]), plays(s, ["Turned"]), plays(s, ["Without"])] == was)
  let turned = try s.swap(n("Switch"), to: on.index); try check("another variant: its own goes along, the variant's is the new one's", ["Switch"], "hover go B, click state Property 1=Off"); _ = s.revert(turned, k.g.archive)

  // Reset: taking back another change leaves interactions alone. Whether "Reset all changes" takes them back too, the help doesn't say: this only tells what happens now.
  _ = try s.change([(n("Both"), [.fill([1, 0, 0, 1])])]); let l = s.differences(n("Both")); k.check("one change", l.count == 1, "\(l.map(\.what))"); let st = try s.reset(n("Both"), l); try check("its interactions stay after that is taken back", ["Both"], "hover over Tip, click go A"); _ = s.revert(st, k.g.archive)
  for w in ["Turned", "Without", "Both", "Switch"] { print("  \(w): what Reset lists \(s.differences(n(w)).map(\.what))") }
  // The same trigger on an instance of a component without variants. The help says nothing about it: this only tells what happens now.
  try place(plain, "Twice", 450); _ = try does(.over, tip, on: n("Twice")); print("  the same trigger without variants: \(try plays(s, ["Twice"]))")
  k.g.stop(); print("linkownertest: \(k.ok) ok, \(k.bad) bad"); return k.bad == 0 }
