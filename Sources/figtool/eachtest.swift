import Foundation
import CoreGraphics
import FigCodec

/// figtool folder eachtest : a sum for several layers that differ. For every number a field can show, each layer has to get the result for its own number; one number for all of them is a failure.
func eachTest(_ dir: URL) throws -> Bool {
  setvbuf(stdout, nil, _IOLBF, 0); var ok = 0, bad = 0; func check(_ w: String, _ b: Bool, _ more: @autoclosure () -> String = "") { if b { ok += 1 } else { bad += 1; print("FAIL", w, more()) } }
  let fm = FileManager.default; try fm.createDirectory(at: dir, withIntermediateDirectories: true); let u = dir.appendingPathComponent("each.fig"), v = dir.appendingPathComponent("each-out.fig"); defer { for x in [u, v] { try? fm.removeItem(at: x) } }
  try Blank.write(to: u); let g = try Engine(u), s = g.scene, p = try s.page(0); defer { g.stop() }; s.shown = p

  // What was typed
  func about(_ t: String, _ mixed: Bool = true, _ share: Bool = true) -> Double? { FieldSum.about(t, mixed: mixed, share: share).flatMap { FieldSum.evaluate($0, x: 80) } }
  for (t, want) in [("+2", 82.0), ("*2", 160), ("/4", 20), ("^2", 6400), ("Mixed+100", 180), ("Mixed/2", 40), ("mixed - 10", 70), ("50%", 40), ("150 %", 120), ("(x/2)+6", 46), ("x-5", 75)] { let r = about(t); check("typed \(t)", r.map { abs($0 - want) < 1e-9 } == true, "\(r ?? -1)") }
  for t in ["20", "-20", "1,440", "abc", "", "Mixed"] where t != "Mixed" { check("\(t) is no sum", about(t) == nil) }
  check("a share only where the number isn't in per cent", about("50%", true, false) == nil); check("one number: 50% is not for each", about("50%", false) == nil); check("one number: *2", about("*2", false) == 160); check("one number: +5 is five", about("+5", false) == nil)

  // Pairs of layers, and one that differs in itself
  var made: [String: [Node]] = [:]
  func box(_ name: String, _ e: [Edit], type: String = "FRAME") throws -> Node { var n: Node!; _ = try s.recorded { n = try s.create(type, name: name, in: p, frame: CGRect(x: 0, y: 0, width: 100, height: 80)) }; for x in e { _ = try s.change([(n, [x])]) }; return n }
  let line: Edit = .paint(.strokes, .add); func dashed(_ d: [CGFloat]) -> Edit { .look(.dash(d)) }
  made["box"] = [try box("A", [.opacity(0.3), .radius(4), .look(.smoothing(0.2)), line, .strokeWeight(2), dashed([4, 6])]), try box("B", [.opacity(0.4), .radius(10), .look(.smoothing(0.3)), line, .strokeWeight(5), dashed([10, 3])]),
    try box("C", [.opacity(0.1), .look(.corners([1, 2, 3, 4])), .look(.smoothing(0.1)), line, .look(.sides([1, 2, 3, 4])), dashed([7])]), try box("Plain", [.opacity(0.2)])]
  for (n, m) in [(0, 40), (1, 60), (2, 90)] { _ = try s.change([(made["box"]![n], [.shape(.miter(CGFloat(m)))])]) }
  let vector = "ELLIPSE"
  made["drawn"] = [try box("D", [line, .shape(.rough(.drawn((frequency: 1, wiggle: 0.2, smoothen: 0.3)))), .shape(.rough(.trim(0.1, 0.4)))], type: vector), try box("E", [line, .shape(.rough(.drawn((frequency: 3, wiggle: 0.5, smoothen: 0.4)))), .shape(.rough(.trim(0.2, 0.3)))], type: vector), try box("Even", [line], type: vector)]
  let brushes = s.brushChoices().filter(\.scatters); made["brush"] = []
  if let b = brushes.first { for (i, k) in [0.5, 0.8].enumerated() { let n = try box("Brush \(i)", [line], type: vector); _ = try s.paint([n], brush: b.id, own: b.own); var q = Rough.Scatter(); q.gap = k; q.wiggle = k / 2; q.sizes = k / 4; q.rotation = k * 10; q.turn = k * 20; _ = try s.change([(n, [.shape(.rough(.scatter(q)))])]); made["brush"]!.append(n) } }
  check("there is a brush that repeats", made["brush"]!.count == 2)
  func text(_ t: String, _ f: (Scene, inout TextModel) throws -> Void) throws -> Node { var m = TextModel(); m.base.family = "Inter"; m.base.style = "Regular"; m.base.size = 20; m.autoSize = 1; m.replace(0..<0, with: t, style: 0); try f(s, &m); var n: Node!; _ = try s.recorded { n = try s.createText(m, in: p, at: .zero) }; return n }
  func look(_ size: CGFloat, _ line: TextStyle.Measure, _ gap: TextStyle.Measure, _ clear: CGFloat, _ thick: CGFloat, _ away: CGFloat) -> [TextChange] { [.size(size), .line(line), .spacing(gap), .color([1, 0, 0, clear]), .decoration(1), .lineThickness(.init(thick, 1)), .lineOffset(.init(away, 1)), .lineColor([0, 0, 1, clear / 2])] }
  let one = look(16, .init(20, 1), .init(2, 2), 0.4, 2, 3), two = look(30, .init(1.5, 0), .init(4, 1), 0.2, 4, 1)
  func rows(_ gap: CGFloat, _ first: CGFloat, _ list: CGFloat, _ most: Int) -> [TextChange] { [.paragraphGap(gap), .firstLine(first), .listGap(list), .list(1), .truncate(true), .maxLines(most)] }
  made["text"] = [try text("One\nmore", { s, m in for c in one + rows(4, 6, 8, 2) { try s.restyle(&m, nil, c) } }), try text("Another\none\nhere", { s, m in for c in two + rows(10, 12, 14, 3) { try s.restyle(&m, nil, c) } }),
    try text("Hello world", { s, m in for c in one { try s.restyle(&m, 0..<5, c) }; for c in two { try s.restyle(&m, 5..<11, c) } })]
  if Fonts.has("Montserrat", "Regular") { made["axis"] = [300, 600].compactMap { w in try? text("Wide", { s, m in try s.restyle(&m, nil, .font("Montserrat", "Regular")); try s.restyle(&m, nil, .axis(0x77676874, CGFloat(w))) }) } }
  func grid(_ gap: CGFloat) throws -> Node { let n = try box("Grid", []); _ = try s.change([(n, [.flow(.grid)])]); _ = try s.change([(n, [.flow(.gridGap(row: gap, column: gap + 3))])]); return n }; made["grid"] = [try grid(4), try grid(9)]

  func kind(_ k: LayerNumber) -> String { switch k { case .frequency, .wiggle, .smoothen, .trimStart, .trimEnd: "drawn"; case .brushGap, .brushWiggle, .sizeJitter, .brushRotation, .angularJitter: "brush"; case .columnGap, .rowGap: "grid"; case .axis: "axis"
    case .fontSize, .lineHeight, .letterSpacing, .textOpacity, .underlineThickness, .underlineOffset, .underlineOpacity, .paragraphSpacing, .paragraphIndent, .listSpacing, .maxLines: "text"; default: "box" } }
  func near(_ a: [[Double]], _ b: [[Double]]) -> Bool { a.count == b.count && Swift.zip(a, b).allSatisfy { x, y in x.count == y.count && Swift.zip(x, y).allSatisfy { abs($0 - $1) < 0.02 } } }
  for k in LayerNumber.all {
    guard let l = made[kind(k)], l.count > 1 else { check("\(k): layers to try it on", kind(k) == "axis" && !Fonts.has("Montserrat", "Regular")); continue }
    let was = try l.map { try s.numbers(k, $0) }; check("\(k): the layers differ", Set(was.filter { !$0.isEmpty }).count > 1 && was[0].count == 1 && was[1].count == 1, "\(was)")
    for t in ["+2", "Mixed*2", "x/2", "50%"] {
      guard let q = FieldSum.about(t, mixed: true, share: true) else { check("\(k) \(t): is a sum", false); continue }; let f = { (x: Double) in FieldSum.evaluate(q, x: x)! }, before = s.doc.edits
      let step = try s.each(k, l, f), now = try l.map { try s.numbers(k, $0) }; var want = was.map { $0.map(f) }; if case .maxLines = k { want = want.map { $0.map { max($0.rounded(), 1) } } }
      switch k { case .trimStart, .trimEnd: want = want.map { $0.map { min(max($0, 0), 100) } }; case .axis: want = want.map { $0.map { min(max($0, 100), 900) } }; default: break }     // as far as these numbers go
      check("\(k) \(t): each has its own result", near(now, want), "\(was) became \(now), not \(want)")
      check("\(k) \(t): not one number for all", k == .maxLines || Set(now.filter { !$0.isEmpty }.map { $0.map { ($0 * 100).rounded() } }).count > 1, "\(now)")
      _ = s.revert(step, g.archive); let back = try l.map { try s.numbers(k, $0) }; check("\(k) \(t): one undo brings it back", near(back, was) && Set(s.doc.edits.keys) == Set(before.keys) && before.allSatisfy { s.doc.edits[$0.key] == $0.value }, "\(back)") } }

  // Signs and lists while typing
  for (w, sign) in [("a <=", "≤"), ("a >=", "≥"), ("a =", nil), ("=", nil), ("a <", nil)] as [(String, String?)] { var m = TextModel(); m.replace(0..<0, with: w, style: 0); let q = m.sign(before: m.chars.count); check("\(w) becomes \(sign ?? "nothing")", q?.sign == sign && (q == nil || q!.range == m.chars.count - 2..<m.chars.count)) }
  check("the dot of Option 8 begins a list, like - and *", ["•", "-", "*"].allSatisfy { TextModel.listStart($0)?.kind == 2 } && TextModel.listStart("·") == nil)
  // Layers without the number, limits, and layers in a scaled copy
  let plain = made["box"]![3], even = made["drawn"]![2]; let none = try s.numbers(.dash, plain) + s.numbers(.stroke, plain) + s.numbers(.wiggle, even); check("a layer without a stroke has no dashes", none.isEmpty, "\(none)")
  let old = s.doc.edits[plain.index]; _ = try s.each(.dash, made["box"]!) { $0 + 1 }; check("and isn't written", s.doc.edits[plain.index] == old)
  _ = try s.each(.opacity, made["box"]!) { $0 + 65 }; let full = try made["box"]!.map { try s.numbers(.opacity, $0)[0] }; check("opacity stops at 100", near([full], [[95, 100, 75, 85]]), "\(full)")
  let frame = try box("Card", []), inside = made["text"]![0], other = made["text"]![1]; _ = try s.move([inside], into: frame, at: 0); let main = try s.makeComponent([frame]).1; var copy: Node!; copy = try s.placeCopy(of: main.index, in: p, at: CGPoint(x: 0, y: 400)).1; _ = try s.scale([copy], by: 2, about: .zero); copy = p.children.first { $0.p.type == "INSTANCE" } ?? copy
  if let t = copy.children.first { let size = try s.numbers(.fontSize, t); check("in a copy twice as large the size counts as drawn", size == [32], "\(size)"); _ = try s.each(.fontSize, [t, other]) { $0 + 2 }; let after = try s.numbers(.fontSize, t) + s.numbers(.fontSize, other); check("and gets two more as drawn", near([after], [[34, 32]]), "\(after)") } else { check("a copy with its text", false) }

  // Gaps between layers, each with the same sum
  let q = Spacing([CGRect(x: 0, y: 0, width: 10, height: 10), CGRect(x: 15, y: 0, width: 10, height: 10), CGRect(x: 45, y: 0, width: 10, height: 10)])!; let more = q.spaced(across: true) { $0 * 2 }.map(\.minX); check("gaps of 5 and 20 become 10 and 40", more == [0, 20, 70], "\(more)")

  let last = try s.numbers(.fontSize, made["text"]![2]); try s.export(from: g.archive, to: v); let e = try Engine(v), o = try e.scene.page(0); defer { e.stop() }; e.scene.shown = o
  if let n = o.children.first(where: { $0.p.text == "Hello world" }) { let l = try e.scene.numbers(.fontSize, n); check("opened again", l == last && l == [16, 30], "\(l)") } else { check("opened again", false) }
  print("eachtest: \(ok) checks passed, \(bad) failed"); return withExtendedLifetime((g, o)) { bad == 0 } }
