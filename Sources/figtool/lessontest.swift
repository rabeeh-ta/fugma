import Foundation
import CoreGraphics
import ImageIO
import FigCodec

/// figtool folder lessontest : what Figma's beginner course says happens, step by step (help pages 30974070391191 to 31010011820311).
func lessonTest(_ dir: URL) throws -> Bool {
  let b = try LayoutBench(dir, "lesson"), s = b.s, p = b.p; func names(_ l: [Node]) -> [String] { l.map { $0.p.name ?? "" } }
  // "Figma will automatically name the new frames Shape 2, Shape 3, and so on"
  let shape = try b.box("Shape 1", 100, 80, "FRAME"); var last = shape, got: [String] = []
  for k in 1...3 { let (st, l) = try s.duplicate([last], by: CGPoint(x: 120, y: 0)); last = l[0]; got += names(l); if k == 3 { _ = s.revert(st, b.g.archive); b.check("undone", names(p.children).filter { $0.hasPrefix("Shape") } == ["Shape 1", "Shape 2", "Shape 3"], "\(names(p.children))"); _ = try s.duplicate([p.children.last!], by: CGPoint(x: 120, y: 0)) } }
  b.check("each copy counts on", got == ["Shape 2", "Shape 3", "Shape 4"], "\(got)"); let two = try s.duplicate([shape, p.children.last!], by: CGPoint(x: 0, y: 200)).1; b.check("several at once", Set(names(two)).count == 2 && names(two).allSatisfy { $0 == "Shape 5" || $0 == "Shape 6" }, "\(names(two))")
  let plain = try b.box("Hero", 50, 50, x: 0, y: 500), copy = try s.duplicate([plain], by: CGPoint(x: 60, y: 0)).1[0]; b.check("a name without a number stays", copy.p.name == "Hero")
  let main = try s.makeComponent([b.box("Dot 1", 20, 20, x: 0, y: 700, "FRAME")]).1, one = try s.placeCopy(of: main.index, in: p, at: CGPoint(x: 100, y: 710)).1; b.check("an instance keeps the name of its component", try s.duplicate([one], by: CGPoint(x: 40, y: 0)).1[0].p.name == one.p.name)
  // "Since our layers were already arranged into multiple rows, Figma automatically set the Direction to Wrap"
  var skills: [Node] = []; let places: [(x: CGFloat, y: CGFloat, w: CGFloat)] = [(0, 0, 90), (100, 0, 40), (160, 0, 90), (260, 0, 40), (0, 60, 90), (100, 60, 40), (160, 60, 90), (260, 60, 40)]
  for (i, r) in places.enumerated() { let n = try b.box("Skill \(i)", r.w, 40, x: 1000 + r.x, y: r.y); skills.append(n) }
  let was = skills.map(\.pageFrame), (st, list) = try s.autoLayout([skills[3], skills[0], skills[6], skills[1], skills[2], skills[5], skills[4], skills[7]])
  b.check("rows become a wrapping frame", list.p.stack == 1 && list.p.flow?.wrap == true, "\(list.p.stack ?? 0) \(String(describing: list.p.flow?.wrap))"); b.check("in the order they are read", names(list.children) == (0..<8).map { "Skill \($0)" }, "\(names(list.children))")
  func still(_ a: CGRect, _ c: CGRect) -> Bool { abs(a.minX - c.minX) < 11 && abs(a.minY - c.minY) < 1 }
  let now = list.children.map(\.pageFrame); b.check("everything stays where it was", Swift.zip(now, was).allSatisfy(still), "\(now)"); b.check("the gaps", list.p.gap == 20 || list.p.gap == 10, "\(list.p.gap ?? -1)"); b.check("between the rows", list.p.flow?.crossGap == 20, "\(list.p.flow?.crossGap ?? -1)")
  b.check("a frame of auto layout doesn't clip", list.p.noClip == true); _ = st
  let c1 = try b.box("A", 80, 20, x: 2000, y: 0), c2 = try b.box("B", 80, 20, x: 2000, y: 30), c3 = try b.box("C", 80, 20, x: 2000, y: 60), column = try s.autoLayout([c1, c2, c3]).1; b.check("a column stays one", column.p.stack == 2 && column.p.flow?.wrap != true)
  let r1 = try b.box("D", 30, 20, x: 2200, y: 0), r2 = try b.box("E", 30, 20, x: 2240, y: 4), r3 = try b.box("F", 30, 20, x: 2280, y: 0), row = try s.autoLayout([r1, r2, r3]).1; b.check("and so does a row", row.p.stack == 1 && row.p.flow?.wrap != true)
  // "You can't apply boolean operations to container elements like sections or frames"
  let ring = try b.box("Ring", 40, 40, x: 2400), holder = try b.box("Holder", 60, 60, x: 2420, "FRAME"); b.refused("no union with a frame") { _ = try s.combine([ring, holder], .union) }
  // "Select the check icon component and hold the shortcut while dragging your cursor to create an instance. Drag the instance into the selected variant" (39989625366423)
  let check = try s.makeComponent([b.box("check", 10, 10, x: 3000, y: 0, "FRAME")]).1, boxes = try s.makeComponent([b.box("checkbox/default", 24, 24, x: 3100, y: 0, "FRAME")]).1
  let more = try s.addVariant(boxes), home = more.1.parent!; b.check("the first property is Property 1", s.variantGrid(home).map(\.name) == ["Property 1"] && s.variantGrid(home)[0].values == ["default", "Variant2"], "\(s.variantGrid(home))")
  let spot = CGPoint(x: boxes.pageFrame.midX, y: boxes.pageFrame.midY); b.check("a component itself goes into the set", s.destination(spot, [check], in: p)?.into === home); b.check("a copy of it into the variant", s.destination(spot, [check], in: p, copy: true)?.into === boxes)
  let far = CGPoint(x: spot.x - check.pageFrame.midX, y: spot.y - check.pageFrame.midY), (put, new) = try s.drop([check], into: boxes, at: 0, by: far, copy: true)
  b.check("an instance is in it", new.count == 1 && new[0].p.type == "INSTANCE" && new[0].parent === boxes && abs(new[0].pageFrame.midX - spot.x) < 0.01 && abs(new[0].pageFrame.midY - spot.y) < 0.01, "\(new.map(\.pageFrame)) \(spot)"); b.check("the component stays", check.parent === p && check.p.type == "SYMBOL")
  b.check("no copy of a component in itself", s.destination(CGPoint(x: check.pageFrame.midX, y: check.pageFrame.midY), [check], in: p, copy: true)?.into !== check); b.check("nor in one that it holds", !s.welcomes([boxes], in: check, copy: true) || !s.isVariantSet(home)); _ = s.revert(put, b.g.archive); b.check("undone too", boxes.children.isEmpty)
  b.check("a variant's copy stays in its set", s.destination(spot, [more.1], in: p, copy: true)?.into !== boxes); _ = try s.renameAxis(more.1, "Property 1", to: "state"); b.check("renamed from a variant", s.variantGrid(home).map(\.name) == ["state"])
  // "To snap the bounding box to the shape's true boundary, you can flatten the shape" (360040450133)
  let bar = try b.box("Bar", 40, 10, x: 3300, y: 0); var t = CGAffineTransform(translationX: 3300, y: 100); t = CGAffineTransform(rotationAngle: .pi / 4).concatenating(t); _ = try s.change([(bar, [.transform(t)])]); let around = bar.pageFrame, flat = try s.flatten([bar]).1, z = flat.p.transform!
  b.check("flattened, it isn't turned", abs(z.a - 1) < 1e-6 && abs(z.b) < 1e-6 && abs(flat.pageFrame.width - around.width) < 0.1 && abs(flat.pageFrame.minX - around.minX) < 0.1 && abs(flat.p.size!.width - around.width) < 0.1, "\(z) \(flat.pageFrame) \(around)")
  b.refused("a plain vector is one already") { _ = try s.flatten([flat]) }; _ = try s.change([(flat, [.transform(CGAffineTransform(rotationAngle: .pi / 4).concatenating(z))])]); let twice = try s.flatten([flat]).1; b.check("a turned vector too", abs(twice.p.transform!.b) < 1e-6)
  // The color of the section behind components in Assets (31010075634967)
  let area = try b.box("Area", 400, 300, x: 3600, y: 0, "SECTION"); _ = try s.change([(area, [.paint(.fills, .color(0, [0.2, 0.1, 0.4, 1]))])]); let deep = try s.makeComponent([b.box("Deep", 20, 20, x: 3620, y: 20, "FRAME")]).1; _ = try s.move([deep], into: area, at: 0)
  let on = s.grounds([deep.index, check.index]); b.check("its section's color", on[deep.index].map { abs($0[0] - 0.2) < 0.01 && abs($0[2] - 0.4) < 0.01 } == true && on[check.index] == nil, "\(on)")
  // A slot with more in it than the variant has: "accommodate varying lengths" (39989625366423)
  let line = try b.box("Row", 100, 20, x: 4200, y: 0), hold = try s.autoLayout([line]).1; _ = try s.change([(hold, [.rename("Slot"), .flow(.direction(2))])]); let list2 = try s.makeComponent([s.autoLayout([hold]).1]).1; _ = try s.makeProperty(hold, .slot, name: "Items")
  let other = try s.addVariant(list2).1; _ = try s.change([(other, [.flow(.pads([30, 30, 30, 30]))])]); let use = try s.placeCopy(of: list2.index, in: p, at: CGPoint(x: 4600, y: 100)).1; func slot() -> Node? { s.slots(of: use).first }
  b.check("the panel's row finds its slot in a set", s.properties(use).filter { $0.kind == .slot }.allSatisfy { s.slot(of: use, for: $0.id) === slot() } && s.properties(use).contains { $0.kind == .slot }, "\(s.properties(use).map(\.name)) \(String(describing: slot().flatMap(s.slotSource)))")
  for k in 1...2 { _ = try s.move([b.box("More \(k)", 100, 20, x: 5000, y: 0)], into: slot()!, at: k) }; let tall = slot()!.p.size!.height, all = use.p.size!.height; b.check("three rows", slot()!.children.count == 3 && tall >= 60, "\(tall)")
  let turned = try s.swap(use, to: other.index); b.check("as high as what is in it", slot()?.children.count == 3 && abs(slot()!.p.size!.height - tall) < 0.5 && Solver.off(slot()!) == nil, "\(slot()!.p.size!) \(tall) \(Solver.off(slot()!) ?? "")"); b.check("so is the instance", use.p.size!.height > all + 1, "\(use.p.size!.height) \(all)"); let undo = s.revert(turned, b.g.archive); b.check("undone", abs(use.p.size!.height - all) < 0.01 && slot()?.children.count == 3); _ = s.revert(undo, b.g.archive)
  // The same in a row, which grows sideways
  _ = try s.change([(hold, [.flow(.direction(1))])]); _ = try s.change([(other.children[0], [.flow(.direction(1))])]); b.check("sideways as well", Solver.off(slot()!) == nil && slot()!.p.size!.width > 300, "\(slot()!.p.size!)"); let across = slot()!.p.size!.width
  let home2 = try s.swap(use, to: list2.index); b.check("and back", abs(slot()!.p.size!.width - across) < 0.5 && Solver.off(slot()!) == nil, "\(slot()!.p.size!) \(across)"); _ = s.revert(home2, b.g.archive)
  try b.again { s, q in let l = q.children.filter { $0.p.type == "INSTANCE" && $0.pageFrame.minX > 4500 }.flatMap(s.slots(of:)); b.check("and in the file", l.count == 1 && abs(l[0].p.size!.width - across) < 0.5, "\(l.map { $0.p.size! })") }; _ = turned
  // A variant copied with Option: another variant in its own set, an instance anywhere else
  let wide = try s.makeComponent([b.box("Holder of parts", 200, 200, x: 5400, y: 0, "FRAME")]).1, mid = CGPoint(x: wide.pageFrame.midX, y: wide.pageFrame.midY), one1 = more.1, beside = home.children.first { $0 !== one1 }!
  b.check("a variant's copy goes into another component", s.destination(mid, [one1], in: p, copy: true)?.into === wide); b.check("the variant itself doesn't", s.destination(mid, [one1], in: p)?.into !== wide); b.check("over its sister it stays in the set", s.destination(CGPoint(x: beside.pageFrame.midX, y: beside.pageFrame.midY), [one1], in: p, copy: true)?.into !== beside)
  let (_, landed) = try s.drop([one1], into: wide, at: 0, by: CGPoint(x: mid.x - one1.pageFrame.midX, y: mid.y - one1.pageFrame.midY), copy: true); b.check("and is an instance there", landed.count == 1 && landed[0].p.type == "INSTANCE" && landed[0].parent === wide && home.children.count == 2, "\(landed.map { $0.p.type ?? "" }) \(home.children.count)")
  // A picture pasted on shapes, also on ones whose fill can't be seen, and on one in an instance (31010075634967)
  let dots = CGContext(data: nil, width: 8, height: 6, bitsPerComponent: 8, bytesPerRow: 32, space: CGColorSpace(name: CGColorSpace.sRGB)!, bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue)!; dots.setFillColor(CGColor(red: 1, green: 0, blue: 0, alpha: 1)); dots.fill(CGRect(x: 0, y: 0, width: 8, height: 6))
  let png = NSMutableData(), to = CGImageDestinationCreateWithData(png, "public.png" as CFString, 1, nil)!; CGImageDestinationAddImage(to, dots.makeImage()!, nil); CGImageDestinationFinalize(to); let photo = try Photo(png as Data, name: "Dots")
  func whole(_ n: Node) -> Bool { let f = n.p.fills ?? []; return f.count == 1 && f[0].type == 5 && f[0].visible && f[0].opacity == 1 }
  let faint = try b.box("Faint", 40, 30, x: 5800, y: 0), hidden = try b.box("Hidden", 40, 30, x: 5850, y: 0); _ = try s.change([(faint, [.paint(.fills, .opacity(0, 0.2)), .paint(.fills, .add)]), (hidden, [.paint(.fills, .visible(0, false))])])
  let put2 = try s.fill([faint, hidden], only: photo, b.g.archive); b.check("the picture is seen", whole(faint) && whole(hidden), "\(faint.p.fills ?? [])"); _ = s.revert(put2, b.g.archive); b.check("and gone again", faint.p.fills?.count == 2 && hidden.p.fills?.first?.visible == false)
  let frame3 = try b.box("Card with a place", 100, 80, x: 5900, y: 0, "FRAME"), place = try b.box("Place", 60, 40); _ = try s.move([place], into: frame3, at: 0); let card3 = try s.makeComponent([frame3]).1, inst = try s.placeCopy(of: card3.index, in: p, at: CGPoint(x: 6200, y: 100)).1
  _ = try s.fill([inst.children[0]], only: photo, b.g.archive); b.check("in an instance", whole(inst.children[0]) && card3.children[0].p.fills?.first?.type == 0, "\(inst.children[0].p.fills ?? [])"); try b.again { _, q in let l = q.children.filter { $0.p.type == "INSTANCE" && $0.p.name == "Card with a place" }; b.check("in the file as well", l.count == 1 && whole(l[0].children[0])) }
  // The names Figma writes
  if Fonts.has("Inter", "Semi Bold") { let l = Fonts.styles("Inter").map(\.name); b.check("Inter says Semi Bold", l.contains("Semi Bold") && !l.contains("SemiBold"), "\(l)"); b.check("found by either name", Fonts.has("Inter", "SemiBold") && Fonts.nearest("Inter", to: "SemiBold", of: "Poppins") == "Semi Bold") }
  if Fonts.has("Poppins", "SemiBold") { b.check("Poppins says SemiBold", Fonts.styles("Poppins").map(\.name).contains("SemiBold")) }
  return b.end("lessontest") }
