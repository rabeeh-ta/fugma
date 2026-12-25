import Foundation
import CoreGraphics
import FigCodec

/// Code for the older way to build apps: UIKit and XML layouts.
func viewCodeTest(_ t: DevCheck) throws {
  let (g, s, p) = try t.open("view code"); defer { g.stop() }; var said: [(String, String, String)] = []
  func code(_ n: Node, _ u: Specs.Unit? = nil) throws -> (kit: String, xml: String) { let x = try s.specs(n), r = u.map { (x.code(.uiKit, in: $0), x.code(.xml, in: $0)) } ?? (x.code(.uiKit), x.code(.xml)); said.append((x.name, r.0, r.1)); return r }
  func has(_ what: String, _ c: String, _ parts: String...) { let gone = parts.filter { !c.contains($0) }; t.check(what, gone.isEmpty, "missing \(gone) in\n\(c)") }

  // A row with everything a frame can have
  let row = try t.make(s, "FRAME", "Card row", 40, 60, 200, 100, in: p); _ = try s.change([(row, [.flow(.start)])]); _ = try s.change([(row, [.flow(.gap(12)), .flow(.pads([16, 8, 16, 8])), .radius(6), .paint(.strokes, .add), .strokeWeight(1), .effect(.add(1)), .opacity(0.5)])]); _ = try s.change([(row, [.resize(CGSize(width: 201, height: 100))])])
  let one = try t.make(s, "ROUNDED_RECTANGLE", "One", 0, 0, 20, 20, in: row); _ = try t.make(s, "ROUNDED_RECTANGLE", "Two", 0, 0, 20, 20, in: row); var c = try code(row)
  has("a stack in UIKit", c.kit, "// Card row", "let stack = UIStackView()", "stack.axis = .horizontal", "stack.spacing = 12", "stack.isLayoutMarginsRelativeArrangement = true", "NSDirectionalEdgeInsets(top: 8, leading: 16, bottom: 8, trailing: 16)", "stack.layer.cornerRadius = 6", "stack.layer.borderWidth = 1", "stack.layer.shadowOpacity = ", "stack.alpha = 0.5", "stack.addArrangedSubview(_:)", "stack.widthAnchor.constraint(equalToConstant: 201)")
  has("the same in XML", c.xml, "<!-- Card row -->", "<LinearLayout", "android:id=\"@+id/card_row\"", "android:layout_width=\"201dp\"", "android:orientation=\"horizontal\"", "android:paddingHorizontal=\"16dp\"", "android:paddingVertical=\"8dp\"", "android:background=\"@drawable/card_row_background\"", "<corners android:radius=\"6dp\" />", "<stroke android:width=\"1dp\"", "android:alpha=\"0.5\"", "12dp between the layers", "<!-- 2 layers -->", "</LinearLayout>")
  c = try code(row, .init("pt", 2)); has("a design drawn twice as large", c.kit, "spacing = 6", "cornerRadius = 3", "equalToConstant: 100.5"); c = try code(row, .init("dp", 2)); has("in dp", c.xml, "\"100.5dp\"", "\"3dp\""); c = try code(row, .init("px")); has("in px", c.xml, "\"201px\"", "\"6px\""); t.check("no dp left", !c.xml.contains("dp\""), c.xml)
  c = try code(one); has("a layer in a stack", c.kit, "let view = UIView()", "view.widthAnchor.constraint(equalToConstant: 20)", "view.heightAnchor.constraint(equalToConstant: 20)"); t.check("has no place of its own", !c.kit.contains("frame =") && !c.xml.contains("layout_margin"), c.kit + c.xml); has("a plain color needs no drawable", c.xml, "<View", "android:background=\"#"); t.check("and gets none", !c.xml.contains("@drawable"), c.xml)

  // Letters
  func words(_ y: CGFloat, _ f: (inout TextModel) -> Void) throws -> Node { var n: Node!; _ = try s.recorded { var m = TextModel(); m.base.size = 14; m.autoSize = 1; f(&m); n = try s.createText(m, in: p, at: CGPoint(x: 0, y: y)) }; return n }
  c = try code(words(300) { $0.replace(0..<0, with: "Say \"hi\" & it's <b>\\n</b>\nnow", style: 0) }); has("text in UIKit", c.kit, "let label = UILabel()", "label.numberOfLines = 0", "size: 14)", "\\\"hi\\\""); has("text in XML", c.xml, "<TextView", "android:textSize=\"14sp\"", "Say &quot;hi&quot; &amp; it\\'s &lt;b&gt;\\\\n&lt;/b&gt;\\nnow", "android:layout_width=\"wrap_content\"", "android:textFontWeight=\"400\"")
  c = try code(words(340) { $0.base.spacing = .init(10, 2); $0.base.line = .init(21, 1); $0.replace(0..<0, with: "Wide", style: 0) }); has("spacing of letters and lines", c.kit, ".kern: 1.4", "paragraph.minimumLineHeight = 21", "paragraph.maximumLineHeight = 21", "label.attributedText = NSAttributedString("); has("in XML it counts in letters", c.xml, "android:letterSpacing=\"0.1\"", "android:lineHeight=\"21sp\"")
  c = try code(words(380) { $0.replace(0..<0, with: "@name", style: 0) }); has("a sign that would mean a resource", c.xml, "android:text=\"\\@name\"")

  // Colors and shapes
  let board = try t.make(s, "FRAME", "Board", 300, 0, 80, 80, in: p), oval = try t.make(s, "ELLIPSE", "Dot", 10, 20, 40, 40, in: board); c = try code(oval); has("a circle", c.kit, "view.layer.cornerRadius = 20", "view.frame = CGRect(x: 10, y: 20, width: 40, height: 40)"); has("its place in XML", c.xml, "android:layout_marginStart=\"10dp\"", "android:layout_marginTop=\"20dp\""); has("a circle in XML", c.xml, "android:shape=\"oval\"")
  _ = try s.change([(one, [.paint(.fills, .kind(0, 1))])]); c = try code(one); has("a gradient", c.kit, "CAGradientLayer()", ".type = .axial", ".colors = [", ".startPoint = ", "insertSublayer(gradient, at: 0)"); has("a gradient in XML", c.xml, "<gradient", "android:type=\"linear\"", "android:startColor=\"#", "android:endColor=\"#")
  let star = try t.make(s, "STAR", "2 Stars -- */ \"x\"", 400, 0, 40, 40, in: p); c = try code(star); has("a shape is a picture", c.kit, "UIImageView(image: UIImage(named: \"2 Stars -- */ \\\"x\\\"\"))"); has("a shape in XML", c.xml, "<ImageView", "android:src=\"@drawable/layer_2_stars_x\"", "<!-- 2 Stars - - */ \"x\" -->")
  let odd = try t.make(s, "FRAME", "🔵", 500, 0, 40, 40, in: p); has("a name without letters", try code(odd).xml, "@+id/layer\"")

  // Names of variables
  let m = s.modes; var base: GUID = 0, blue: GUID = 0, gap: GUID = 0; _ = try s.recorded { base = try m.addSet("Theme").1; let l = try m.add([.init("Brand/Blue", .color, [.color([0, 0, 1, 1])]), .init("Space 3", .number, [.number(12)])], to: base).1; (blue, gap) = (l[0], l[1]) }
  _ = try s.change([(row, [.paint(.fills, .follow(0, blue))])]); _ = try s.bind([row], Bound.gap, to: gap); c = try code(row); has("a variable without a name in code", c.kit, "// Brand/Blue: #0000FF"); has("in XML too", c.xml, "<!-- Brand/Blue: #0000FF -->", "#0000FF")
  _ = try s.recorded { _ = try m.code(blue, "iOS", "UIColor.brand"); _ = try m.code(blue, "ANDROID", "@color/brand"); _ = try m.code(gap, "iOS", "Space.three"); _ = try m.code(gap, "ANDROID", "@dimen/space_3") }
  c = try code(row); has("names for iOS", c.kit, "stack.backgroundColor = UIColor.brand", "stack.spacing = Space.three"); has("names for Android", c.xml, "<solid android:color=\"@color/brand\" />", "@dimen/space_3 between the layers")
  let x = try s.specs(row); for k in [Specs.Code.uiKit, .xml] { t.check("\(k.rawValue): names can be found", Set(x.mentions(k).map(\.id)) == [blue, gap] && [blue, gap].allSatisfy { v in x.mentions(k).contains { $0.id == v && x.code(k).contains($0.text) } }) }
  t.check("the names in the list", Specs.Code.uiKit.rawValue == "UIKit" && Specs.Code.xml.rawValue == "XML")

  // Every layout is one element, with its drawable after it, and can be read back
  for (name, _, xml) in said { for part in xml.components(separatedBy: "\n\n") { t.check("\(name): can be read", (try? XMLDocument(xmlString: part.contains("xmlns:android") ? part : "<r xmlns:android=\"a\">\(part)</r>")) != nil, part) } }
  if let d = ProcessInfo.processInfo.environment["TERN_CODES"] { try said.enumerated().map { "func layer\($0)() {\n\($1.1)\n}" }.joined(separator: "\n\n").write(toFile: d + "/kit.swift", atomically: true, encoding: .utf8); try said.map(\.2).joined(separator: "\n\n==========\n\n").write(toFile: d + "/all.txt", atomically: true, encoding: .utf8) }
}
