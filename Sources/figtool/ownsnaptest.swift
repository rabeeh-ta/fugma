import Foundation
import CoreGraphics
import FigCodec

/// figtool folder ownsnaptest : sizes a layer lines up with in itself while its sides are dragged.
func ownSnapTest(_ dir: URL) throws -> Bool {
  setvbuf(stdout, nil, _IOLBF, 0); var ok = 0, bad = 0; func check(_ w: String, _ b: Bool, _ more: @autoclosure () -> String = "") { if b { ok += 1 } else { bad += 1; print("FAIL", w, more()) } }
  let fm = FileManager.default; try fm.createDirectory(at: dir, withIntermediateDirectories: true); let u = dir.appendingPathComponent("own.fig"); defer { try? fm.removeItem(at: u) }
  try Blank.write(to: u); let g = try Engine(u), s = g.scene, p = try s.page(0); defer { g.stop() }; s.shown = p
  func box(_ name: String, _ r: CGRect, in f: Node? = nil, type: String = "FRAME") throws -> Node { var n: Node!; _ = try s.recorded { n = try s.create(type, name: name, in: f ?? p, frame: r) }; return n }
  let right = CGPoint(x: 1, y: 0.5), left = CGPoint(x: 0, y: 0.5), low = CGPoint(x: 0.5, y: 1), corner = CGPoint(x: 1, y: 1), f = CGRect(x: 0, y: 0, width: 200, height: 100), none = Snapper()

  // A picture of 3 to 2
  var pic = OwnSnaps(); pic.ratio = 1.5; func w(_ r: CGRect, _ grip: CGPoint, _ o: OwnSnaps?, still: Bool = false, _ sn: Snapper? = nil) -> CGRect { (sn ?? none).resize(r, from: f, grip, reach: 6, own: o, still: still).0 }
  check("the shape of the picture", w(CGRect(x: 0, y: 0, width: 154, height: 100), right, pic).width == 150); check("too far off", w(CGRect(x: 0, y: 0, width: 158, height: 100), right, pic).width == 158)
  let l = w(CGRect(x: 53, y: 0, width: 147, height: 100), left, pic); check("from the left the right side stays", l.width == 150 && l.maxX == 200, "\(l)"); check("down", w(CGRect(x: 0, y: 0, width: 200, height: 131), low, pic).height == 200 / 1.5); check("a corner", w(CGRect(x: 0, y: 0, width: 303, height: 200), corner, pic).width == 300)
  check("a closer line wins", w(CGRect(x: 0, y: 0, width: 154, height: 100), right, pic, Snapper([CGRect(x: 155, y: 200, width: 10, height: 10)], inside: nil)).width == 155); check("nothing of its own", w(CGRect(x: 0, y: 0, width: 154, height: 100), right, nil).width == 154)

  // What is in a frame in the middle
  let a = try box("A", f), k = try box("K", CGRect(x: 30, y: 20, width: 60, height: 40), in: a), o = s.ownSnaps(a); check("held at the left and top", o?.inside == CGRect(x: 30, y: 20, width: 60, height: 40) && o?.fromLeft == true && o?.fromTop == true, "\(String(describing: o))")
  check("in the middle across", w(CGRect(x: 0, y: 0, width: 123, height: 100), right, o).width == 120); check("in the middle down", w(CGRect(x: 0, y: 0, width: 200, height: 77), low, o).height == 80); let both = w(CGRect(x: 0, y: 0, width: 117, height: 84), corner, o); check("both at once", both.size == CGSize(width: 120, height: 80), "\(both)")
  let b = w(CGRect(x: 83, y: 0, width: 117, height: 100), left, o); check("from the left they move along", b.width == 120 && b.maxX == 200, "\(b)"); let c = w(CGRect(x: -77, y: 0, width: 277, height: 100), left, o, still: true); check("from the left, layers stay", c.width == 280 && c.minX == -80, "\(c)")
  check("a line shows it", none.resize(CGRect(x: 0, y: 0, width: 121, height: 100), from: f, right, reach: 6, own: o).1.contains { if case .line(let p, let q) = $0 { return p.x == 60 && q.x == 60 }; return false })
  _ = try s.change([(k, [.flow(.hold(across: 2, down: 2))])]); let e = s.ownSnaps(a); check("held at the far side", e?.fromLeft == false && e?.fromTop == false, "\(String(describing: e))"); check("in the middle from there", w(CGRect(x: 0, y: 0, width: 278, height: 100), right, e).width == 280)
  _ = try s.change([(k, [.flow(.hold(across: 1, down: 1))])]); check("centered ones need nothing", s.ownSnaps(a)?.fromLeft == nil); let empty = try box("Empty", CGRect(x: 0, y: 500, width: 50, height: 50)); check("an empty frame", s.ownSnaps(empty) == nil); _ = try s.change([(a, [.flow(.direction(1))])]); check("not auto layout", s.ownSnaps(a) == nil)

  // The height of words
  var m = TextModel(); m.base.family = "Helvetica Neue"; m.base.style = "Regular"; m.base.size = 20; m.autoSize = 1; m.replace(0..<0, with: "Words", style: 0); var t: Node!; _ = try s.recorded { t = try s.createText(m, in: p, at: CGPoint(x: 0, y: 800)) }; let high = t.p.size!.height
  _ = try s.change([(t, [.resize(CGSize(width: 200, height: 100))])]); let q = s.ownSnaps(t); check("the height of the words", abs((q?.words ?? 0) - high) < 0.6, "\(String(describing: q)) \(high)"); check("a text box snaps to it", w(CGRect(x: 0, y: 0, width: 200, height: high + 4), low, q).height == q?.words)
  print("ownsnaptest: \(ok) checks passed, \(bad) failed"); return withExtendedLifetime((g, p)) { bad == 0 } }
