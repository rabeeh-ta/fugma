import Foundation
import CoreGraphics
import FigCodec

/// figtool folder slotaimtest : which slot is under the pointer, so that a plus can stand on it.
func slotAimTest(_ dir: URL) throws -> Bool {
  let b = try LayoutBench(dir, "slotaim"), s = b.s; func at(_ x: CGFloat, _ y: CGFloat, _ n: Node) -> Node? { s.slot(at: CGPoint(x: x, y: y), around: n) { $0.children } }
  let head = try b.box("Head", 160, 20, x: 20, y: 20), hold = try b.box("Content", 160, 80, x: 20, y: 60, "FRAME"), foot = try b.box("Foot", 160, 40, x: 20, y: 160, "FRAME"), card = try b.box("Card", 200, 220, "FRAME"); _ = try s.move([head, hold, foot], into: card, at: 0)
  _ = try s.change([(card, [.flow(.direction(2)), .flow(.gap(10)), .flow(.pads([20, 20, 20, 20]))]), (hold, [.flow(.direction(2)), .flow(.gap(4))]), (foot, [.flow(.direction(1)), .flow(.gap(4))])])
  let main = try s.makeComponent([card]).1; _ = try s.makeProperty(hold, .slot, name: "Content"); _ = try s.makeProperty(foot, .slot, name: "Foot")
  let dot = try s.makeComponent([b.box("Dot", 30, 30, x: 0, y: 400, "FRAME")]).1, one = try s.placeCopy(of: main.index, in: b.p, at: CGPoint(x: 500, y: 110)).1; let l = s.slots(of: one); b.check("two slots", l.count == 2)
  let c = l[0].pageFrame, d = l[1].pageFrame; b.check("the first one", at(c.midX, c.midY, one) === l[0], "\(c)"); b.check("the second one", at(d.midX, d.midY, one) === l[1]); b.check("from a layer inside", at(c.midX, c.midY, l[0]) === l[0]); b.check("between them there is none", at(c.midX, c.minY - 5, one) == nil); b.check("nor beside the instance", at(one.pageFrame.maxX + 5, c.midY, one) == nil)
  b.check("not in the component itself", at(hold.pageFrame.midX, hold.pageFrame.midY, main) == nil)
  try b.whole("an instance goes into it") { try s.placeCopy(of: dot.index, in: l[1], at: .zero).0 }; b.check("it is there", s.slots(of: one)[1].children.contains { $0.p.type == "INSTANCE" }); let f = s.slots(of: one)[1]; b.check("the slot is still found", at(f.pageFrame.midX, f.pageFrame.midY, one) === f)
  _ = try s.change([(one, [.look(.pinned(true))])]); b.check("not when it is locked", at(c.midX, c.midY, one) == nil); _ = try s.change([(one, [.look(.pinned(false))])])
  // "Add instances" in the panel: in the top left corner of the slot, where it can be seen.
  do { let q = s.slots(of: one)[0], (st, n) = try s.fillSlot(q, with: dot.index), a = q.pageFrame, f = n.pageFrame; b.check("added from the panel it lies in the slot", n.parent === q && (q.p.stack ?? 0 != 0 || abs(f.minX - a.minX) < 0.01 && abs(f.minY - a.minY) < 0.01) && a.intersects(f), "\(f) in \(a)"); _ = s.revert(st, b.g.archive) }
  // The same in a slot without auto layout, which places nothing by itself. It went to the zero point of the page and was cut off.
  do { let shell = try b.box("Shell", 200, 220, x: 1400, "FRAME"), hole = try b.box("Hole", 120, 100, x: 1440, y: 40, "FRAME"); _ = try s.move([hole], into: shell, at: 0); let m2 = try s.makeComponent([shell]).1; _ = try s.makeProperty(hole, .slot, name: "Hole")
    let two = try s.placeCopy(of: m2.index, in: b.p, at: CGPoint(x: 1800, y: 110)).1, q = s.slots(of: two)[0]; b.check("no auto layout", q.p.stack ?? 0 == 0); let n = try s.fillSlot(q, with: dot.index).1, a = q.pageFrame, f = n.pageFrame; b.check("it lies in the corner of the slot", abs(f.minX - a.minX) < 0.01 && abs(f.minY - a.minY) < 0.01 && f.size == CGSize(width: 30, height: 30), "\(f) in \(a)") }
  let holder = try b.box("Holder", 300, 300, x: 800, "FRAME"), two = try s.placeCopy(of: main.index, in: holder, at: CGPoint(x: 950, y: 140)).1, e = s.slots(of: two)[0]; b.check("in a frame", at(e.pageFrame.midX, e.pageFrame.midY, two) === e)
  _ = try s.change([(two, [.transform(CGAffineTransform(translationX: 100, y: 100).rotated(by: 0.5))])]); let mid = CGPoint(x: (e.p.size?.width ?? 0) / 2, y: (e.p.size?.height ?? 0) / 2).applying(e.toPage); b.check("in a turned instance", at(mid.x, mid.y, two) === e)
  if let k = ProcessInfo.processInfo.environment["KEEPSLOTS"] { try s.export(from: b.g.archive, to: URL(fileURLWithPath: k)) }
  return b.end("slotaimtest") }
