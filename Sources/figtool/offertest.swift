import Foundation
import CoreGraphics
import FigCodec

/// figtool folder offertest : which variables are offered where, a text's paragraphs that follow one, two sets beside each other, and the picture of a new design with unsaved work
func offerTest(_ dir: URL) throws {
  var ok = 0, bad = 0; func check(_ w: String, _ b: Bool, _ more: @autoclosure () -> String = "") { if b { ok += 1 } else { bad += 1; print("FAIL", w, more()) } }
  let fm = FileManager.default; try fm.createDirectory(at: dir, withIntermediateDirectories: true); let u = dir.appendingPathComponent("offer-\(UUID().uuidString).fig").standardizedFileURL; SavedWork.folder = dir.appendingPathComponent("work-\(UUID().uuidString)"); defer { try? fm.removeItem(at: u); try? fm.removeItem(at: SavedWork.folder) }
  try Blank.write(to: u); let g = try Engine(u), s = g.scene, m = s.modes, p = try s.page(0); s.shown = p; defer { g.stop() }
  func did<T>(_ r: (Step, T)) -> T { r.1 }; let size = CGSize(width: 536, height: 300)

  // Offered where.
  let a = did(try m.addSet("Kit", modes: ["Light", "Dark"])), b = did(try m.addSet("Kit", modes: ["light", "Dark"])), ml = m.modes(of: a), mr = m.modes(of: b)
  let ids = did(try m.add([.init("text/main", .color, [.color([0, 0, 0, 1]), .color([1, 1, 1, 1])]), .init("line", .color, [.color([0.5, 0.5, 0.5, 1])]), .init("space", .number, [.number(8)]), .init("round", .number, [.number(4)]), .init("faint", .color, [.color([1, 0, 0, 1])]), .init("only here", .number, [.number(1)])], to: a)), (ink, line, space, round, faint) = (ids[0], ids[1], ids[2], ids[3], ids[4])
  _ = try m.offer([ink], in: ["TEXT_FILL"]); _ = try m.offer([line], in: ["STROKE", "ALL_FILLS"]); _ = try m.offer([space], in: ["GAP", "PARAGRAPH_SPACING"]); _ = try m.offer([round], in: ["CORNER_RADIUS"]); _ = try m.assign(.formula(.tint(.link(ink), .number(50))), to: faint, mode: ml[0].id)
  let box = try s.create("FRAME", name: "Box", in: p, frame: CGRect(x: 0, y: 0, width: 200, height: 100)); var t = TextModel(); t.base.size = 14; t.autoSize = 1; t.replace(0..<0, with: "One\nTwo", style: 0); let words = try s.createText(t, in: p, at: CGPoint(x: 0, y: 200))
  let colours = m.choices([.color], at: box), numbers = m.choices([.number], at: box); func names(_ l: [Modes.Choice], _ use: String?, _ keep: GUID? = nil) -> [String] { Modes.fitting(l, for: use, keep: keep).map(\.about.name) }
  check("for a frame", names(colours, Modes.fill(of: box)) == ["line", "faint"], "\(names(colours, "FRAME_FILL"))"); check("for a text", names(colours, Modes.fill(of: words)) == ["text/main", "line", "faint"]); check("for a stroke", names(colours, "STROKE") == ["line", "faint"]); check("for a shadow", names(colours, "EFFECT_COLOR") == ["faint"]); check("anywhere", names(colours, nil).count == 3)
  check("for corners", names(numbers, Bound.use(Bound.radius)) == ["round", "only here"]); check("for a gap", names(numbers, Bound.use(Bound.gap)) == ["space", "only here"]); check("for one side of the padding", Bound.use(Bound.pads[2]) == "GAP" && Bound.use(Bound.sides[1]) == "STROKE_FLOAT" && Bound.use([26]) == "WIDTH_HEIGHT" && Bound.use(Bound.visible) == nil); check("the one that is there stays", names(numbers, "GAP", round) == ["space", "round", "only here"])
  check("the same answer twice", m.choices([.color, .number, .text, .bool], at: nil).allSatisfy { c in Modes.places.allSatisfy { p in c.uses.contains(p.code) == m.offered(c.id, for: p.code) } })
  let f = colours.first { $0.id == faint }!.about; check("a formula in full", f.brief == "#000000 50%" && f.told == "faint\n#000000 50%, from text/main at 50%, in Light\nKit", f.told); _ = try m.choose(ml[1].id, for: a, on: [box]); check("as it is at the layer", m.choices([.color], at: box).first { $0.id == faint }?.about.mode == "Dark")

  // The paragraphs of a text.
  _ = try s.bind([words], Bound.paragraphGap, to: space); check("room between paragraphs", try s.textModel(words).paragraphGap == 8 && s.bindings(words)[2] == space); _ = try s.bind([words], Bound.indent, to: ids[5]); check("first line", try s.textModel(words).indent == 1 && s.bindings(words)[3] == ids[5])
  let tall = words.p.size!.height; _ = try m.assign(.number(20), to: space, mode: ml[0].id); Relook.all(s, p); check("follows", abs(words.p.size!.height - tall - 12) < 0.6, "\(tall) \(words.p.size!.height)")
  _ = try s.changeTexts([words]) { _ in .paragraphGap(5) }; check("a number by hand lets go of it only", try s.textModel(words).paragraphGap == 5 && s.bindings(words) == [3: ids[5]], "\(s.bindings(words))"); _ = try s.changeTexts([words]) { _ in .firstLine(0) }; check("the first line too", s.bindings(words).isEmpty)

  // Side by side.
  _ = did(try m.add([.init("text/main", .color, [.color([0, 0, 0, 1]), .color([0, 1, 0, 1])]), .init("line", .color, [.color([0.5, 0.5, 0.5, 1])]), .init("Space", .number, [.number(20)]), .init("round", .number, [.number(4), .number(6)]), .init("faint", .color, [.color([0, 0, 0, 0.5]), .color([1, 0, 0, 1])]), .init("only there", .number, [.number(1)])], to: b))
  let c = m.compare(a, b), x = m.match(a, b); check("modes of the same name", c.columns.map(\.name) == ["Light", "Dark"]); check("what differs", c.different.map(\.name) == ["text/main", "space", "round"] && c.different.count == x.differ, "\(c.different.map(\.name)) \(x.differ)"); check("both values", c.different[0].cells.map(\.same) == [true, false] && c.different[0].cells[1].left == "#FFFFFF" && c.different[0].cells[1].right == "#00FF00")
  check("in one only", c.alone.map(\.name) == ["only here", "only there"] && c.alone[0].b == nil && c.alone[1].a == nil && c.alone[1].cells[0].left == ""); check("where it comes from", c.rows.first { $0.name == "faint" }?.cells[0].leftFrom == "text/main at 50%"); check("the other way round", m.compare(b, a).different.count == 3)
  // Names that stand twice count once, so both sets add up.
  let t1 = did(try m.addSet("Twice", modes: ["One"])), t2 = did(try m.addSet("Twice too", modes: ["One"])); _ = try m.add([.init("x", .number, [.number(1)]), .init("y", .number, [.number(1)]), .init("z", .number, [.number(1)])], to: t1); let l2 = did(try m.add([.init("x", .number, [.number(1)]), .init("q", .number, [.number(2)]), .init("w", .number, [.number(2)])], to: t2)); _ = try? m.rename([l2[1]: "x"])
  let tw = m.compare(t2, t1), wt = m.compare(t1, t2), dup = m.groups(items: true).first { $0.id == t2 }!.items.filter { $0.name == "x" }.count; check("adds up", tw.shared + tw.onlyRight == 3 && wt.shared + wt.onlyLeft == 3 && tw.shared == 1 && wt.shared == 1 && tw.twice.left == (dup == 2 ? 1 : 0) && wt.twice.right == tw.twice.left, "\(tw.shared) \(tw.onlyLeft) \(tw.onlyRight) \(tw.twice) \(wt.shared) \(dup)"); check("a second one of a name is not alone", !wt.alone.contains { $0.name == "x" })
  let third = did(try m.addSet("Other", modes: ["Plain"])); _ = try m.add([.init("space", .number, [.number(1)])], to: third); let q = m.compare(a, third); check("no mode in common", q.columns.map(\.name) == ["No mode chosen"] && q.different.map(\.name) == ["space"] && q.different[0].cells[0].left == "20"); check("the same name first", m.rivals(of: a).map(\.set) == [b, third])

  // The picture of a design that was never saved.
  func pixel(_ i: CGImage, _ x: Int, _ y: Int) -> [Int] { let d = i.dataProvider!.data! as Data, o = y * i.bytesPerRow + x * 4; return [Int(d[o + 2]), Int(d[o + 1]), Int(d[o])] }
  check("nothing waits", SavedWork.picture(of: u, size) == nil); _ = try s.edit(box, .paint(.fills, .color(0, [1, 0, 0, 1]))); let work = SavedWork(u, g.archive); try work.save(s.doc.changes, images: g.archive.added)
  if let i = SavedWork.picture(of: u, size) { let k = Painter.bounds(p); check("its size", i.width == 536 && i.height == 300); check("the frame is in it", pixel(i, Int(268 + (box.p.size!.width / 2 - k.midX)), Int(150 + (50 - k.midY))) == [255, 0, 0], "\(pixel(i, 268, 60)) \(k)"); if CommandLine.arguments.contains("picture"), let d = Painter.png(i) { try d.write(to: dir.appendingPathComponent("picture.png")) } } else { check("a picture", false) }
  try work.keep(); check("found as before afterwards", SavedWork.find(u, g.archive).count == 1 && SavedWork.picture(of: u, size) != nil); check("not for another design", SavedWork.picture(of: u.appendingPathExtension("x"), size) == nil)
  print("offertest: \(ok) right, \(bad) wrong"); if bad > 0 { exit(1) }
}

/// figtool file offerreal : on a real design, how long the lists take and whether both ways of comparing sets agree. Numbers only.
func offerReal(_ file: URL) throws {
  func ms(_ t: Date) -> String { String(format: "%.1f ms", Date().timeIntervalSince(t) * 1000) }; let g = try Engine(file), m = g.scene.modes; defer { g.stop() }
  for k in [Modes.Kind.color, .number, .text] { var t = Date(); let l = m.choices([k], at: nil); print(k, l.count, "read in", ms(t)); t = Date(); _ = m.choices([k], at: nil); print("  again in", ms(t)); for p in Modes.places(for: k) { print("  ", p.code, Modes.fitting(l, for: p.code).count) }; print("   without a value", l.filter { $0.about.value == nil }.count, "no words", l.filter { $0.about.brief == "Not known here" || $0.about.brief == "No value" }.count) }
  let sets = m.groups(items: true, empty: true); var wrong = 0; for (i, a) in sets.enumerated() { for r in m.rivals(of: a.id).prefix(4) { let t = Date(), c = m.compare(a.id, r.set); print("set", i, "with", sets.firstIndex { $0.id == r.set } ?? -1, ":", c.columns.count, "modes,", c.shared, "in both,", c.different.count, "differ,", c.alone.count, "in one, in", ms(t)); if Set(c.different.compactMap(\.a)).count != r.match.differ && c.twice.right == 0 || Set(c.rows.filter(\.both).compactMap(\.a)).count != r.match.count || c.shared + c.onlyLeft != Set(a.items.map { $0.name.lowercased() + "\($0.kind)" }).count && c.twice.left == 0 { wrong += 1; print("FAIL the two counts differ:", r.match.differ, r.match.count) } } }
  print("offerreal:", wrong, "wrong"); if wrong > 0 { exit(1) }
}
