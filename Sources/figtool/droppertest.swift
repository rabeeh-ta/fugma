import Foundation
import CoreGraphics
import FigCodec

/// figtool folder droppertest : what a color picked from the design comes from, and giving it to layers alone, with its variable, with its style, or as a new style.
func dropperTest(_ dir: URL) throws -> Bool {
  let x = try PaintLab(dir, "pick"), s = x.s, m = s.modes; let red: [CGFloat] = [0.8, 0.2, 0.1], blue: [CGFloat] = [0.1, 0.3, 0.9], green: [CGFloat] = [0.2, 0.7, 0.3]
  func near(_ a: [CGFloat], _ b: [CGFloat]) -> Bool { Swift.zip(a.prefix(3), b).allSatisfy { abs($0 - $1) < 0.004 } }
  func look(_ n: Node) -> String { (n.p.fills ?? []).map { p in p.color.prefix(3).map { String(format: "%.3f", $0) }.joined(separator: " ") + " \(p.type) \(p.colorLink.map { "\($0)" } ?? "-")" }.joined(separator: ", ") + " | " + style(n) }
  func style(_ n: Node) -> String { if case .one(let t)? = s.styleUses(n)[.fill] { return t.name }; return "-" }
  func name(_ o: ColorOrigin?) -> String { o.map { ($0.isStyle ? "style " : "variable ") + $0.name } ?? "none" }
  var id: GUID!; _ = try s.recorded { let set = try m.addSet("Colors").1; id = try m.add([.init("Brand / Red", .color, [.color(red + [1])])], to: set).1[0] }

  // MARK: Where a color comes from
  let plain = try x.box(CGRect(x: 0, y: 0, width: 80, height: 80), blue), tied = try x.box(CGRect(x: 100, y: 0, width: 80, height: 80), red, [.paint(.fills, .follow(0, id))])
  x.check("a color of its own", s.origin(of: blue, in: [plain]) == nil); x.check("from a variable", name(s.origin(of: red, in: [tied])) == "variable Brand/Red", name(s.origin(of: red, in: [tied])))
  if case .variable(let g)? = s.origin(of: red, in: [tied])?.kind { x.check("and which one", g == id) } else { x.check("and which one", false) }
  x.check("another color of the same layer has no name", s.origin(of: [0.8, 0.25, 0.1], in: [tied]) == nil); x.check("as close as eight bits allow", s.origin(of: red.map { ($0 * 255).rounded() / 255 }, in: [tied]) != nil); x.check("nothing under the pointer", s.origin(of: red, in: []) == nil)
  let worn = try x.box(CGRect(x: 200, y: 0, width: 80, height: 80), [1, 1, 1]); let (_, sea) = try s.newStyle("Sea / Deep", "For water", color: green, for: [worn])
  x.check("a new style is worn at once", style(worn) == "Sea / Deep" && near(worn.p.fills![0].color, green), look(worn)); x.check("its note stays with it", s.sharedStyles(.fill).first { $0.name == "Sea / Deep" }?.note == "For water"); x.check("from a style", name(s.origin(of: green, in: [worn])) == "style Sea / Deep", name(s.origin(of: green, in: [worn])))
  // The topmost paint counts, a hidden one and a see-through one never do, and a layer without the color lets what lies behind it speak.
  let two = try x.box(CGRect(x: 300, y: 0, width: 80, height: 80), red, [.paint(.fills, .follow(0, id)), .paint(.fills, .add), .paint(.fills, .color(1, red))]); x.check("a plain paint over it", (two.p.fills?.count ?? 0) == 2 && s.origin(of: red, in: [two]) == nil, look(two))
  try x.set(two, .paint(.fills, .visible(1, false))); x.check("a hidden paint over it", name(s.origin(of: red, in: [two])) == "variable Brand/Red"); try x.set(tied, .paint(.fills, .opacity(0, 0.5))); x.check("a see-through paint is another color", s.origin(of: red, in: [tied]) == nil); try x.set(tied, .paint(.fills, .opacity(0, 1)))
  let wall = try x.box(CGRect(x: 400, y: 0, width: 200, height: 200), red, [.paint(.fills, .follow(0, id))], type: "FRAME"), glass = try x.box(CGRect(x: 20, y: 20, width: 40, height: 40), blue, in: wall); x.check("what lies behind", name(s.origin(of: red, in: [glass, wall])) == "variable Brand/Red" && s.origin(of: blue, in: [glass, wall]) == nil)
  let edged = try x.box(CGRect(x: 700, y: 0, width: 80, height: 80), blue, [.paint(.strokes, .add), .paint(.strokes, .color(0, red)), .strokeWeight(8), .paint(.strokes, .follow(0, id))]); x.check("a stroke", name(s.origin(of: red, in: [edged])) == "variable Brand/Red" && s.origin(of: blue, in: [edged]) == nil, "\(edged.p.strokes ?? [])")

  // MARK: Giving it to layers
  let a = try x.box(CGRect(x: 0, y: 300, width: 80, height: 80), [1, 1, 1]), b = try x.box(CGRect(x: 100, y: 300, width: 80, height: 80), [0, 0, 0]); let from = s.origin(of: red, in: [tied]), wear = s.origin(of: green, in: [worn])
  try x.whole("only the color", a, look) { try s.fill([a, b], picked: red, from: nil) }; x.check("both layers", near(b.p.fills![0].color, red) && a.p.fills![0].colorLink == nil)
  try x.whole("with its variable", a, look) { try s.fill([a, b], picked: red, from: from) }; x.check("both follow it", [a, b].allSatisfy { $0.p.fills![0].colorLink == id })
  try x.whole("a color ends the following", a, look) { try s.fill([a], picked: blue, from: nil) }; x.check("no longer tied", a.p.fills![0].colorLink == nil && near(a.p.fills![0].color, blue))
  try x.whole("with its style", a, look) { try s.fill([a, b], picked: green, from: wear) }; x.check("both wear it", style(a) == "Sea / Deep" && style(b) == "Sea / Deep"); try x.whole("a color takes the style off", a, look) { try s.fill([a], picked: blue, from: nil) }; x.check("no style", style(a) == "-", look(a))
  try x.whole("a variable takes the style off", b, look) { try s.fill([b], picked: red, from: from) }; x.check("tied, not worn", style(b) == "-" && b.p.fills![0].colorLink == id, look(b))
  let none = try x.box(CGRect(x: 200, y: 300, width: 80, height: 80), [1, 1, 1]); try x.set(none, .paint(.fills, .remove(0))); try x.whole("a layer without a fill", none, look) { try s.fill([none], picked: red, from: from) }; x.check("gets one that follows", none.p.fills?.count == 1 && none.p.fills?[0].colorLink == id, look(none))
  let many = try x.box(CGRect(x: 300, y: 300, width: 80, height: 80), blue, [.paint(.fills, .add), .paint(.fills, .color(1, green))]); try x.whole("the first plain fill", many, look) { try s.fill([many], picked: red, from: nil) }; x.check("the other one stays", near(many.p.fills![0].color, red) && near(many.p.fills![1].color, green), look(many))

  // MARK: Making something of it
  let c = try x.box(CGRect(x: 0, y: 600, width: 80, height: 80), [1, 1, 1]); try x.whole("a new style", c, look) { try s.newStyle("Fire", "", color: red, for: [c]).0 }; x.check("worn", style(c) == "Fire" && near(c.p.fills![0].color, red)); x.refused("a style without a name") { _ = try s.newStyle("  ", "", color: red, for: [c]) }
  let count = s.sharedStyles(.fill).count, (_, alone) = try s.newStyle("Alone", "", color: blue, for: []); x.check("a style for no layer", s.sharedStyles(.fill).count == count + 1 && alone.name == "Alone")
  x.check("busy or not", x.g.now { 7 } == 7); _ = sea

  // MARK: Saved and opened again
  let boxes = [a, b, c, none, worn, tied].map { ($0.pageFrame, look($0)) }
  try x.again { e, p in let z = e.scene; func seen(_ n: Node) -> String { var t = "-"; if case .one(let q)? = z.styleUses(n)[.fill] { t = q.name }; return (n.p.fills ?? []).map { p in p.color.prefix(3).map { String(format: "%.3f", $0) }.joined(separator: " ") + " \(p.type) \(p.colorLink.map { "\($0)" } ?? "-")" }.joined(separator: ", ") + " | " + t }
    for (k, w) in boxes.enumerated() { let n = p.children.first { abs($0.pageFrame.minX - w.0.minX) < 0.1 && abs($0.pageFrame.minY - w.0.minY) < 0.1 }; x.check("kept \(k)", n.map(seen) == w.1, "\(n.map(seen) ?? "gone") not \(w.1)") }
    if let n = p.children.first(where: { abs($0.pageFrame.minX - 200) < 0.1 && $0.pageFrame.minY < 1 }) { x.check("the name is found again", z.origin(of: green, in: [n])?.name == "Sea / Deep") } }
  return x.done("droppertest") }
