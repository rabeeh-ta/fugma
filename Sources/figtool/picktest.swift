import Foundation
import CoreGraphics
import ImageIO
import FigCodec

/// The picker's way through every kind of paint, without a window: each change makes the rows anew and late, as the panel does, and the picker has to find its place again and show what belongs to that kind.
/// Part of `pickertest`. Everything it makes is taken back.
func pickThrough(_ g: Engine, _ page: Node, _ t: Arranging.Tally) throws {
  let s = g.scene, box = CGRect(x: 92000, y: 90000, width: 60, height: 60), n = try s.create("RECTANGLE", name: "Kinds", in: page, frame: box), other = try s.create("RECTANGLE", name: "Other", in: page, frame: box.offsetBy(dx: 100, dy: 0)), dot = try s.create("FRAME", name: "Repeated", in: page, frame: CGRect(x: 93000, y: 90000, width: 10, height: 10))
  let im = CGContext(data: nil, width: 4, height: 4, bitsPerComponent: 8, bytesPerRow: 0, space: CGColorSpace(name: CGColorSpace.sRGB)!, bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue)!; im.setFillColor(red: 1, green: 0, blue: 0, alpha: 1); im.fill(CGRect(x: 0, y: 0, width: 4, height: 4))
  let png = NSMutableData(), to = CGImageDestinationCreateWithData(png, "public.png" as CFString, 1, nil)!; CGImageDestinationAddImage(to, im.makeImage()!, nil); CGImageDestinationFinalize(to); let photo = try Photo(png as Data, name: "Red")
  func paints(_ x: Node, _ l: PaintList) -> [Paint] { (l == .fills ? x.p.fills : x.p.strokes) ?? [] }
  /// The places in the panel, top paint first, fills over strokes.
  func rows(_ x: Node) -> [PickSeat] { [PaintList.fills, .strokes].flatMap { l in paints(x, l).indices.reversed().map { PickSeat(l, $0) } } }
  /// Looks as the window does, while the rows come after `late` looks. nil: it closes.
  func look(_ seat: PickSeat, _ x: Node, late: Int) -> PickSeat? {
    var left = seat.patience, k = 0; while true { let l = k < late ? [] : rows(x); if let i = seat.find(l) { return l[i] }; guard PickSeat.waits(left, due: seat.list.map { !paints(x, $0).isEmpty } ?? false) else { return nil }; left -= 1; k += 1 } }
  let kinds: [(name: String, type: Int, part: Paint.Part)] = [("solid", 0, .colour), ("linear", 1, .gradient), ("radial", 2, .gradient), ("angular", 3, .gradient), ("diamond", 4, .gradient), ("picture", 5, .picture), ("pattern", 8, .pattern)]
  func turn(_ l: PaintList, _ i: Int, _ type: Int) throws -> Step { type == 5 ? try s.fill([n], with: photo, l, at: i, g.archive) : try s.change([(n, [.paint(l, type == 8 ? .pattern(i, .source(s.guid(of: dot.index))) : .kind(i, type))])]) }
  func same(_ a: Paint, _ b: Paint) -> Bool { a.type == b.type && a.color == b.color && a.opacity == b.opacity && a.stops.map(\.1) == b.stops.map(\.1) && a.stops.map(\.0) == b.stops.map(\.0) && a.image == b.image && a.pattern?.source == b.pattern?.source && a.transform == b.transform }
  for x in [n, other] { for l in [PaintList.fills, .strokes] { while paints(x, l).count < (x === n ? 3 : 1) { _ = try s.change([(x, [.paint(l, .add)])]) } } }
  // From every kind to every other, on the middle one of three, so that a neighbour taken for it would show
  for (l, word) in [(PaintList.fills, "fill"), (.strokes, "stroke")] { let seat = PickSeat(l, 1)
    for a in kinds { var lost: [String] = []
      for b in kinds where b.type != a.type { if paints(n, l)[1].type != a.type { _ = try turn(l, 1, a.type) }; let was = paints(n, l), step = try turn(l, 1, b.type), now = paints(n, l)
        let kept = now.count == 3 && same(now[0], was[0]) && same(now[2], was[2]), there = [0, 1, 11, 39].allSatisfy { look(seat, n, late: $0) == seat }
        if !there || !kept || now[1].type != b.type || now[1].part != b.part { lost.append(b.name) }
        _ = s.revert(step, g.archive); let back = paints(n, l); if back.count != 3 || !same(back[1], was[1]) || back[1].part != a.part || look(seat, n, late: 3) != seat { lost.append("undo of " + b.name) } }
      t.check("a \(word) from \(a.name) to the six other kinds and back by undo" + (lost.isEmpty ? "" : ": lost at " + lost.joined(separator: ", ")), lost.isEmpty) }
    t.check("another layer with one \(word) shows that one", look(seat, other, late: 5) == PickSeat(l, 0))
    let gone = try s.change([(other, [.paint(l, .remove(0))])]); t.check("no \(word) left closes it", look(seat, other, late: 0) == nil); _ = s.revert(gone, g.archive); t.check("a \(word) back by undo is found", look(seat, other, late: 5) == PickSeat(l, 0)) }
  // What used to go wrong: the row was gone and with it the name of its place
  t.check("a place without a name is not found again", look(PickSeat(role: ""), n, late: 0) == nil)
}
