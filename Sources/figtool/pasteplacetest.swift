import Foundation
import FigCodec

/// Where pasted layers land, with the three frames of Figma's own example.
func pastePlaceTest() -> Bool {
  var good = 0, bad = 0; func check(_ t: String, _ ok: Bool, _ more: String = "") { if ok { good += 1 } else { bad += 1; print("  FAILED", t, more) } }
  func r(_ x: CGFloat, _ y: CGFloat, _ w: CGFloat, _ h: CGFloat) -> CGRect { CGRect(x: x, y: y, width: w, height: h) }
  func at(_ b: CGRect, _ d: CGPoint?) -> CGPoint? { d.map { CGPoint(x: b.minX + $0.x, y: b.minY + $0.y) } }
  let one = r(0, 0, 400, 400), ellipse = r(20, 20, 60, 60), star = r(20, 320, 60, 60), square = r(320, 320, 60, 60), two = r(1000, 100, 300, 300), three = r(2000, 0, 300, 400)
  check("smaller frame: near the corner both stay", at(ellipse, PastePlace.shift(ellipse, from: one, into: two)) == CGPoint(x: 1020, y: 120))
  check("smaller frame: the lower one keeps x only", at(star, PastePlace.shift(star, from: one, into: two)) == CGPoint(x: 1020, y: 220)); check("smaller frame: the last one is in the middle", at(square, PastePlace.shift(square, from: one, into: two)) == CGPoint(x: 1120, y: 220))
  check("narrower frame: both at the left stay", at(ellipse, PastePlace.shift(ellipse, from: one, into: three)) == CGPoint(x: 2020, y: 20) && at(star, PastePlace.shift(star, from: one, into: three)) == CGPoint(x: 2020, y: 320))
  check("narrower frame: the last one keeps y only", at(square, PastePlace.shift(square, from: one, into: three)) == CGPoint(x: 2120, y: 320)); check("from the page: in the middle", at(ellipse, PastePlace.shift(ellipse, from: nil, into: two)) == CGPoint(x: 1120, y: 220))
  let over = r(-10, 390, 60, 60); check("one that hung over the edge does so again", at(over, PastePlace.shift(over, from: one, into: r(1000, 0, 400, 400))) == CGPoint(x: 990, y: 390)); check("but not in a smaller frame", at(over, PastePlace.shift(over, from: one, into: two)) == CGPoint(x: 990, y: 220))
  // The view is 800 × 600. Near is up to 200 beside it and 150 above and below.
  let v = r(0, 0, 800, 600); check("near is half as large again", PastePlace.near(v) == r(-200, -150, 1200, 900))
  check("a frame just outside takes it", at(ellipse, PastePlace.inFrame(ellipse, from: one, into: r(850, 0, 400, 400), view: v, chosen: true)) == CGPoint(x: 870, y: 20)); check("a frame far away doesn't", PastePlace.inFrame(ellipse, from: one, into: r(3000, 0, 400, 400), view: v, chosen: true) == nil)
  let big = r(-2000, -2000, 5000, 5000), low = r(4000, 4000, 100, 100), from = r(0, 0, 5000, 5000)
  check("a frame larger than the view: in the middle of what is seen", at(low, PastePlace.inFrame(low, from: from, into: big, view: v, chosen: true)) == CGPoint(x: 350, y: 250)); check("where it would be in view already it keeps its place", at(r(2100, 2100, 100, 100), PastePlace.inFrame(r(2100, 2100, 100, 100), from: from, into: big, view: v, chosen: true)) == CGPoint(x: 100, y: 100))
  check("beside a layer in that frame it goes by distance", PastePlace.inFrame(low, from: from, into: big, view: v, chosen: false) == nil); let edge = r(700, 0, 3000, 3000)
  check("only the edge of a large frame in view: it stays inside", at(low, PastePlace.inFrame(low, from: from, into: edge, view: v, chosen: true)) == CGPoint(x: 700, y: 250), "\(String(describing: at(low, PastePlace.inFrame(low, from: from, into: edge, view: v, chosen: true))))")
  check("on the page in view: the same place", PastePlace.onPage(ellipse, view: v) == .zero && PastePlace.onPage(r(900, 0, 50, 50), view: v) == .zero); check("on the page out of view: in the middle", at(low, PastePlace.onPage(low, view: v)) == CGPoint(x: 350, y: 250))
  let z = CGSize(width: 800, height: 600); func see(_ b: CGRect, _ k: CGFloat = 1) -> (origin: CGPoint, zoom: CGFloat)? { Sight.follow(b, from: .zero, zoom: k, room: z) }
  check("in view: nothing moves", see(r(100, 100, 50, 50)) == nil && see(r(100, 100, 4, 4)) == nil); if let s = see(r(900, 100, 50, 50)) { check("beside the view: only as far as needed", s.zoom == 1 && s.origin == CGPoint(x: 190, y: 0), "\(s)") } else { check("beside the view", false) }
  if let s = see(r(-100, -30, 50, 50)) { check("to the left and up", s.zoom == 1 && s.origin == CGPoint(x: -140, y: -70), "\(s)") } else { check("to the left and up", false) }; if let s = see(r(0, 0, 1440, 900)) { check("larger than the view: out until it fits", s.zoom == 0.5, "\(s)") } else { check("larger than the view", false) }
  if let s = see(r(900, 0, 4, 4)) { check("a small one doesn't come closer", s.zoom == 1 && s.origin.x == 144, "\(s)") } else { check("a small one", false) }
  print("paste place: \(good) passed, \(bad) failed"); return bad == 0 }
