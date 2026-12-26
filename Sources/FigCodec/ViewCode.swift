import Foundation
import CoreGraphics

/// The older way to build screens on both platforms: views in UIKit, and layouts in XML.
extension Specs {
  /// Words that go into a comment of this language.
  static func remark(_ s: String, _ c: Code) -> String {
    guard c == .xml else { return s.replacingOccurrences(of: "*/", with: "* /").replacingOccurrences(of: "\n", with: " ") }; var t = s.replacingOccurrences(of: "\n", with: " "); while t.contains("--") { t = t.replacingOccurrences(of: "--", with: "- -") }; return t }
  /// How a layer fills the one around it, and whether its contents decide its size.
  private var filling: (row: Bool, wide: Bool, tall: Bool, hugs: (Bool, Bool)) {
    let row = parentStack == 1; return (row, parentStack > 0 && (row ? grow : stretch), parentStack > 0 && (row ? stretch : grow), stack.map { $0.axis == 2 ? ($0.hugsCross, $0.hugsMain) : ($0.hugsMain, $0.hugsCross) } ?? (words.map { !$0.fixed } ?? false, words != nil)) }
  private var layers: String { "\(children) layer\(children == 1 ? "" : "s")" }

  // MARK: UIKit
  private func paint(_ c: [CGFloat], _ a: CGFloat) -> String {
    func q(_ v: CGFloat) -> String { let r = (Double(min(max(v, 0), 1)) * 1000).rounded() / 1000; return r == r.rounded() ? String(Int(r)) : String(r) }
    return "UIColor(red: \(q(c[0])), green: \(q(c[1])), blue: \(q(c[2])), alpha: \(n(a)))" }
  private func paint(_ t: Tint) -> String { t.token?.code["iOS"].flatMap { $0.isEmpty ? nil : $0 } ?? paint(t.color, t.opacity) }
  var uiKit: String {
    let f = filling, stacked = stack.map { $0.axis < 3 } ?? false, picture = fills.last.map { $0.kind > 4 } ?? false, v = words != nil ? "label" : stacked ? "stack" : isShape || picture && children == 0 ? "imageView" : "view"
    var o = ["// \(note(name))"]; func set(_ k: String, _ x: String) { o.append("\(v).\(k) = \(x)") }
    for t in fills + strokes { for (k, c) in t.named { o.append("// \(note(k.name)): \(Self.hex(c))") } }
    if let w = words {
      if let s = w.style { o.append("// Text style: \(note(s.name))") }
      let text = quoted(String((w.casing == "UPPER" ? w.text.uppercased() : w.casing == "LOWER" ? w.text.lowercased() : w.text).prefix(2000))), face = (w.family + "-" + (w.face.isEmpty ? "Regular" : w.face)).filter { $0 != " " }, font = "UIFont(name: \(quoted(face)), size: \(own(l(w.size), "iOS", "FONT_SIZE")))"
      let ink = fills.last.map { $0.kind == 0 ? paint($0) : "UIColor.label" } ?? "UIColor.clear", side = ["CENTER": ".center", "RIGHT": ".right", "JUSTIFIED": ".justified"][w.align], line = ["UNDERLINE": ".underlineStyle", "STRIKETHROUGH": ".strikethroughStyle"][w.decoration]
      if let t = fills.last, t.kind != 0 { o.append("// The text is filled with \(t.kind > 4 ? "an image" : "a gradient"): draw that as a layer and use the label as its mask") }
      o.append("let label = UILabel()"); set("numberOfLines", "\(w.maxLines)"); if w.maxLines > 0 { set("lineBreakMode", ".byTruncatingTail") }
      if w.lineHeight == nil, abs(w.tracking) <= 0.004, line == nil { set("text", text); set("font", font); set("textColor", ink); if let side { set("textAlignment", side) } } else {
        var a = [".font: \(font)!", ".foregroundColor: \(ink)"]; if abs(w.tracking) > 0.004 { a.append(".kern: \(l(w.tracking))") }; if let line { a.append("\(line): NSUnderlineStyle.single.rawValue") }
        if let h = w.lineHeight { let q = own(l(h), "iOS", "LINE_HEIGHT"); o.append("let paragraph = NSMutableParagraphStyle()"); o.append("paragraph.minimumLineHeight = \(q)"); o.append("paragraph.maximumLineHeight = \(q)"); if let side { o.append("paragraph.alignment = \(side)") }; a.append(".paragraphStyle: paragraph") } else if let side { set("textAlignment", side) }
        o.append("label.attributedText = NSAttributedString(string: \(text), attributes: ["); o += a.map { "  \($0)," }; o.append("])") }
    } else if stacked, let s = stack {
      o.append("let stack = UIStackView()"); set("axis", s.axis == 1 ? ".horizontal" : ".vertical"); set("alignment", (s.axis == 1 ? ["MIN": ".top", "CENTER": ".center", "MAX": ".bottom", "BASELINE": ".firstBaseline"] : ["MIN": ".leading", "CENTER": ".center", "MAX": ".trailing"])[s.cross] ?? ".fill")
      if s.main.hasPrefix("SPACE") { set("distribution", ".equalSpacing"); if s.main == "SPACE_AROUND" || s.main == "SPACE_EVENLY_CSS" { o.append("// The design has space at both ends too: add an empty view there") } } else { set("spacing", own(l(s.gap), "iOS", "STACK_SPACING")) }
      if sum(s.padding) { let p = zip(s.padding, Self.pads).map { own(l($0), "iOS", $1) }; set("isLayoutMarginsRelativeArrangement", "true"); set("directionalLayoutMargins", "NSDirectionalEdgeInsets(top: \(p[0]), leading: \(p[3]), bottom: \(p[2]), trailing: \(p[1]))") }
      if s.wraps { o.append("// It wraps, which a stack view can’t: use a UICollectionView with a flow layout") }
      o.append("// \(layers): add \(children == 1 ? "it" : "them") with stack.addArrangedSubview(_:)")
    } else if v == "imageView" {
      o.append("let imageView = UIImageView(image: UIImage(named: \(quoted(isShape ? name : "image"))))" + (isShape ? " // export this shape as SVG or PDF" : "")); if !isShape { set("contentMode", [".scaleToFill", ".scaleAspectFit", ".scaleAspectFill"][min(max(fills.last!.scaleMode, 0), 2)]); if fills.last!.scaleMode == 3 { o.append("// The image repeats: use UIColor(patternImage:) as the background") } }
    } else { o.append("let view = UIView()"); if stack != nil { o.append("// It is a grid: use a UICollectionView") }; if children > 0 { o.append("// \(layers): add \(children == 1 ? "it" : "them") with view.addSubview(_:)") } }
    if words == nil, !isShape {
      let flat = fills.filter { $0.kind == 0 }
      if isOval, abs(size.width - size.height) > 0.5 { o.append("let oval = CAShapeLayer()"); o.append("oval.path = UIBezierPath(ovalIn: CGRect(x: 0, y: 0, width: \(l(size.width)), height: \(l(size.height)))).cgPath"); o.append("oval.fillColor = \(flat.last.map { paint($0) + ".cgColor" } ?? "nil")"); o.append("view.layer.addSublayer(oval)") } else {
        if let t = flat.last { set("backgroundColor", paint(t)) }; if flat.count > 1 { o.append("// \(flat.count - 1) more color\(flat.count == 2 ? "" : "s") below it: \(flat.dropLast().reversed().map { Self.hex($0.color) + " \(n($0.opacity * 100))%" }.joined(separator: ", "))") }
        if isOval { set("layer.cornerRadius", l(size.width / 2)) } else if sum(radii) {
          let big = radii.max() ?? 0, which = zip(radii, [".layerMinXMinYCorner", ".layerMaxXMinYCorner", ".layerMaxXMaxYCorner", ".layerMinXMaxYCorner"]).filter { $0.0 > 0.005 }; set("layer.cornerRadius", Set(radii.map(n)).count == 1 ? own(l(big), "iOS", "CORNER_RADIUS", "RECTANGLE_TOP_LEFT_CORNER_RADIUS") : l(big))
          if which.count < 4 { set("layer.maskedCorners", "[\(which.map(\.1).joined(separator: ", "))]") }; if Set(which.map { n($0.0) }).count > 1 { o.append("// The corners differ: top left \(l(radii[0])), top right \(l(radii[1])), bottom right \(l(radii[2])), bottom left \(l(radii[3])). A layer has one radius: draw these with a UIBezierPath as its mask") } } }
      if let at = fills.firstIndex(where: { (1...4).contains($0.kind) }), fills.dropFirst(at).contains(where: { $0.kind == 0 }) { o.append("// The color lies above the gradient in the design: give it a layer of its own") }
      for (i, t) in fills.filter({ (1...4).contains($0.kind) }).enumerated() { let g = i == 0 ? "gradient" : "gradient\(i + 1)"
        let long = hypot((t.to.x - t.from.x) * size.width, (t.to.y - t.from.y) * size.height), end = t.kind == 2 || t.kind == 4 ? CGPoint(x: t.from.x + long / max(size.width, 0.01), y: t.from.y + long / max(size.height, 0.01)) : t.to
        o.append("let \(g) = CAGradientLayer()"); o.append("\(g).type = \(t.kind == 1 ? ".axial" : t.kind == 3 ? ".conic" : ".radial")"); o.append("\(g).colors = [\(t.stops.enumerated().map { i, s in (t.own(i, "iOS") ?? paint(s.0, s.0[3] * t.opacity)) + ".cgColor" }.joined(separator: ", "))]"); o.append("\(g).locations = [\(t.stops.map { n($0.1) }.joined(separator: ", "))]")
        o.append("\(g).startPoint = CGPoint(x: \(n(t.from.x)), y: \(n(t.from.y)))"); o.append("\(g).endPoint = CGPoint(x: \(n(end.x)), y: \(n(end.y)))"); o.append("\(g).frame = \(v).bounds"); if isOval || sum(radii) { o.append("\(g).cornerRadius = \(v).layer.cornerRadius") }; o.append("\(v).layer.insertSublayer(\(g), at: \(i))") }
      if picture, v != "imageView" { o.append("// The fill is an image: put a UIImageView behind the layers in it") } }
    if hasBorder, words == nil, !isShape, let s = strokes.last {
      set("layer.borderWidth", l(strokeWidths.max() ?? 1)); set("layer.borderColor", (s.kind == 0 ? paint(s) : s.stops.first.map { s.own(0, "iOS") ?? paint($0.0, $0.0[3]) } ?? "UIColor.label") + ".cgColor"); if s.kind != 0 { o.append("// The border is a gradient or an image; this is its first color") }
      if strokeAlign != "INSIDE" { o.append("// The design draws it \(strokeAlign == "CENTER" ? "on the edge" : "outside"), a layer draws it inside") }; if !oneWidth { o.append("// Only some sides have a border: top, right, bottom, left \(strokeWidths.map(l).joined(separator: ", "))") }
      if !dash.isEmpty { o.append("// It is dashed: draw it with a CAShapeLayer and lineDashPattern = [\(dash.map(l).joined(separator: ", "))]") } }
    for (i, s) in shades.filter({ $0.type == 1 }).enumerated() {
      if i > 0 { o.append("// One more shadow: \(Self.hex(s.color)) \(n(s.color[3] * 100))%, x \(l(s.offset.x)), y \(l(s.offset.y)), blur \(l(s.radius)). A layer has one: add another view for it"); continue }
      set("layer.shadowColor", paint(s.color, 1) + ".cgColor"); set("layer.shadowOpacity", n(s.color[3])); set("layer.shadowOffset", "CGSize(width: \(l(s.offset.x)), height: \(l(s.offset.y)))"); set("layer.shadowRadius", l(s.radius / 2)); if s.spread != 0 { o.append("// The design also spreads it by \(l(s.spread)): use a larger shadowPath") } }
    for s in shades where s.type == 0 { o.append("// Inner shadow: \(Self.hex(s.color)) \(n(s.color[3] * 100))%, x \(l(s.offset.x)), y \(l(s.offset.y)), blur \(l(s.radius))") }
    if let b = shades.first(where: { $0.type == 2 }) { o.append("// Blurred by \(l(b.radius)): draw it as an image and use CIFilter.gaussianBlur()") }; if shades.contains(where: { $0.type == 3 }) { o.append("// Blurs what is behind it: put a UIVisualEffectView with UIBlurEffect(style: .systemUltraThinMaterial) at the back") }
    if clips || v == "imageView" && !isShape { if shades.contains(where: { $0.type == 1 }) { o.append("// It cuts off what sticks out, and a shadow would go with that: put the shadow on a view around it") }; set("clipsToBounds", "true") }
    if opacity < 0.995 { set("alpha", n(opacity)) }; if turn != 0 { set("transform", "CGAffineTransform(rotationAngle: \(n(CGFloat(-turn))) * .pi / 180)") }
    if parentStack == 0, parent != nil, turn == 0 { set("frame", "CGRect(x: \(l(place.x)), y: \(l(place.y)), width: \(l(size.width)), height: \(l(size.height)))") } else {
      let c = [f.wide || f.hugs.0 ? nil : "widthAnchor.constraint(equalToConstant: \(own(l(size.width), "iOS", "WIDTH")))", f.tall || f.hugs.1 ? nil : "heightAnchor.constraint(equalToConstant: \(own(l(size.height), "iOS", "HEIGHT")))"].compactMap { $0 }
      if !c.isEmpty { if parentStack == 0 { set("translatesAutoresizingMaskIntoConstraints", "false") }; o.append("NSLayoutConstraint.activate(["); o += c.map { "  \(v).\($0)," }; o.append("])") } }
    if parentStack > 0, grow { o.append("\(v).setContentHuggingPriority(.defaultLow, for: \(f.row ? ".horizontal" : ".vertical")) // takes the room that is left") }
    if parentStack > 0, stretch { o.append("// As \(f.row ? "tall" : "wide") as the stack around it: give that the alignment .fill") }
    return o.joined(separator: "\n")
  }

  // MARK: XML
  /// Quotes and brackets have a meaning in XML, and Android reads a few more signs in texts.
  private func attribute(_ s: String) -> String { s.replacingOccurrences(of: "&", with: "&amp;").replacingOccurrences(of: "<", with: "&lt;").replacingOccurrences(of: ">", with: "&gt;").replacingOccurrences(of: "\"", with: "&quot;") }
  private func words(xml s: String) -> String {
    let t = s.replacingOccurrences(of: "\\", with: "\\\\").replacingOccurrences(of: "'", with: "\\'").replacingOccurrences(of: "\r", with: "").replacingOccurrences(of: "\u{2028}", with: "\\n").replacingOccurrences(of: "\n", with: "\\n").replacingOccurrences(of: "\t", with: "\\t"); return attribute(t.hasPrefix("@") || t.hasPrefix("?") ? "\\" + t : t) }
  /// A name for resources: small letters, digits and underscores, beginning with a letter.
  static func resource(_ s: String) -> String {
    let t = s.lowercased().unicodeScalars.map { ("a"..."z").contains($0) || ("0"..."9").contains($0) ? String($0) : "_" }.joined().split(separator: "_").joined(separator: "_").prefix(40), a = t.first.map { $0.isNumber ? "layer_" + t : String(t) } ?? "layer"; return a.hasSuffix("_") ? String(a.dropLast()) : a }
  private func argb(_ c: [CGFloat], _ a: CGFloat) -> String { "#" + (a > 0.995 ? "" : String(format: "%02X", Int((min(max(a, 0), 1) * 255).rounded()))) + Self.hex(c).dropFirst() }
  private func shadeOf(_ t: Tint) -> String { t.token?.code["ANDROID"].flatMap { $0.isEmpty ? nil : attribute($0) } ?? argb(t.color, t.opacity) }
  private func dim(_ v: CGFloat, _ u: String = "dp") -> String { l(v) + (unit?.name == "px" ? "px" : u) }
  /// The same, or the name of the variable one of these fields follows.
  private func named(_ v: CGFloat, _ u: String, _ fields: String...) -> String { for f in fields { let x = own("", "ANDROID", f); if !x.isEmpty { return attribute(x) } }; return dim(v, u) }
  var xml: String {
    let f = filling, id = Self.resource(name), t = fills.last, picture = t.map { $0.kind > 4 } ?? false, holds = stack != nil || children > 0 || component != nil, image = isShape || picture && !holds && words == nil
    var o = ["<!-- \(Self.remark(name, .xml)) -->"], a: [String] = [], inside: [String] = []; func say(_ s: String) { o.append("<!-- \(s) -->") }; func add(_ k: String, _ v: String) { a.append("android:\(k)=\"\(v)\"") }
    for t in fills + strokes { for (k, c) in t.named { say("\(Self.remark(k.name, .xml)): \(Self.hex(c))") } }
    add("id", "@+id/" + id); add("layout_width", f.wide ? f.row ? "0dp" : "match_parent" : f.hugs.0 ? "wrap_content" : named(size.width, "dp", "WIDTH")); add("layout_height", f.tall ? f.row ? "match_parent" : "0dp" : f.hugs.1 ? "wrap_content" : named(size.height, "dp", "HEIGHT")); if parentStack > 0, grow { add("layout_weight", "1") }
    if parentStack == 0, parent != nil { add("layout_marginStart", dim(place.x)); add("layout_marginTop", dim(place.y)) }
    var tag = "View"
    if let w = words {
      tag = "TextView"; if let s = w.style { say("Text style: \(Self.remark(s.name, .xml))") }; add("text", words(xml: String((w.casing == "LOWER" ? w.text.lowercased() : w.text).prefix(2000)))); if w.casing == "UPPER" { add("textAllCaps", "true") }
      if let t { if t.kind == 0 { add("textColor", shadeOf(t)) } else { say("The text is filled with \(t.kind > 4 ? "an image" : "a gradient"): set a shader on its paint in code") } }
      add("textSize", named(w.size, "sp", "FONT_SIZE")); add("fontFamily", "@font/" + Self.resource(w.family)); add("textFontWeight", "\(w.weight)"); if w.italic { add("textStyle", "italic") }
      if let h = w.lineHeight { add("lineHeight", named(h, "sp", "LINE_HEIGHT")) }; if abs(w.tracking) > 0.004, w.size > 0 { add("letterSpacing", Self.fine(w.tracking / w.size)) }     // counted in the size of the letters
      if let g = ["CENTER": "center_horizontal", "RIGHT": "end"][w.align] { add("gravity", g) } else if w.align == "JUSTIFIED" { add("justificationMode", "inter_word") }
      if w.maxLines > 0 { add("maxLines", "\(w.maxLines)"); add("ellipsize", "end") }; if w.decoration != "NONE" { say(w.decoration == "UNDERLINE" ? "Underlined: use <u> in the text, or paintFlags in code" : "Struck through: set paintFlags in code") }
    } else if image {
      tag = "ImageView"; add("src", "@drawable/" + (isShape ? id : "image")); if !isShape { add("scaleType", ["fitXY", "fitCenter", "centerCrop"][min(max(t!.scaleMode, 0), 2)]); if t!.scaleMode == 3 { say("The image repeats: use a bitmap drawable with tileMode=\"repeat\"") } }; add("contentDescription", "@null"); if isShape { say("Export this shape as SVG and add it as a vector asset") }
    } else if let s = stack {
      tag = s.axis == 3 ? "GridLayout" : "LinearLayout"; if s.axis < 3 { add("orientation", s.axis == 1 ? "horizontal" : "vertical"); let spread = s.main.hasPrefix("SPACE")
        let main = spread ? nil : (s.axis == 1 ? ["CENTER": "center_horizontal", "MAX": "end"] : ["CENTER": "center_vertical", "MAX": "bottom"])[s.main], cross = (s.axis == 1 ? ["CENTER": "center_vertical", "MAX": "bottom"] : ["CENTER": "center_horizontal", "MAX": "end"])[s.cross]
        if main != nil || cross != nil { add("gravity", main != nil && cross != nil && s.main == "CENTER" && s.cross == "CENTER" ? "center" : [main, cross].compactMap { $0 }.joined(separator: "|")) }; if s.axis == 1, s.cross != "BASELINE" { add("baselineAligned", "false") }
        if children > 1 { if spread { say("The room that is left goes between the layers\(s.main == "SPACE_AROUND" || s.main == "SPACE_EVENLY_CSS" ? " and at both ends" : ""): put a Space with layout_weight=\"1\" there") } else if s.gap != 0 { say("\(named(s.gap, "dp", "STACK_SPACING")) between the layers: give all but the first \(s.axis == 1 ? "layout_marginStart" : "layout_marginTop")") } }
        if s.wraps { say("It wraps, which a LinearLayout can’t: use a FlexboxLayout with flexWrap") } }
      if sum(s.padding) { let p = zip(s.padding, Self.pads).map { named($0, "dp", $1) }; if Set(p).count == 1 { add("padding", p[0]) } else if p[0] == p[2], p[1] == p[3] { add("paddingHorizontal", p[1]); add("paddingVertical", p[0]) } else { for (k, v) in zip(["paddingStart", "paddingTop", "paddingEnd", "paddingBottom"], [p[3], p[0], p[1], p[2]]) { add(k, v) } } }
      inside = ["    <!-- \(layers) -->"]
    } else if holds { tag = "FrameLayout"; inside = ["    <!-- \(layers) -->"] }

    // One plain color goes on the view. Anything more is a drawable of its own.
    var drawn: [String] = []; let bordered = hasBorder && !isShape, round = isOval || sum(radii), painted = fills.filter { $0.kind < 5 }
    if words == nil, !isShape {
      if painted.count == 1, painted[0].kind == 0, !round, !bordered { add("background", shadeOf(painted[0])) } else if !painted.isEmpty || bordered { add("background", "@drawable/\(id)_background")
        let space = " xmlns:android=\"http://schemas.android.com/apk/res/android\""
        func corners() -> String {
          if Set(radii.map(n)).count == 1 { return "    <corners android:radius=\"" + named(radii[0], "dp", "CORNER_RADIUS", "RECTANGLE_TOP_LEFT_CORNER_RADIUS") + "\" />" }
          let each: [String] = Swift.zip(["topLeft", "topRight", "bottomRight", "bottomLeft"], radii).map { k, r in "android:" + k + "Radius=\"" + dim(r) + "\"" }; return "    <corners " + each.joined(separator: " ") + " />" }
        func edge(_ k: Tint) -> String {
          let color: String = k.kind == 0 ? shadeOf(k) : k.stops.first.map { k.own(0, "ANDROID").map(attribute) ?? argb($0.0, $0.0[3]) } ?? "#000000"; var s = "    <stroke android:width=\"" + dim(strokeWidths.max() ?? 1) + "\" android:color=\"" + color + "\""
          if let on = dash.first { s += " android:dashWidth=\"" + dim(on) + "\" android:dashGap=\"" + dim(dash.count > 1 ? dash[1] : on) + "\"" }; return s + " />" }
        func shape(_ t: Tint?, _ border: Bool, _ gap: String) -> [String] {
          var s = ["<shape" + (gap.isEmpty ? space : "") + " android:shape=\"" + (isOval ? "oval" : "rectangle") + "\">"]
          if let t { if t.kind == 0 { s.append("    <solid android:color=\"" + shadeOf(t) + "\" />") } else { s += gradient(t).map { "    " + $0 } } }
          if !isOval, sum(radii) { s.append(corners()) }; if border, let k = strokes.last { s.append(edge(k)) }
          s.append("</shape>"); return s.map { gap + $0 } }
        drawn = ["", "<!-- res/drawable/" + id + "_background.xml -->"]
        if painted.count < 2 { drawn += shape(painted.first, bordered, "") } else {
          drawn.append("<layer-list" + space + ">"); for (i, t) in painted.enumerated() { drawn.append("    <item>"); drawn += shape(t, bordered && i == painted.count - 1, "        "); drawn.append("    </item>") }; drawn.append("</layer-list>") } }
      if bordered, let k = strokes.last { if k.kind != 0 { say("The border is a gradient or an image; this is its first color") }; if strokeAlign == "OUTSIDE" { say("The design draws the border outside, a shape draws it on the edge") }; if !oneWidth { say("Only some sides have a border: top, right, bottom, left \(strokeWidths.map { dim($0) }.joined(separator: ", "))") } }
      if picture, !image { say("The fill is an image: put an ImageView behind the layers in it") } }
    for s in shades { let at = "x \(dim(s.offset.x)), y \(dim(s.offset.y)), blur \(dim(s.radius))" + (s.spread != 0 ? ", spread \(dim(s.spread))" : "")
      switch s.type { case 1: say("Drop shadow: \(argb(s.color, s.color[3])), \(at). Views only have android:elevation"); case 0: say("Inner shadow: \(argb(s.color, s.color[3])), \(at)"); case 2: say("Blurred by \(dim(s.radius)): use RenderEffect.createBlurEffect in code"); case 3: say("Blurs what is behind it, which views can’t do"); default: break } }
    if clips, round { add("clipToOutline", "true") }; if opacity < 0.995 { add("alpha", n(opacity)) }; if turn != 0 { add("rotation", n(CGFloat(-turn))) }
    o.append("<\(tag)"); o += a.enumerated().map { "    \($0.element)" + ($0.offset < a.count - 1 ? "" : inside.isEmpty ? " />" : ">") }; if !inside.isEmpty { o += inside; o.append("</\(tag)>") }; return (o + drawn).joined(separator: "\n")
  }
  /// Three decimals, for a part of something small.
  static func fine(_ v: CGFloat) -> String { let r = (Double(v) * 1000).rounded() / 1000; return !r.isFinite || r == 0 ? "0" : r == r.rounded() ? String(Int(r)) : String(r) }
  private func gradient(_ t: Tint) -> [String] {
    func shade(_ i: Int, _ s: ([CGFloat], CGFloat)) -> String { t.own(i, "ANDROID").map(attribute) ?? argb(s.0, s.0[3] * t.opacity) }
    guard let a = t.stops.first, let b = t.stops.last else { return ["<solid android:color=\"@android:color/transparent\" />"] }; let dx = (t.to.x - t.from.x) * size.width, dy = (t.to.y - t.from.y) * size.height
    // Counted against the clock from the left, in steps of 45.
    var deg = atan2(-dy, dx) * 180 / .pi; if deg < 0 { deg += 360 }; let near = Int((deg / 45).rounded()) * 45 % 360, off = abs(deg - CGFloat(near)) > 1 && abs(deg - 360) > 1; var s = "<gradient android:type=\"\(t.kind == 1 ? "linear" : t.kind == 3 ? "sweep" : "radial")\"", out: [String] = []
    if t.kind == 1 { s += " android:angle=\"\(near)\""; if off { out.append("<!-- The design has \(n(deg)) degrees, a shape only steps of 45 -->") } } else { s += " android:centerX=\"\(n(t.from.x))\" android:centerY=\"\(n(t.from.y))\""; if t.kind != 3 { s += " android:gradientRadius=\"\(dim(hypot(dx, dy)))\"" } }
    s += " android:startColor=\"\(shade(0, a))\""; if t.stops.count > 2 { let m = t.stops[t.stops.count / 2]; s += " android:centerColor=\"\(shade(t.stops.count / 2, m))\"" }; s += " android:endColor=\"\(shade(t.stops.count - 1, b))\" />"
    if t.stops.count > 3 { out.append("<!-- It has \(t.stops.count) colors, a shape takes three: \(t.stops.map { argb($0.0, $0.0[3] * t.opacity) + " " + n($0.1 * 100) + "%" }.joined(separator: ", ")) -->") }; return out + [s] }
}
