import Foundation
import CoreGraphics
import FigCodec

/// figtool folder devviewtest : what Dev Mode says about a layer: the variables on the colors of a gradient, the box model, and links to the focus view.
func devViewTest(_ dir: URL) throws -> Bool {
  setvbuf(stdout, nil, _IOLBF, 0); let fm = FileManager.default; try fm.createDirectory(at: dir, withIntermediateDirectories: true); let t = DevCheck(dir)
  for (name, f) in [("gradient variables", stopTest), ("box model", boxTest), ("links to the focus view", focusLinkTest), ("last edited", editedTest)] { let was = (t.ok, t.bad); try f(t); print("\(name): \(t.ok - was.0) passed, \(t.bad - was.1) failed") }
  print("dev view: \(t.ok) checks passed, \(t.bad) failed"); return t.bad == 0
}

private func stopTest(_ t: DevCheck) throws {
  let (g, s, p) = try t.open("stops"); defer { g.stop() }; let m = s.modes; var green: GUID = 0, night: GUID = 0
  _ = try s.recorded { let set = try m.addSet("Theme", modes: ["Light", "Dark"]).1, l = try m.add([.init("Brand/Green", .color, [.color([20 / 255, 174 / 255, 92 / 255, 1]), .color([0, 1, 0, 1])]), .init("Brand/Night", .color, [.color([0, 0, 0, 0.5]), .color([1, 1, 1, 1])])], to: set).1; (green, night) = (l[0], l[1]) }
  let box = try t.make(s, "ROUNDED_RECTANGLE", "Box", 0, 0, 100, 50, in: p); _ = try s.change([(box, [.paint(.fills, .kind(0, 1))])]); _ = try s.change([(box, [.paint(.fills, .stops(0, [([1, 0, 0, 1], 0), ([0, 1, 0, 1], 0.5), ([0, 0, 1, 1], 1)]))])])
  let plain = try s.specs(box); t.check("no variables, no names", plain.fills[0].stops.count == 3 && (0..<3).allSatisfy { plain.fills[0].mark($0) == nil } && !plain.code(.css).contains("var("))
  let one = try s.change([(box, [.paint(.fills, .followStop(0, 1, green))])]); var x = try s.specs(box), css = x.code(.css)
  t.check("one of three stops", x.fills[0].mark(0) == nil && x.fills[0].mark(1)?.id == green && x.fills[0].mark(2) == nil && x.fills[0].mark(9) == nil); t.check("in CSS with its color behind it", css.contains("var(--Brand-Green, #14AE5C) 50%") && css.contains("#FF0000 0%") && css.contains("#0000FF 100%"), css)
  t.check("its name can be found in the code", x.mentions(.css).map(\.id) == [green] && css.contains(x.mentions(.css)[0].text)); for c in Specs.Code.allCases where c != .css { t.check("\(c.rawValue) says its name", x.code(c).contains("Brand/Green"), x.code(c)) }

  // See-through colors, and the opacity of the whole paint.
  _ = try s.change([(box, [.paint(.fills, .followStop(0, 2, night))])]); css = try s.specs(box).code(.css); t.check("half a color", css.contains("var(--Brand-Night, rgba(0, 0, 0, 0.5)) 100%"), css)
  _ = try s.change([(box, [.paint(.fills, .opacity(0, 0.5))])]); css = try s.specs(box).code(.css); t.check("in a paint that is half there", css.contains("var(--Brand-Night, rgba(0, 0, 0, 0.25)) 100%"), css); _ = try s.change([(box, [.paint(.fills, .opacity(0, 1))])])
  // Names given for each platform.
  _ = try s.recorded { _ = try m.code(green, "WEB", "$green"); _ = try m.code(green, "iOS", "Color.green5"); _ = try m.code(green, "ANDROID", "Theme.green5") }
  x = try s.specs(box); t.check("a name for the web", x.code(.css).contains("$green 50%"), x.code(.css)); t.check("a name for SwiftUI", x.code(.swiftUI).contains(".init(color: Color.green5, location: 0.5)"), x.code(.swiftUI)); t.check("a name for UIKit", x.code(.uiKit).contains("Color.green5.cgColor"), x.code(.uiKit)); t.check("a name for Compose", x.code(.compose).contains("0.5f to Theme.green5"), x.code(.compose)); t.check("a name in XML", x.code(.xml).contains("centerColor") && x.code(.xml).contains("green5"), x.code(.xml))
  // The same variable twice is named once above the code.
  _ = try s.change([(box, [.paint(.fills, .followStop(0, 0, green))])]); x = try s.specs(box); t.check("named once", x.code(.swiftUI).components(separatedBy: "// Brand/Green").count == 2 && x.mentions(.swiftUI).filter { $0.id == green }.count <= 2, x.code(.swiftUI))
  // A gradient around a layer, and a kind of gradient without a match.
  _ = try s.change([(box, [.paint(.strokes, .add)])]); _ = try s.change([(box, [.paint(.strokes, .kind(0, 2))])]); _ = try s.change([(box, [.paint(.strokes, .followStop(0, 0, green))])]); css = try s.specs(box).code(.css); t.check("the first color of a border", css.contains("solid $green"), css)
  // Another mode, a copy, and the file opened again.
  let main = try s.makeComponent([try t.make(s, "FRAME", "Card", 300, 0, 200, 200, in: p)]).1; _ = try s.change([(main, [.paint(.fills, .kind(0, 1))])]); _ = try s.change([(main, [.paint(.fills, .followStop(0, 0, green))])]); let copy = try s.placeCopy(of: main.index, in: p, at: CGPoint(x: 600, y: 0)).1
  t.check("a copy follows it too", try s.specs(copy).fills.first?.mark(0)?.id == green)
  let e = try t.again(g, "stops"); defer { e.stop() }; if let n = node(e, s.guid(of: box.index)) { t.check("the same when opened again", try e.scene.specs(n).code(.css) == s.specs(box).code(.css)) } else { t.check("found again", false) }
  _ = one }

private func boxTest(_ t: DevCheck) throws {
  let (g, s, p) = try t.open("boxes"); defer { g.stop() }
  let home = try t.make(s, "FRAME", "Home", 100, 100, 400, 300, in: p), row = try t.make(s, "FRAME", "Row", 20, 30, 200, 100, in: home)
  t.check("on the page there is no margin", try s.specs(home).box == Specs.Box(margin: nil, border: [0, 0, 0, 0], padding: [0, 0, 0, 0])); t.check("the space to the frame around it", try s.specs(row).box.margin == [30, 180, 170, 20])
  _ = try s.change([(row, [.flow(.start)])]); _ = try s.change([(row, [.flow(.pads([4, 1, 2, 3]))])]); let padded = try s.specs(row).box; t.check("padding from the top round to the left", padded.padding == [1, 2, 3, 4], "\(padded.padding)")
  let st = try s.change([(row, [.paint(.strokes, .add), .strokeWeight(5)])]); t.check("a border on all sides", try s.specs(row).box.border == [5, 5, 5, 5]); _ = try s.change([(row, [.paint(.strokes, .visible(0, false))])]); t.check("a border nobody sees is none", try s.specs(row).box.border == [0, 0, 0, 0]); _ = try s.change([(row, [.paint(.strokes, .visible(0, true))])])
  _ = st; let e = try t.again(g, "boxes"); defer { e.stop() }; let q = try e.scene.page(0); e.scene.shown = q; try withExtendedLifetime(q) { if let n = q.children.first?.children.first { let b = try e.scene.specs(n).box; t.check("the same when opened again", try b == s.specs(row).box && b.margin != nil, "\(b)") } else { t.check("found again", false) } } }

private func focusLinkTest(_ t: DevCheck) throws {
  let (g, s, p) = try t.open("focus-link"); defer { g.stop() }; let a = try t.make(s, "FRAME", "A", 0, 0, in: p), id = s.guid(of: a.index), l = LayerLink(file: "/Designs/A & B.fig", layer: id, focus: true)
  t.check("it comes back as it was", l.focus && l.url.flatMap(LayerLink.init) == l); t.check("other links stay other links", LayerLink(file: "/Designs/A & B.fig", layer: id) != l && LayerLink(file: "/a.fig", layer: id).url.flatMap(LayerLink.init)?.focus == false && !(LayerLink(file: "/a.fig", layer: id).url?.absoluteString.contains("focus") ?? true))
  t.check("without a layer there is nothing to focus on", !LayerLink(file: "/a.fig", layer: nil, focus: true).focus && LayerLink(URL(string: "fugma://open?file=/a.fig&focus=1")!)?.focus == false); t.check("playing comes first", { let x = LayerLink(file: "/a.fig", layer: id, plays: true, focus: true); return x.plays && !x.focus && x.url.flatMap(LayerLink.init) == x }()) }
