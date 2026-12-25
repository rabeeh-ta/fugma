import Foundation
import CoreGraphics
import FigCodec

/// figtool folder designcheck : values written by hand that the file has a variable or a text style for, what is offered for them, and putting it in.
func designCheckTest(_ dir: URL) throws -> Bool {
  let b = try LayoutBench(dir, "designs"), s = b.s, m = s.modes; func check(_ w: String, _ q: Bool, _ more: @autoclosure () -> String = "") { b.check(w, q, more()) }
  func hex(_ v: Int) -> [CGFloat] { [CGFloat(v >> 16 & 255) / 255, CGFloat(v >> 8 & 255) / 255, CGFloat(v & 255) / 255, 1] }
  func text(_ t: String, _ x: CGFloat, _ y: CGFloat, _ size: CGFloat = 14, in up: Node? = nil) throws -> Node { var q = TextModel(); q.base.size = size; q.autoSize = 1; q.replace(0..<0, with: t, style: 0); var n: Node!; _ = try s.recorded { n = try s.createText(q, in: up ?? b.p, at: CGPoint(x: x, y: y)) }; return n }
  func paint(_ n: Node, _ c: Int) throws { _ = try s.change([(n, [.fill(hex(c))])]) }
  func look(_ l: [Node]? = nil, contrast: Double? = nil) -> DesignCheck { s.check(designs: l ?? b.p.children, least: contrast.map { v in { _ in v } }, backdrop: contrast.map { _ in { Painter(s, b.g.archive).backdrop($0) { true }?.rgb } }) { true }! }
  func row(_ c: DesignCheck, _ section: String, _ now: String) -> DesignCheck.Row? { c.rows.first { $0.section == section && $0.now == now } }
  func told(_ c: DesignCheck) -> String { "\n" + c.rows.map { r in "  \(r.tab.title) \(r.section) \(r.now) x\(r.seats.count): " + r.ideas.map { "\($0.name)\($0.isMatch ? " =" : "")" }.joined(separator: ", ") }.joined(separator: "\n") }

  let theme = try m.addSet("Theme", modes: ["Light", "Dark"]).1, light = m.modes(of: theme)[0].id, dark = m.modes(of: theme)[1].id
  let ids = try m.add([.init("ink", .color, [.color(hex(0x1A1A1A)), .color(hex(0xEEEEEE))]), .init("ground", .color, [.color(hex(0xFFFFFF)), .color(hex(0x111111))]), .init("secret", .color, [.color(hex(0x3366CC))]), .init("letters", .color, [.color(hex(0x5A5A5A)), .color(hex(0xBBBBBB))])], to: theme).1
  let sizes = try m.addSet("Sizes", modes: ["One"]).1, nums = try m.add([.init("space/s", .number, [.number(8)]), .init("space/m", .number, [.number(16)]), .init("round/m", .number, [.number(16)])], to: sizes).1
  _ = try m.hide([ids[2]], true); _ = try m.offer([ids[3]], in: ["TEXT_FILL"]); _ = try m.offer([nums[0], nums[1]], in: ["GAP"]); _ = try m.offer([nums[2]], in: ["CORNER_RADIUS"])

  // Colors.
  let same = try b.box("Same", 40, 40), near = try b.box("Near", 40, 40, x: 60), far = try b.box("Far", 40, 40, x: 120), secret = try b.box("Secret", 40, 40, x: 180), linked = try b.box("Linked", 40, 40, x: 240)
  try paint(same, 0x1A1A1A); try paint(near, 0x1C1C1C); try paint(far, 0xFF00FF); try paint(secret, 0x3366CC); try paint(linked, 0x1A1A1A); _ = try s.change([(linked, [.paint(.fills, .follow(0, ids[0]))])])
  var c = look(); check("the same color is a match", row(c, "Shape fill", "#1A1A1A")?.ideas.first.map { $0.name == "ink" && $0.isMatch } == true, told(c)); check("only the layer that isn't linked", row(c, "Shape fill", "#1A1A1A")?.layers.map(\.index) == [same.index], told(c))
  check("a color that is close is offered, not as a match", row(c, "Shape fill", "#1C1C1C")?.ideas.first.map { $0.name == "ink" && !$0.isMatch } == true, told(c)); check("nothing for a color the file has nothing like", row(c, "Shape fill", "#FF00FF") == nil, told(c)); check("a hidden variable isn't offered", row(c, "Shape fill", "#3366CC") == nil, told(c))
  check("letters have a variable of their own", !c.rows.contains { $0.section == "Shape fill" && $0.ideas.contains { $0.name == "letters" } }, told(c))
  let shy = try b.box("Hidden", 40, 40, x: 300); try paint(shy, 0x1D1D1D); _ = try s.change([(shy, [.visible(false)])]); check("a hidden layer is left out", row(look([try b.frame("Around", 50, 50, x: 400, way: 1, [shy])]), "Shape fill", "#1D1D1D") == nil); check("unless it is chosen", row(look([shy]), "Shape fill", "#1D1D1D") != nil)
  let glass = try b.box("Half", 40, 40, x: 360); try paint(glass, 0x1A1A1A); _ = try s.change([(glass, [.paint(.fills, .opacity(0, 0.5))])]); check("half of a color isn't a match", !look([glass]).rows.contains { $0.ideas.contains(where: \.isMatch) }, told(look([glass])))
  // Another mode has other values.
  let night = try b.frame("Night", 100, 100, y: 100, way: 1, gap: 0, pad: 0, []), inside = try b.box("Inside", 20, 20); _ = try s.move([inside], into: night, at: 0); try paint(night, 0x111111); try paint(inside, 0xEEEEEE); _ = try m.choose(dark, for: theme, on: [night]); c = look()
  check("in dark, the dark value is the match", row(c, "Frame fill", "#111111")?.ideas.first.map { $0.name == "ground" && $0.isMatch } == true && row(c, "Shape fill", "#EEEEEE")?.ideas.first.map { $0.name == "ink" && $0.isMatch } == true, told(c)); check("looked at by itself too", row(look([inside]), "Shape fill", "#EEEEEE")?.ideas.first?.isMatch == true)
  _ = try m.choose(light, for: theme, on: [night]); check("and in light not", row(look(), "Shape fill", "#EEEEEE")?.ideas.first?.isMatch != true, told(look())); _ = try m.choose(dark, for: theme, on: [night])

  // Dimensions.
  let one = try b.box("One", 20, 20), two = try b.box("Two", 20, 20), card = try b.frame("Card", 200, 100, y: 300, way: 1, gap: 16, pad: 8, [one, two]); _ = try s.change([(card, [.radius(16)])]); try paint(card, 0xFF00FF); c = look([card])
  check("the gap", row(c, "Gap", "16")?.ideas.first.map { $0.name == "space/m" && $0.isMatch } == true, told(c)); check("four sides, one layer", row(c, "Padding", "8").map { $0.seats.count == 4 && $0.layers.count == 1 && $0.ideas.first?.name == "space/s" } == true, told(c))
  check("the corners take what is made for corners", row(c, "Corner radius", "16")?.ideas.map(\.name) == ["round/m"], told(c)); check("a gap doesn't", row(c, "Gap", "16")?.ideas.contains { $0.name == "round/m" } == false, told(c))
  _ = try b.s.bind([card], Bound.gap, to: nums[1]); check("a linked gap is fine", row(look([card]), "Gap", "16") == nil, told(look([card]))); _ = try b.s.change([(card, [.flow(.gap(16))])]); check("and isn't when it is written by hand again", row(look([card]), "Gap", "16") != nil)

  // Letters.
  let head = try text("A heading", 0, 500, 24), plain = try text("Some words", 0, 560, 14), other = try text("More words", 0, 600, 24), loose = try text("Nearly", 0, 640, 23); _ = try s.newStyle("Heading", from: head, .text); for t in [head, plain, other, loose] { try paint(t, 0xFF00FF) }
  _ = try s.wear([head], .text, s.sharedStyles(.text)[0]); c = look([head, plain, other, loose]); let words = c.rows(.typography)
  check("letters like those of a style", words.contains { $0.layers.map(\.index) == [other.index] && $0.ideas.first.map { $0.name == "Heading" && $0.isMatch } == true }, told(c)); check("nearly", words.contains { $0.layers.map(\.index) == [loose.index] && $0.ideas.first?.isMatch == false }, told(c))
  check("not the text that has the style, nor one that is quite different", !words.contains { $0.layers.contains { $0 === head } }, told(c))
  // A part of a text that looks like the style.
  let mixed = try text("Large and small", 0, 700, 14); try paint(mixed, 0xFF00FF); _ = try s.changeText(mixed) { q in var t = try q.textModel(mixed); try q.restyle(&t, 0..<5, .size(24)); try q.write(mixed, t) }; c = look([mixed])
  check("a part of a text", c.rows(.typography).contains { r in r.ideas.first?.isMatch == true && r.seats.count == 1 && { if case .letters(let p?) = r.seats[0].place { return p == 0..<5 }; return false }() }, told(c))
  if let r = c.rows(.typography).first(where: { $0.ideas.first?.isMatch == true }) { try b.whole("a style for a part") { try s.mend([(r, r.ideas[0])]).step }; let t = try s.textModel(mixed); check("only that part", { if case .one = s.styleUse(t, 0..<5) { return true }; return false }() && { if case .some(.none) = s.styleUse(t, 6..<15) { return true }; return false }()); check("then it is done", !look([mixed]).rows(.typography).contains { $0.ideas.first?.isMatch == true }, told(look([mixed]))) }

  // Contrast.
  let pale = try text("Hard to read", 0, 800, 14); try paint(pale, 0xAAAAAA); check("not looked at unless asked", row(look([pale]), "Contrast", "#AAAAAA") == nil); c = look([pale], contrast: 4.5)
  check("too pale", row(c, "Contrast", "#AAAAAA").map { ($0.contrast?.now ?? 9) < 4.5 && $0.contrast?.least == 4.5 } == true, told(c)); check("only what can be read is offered", row(c, "Contrast", "#AAAAAA").map { r in !r.ideas.isEmpty && r.ideas.allSatisfy { ($0.ratio ?? 0) >= 4.5 } && r.ideas.first?.name == "letters" } == true, told(c))
  check("more is asked for the highest level", row(look([pale], contrast: 7), "Contrast", "#AAAAAA")?.ideas.contains { $0.name == "letters" } == false, told(look([pale], contrast: 7)))
  if let r = row(c, "Contrast", "#AAAAAA") { try b.whole("a color that can be read") { try s.mend([(r, r.ideas[0])]).step }; check("nothing left", row(look([pale], contrast: 4.5), "Contrast", "#5A5A5A") == nil, told(look([pale], contrast: 4.5))) }
  let bound = try text("Linked and pale", 0, 840, 14); _ = try m.add([.init("faint", .color, [.color(hex(0xCCCCCC))])], to: theme).1; let faint = s.modes.choices([.color], at: nil).first { $0.about.name == "faint" }!.id; _ = try s.change([(bound, [.paint(.fills, .follow(0, faint))])])
  check("a variable that is hard to read is told too", look([bound], contrast: 4.5).rows.contains { $0.section == "Contrast" }, told(look([bound], contrast: 4.5)))

  // Components.
  let button = try b.box("Button", 60, 20, y: 900), main = try s.makeComponent([button]).1; let copy = try s.placeCopy(of: main.index, in: b.p, at: CGPoint(x: 200, y: 900)).1; check("a copy is fine", look([copy]).rows(.components).isEmpty, told(look([copy])))
  let free = try s.detach([copy]).1; c = look(free); check("one that was detached is named", c.rows(.components).map(\.now) == ["Button"] && c.rows(.components)[0].ideas.isEmpty, told(c))
  // What the component decides isn't said again at its copies.
  try paint(main, 0x1A1A1A); let second = try s.placeCopy(of: main.index, in: b.p, at: CGPoint(x: 300, y: 900)).1; check("a copy like its component", look([second]).rows(.colors).isEmpty, told(look([second]))); check("the component itself", row(look([main]), "Frame fill", "#1A1A1A") != nil || row(look([main]), "Shape fill", "#1A1A1A") != nil, told(look([main])))
  try paint(second, 0x1C1C1C); check("a copy with a color of its own", look([second]).rows(.colors).count == 1, told(look([second])))

  if let k = ProcessInfo.processInfo.environment["KEEP"] { try s.export(from: b.g.archive, to: URL(fileURLWithPath: k)) }     // to look at in the app
  // Everything at once: one step, and nothing is left to do for what was put in.
  c = look(); let all = c.rows.compactMap { r in r.ideas.first.map { (row: r, idea: $0) } }; check("there is something to do", all.count > 5, told(c)); var no: [Refusal] = []
  try b.whole("all of it") { let r = try s.mend(all); no = r.refused; return r.step }; check("nothing refused", no.isEmpty, "\(no.map(\.message))"); c = look(); check("all done", c.rows.allSatisfy { $0.ideas.isEmpty }, told(c))
  check("linked", s.bindings(card)[6] == nums[0] && s.bindings(card)[14] == nums[2] && near.p.fills?.first?.colorVar == ids[0]); check("left alone", far.p.fills?.first?.colorVar == nil)
  try b.again { q, page in let r = q.check(designs: page.children) { true }!; check("after saving", r.rows.allSatisfy { $0.ideas.isEmpty }, r.rows.map(\.now).joined(separator: " ")) }
  check("stopped", s.check(designs: b.p.children) { false } == nil); check("counted", s.checkable([card]) == 3)
  return b.end("designcheck") }
