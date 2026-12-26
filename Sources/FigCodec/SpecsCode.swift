import Foundation
import CoreGraphics

/// Code for one layer, ready to paste. Where a platform has no exact match the code says so in a comment.
extension Specs {
  public enum Code: String, CaseIterable { case css = "CSS", swiftUI = "SwiftUI", uiKit = "UIKit", compose = "Compose", xml = "XML" }
  public func code(_ c: Code) -> String { switch c { case .css: return css; case .swiftUI: return swiftUI; case .compose: return compose; case .uiKit: return uiKit; case .xml: return xml } }

  /// 12, 12.5 or 12.35.
  public static func num(_ v: CGFloat) -> String { let r = (Double(v) * 100).rounded() / 100; return !r.isFinite ? "0" : r == r.rounded() && abs(r) < 1e15 ? String(Int(r)) : String(r) }
  public static func hex(_ c: [CGFloat]) -> String { "#" + c.prefix(3).map { String(format: "%02X", Int((min(max($0, 0), 1) * 255).rounded())) }.joined() }
  func n(_ v: CGFloat) -> String { Self.num(v) }
  /// A length in CSS, and one that is written even when it is next to nothing.
  private func px(_ v: CGFloat) -> String { abs(v) < 0.005 ? "0" : exact(v) }
  private func exact(_ v: CGFloat) -> String { Self.measure(v, unit ?? Unit("px")) + (unit?.name ?? "px") }
  /// A length in SwiftUI and Compose, without its unit.
  func l(_ v: CGFloat) -> String { Self.measure(v, unit ?? Unit("px")) }
  func quoted(_ s: String) -> String { "\"" + s.replacingOccurrences(of: "\\", with: "\\\\").replacingOccurrences(of: "\"", with: "\\\"").replacingOccurrences(of: "\n", with: "\\n").replacingOccurrences(of: "\u{2028}", with: "\\n").replacingOccurrences(of: "\r", with: "") + "\"" }
  func note(_ s: String) -> String { s.replacingOccurrences(of: "*/", with: "* /").replacingOccurrences(of: "\n", with: " ") }
  func sum(_ v: [CGFloat]) -> Bool { v.contains { abs($0) > 0.005 } }
  var isOval: Bool { type == "ELLIPSE" }
  var isShape: Bool { ["VECTOR", "STAR", "REGULAR_POLYGON", "BOOLEAN_OPERATION", "LINE"].contains(type) }
  static let pads = ["STACK_PADDING_TOP", "STACK_PADDING_RIGHT", "STACK_PADDING_BOTTOM", "STACK_PADDING_LEFT"]
  var hasBorder: Bool { !strokes.isEmpty && strokeWidths.contains { $0 > 0 } }
  var oneWidth: Bool { Set(strokeWidths.map(n)).count == 1 }

  // MARK: CSS
  /// "🔵 Blue 0000FF" is --Blue-0000FF: what CSS can't have becomes a dash, capitals stay.
  public static func cssName(_ s: String) -> String {
    let t = s.unicodeScalars.map { CharacterSet.alphanumerics.contains($0) || $0 == "-" || $0 == "_" ? String($0) : "-" }.joined()
    return "--" + t.split(separator: "-").joined(separator: "-") }
  private func css(_ c: [CGFloat], _ a: CGFloat) -> String { a > 0.995 ? Self.hex(c) : "rgba(" + c.prefix(3).map { "\(Int((min(max($0, 0), 1) * 255).rounded()))" }.joined(separator: ", ") + ", \(n(a)))" }
  private func css(_ t: Tint) -> String {
    let c = css(t.color, t.opacity); return t.token.map { $0.css(c) } ?? c }
  private func cssLength(_ v: CGFloat, _ field: String) -> String { bound[field].map { $0.css(px(v)) } ?? px(v) }
  private func gradient(_ t: Tint) -> String {
    let w = max(size.width, 0.01), h = max(size.height, 0.01), a = CGPoint(x: t.from.x * w, y: t.from.y * h), b = CGPoint(x: t.to.x * w, y: t.to.y * h), dx = b.x - a.x, dy = b.y - a.y, long = max(hypot(dx, dy), 0.001)
    func stops(_ f: (CGFloat) -> String) -> String { t.stops.enumerated().map { i, s in let c = css(s.0, s.0[3] * t.opacity); return (t.mark(i)?.css(c) ?? c) + " " + f(s.1) }.joined(separator: ", ") }
    func pct(_ v: CGFloat) -> String { n((v * 1000).rounded() / 10) + "%" }
    switch t.kind {
    case 1:
      var deg = atan2(dy, dx) * 180 / .pi + 90; if deg < 0 { deg += 360 }
      // The browser measures along its own line through the middle, so the stops move to match.
      let u = CGPoint(x: dx / long, y: dy / long), line = max(abs(w * u.x) + abs(h * u.y), 0.001), s = ((a.x - w / 2) * u.x + (a.y - h / 2) * u.y) / line + 0.5
      return "linear-gradient(\(n(deg))deg, \(stops { pct(s + $0 * long / line) }))"
    case 3: var deg = atan2(dy, dx) * 180 / .pi + 90; if deg < 0 { deg += 360 }; return "conic-gradient(from \(n(deg))deg at \(pct(t.from.x)) \(pct(t.from.y)), \(stops(pct)))"
    default: return "radial-gradient(\(px(long)) \(px(long)) at \(pct(t.from.x)) \(pct(t.from.y)), \(stops(pct)))" }
  }
  private func picture(_ t: Tint) -> String { "url(\"image.png\") center / " + ["100% 100%", "contain", "cover", "auto"][min(max(t.scaleMode, 0), 3)] + (t.scaleMode == 3 ? " repeat" : " no-repeat") }
  /// All fills in one value, the top one first. Only the last may be a plain colour.
  private func cssFills(_ l: [Tint]) -> String {
    let top = Array(l.reversed()); return top.enumerated().map { i, t in t.kind == 0 ? (i == top.count - 1 ? css(t) : "linear-gradient(\(css(t)), \(css(t)))") : t.stops.isEmpty ? picture(t) : gradient(t) }.joined(separator: ", ") }
  private var css: String {
    var o: [String] = ["/* \(note(name)) */"]; func add(_ k: String, _ v: String) { o.append("\(k): \(v);") }
    if parentStack == 0, parent != nil { add("position", "absolute"); add("left", px(place.x)); add("top", px(place.y)) }
    let row = parentStack == 1, wide = row ? grow : stretch, tall = row ? stretch : grow, hugs = stack.map { $0.axis == 2 ? ($0.hugsCross, $0.hugsMain) : ($0.hugsMain, $0.hugsCross) } ?? (words.map { !$0.fixed } ?? false, words != nil)
    if parentStack > 0, grow { add("flex", "1") }; if parentStack > 0, stretch { add("align-self", "stretch") }
    if !(parentStack > 0 && wide), !hugs.0 { add("width", cssLength(size.width, "WIDTH")) }; if !(parentStack > 0 && tall), !hugs.1 { add("height", cssLength(size.height, "HEIGHT")) }
    if let s = stack {
      add("display", s.axis == 3 ? "grid" : "flex"); if s.axis == 2 { add("flex-direction", "column") }; if s.wraps { add("flex-wrap", "wrap") }
      let ends = ["MIN": "flex-start", "CENTER": "center", "MAX": "flex-end", "SPACE_BETWEEN": "space-between", "SPACE_EVENLY": "space-between", "SPACE_AROUND": "space-around", "SPACE_EVENLY_CSS": "space-evenly", "BASELINE": "baseline"]
      if s.axis < 3 { if s.main != "MIN" { add("justify-content", ends[s.main] ?? "flex-start") }; add("align-items", ends[s.cross] ?? "flex-start") }
      if s.axis < 3, s.main.hasPrefix("SPACE") {} else if s.wraps || s.axis == 3, n(s.crossGap) != n(s.gap) { add("gap", "\(px(s.axis == 1 || s.axis == 3 ? s.crossGap : s.gap)) \(px(s.axis == 1 || s.axis == 3 ? s.gap : s.crossGap))") } else if s.gap != 0 { add("gap", cssLength(s.gap, "STACK_SPACING")) }
      if sum(s.padding) {
        let p = zip(s.padding, ["STACK_PADDING_TOP", "STACK_PADDING_RIGHT", "STACK_PADDING_BOTTOM", "STACK_PADDING_LEFT"]).map { cssLength($0, $1) }
        add("padding", p[0] == p[2] && p[1] == p[3] ? (p[0] == p[1] ? p[0] : "\(p[0]) \(p[1])") : p.joined(separator: " ")) } }
    if clips { add("overflow", "hidden") }
    if isOval { add("border-radius", "50%") } else if sum(radii) { add("border-radius", Set(radii.map(n)).count == 1 ? bound["CORNER_RADIUS"] == nil ? cssLength(radii[0], "RECTANGLE_TOP_LEFT_CORNER_RADIUS") : cssLength(radii[0], "CORNER_RADIUS") : radii.map(px).joined(separator: " ")) }
    if let w = words {
      if !fills.isEmpty { if fills.count == 1, fills[0].kind == 0 { add("color", css(fills[0])) } else { add("background", cssFills(fills)); add("-webkit-background-clip", "text"); add("color", "transparent") } }
      add("font-family", quoted(w.family)); add("font-size", cssLength(w.size, "FONT_SIZE")); add("font-weight", bound["FONT_STYLE"].flatMap { $0.kind == .number ? $0.css("\(w.weight)") : nil } ?? "\(w.weight)"); if w.italic { add("font-style", "italic") }
      if let l = w.lineHeight { add("line-height", cssLength(l, "LINE_HEIGHT")) }; if abs(w.tracking) > 0.004 { add("letter-spacing", bound["LETTER_SPACING"]?.css(exact(w.tracking)) ?? exact(w.tracking)) }
      if w.align != "LEFT" { add("text-align", ["CENTER": "center", "RIGHT": "right", "JUSTIFIED": "justify"][w.align] ?? "left") }
      if let t = ["UPPER": "uppercase", "LOWER": "lowercase", "TITLE": "capitalize"][w.casing] { add("text-transform", t) } else if w.casing.hasPrefix("SMALL_CAPS") { add("font-variant-caps", w.casing.hasSuffix("FORCED") ? "all-small-caps" : "small-caps") }
      if let t = ["UNDERLINE": "underline", "STRIKETHROUGH": "line-through"][w.decoration] { add("text-decoration", t) }
      if w.decoration == "UNDERLINE" { func size(_ l: Length) -> String { l.unit == 2 ? "\(n(l.value))%" : px(l.value) }
        if w.lines.kind != "SOLID" { add("text-decoration-style", w.lines.kind.lowercased()) }; if let c = w.lines.color { add("text-decoration-color", css(c, c[3])) }; if let t = w.lines.thickness { add("text-decoration-thickness", size(t)) }; if let t = w.lines.offset { add("text-underline-offset", size(t)) }; if !w.lines.skips { add("text-decoration-skip-ink", "none") } }
      if w.fixed, let t = ["BALANCE": "balance", "PRETTY": "pretty"][w.lines.wrap] { add("text-wrap", t) }
      if w.maxLines > 1 { add("display", "-webkit-box"); add("-webkit-box-orient", "vertical"); add("-webkit-line-clamp", "\(w.maxLines)"); add("overflow", "hidden") } else if w.maxLines == 1 { add("white-space", "nowrap"); add("overflow", "hidden"); add("text-overflow", "ellipsis") }
    } else if isShape { if !fills.isEmpty { o.append("/* Export this shape as SVG. Its fill: \(cssFills(fills)) */") } } else if !fills.isEmpty { add("background", cssFills(fills)) }
    if hasBorder, words == nil, !isShape, let s = strokes.last {
      let c = s.kind == 0 ? css(s) : s.stops.first.map { let c = css($0.0, $0.0[3]); return s.mark(0)?.css(c) ?? c } ?? "currentColor", kind = dash.isEmpty ? "solid" : "dashed", w = strokeWidths
      if s.kind != 0 { o.append("/* The border is a gradient or an image; this is its first color. */") }
      if strokeAlign == "INSIDE" || !oneWidth { add("box-sizing", "border-box"); if oneWidth { add("border", "\(px(w[0])) \(kind) \(c)") } else { add("border-style", kind); add("border-color", c); add("border-width", w.map(px).joined(separator: " ")) } }
      else { add("outline", "\(px(w[0])) \(kind) \(c)"); if strokeAlign == "CENTER" { add("outline-offset", exact(-w[0] / 2)) } } }
    let sh = shades.filter { $0.type < 2 }.reversed().map { s in (s.type == 0 && words == nil ? "inset " : "") + [px(s.offset.x), px(s.offset.y), px(s.radius)].joined(separator: " ") + (words == nil && s.spread != 0 ? " " + px(s.spread) : "") + " " + (s.token.map { $0.css(css(s.color, s.color[3])) } ?? css(s.color, s.color[3])) }
    if !sh.isEmpty { add(words == nil ? "box-shadow" : "text-shadow", sh.joined(separator: ", ")) }
    if let b = shades.first(where: { $0.type == 2 }) { add("filter", "blur(\(px(b.radius / 2)))") }; if let b = shades.first(where: { $0.type == 3 }) { add("backdrop-filter", "blur(\(px(b.radius / 2)))") }
    if opacity < 0.995 { add("opacity", n(opacity)) }
    if blend != "NORMAL", let b = ["LINEAR_DODGE": "plus-lighter"][blend] ?? (["LINEAR_BURN"].contains(blend) ? nil : blend.lowercased().replacingOccurrences(of: "_", with: "-")) { add("mix-blend-mode", b) }
    if turn != 0 { add("transform", "rotate(\(n(CGFloat(-turn)))deg)"); add("transform-origin", "0 0") }
    return o.joined(separator: "\n")
  }

  // MARK: SwiftUI
  private func swift(_ c: [CGFloat], _ a: CGFloat) -> String {
    func q(_ v: CGFloat) -> String { let r = (Double(min(max(v, 0), 1)) * 1000).rounded() / 1000; return r == r.rounded() ? String(Int(r)) : String(r) }
    return "Color(red: \(q(c[0])), green: \(q(c[1])), blue: \(q(c[2]))\(a > 0.995 ? "" : ", opacity: \(n(a))"))" }
  private func swift(_ t: Tint) -> String {
    if t.kind == 0 { return t.token?.code["iOS"].flatMap { $0.isEmpty ? nil : $0 } ?? swift(t.color, t.opacity) }
    func p(_ q: CGPoint) -> String { "UnitPoint(x: \(n(q.x)), y: \(n(q.y)))" }
    let g = "Gradient(stops: [\(t.stops.enumerated().map { i, s in ".init(color: \(t.own(i, "iOS") ?? swift(s.0, s.0[3] * t.opacity)), location: \(n(s.1)))" }.joined(separator: ", "))])"
    let long = hypot((t.to.x - t.from.x) * size.width, (t.to.y - t.from.y) * size.height), deg = atan2((t.to.y - t.from.y) * size.height, (t.to.x - t.from.x) * size.width) * 180 / .pi
    switch t.kind {
    case 1: return "LinearGradient(gradient: \(g), startPoint: \(p(t.from)), endPoint: \(p(t.to)))"
    case 3: return "AngularGradient(gradient: \(g), center: \(p(t.from)), angle: .degrees(\(n(deg))))"
    case 2, 4: return "RadialGradient(gradient: \(g), center: \(p(t.from)), startRadius: 0, endRadius: \(l(long)))"
    default: return "Image(\"image\").resizable()" + (t.scaleMode == 1 ? ".scaledToFit()" : t.scaleMode == 2 ? ".scaledToFill()" : "") } }
  private var swiftShape: String {
    if isOval { return "Ellipse()" }; if !sum(radii) { return "Rectangle()" }
    if Set(radii.map(n)).count == 1 { return "RoundedRectangle(cornerRadius: \(own(l(radii[0]), "iOS", "CORNER_RADIUS", "RECTANGLE_TOP_LEFT_CORNER_RADIUS")))" }
    return "UnevenRoundedRectangle(topLeadingRadius: \(l(radii[0])), bottomLeadingRadius: \(l(radii[3])), bottomTrailingRadius: \(l(radii[2])), topTrailingRadius: \(l(radii[1])))" }
  private var swiftUI: String {
    var o: [String] = ["// \(note(name))"], m: [String] = []
    func used(_ t: Tint) { for (k, c) in t.named { o.append("// \(note(k.name)): \(Self.hex(c))") } }
    (fills + strokes).forEach(used)
    if let w = words {
      if let s = w.style { o.append("// Text style: \(note(s.name))") }
      o.append("Text(\(quoted(String(w.text.prefix(2000)))))")
      let weights = [100: "ultraLight", 200: "thin", 300: "light", 400: "regular", 500: "medium", 600: "semibold", 700: "bold", 800: "heavy", 900: "black"]
      m.append(".font(.custom(\(quoted(w.family)), size: \(own(l(w.size), "iOS", "FONT_SIZE"))).weight(.\(weights[w.weight / 100 * 100] ?? "regular"))\(w.italic ? ".italic()" : ""))")
      if abs(w.tracking) > 0.004 { m.append(".tracking(\(l(w.tracking)))") }
      if let l = w.lineHeight, abs(l - w.size * 1.2) > 0.5 { m.append(".lineSpacing(\(self.l(max(0, l - w.size * 1.2)))) // line height \(self.l(l))") }
      if let t = ["UPPER": ".textCase(.uppercase)", "LOWER": ".textCase(.lowercase)"][w.casing] { m.append(t) }; if w.decoration == "UNDERLINE" { m.append(".underline()") } else if w.decoration == "STRIKETHROUGH" { m.append(".strikethrough()") }
      if ["CENTER", "RIGHT"].contains(w.align) { m.append(".multilineTextAlignment(.\(w.align == "CENTER" ? "center" : "trailing"))") }; if w.maxLines > 0 { m.append(".lineLimit(\(w.maxLines))") }
      if let f = fills.last { m.append(".foregroundStyle(\(f.kind > 4 ? "Color.primary" : swift(f)))") }
      if w.fixed { m.append(".frame(width: \(l(size.width)), alignment: .\(["CENTER": "center", "RIGHT": "trailing"][w.align] ?? "leading"))") }
    } else {
      let holds = stack != nil || children > 0 || component != nil
      if let s = stack, s.axis < 3 {
        let spread = s.main.hasPrefix("SPACE"), side = s.axis == 1 ? ["MIN": "top", "CENTER": "center", "MAX": "bottom", "BASELINE": "firstTextBaseline"] : ["MIN": "leading", "CENTER": "center", "MAX": "trailing"]
        o.append("\(s.axis == 1 ? "HStack" : "VStack")(alignment: .\(side[s.cross] ?? "center"), spacing: \(spread ? "0" : own(l(s.gap), "iOS", "STACK_SPACING"))) {"); o.append("  // \(children) layer\(children == 1 ? "" : "s")\(!spread ? "" : s.main == "SPACE_AROUND" || s.main == "SPACE_EVENLY_CSS" ? ", with Spacer() between them and at both ends" : ", with Spacer() between them")"); o.append("}")
        let p = zip(s.padding, Self.pads).map { own(l($0), "iOS", $1) }; if sum(s.padding) { m.append(Set(p).count == 1 ? ".padding(\(p[0]))" : p[0] == p[2] && p[1] == p[3] ? ".padding(.horizontal, \(p[1]))\n  .padding(.vertical, \(p[0]))" : ".padding(EdgeInsets(top: \(p[0]), leading: \(p[3]), bottom: \(p[2]), trailing: \(p[1])))") }
      } else if holds { o.append("ZStack(alignment: .topLeading) {"); o.append("  // \(children) layer\(children == 1 ? "" : "s")"); o.append("}") }
      else if isShape { o.append("Image(\"\(note(name).replacingOccurrences(of: "\"", with: ""))\") // export this shape as SVG or PDF") } else { o.append(swiftShape) }
      if !holds, !isShape, let f = fills.last { m.append(f.kind > 4 ? ".fill(.clear) // the fill is an image" : ".fill(\(swift(f)))") }
      let hugs = stack.map { $0.axis == 2 ? ($0.hugsCross, $0.hugsMain) : ($0.hugsMain, $0.hugsCross) } ?? (false, false), row = parentStack == 1, wide = parentStack > 0 && (row ? grow : stretch), tall = parentStack > 0 && (row ? stretch : grow)
      func along(_ on: Bool, _ v: String) -> String? { on ? nil : v }
      let fixed = [along(wide || hugs.0, "width: \(own(l(size.width), "iOS", "WIDTH"))"), along(tall || hugs.1, "height: \(own(l(size.height), "iOS", "HEIGHT"))")].compactMap { $0 }, free = [wide ? "maxWidth: .infinity" : nil, tall ? "maxHeight: .infinity" : nil].compactMap { $0 }
      if !fixed.isEmpty { m.append(".frame(\(fixed.joined(separator: ", ")))") }; if !free.isEmpty { m.append(".frame(\(free.joined(separator: ", ")))") }
      if holds { for f in fills.reversed() { m.append(".background(\(swift(f)))") }; if clips || (sum(radii) && !fills.isEmpty) { m.append(".clipShape(\(swiftShape))") } }
    }
    if hasBorder, words == nil, !isShape, let s = strokes.last {
      let w = strokeWidths.max() ?? 1, d = dash.isEmpty ? "lineWidth: \(l(w))" : "style: StrokeStyle(lineWidth: \(l(w)), dash: [\(dash.map(l).joined(separator: ", "))])", c = s.kind > 4 ? "Color.primary" : swift(s)
      let line = strokeAlign == "CENTER" ? ".stroke(\(c), \(d))" : ".strokeBorder(\(c), \(d))"
      m.append(".overlay(\(swiftShape)\(line)\(strokeAlign == "OUTSIDE" ? ".padding(-\(l(w)))" : ""))\(oneWidth ? "" : " // only some sides have a border: top, right, bottom, left \(strokeWidths.map(l).joined(separator: ", "))")") }
    for s in shades where s.type == 1 { m.append(".shadow(color: \(swift(s.color, s.color[3])), radius: \(l(s.radius / 2)), x: \(l(s.offset.x)), y: \(l(s.offset.y)))\(s.spread != 0 ? " // the design also spreads it by \(l(s.spread))" : "")") }
    for s in shades where s.type == 0 { m.append("// Inner shadow: \(Self.hex(s.color)) \(n(s.color[3] * 100))%, x \(l(s.offset.x)), y \(l(s.offset.y)), blur \(l(s.radius)). Add it to the fill with .shadow(.inner(…))") }
    if let b = shades.first(where: { $0.type == 2 }) { m.append(".blur(radius: \(l(b.radius / 2)))") }; if shades.contains(where: { $0.type == 3 }) { m.append("// Blurs what is behind it: use .background(.ultraThinMaterial)") }
    if opacity < 0.995 { m.append(".opacity(\(n(opacity)))") }; if turn != 0 { m.append(".rotationEffect(.degrees(\(n(CGFloat(-turn)))))") }
    return (o + m.map { "  " + $0 }).joined(separator: "\n")
  }

  // MARK: Compose
  private func kotlin(_ c: [CGFloat], _ a: CGFloat) -> String { "Color(0x" + String(format: "%02X", Int((min(max(a, 0), 1) * 255).rounded())) + Self.hex(c).dropFirst() + ")" }
  private func brush(_ t: Tint) -> String {
    let stops = t.stops.enumerated().map { i, s in "\(n(s.1))f to \(t.own(i, "ANDROID") ?? kotlin(s.0, s.0[3] * t.opacity))" }.joined(separator: ", "), dx = (t.to.x - t.from.x) * size.width, dy = (t.to.y - t.from.y) * size.height
    if t.kind == 1 { return abs(dx) < 0.5 && dy > 0 ? "Brush.verticalGradient(\(stops))" : abs(dy) < 0.5 && dx > 0 ? "Brush.horizontalGradient(\(stops))" : "Brush.linearGradient(\(stops))" }
    return t.kind == 3 ? "Brush.sweepGradient(\(stops))" : "Brush.radialGradient(\(stops))" }
  private var kotlinShape: String { isOval ? "CircleShape" : !sum(radii) ? "RectangleShape" : Set(radii.map(n)).count == 1 ? "RoundedCornerShape(\(own(dp(radii[0]), "ANDROID", "CORNER_RADIUS", "RECTANGLE_TOP_LEFT_CORNER_RADIUS")))" : "RoundedCornerShape(topStart = \(dp(radii[0])), topEnd = \(dp(radii[1])), bottomEnd = \(dp(radii[2])), bottomStart = \(dp(radii[3])))" }
  private func tone(_ t: Tint) -> String { t.token?.code["ANDROID"].flatMap { $0.isEmpty ? nil : $0 } ?? kotlin(t.color, t.opacity) }
  private var plain: Bool { unit?.name == "px" }
  private func dp(_ v: CGFloat) -> String { (v < 0 ? "(\(l(v)))" : l(v)) + (plain ? ".px" : ".dp") }
  private func sp(_ v: CGFloat) -> String { (v < 0 ? "(\(l(v)))" : l(v)) + (plain ? ".px" : ".sp") }
  private var compose: String {
    var o: [String] = ["// \(note(name))"] + (plain ? ["// Compose has no .px of its own: turn these into dp and sp with LocalDensity"] : []), m: [String] = []; for t in fills + strokes { for (k, c) in t.named { o.append("// \(note(k.name)): \(Self.hex(c))") } }
    // A comment inside a chain has to end its line, so it goes last.
    let row = parentStack == 1, wide = parentStack > 0 && (row ? grow : stretch), tall = parentStack > 0 && (row ? stretch : grow), hugs = stack.map { $0.axis == 2 ? ($0.hugsCross, $0.hugsMain) : ($0.hugsMain, $0.hugsCross) } ?? (words.map { !$0.fixed } ?? false, words != nil), shape = kotlinShape
    if parentStack == 0, parent != nil { m.append(".offset(x = \(dp(place.x)), y = \(dp(place.y)))") }
    if parentStack > 0, grow { m.append(".weight(1f)") }; if wide, !row { m.append(".fillMaxWidth()") }; if tall, row { m.append(".fillMaxHeight()") }
    if !wide, !hugs.0 { m.append(".width(\(own(dp(size.width), "ANDROID", "WIDTH")))") }; if !tall, !hugs.1 { m.append(".height(\(own(dp(size.height), "ANDROID", "HEIGHT")))") }
    if turn != 0 { m.append(".rotate(\(n(CGFloat(-turn)))f)") }; if opacity < 0.995 { m.append(".alpha(\(n(opacity))f)") }
    func shade(_ s: Shade) -> String { "shape = \(shape), shadow = Shadow(radius = \(dp(s.radius)), spread = \(dp(s.spread)), color = \(kotlin(s.color, s.color[3])), offset = DpOffset(\(dp(s.offset.x)), \(dp(s.offset.y))))" }
    if words == nil {
      for s in shades where s.type == 1 { m.append(".dropShadow(\(shade(s)))") }
      if clips, shape != "RectangleShape" { m.append(".clip(\(shape))") }
      if !isShape { for f in fills where f.kind < 5 { m.append(f.kind == 0 ? ".background(\(tone(f))\(shape == "RectangleShape" ? "" : ", \(shape)"))" : ".background(\(brush(f))\(shape == "RectangleShape" ? "" : ", \(shape)"))") } }
      if hasBorder, !isShape, let s = strokes.last { m.append(".border(\(dp(strokeWidths.max() ?? 1)), \(s.kind == 0 ? tone(s) : s.stops.isEmpty ? "Color.Unspecified" : brush(s)), \(shape))") }
      for s in shades where s.type == 0 { m.append(".innerShadow(\(shade(s)))") } }
    if let b = shades.first(where: { $0.type == 2 }) { m.append(".blur(\(dp(max(0, (b.radius / 2 - 0.5) / 0.57735))))") }
    if let s = stack, sum(s.padding) { let p = zip(s.padding, Self.pads).map { own(dp($0), "ANDROID", $1) }; m.append(Set(p).count == 1 ? ".padding(\(p[0]))" : p[0] == p[2] && p[1] == p[3] ? ".padding(horizontal = \(p[1]), vertical = \(p[0]))" : ".padding(start = \(p[3]), top = \(p[0]), end = \(p[1]), bottom = \(p[2]))") }
    let chain = m.isEmpty ? "Modifier" : "Modifier\n" + m.map { "    " + $0 }.joined(separator: "\n")
    for t in fills + strokes where t.kind == 1 { let x = (t.to.x - t.from.x) * size.width, y = (t.to.y - t.from.y) * size.height; if !(abs(x) < 0.5 && y > 0 || abs(y) < 0.5 && x > 0) { o.append("// Gradient angle: \(n(atan2(y, x) * 180 / .pi + 90)) degrees. Set start and end to match") } }
    if hasBorder, !oneWidth { o.append("// Only some sides have a border: top, right, bottom, left \(strokeWidths.map(l).joined(separator: ", "))") }
    if fills.contains(where: { $0.kind > 4 }) { o.append("// The fill is an image: put an Image(painterResource(…)) inside") }; if shades.contains(where: { $0.type == 3 }) { o.append("// Blurs what is behind it, which Compose has no simple modifier for") }
    if let w = words {
      if let s = w.style { o.append("// Text style: \(note(s.name))") }
      o.append("Text("); o.append("  text = \(quoted(String((w.casing == "UPPER" ? w.text.uppercased() : w.casing == "LOWER" ? w.text.lowercased() : w.text).prefix(2000))).replacingOccurrences(of: "$", with: "\\$")),"); o.append("  modifier = \(chain.replacingOccurrences(of: "\n", with: "\n  ")),"); o.append("  style = TextStyle(")
      o.append("    fontFamily = FontFamily(Font(R.font.\(w.family.lowercased().map { $0.isLetter || $0.isNumber ? String($0) : "_" }.joined()))),"); o.append("    fontSize = \(own(sp(w.size), "ANDROID", "FONT_SIZE")),"); o.append("    fontWeight = FontWeight(\(w.weight)),"); if w.italic { o.append("    fontStyle = FontStyle.Italic,") }
      if let l = w.lineHeight { o.append("    lineHeight = \(sp(l)),") }; if abs(w.tracking) > 0.004 { o.append("    letterSpacing = \(sp(w.tracking)),") }
      if let f = fills.last { o.append(f.kind == 0 ? "    color = \(tone(f))," : f.stops.isEmpty ? "    // The text is filled with an image" : "    brush = \(brush(f)),") }
      if let a = ["CENTER": "Center", "RIGHT": "End", "JUSTIFIED": "Justify"][w.align] { o.append("    textAlign = TextAlign.\(a),") }; if let d = ["UNDERLINE": "Underline", "STRIKETHROUGH": "LineThrough"][w.decoration] { o.append("    textDecoration = TextDecoration.\(d),") }
      o.append("  )" + (w.maxLines > 0 ? ",\n  maxLines = \(w.maxLines), overflow = TextOverflow.Ellipsis" : "")); o.append(")")
    } else if let s = stack, s.axis < 3 {
      let down = s.axis == 2, spread = s.main.hasPrefix("SPACE"), ends = down ? ["MIN": "Top", "CENTER": "CenterVertically", "MAX": "Bottom"] : ["MIN": "Start", "CENTER": "CenterHorizontally", "MAX": "End"], across = down ? ["MIN": "Start", "CENTER": "CenterHorizontally", "MAX": "End"] : ["MIN": "Top", "CENTER": "CenterVertically", "MAX": "Bottom"]
      o.append((down ? "Column" : "Row") + "("); o.append("  modifier = \(chain.replacingOccurrences(of: "\n", with: "\n  ")),")
      o.append("  \(down ? "vertical" : "horizontal")Arrangement = " + (spread ? "Arrangement.\(s.main == "SPACE_AROUND" ? "SpaceAround" : s.main == "SPACE_EVENLY_CSS" ? "SpaceEvenly" : "SpaceBetween")," : "Arrangement.spacedBy(\(own(dp(s.gap), "ANDROID", "STACK_SPACING"))\(s.main == "MIN" ? "" : ", Alignment.\(ends[s.main] ?? "Start")")),")); o.append("  \(down ? "horizontal" : "vertical")Alignment = Alignment.\(across[s.cross] ?? (down ? "Start" : "Top")),"); o.append(") {"); o.append("  // \(children) layer\(children == 1 ? "" : "s")"); o.append("}")
    } else if isShape { o.append("Image("); o.append("  painter = painterResource(R.drawable.shape), // export this shape as SVG"); o.append("  contentDescription = null,"); o.append("  modifier = \(chain.replacingOccurrences(of: "\n", with: "\n  ")),"); o.append(")") }
    else { o.append("Box("); o.append("  modifier = \(chain.replacingOccurrences(of: "\n", with: "\n  "))"); o.append(")" + (children > 0 ? " {\n  // \(children) layer\(children == 1 ? "" : "s")\n}" : "")) }
    return o.joined(separator: "\n")
  }
}
