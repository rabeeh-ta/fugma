import AppKit
import AgentKit
import FigCodec

/// The tools an agent builds a design with: text, vectors, pictures, auto layout, components, links and styles.
/// They write what the editor's own tools write. Everything runs inside the step that `apply` records.
extension AgentEdits {
  /// The bytes of one call's pictures together.
  static let pictureLimit = 24 << 20
  /// Reads the pictures before anything is changed, away from the main thread.
  func pictures(_ list: [(String, JSON)], many: Bool) throws -> [Int: Photo] {
    var out: [Int: Photo] = [:], same: [String: Photo] = [:], total = 0
    for (i, e) in list.enumerated() where e.0 == "set_image" {
      let at = many ? "Edit \(i) (set_image): " : ""; func no(_ s: String) -> AgentRefusal { AgentRefusal(at + s + " Nothing was changed.") }
      guard e.1["path"] == nil else { throw no("\(appName) doesn't open files for agents. Pass the picture as data, or use tern-mcp, which reads path itself.") }
      guard let t = e.1["data"] as? String else { throw no("Give path or data.") }
      if let p = same[t] { out[i] = p; continue }; guard let d = Data(base64Encoded: t, options: .ignoreUnknownCharacters), !d.isEmpty else { throw no("data is not base64.") }
      total += d.count; guard total <= Self.pictureLimit else { throw no("The pictures are larger than \(Self.pictureLimit >> 20) MB together. Use several calls.") }
      do { let p = try autoreleasepool { try Photo(d, name: "Image") }; out[i] = p; same[t] = p } catch { throw no("That isn't a picture \(appName) can read. Use PNG, JPEG or WebP.") } }
    return out }

  /// A colour with its opacity, from #RGB, #RRGGBB or #RRGGBBAA.
  func tint(_ s: String) throws -> [CGFloat] {
    let h = s.trimmingCharacters(in: .whitespaces).replacingOccurrences(of: "#", with: "")
    if h.count == 8, let v = Int(h.suffix(2), radix: 16) { return try hex(String(h.prefix(6))) + [CGFloat(v) / 255] }; return try hex(s) + [1] }
  private func spot(_ v: Any?) -> CGPoint? { guard let l = v as? [NSNumber], l.count == 2 else { return nil }; return CGPoint(x: l[0].doubleValue, y: l[1].doubleValue) }
  private func plain(_ s: String) -> String { s.replacingOccurrences(of: "\0", with: "") }

  // MARK: Text
  /// The style a family really has for "SemiBold", "semi bold" or "600".
  private func face(_ family: String, _ style: String?) throws -> (String, String) {
    let l = Fonts.styles(family); guard !l.isEmpty else { throw AgentRefusal("The font \(family.prefix(60)) isn't installed on this Mac. Ask the person to add it, or use another one.") }
    func flat(_ s: String) -> String { s.lowercased().filter { $0.isLetter || $0.isNumber } }
    let names = ["100": "thin", "200": "extralight", "300": "light", "400": "regular", "500": "medium", "600": "semibold", "700": "bold", "800": "extrabold", "900": "black"], want = flat(style ?? "Regular"), key = names[want] ?? want
    if let s = l.first(where: { $0.name == style }) ?? l.first(where: { flat($0.name) == key }) { return (family, s.name) }
    if style == nil { return (family, (l.first { !$0.italic && $0.weight == 0 } ?? l[0]).name) }
    throw AgentRefusal("\(family.prefix(60)) has no style called \(style!.prefix(40)). It has: \(l.map(\.name).joined(separator: ", ")).") }
  private static let aligns = ["left": 0, "center": 1, "right": 2]
  private func auto(_ a: JSON) -> Int? { (a["auto"] as? String).map { ["none": 0, "width": 1, "height": 2][$0] ?? 1 } }

  private func newText(_ g: Engine, _ a: JSON, _ parent: Node, _ at: CGPoint) throws -> Node {
    let t = plain(a["text"] as? String ?? "").replacingOccurrences(of: "\r\n", with: "\n"); guard !t.isEmpty else { throw AgentRefusal("Give text for a TEXT layer.") }
    func num(_ k: String) -> CGFloat? { (a[k] as? NSNumber).map { CGFloat($0.doubleValue) } }
    var m = TextModel(); (m.base.family, m.base.style) = try face(a["font"] as? String ?? (Fonts.has("Inter", "Regular") ? "Inter" : "Helvetica Neue"), a["font_style"] as? String); m.base.size = num("size") ?? 16
    if let v = num("line_height") { m.base.line = .init(v, 1) }; if let v = num("letter_spacing") { m.base.spacing = .init(v, 1) }
    if let c = a["color"] as? String, c != "none" { m.base.color = try tint(c) } else { m.base.color = [0, 0, 0, 1] }
    let w = num("width"), h = num("height"); m.autoSize = auto(a) ?? (w == nil ? 1 : h == nil ? 2 : 0); m.alignH = Self.aligns[a["align"] as? String ?? "left"] ?? 0
    guard m.autoSize == 1 || w != nil, m.autoSize != 0 || h != nil else { throw AgentRefusal(m.autoSize == 0 ? "Text with auto none needs width and height." : "Text with auto height needs a width.") }
    m.box = CGSize(width: w ?? 0, height: h ?? 0); m.replace(0..<0, with: t, style: 0)
    let n = try g.scene.createText(m, in: parent, at: at)
    // A line as wide as its letters sits in the given width the way it is aligned.
    if m.autoSize == 1, let w, m.alignH > 0, let z = n.p.size, !g.scene.seated(n) { try g.scene.edit(n, .move(CGPoint(x: at.x + (w - z.width) * (m.alignH == 1 ? 0.5 : 1), y: at.y))) }
    if a["color"] as? String == "none" { try g.scene.edit(n, .paint(.fills, .remove(0))) }
    return n }

  private func restyle(_ g: Engine, _ n: Node, _ a: JSON) throws -> Step {
    let s = g.scene; guard n.p.type == "TEXT" else { throw AgentRefusal("\(AgentReads.type(n.p.type ?? "")) layers have no text to style.") }
    if let why = s.closed(n) { throw AgentRefusal(why + ".") }; var m = try s.textModel(n); if let why = m.untouchable { throw AgentRefusal(why + ".") }
    func num(_ k: String) -> CGFloat? { (a[k] as? NSNumber).map { CGFloat($0.doubleValue) } }
    if a["font"] != nil || a["font_style"] != nil { let f = try face(a["font"] as? String ?? m.base.family, a["font_style"] as? String ?? (a["font"] != nil && Fonts.has(a["font"] as! String, m.base.style) ? m.base.style : nil)); try s.restyle(&m, nil, .font(f.0, f.1)) }
    if !m.missingFonts.isEmpty { throw AgentRefusal("This text uses \(m.missingFonts.joined(separator: ", ")), which isn't installed on this Mac. Give another font as well.") }
    if let v = num("size") { try s.restyle(&m, nil, .size(v)) }; if let v = num("line_height") { try s.restyle(&m, nil, .line(.init(v, 1))) }; if let v = num("letter_spacing") { try s.restyle(&m, nil, .spacing(.init(v, 1))) }
    if let v = a["align"] as? String { try s.restyle(&m, nil, .alignH(Self.aligns[v] ?? 0)) }; if let c = a["color"] as? String { try s.restyle(&m, nil, .color(try tint(c))) }
    if let t = a["text"] as? String { guard !t.isEmpty else { throw AgentRefusal("Give some text. To remove the layer, use delete_layer.") }; m.replace(0..<m.chars.count, with: plain(t).replacingOccurrences(of: "\r\n", with: "\n"), style: m.ids.first ?? 0) }
    let w = num("width"), h = num("height"); if w != nil || h != nil { let z = n.p.size ?? .zero; m.box = CGSize(width: w ?? z.width, height: h ?? z.height) }
    if let v = auto(a) ?? (h != nil ? 0 : w != nil && m.autoSize == 1 ? 2 : nil) { try s.restyle(&m, nil, .autoSize(v)) }
    return try s.changeText(n) { try $0.write(n, m) } }

  // MARK: One tool
  /// Makes one change with the tools in this file, or returns nil when the tool is not one of them.
  func making(_ g: Engine, _ tool: String, _ a: JSON, _ made: [Int: (Node, Int)], _ steps: inout [Touch], _ dirty: inout CGRect) throws -> Outcome? {
    let s = g.scene, here = Scene.name(s.guid(of: s.pages[editor.pageIndex]))
    func num(_ k: String) -> CGFloat? { (a[k] as? NSNumber).map { CGFloat($0.doubleValue) } }
    func said<T>(_ f: () throws -> T) throws -> T { do { return try f() } catch let r as Refusal { throw AgentRefusal(r.message + ".") } }
    /// Adds a layer to its parent, and marks what moves aside for it.
    func added(_ id: String?, _ f: (Node) throws -> Node) throws -> (Node, Int) {
      let (parent, page) = try live(g, id ?? here, made); if let why = s.unfit(for: parent) { throw AgentRefusal(why + ".") }
      mark(parent.arranges ? parent : nil, page, &dirty); let n = try said { try s.adding(to: parent) { try f(parent) } }; mark(parent.arranges ? parent : nil, page, &dirty); mark(n, page, &dirty)
      steps.append(Touch(node: n, page: page, list: true, along: parent.arranges ? [parent] + parent.children : [])); return (n, page) }
    func named(_ n: Node) throws { if let t = (a["name"] as? String).map(plain), !t.isEmpty, t != n.p.name { if n.p.type == "TEXT" { try s.nameText(n, t) } else { try s.edit(n, .rename(t)) } } }
    func colored(_ n: Node, _ l: PaintList, _ v: String) throws {
      let c = try tint(v); if (l == .fills ? n.p.fills : n.p.strokes)?.isEmpty != false { try s.edit(n, .paint(l, .add)) }; try s.edit(n, .paint(l, .color(0, c))); if c[3] < 1 { try s.edit(n, .paint(l, .opacity(0, c[3]))) } }

    switch tool {
    case "create_layer":
      let type = a["type"] as? String ?? "", at = CGPoint(x: num("x") ?? 0, y: num("y") ?? 0), size = CGSize(width: num("width") ?? 0, height: num("height") ?? 0), color = a["color"] as? String, stroke = (a["stroke"] as? String).flatMap { $0 == "none" ? nil : $0 }
      for (k, only) in [("text", "TEXT"), ("font", "TEXT"), ("font_style", "TEXT"), ("size", "TEXT"), ("line_height", "TEXT"), ("letter_spacing", "TEXT"), ("align", "TEXT"), ("auto", "TEXT"), ("path", "VECTOR"), ("cap", "VECTOR"), ("join", "VECTOR"), ("rule", "VECTOR"), ("clip", "FRAME")] where a[k] != nil && type != only { throw AgentRefusal("\(k) is only for \(only) layers.") }
      if a["radius"] != nil || a["radii"] != nil, !["FRAME", "RECTANGLE"].contains(type) { throw AgentRefusal("Only frames and rectangles have corners to round.") }
      if !["TEXT", "VECTOR"].contains(type), size.width <= 0 || size.height <= 0 { throw AgentRefusal("Give width and height.") }
      let (n, page) = try added(a["parent"] as? String) { parent in
        switch type {
        case "TEXT": return try newText(g, a, parent, at)
        case "VECTOR":
          guard let d = a["path"] as? String else { throw AgentRefusal("Give path, the SVG path data of the shape.") }; let fill = color == "none" ? nil : color
          guard fill != nil || stroke != nil else { throw AgentRefusal("Give a color, a stroke or both, or the shape can't be seen.") }
          return try s.createVector(try SVGPath.read(d), evenOdd: a["rule"] as? String == "evenodd", fill: try fill.map(tint), stroke: try stroke.map(tint), weight: num("stroke_weight") ?? 1, cap: a["cap"] as? String == "round" ? 1 : 0, join: a["join"] as? String == "round" ? 2 : 0, name: "Vector", in: parent, at: at)
        default: return try s.create(type == "RECTANGLE" ? "ROUNDED_RECTANGLE" : type, name: ["FRAME": "Frame", "ELLIPSE": "Ellipse"][type] ?? "Rectangle", in: parent, frame: CGRect(origin: at, size: size)) } }
      try named(n); if type == "FRAME" { try said { try s.setClip(n, a["clip"] as? Bool ?? false) } }
      if type != "TEXT", type != "VECTOR" { if color == "none" { try s.edit(n, .paint(.fills, .remove(0))) } else if let color { try colored(n, .fills, color) } }
      if type != "VECTOR", let stroke { try colored(n, .strokes, stroke); try s.edit(n, .strokeWeight(num("stroke_weight") ?? 1)) }
      if let r = a["radii"] as? [NSNumber] { try said { try s.setCorners(n, r.map { CGFloat($0.doubleValue) }) } } else if let r = num("radius") { try s.edit(n, .radius(r)) }
      if let o = num("opacity"), o < 1 { try s.edit(n, .opacity(o)) }; mark(n, page, &dirty); return Outcome(node: n, page: page, steps: [])

    case "create_section":
      let (n, page) = try added(a["page"] as? String) { p in guard p.p.type == "CANVAS" || p.p.type == "SECTION" else { throw AgentRefusal("Sections go on a page.") }
        return try s.createSection(plain(a["name"] as? String ?? "Section"), in: p, frame: CGRect(x: num("x") ?? 0, y: num("y") ?? 0, width: num("width") ?? 0, height: num("height") ?? 0), color: try (a["color"] as? String).map(tint)) }
      return Outcome(node: n, page: page, steps: [])

    case "create_instance":
      let id = a["component"] as? String ?? "", i: Int
      if id.hasPrefix("$") { i = try live(g, id, made).0.index } else { guard let k = Scene.guid(id).flatMap(s.position), !s.isGone(k) else { throw AgentRefusal("There is no component \(id.prefix(80)).") }; i = k }
      let (n, page) = try added(a["parent"] as? String) { parent in
        let at = CGPoint(x: num("x") ?? 0, y: num("y") ?? 0), n = try s.placeCopy(of: i, in: parent, at: at.applying(parent.p.type == "CANVAS" ? .identity : parent.toPage)).1
        if !s.seated(n) { try s.edit(n, .move(at)) }; return n }
      try named(n); var out = Outcome(node: n, page: page, steps: []), all = made; all[at] = (n, page)
      for (k, v) in (a["texts"] as? JSON ?? [:]).sorted(by: { $0.key < $1.key }) { guard let t = v as? String else { throw AgentRefusal("texts goes from layer names to words.") }
        out.notes += try one(g, "set_text", ["id": "$\(at)/\(k)", "text": t], all, &steps, &dirty).notes.filter { $0.hasPrefix("Only frames") && !out.notes.contains($0) } }
      return out

    case "set_page_color":
      let (p, page) = try live(g, a["page"] as? String ?? here, made); let was = s.pageColor(p); guard a["color"] != nil || a["opacity"] != nil || a["visible"] != nil else { throw AgentRefusal("Give color, opacity or visible.") }
      try said { try s.setPageColor(p, try (a["color"] as? String).map { Array(try tint($0).prefix(3)) } ?? was.rgb, opacity: num("opacity") ?? was.opacity, shown: a["visible"] as? Bool ?? (a["color"] != nil || was.shown)) }
      steps.append(Touch(node: p, page: page)); var o = Outcome(node: nil, page: page, steps: []); o.more = ["id": s.id(p)]; return o

    case "create_variables": var o = Outcome(node: nil, page: editor.pageIndex, steps: []); o.more = try said { try createVariables(g, a) }; return o

    case "combine_variants":
      let l = try (a["ids"] as? [String] ?? []).map { try live(g, $0, made) }; guard let page = l.first?.1, l.allSatisfy({ $0.1 == page }), Set(l.map { ObjectIdentifier($0.0.parent ?? $0.0) }).count == 1 else { throw AgentRefusal("The components have to be next to each other, in the same parent.") }
      for (n, _) in l { mark(n, page, &dirty) }; let set = try said { try s.combine(l.map(\.0)).1 }; try s.edit(set, .rename(plain(a["name"] as? String ?? "Component")))
      mark(set, page, &dirty); steps.append(Touch(node: set, page: page, list: true, along: l.map(\.0))); return Outcome(node: set, page: page, steps: [])

    case "set_text_style", "set_gradient", "set_shadow", "set_image", "set_auto_layout", "set_layout_child", "make_component", "add_link", "remove_links", "set_start", "set_scroll", "create_style", "apply_style", "use_variable": break
    default: return nil }

    // The rest change a layer that is there.
    let (n, page) = try live(g, a["id"] as? String ?? "", made, inside: Self.insides.contains(tool)), type = n.p.type ?? "", size = n.p.size ?? .zero; var out = Outcome(node: n, page: page, steps: [])
    guard type != "CANVAS" else { throw AgentRefusal("That is a page, not a layer.") }; guard !s.isGone(n.index) else { throw AgentRefusal("That layer has been deleted.") }
    mark(n, page, &dirty); defer { mark(n, page, &dirty) }
    /// For changes that move other layers too.
    func flow(_ f: () throws -> Step) throws { let r = try said(f), q = r.changed + r.parents.map(\.node); steps.append(Touch(node: n, page: page, list: !r.parents.isEmpty, along: q)); for k in q { mark(k, page, &dirty) }; left(r, page, &dirty); if q.count > 1 { mark(n.parent ?? n, page, &dirty) } }
    func open() throws { if let why = s.closed(n, text: false) { throw AgentRefusal(why + ".") } }
    func frame(_ m: Node) throws -> Node { guard m.p.type != "CANVAS", !m.insideInstance, let up = m.parent?.p.type, up == "CANVAS" || up == "SECTION", ["FRAME", "SYMBOL", "INSTANCE"].contains(m.p.type ?? "") else { throw AgentRefusal("“\((m.p.name ?? "").prefix(40))” isn't a screen. Screens are frames directly on a page or in a section.") }; return m }
    switch tool {
    case "set_text_style":
      guard a.keys.contains(where: { !["id", "file"].contains($0) }) else { throw AgentRefusal("Say what to change.") }; try flow { try restyle(g, n, a) }
    case "set_gradient":
      try open(); guard type != "SECTION" else { throw AgentRefusal("Sections can't have a gradient yet.") }; let radial = a["kind"] as? String == "radial", l = a["stops"] as? [JSON] ?? []
      let stops = try l.enumerated().map { k, q -> ([CGFloat], CGFloat) in var c = try tint(q["color"] as? String ?? ""); if let o = q["opacity"] as? NSNumber { c[3] = CGFloat(o.doubleValue) }; return (c, (q["at"] as? NSNumber).map { CGFloat($0.doubleValue) } ?? CGFloat(k) / CGFloat(max(l.count - 1, 1))) }.enumerated().sorted { ($0.element.1, $0.offset) < ($1.element.1, $1.offset) }.map(\.element)
      if radial, a["angle"] != nil { throw AgentRefusal("angle is for linear gradients. Use from and to for a radial one.") }; if a["to"] != nil, a["from"] == nil, !radial { throw AgentRefusal("Give from as well as to.") }; if a["from"] != nil, a["to"] == nil, !radial { throw AgentRefusal("Give to as well as from.") }
      let ends = Scene.gradientEnds(num("angle") ?? 180, size), from = spot(a["from"]) ?? (radial ? CGPoint(x: 0.5, y: 0.5) : ends.0), to = spot(a["to"]) ?? (radial ? nil : ends.1)
      try said { try s.setGradient(n, a["index"] as? Int ?? 0, radial: radial, from: from, to: to, stops: stops) }; steps.append(Touch(node: n, page: page))
    case "set_shadow":
      try open(); for (k, e) in (n.p.effects ?? []).enumerated().reversed() where e.type < 2 { try said { try s.edit(n, .effect(.remove(k))) } }
      for q in a["shadows"] as? [JSON] ?? [] {
        func v(_ k: String) -> CGFloat { CGFloat((q[k] as? NSNumber)?.doubleValue ?? 0) }
        var c = try tint(q["color"] as? String ?? "#000000"); if let o = q["opacity"] as? NSNumber { c[3] = CGFloat(o.doubleValue) }
        try said { try s.edit(n, .effect(.add(q["inner"] as? Bool == true ? 0 : 1))); let i = (n.p.effects ?? []).count - 1
          for e in [EffectChange.color(i, c), .alpha(i, c[3]), .offset(i, x: v("x"), y: v("y")), .radius(i, v("blur")), .spread(i, v("spread"))] { try s.edit(n, .effect(e)) } } }
      steps.append(Touch(node: n, page: page))
    case "set_image":
      try open(); guard let p = photos[at] else { throw AgentRefusal("Give path or data.") }; guard type != "TEXT", type != "SECTION" else { throw AgentRefusal("Pictures go in frames and shapes.") }
      _ = try said { try s.fill([n], with: p, .fills, at: 0, g.archive) }
      switch a["mode"] as? String ?? "fill" { case "fit": try s.edit(n, .look(.picture(.fills, 0, .mode(1)))); case "crop-free": try s.edit(n, .look(.picture(.fills, 0, .crop(.identity)))); default: try s.edit(n, .look(.picture(.fills, 0, .mode(2)))) }
      steps.append(Touch(node: n, page: page)); out.more = ["picture_width": Int(p.size.width), "picture_height": Int(p.size.height)]
    case "set_auto_layout": try layout(g, n, a, flow)
    case "set_layout_child":
      guard let q = n.parent, !n.insideInstance, q.p.stack == 1 || q.p.stack == 2 else { throw AgentRefusal("Its parent has no auto layout.") }; let main = q.p.stack == 1 ? 0 : 1
      guard ["grow", "stretch", "absolute"].contains(where: { a[$0] != nil }) else { throw AgentRefusal("Give grow, stretch or absolute.") }
      if let v = a["absolute"] as? Bool, v != (n.p.absolute == true) { try flow { try s.change([(n, [.flow(.absolute(v))])]) } }
      for (k, d) in [("grow", main), ("stretch", 1 - main)] { guard let v = a[k] as? Bool else { continue }
        if n.p.absolute == true { if v { throw AgentRefusal("A layer placed with absolute can't grow or stretch.") }; continue }
        if v != (n.sizing(d) == .fill) { try flow { try s.change([(n, [.flow(.size(d, v ? .fill : .fixed))])]) } } }
    case "make_component":
      guard type == "FRAME", !n.insideInstance else { throw AgentRefusal(type == "SYMBOL" ? "That is a main component already." : "Only a frame can become a component. Put the layers in a frame first.") }
      let c = try said { try s.makeComponent([n]).1 }; out.node = c; steps.append(Touch(node: c, page: page, list: true))
    case "add_link":
      let to = try (a["to"] as? String).map { try live(g, $0, made) }, does = a["action"] as? String ?? "go"; var act: Link.Action
      switch does { case "back": act = .init(kind: .back); case "close": act = .init(kind: .close)
        case "url": guard let u = a["url"] as? String, !u.trimmingCharacters(in: .whitespaces).isEmpty else { throw AgentRefusal("Give url.") }; act = .init(kind: .url(plain(u)))
        default: guard let to else { throw AgentRefusal("Give to, the screen it leads to.") }; guard to.1 == page else { throw AgentRefusal("That screen is on another page. Links only work within a page.") }; act = .init(kind: does == "overlay" ? .over : .go, target: try frame(to.0).index) }
      if to != nil, !["go", "overlay"].contains(does) { throw AgentRefusal("\(does) doesn't lead to a screen, so leave out to.") }
      let moves = ["instant": "INSTANT_TRANSITION", "dissolve": "DISSOLVE", "smart": "SMART_ANIMATE", "slide_left": "SLIDE_FROM_RIGHT", "slide_right": "SLIDE_FROM_LEFT", "slide_up": "SLIDE_FROM_BOTTOM", "push_left": "PUSH_FROM_RIGHT", "push_right": "PUSH_FROM_LEFT"], move = a["move"] as? String ?? "instant"
      act.move = moves[move] ?? moves["instant"]!; act.time = move == "instant" ? 0 : Double(num("duration") ?? 300) / 1000
      let on = a["on"] as? String ?? "click"; if on == "after" { _ = try frame(n) } else if a["delay"] != nil { throw AgentRefusal("delay goes with on: after.") }
      try said { let id = try s.changeLink(n, nil, .add(act)).id
        if on != "click" { _ = try s.changeLink(n, id, .when(on == "hover" ? .hover : on == "press" ? .press : .wait, wait: Double(num("delay") ?? 800) / 1000, keys: [])) } }
      if does == "overlay", let t = to?.0 { let places = ["center": 0, "top": 2, "bottom": 5]
        if let v = a["place"] as? String { _ = try said { try s.changePlay(t, .place(places[v] ?? 0)) } }; if let v = a["close_outside"] as? Bool { _ = try said { try s.changePlay(t, .closesOutside(v)) } }
        if let v = num("dim") { _ = try said { try s.changePlay(t, .veil(v > 0 ? [0, 0, 0, v] : nil)) } }; steps.append(Touch(node: t, page: page)) }
      else if ["place", "close_outside", "dim"].contains(where: { a[$0] != nil }) { throw AgentRefusal("place, close_outside and dim go with action: overlay.") }
      steps.append(Touch(node: n, page: page)); out.more = ["links": s.linkItems(n).count]
    case "remove_links":
      let l = s.linkItems(n); if l.isEmpty { out.notes.append("It has no links.") }; for k in l { _ = try said { try s.changeLink(n, k.id, .remove) } }; steps.append(Touch(node: n, page: page))
    case "use_variable": try open(); try flow { try useVariable(g, n, a, sets) }
    case "set_start":
      let t = plain(a["name"] as? String ?? "").trimmingCharacters(in: .whitespaces); _ = try said { try s.changePlay(frame(n), .start(t.isEmpty ? nil : t)) }; steps.append(Touch(node: n, page: page))
    case "set_scroll":
      guard a["direction"] != nil || a["fixed"] != nil else { throw AgentRefusal("Give direction, fixed or both.") }
      if let v = a["direction"] as? String { guard ["FRAME", "SYMBOL"].contains(type) else { throw AgentRefusal("Only frames scroll.") }; _ = try said { try s.changePlay(n, .scrolls(["none": 0, "across": 1, "down": 2, "both": 3][v] ?? 0)) } }
      if let v = a["fixed"] as? Bool { _ = try said { try s.changePlay(n, .stays(v ? 1 : 0)) } }; steps.append(Touch(node: n, page: page))
    case "create_style":
      let slot: StyleSlot = ["TEXT": .text, "EFFECT": .effect][a["type"] as? String ?? ""] ?? .fill; if slot == .text, type != "TEXT" { throw AgentRefusal("A text style is made from a text layer.") }
      let t = plain(a["name"] as? String ?? "").trimmingCharacters(in: .whitespaces); guard !t.isEmpty else { throw AgentRefusal("Give the style a name.") }
      let st = try said { try s.newStyle(t, from: n, slot).1 }; styles[at] = st; steps.append(Touch(node: n, page: page)); out.node = nil; out.more = ["id": Scene.name(st.id), "name": st.name, "from": s.id(n)]
    case "apply_style":
      let id = a["style"] as? String ?? "", st: SharedStyle
      if id.hasPrefix("$") { guard let q = Int(id.dropFirst()).flatMap({ styles[$0] }) else { throw AgentRefusal("\(id.prefix(20)) is not a style made earlier in this batch.") }; st = q }
      else { if known == nil { known = Dictionary([StyleKind.fill, .text, .effect].flatMap(s.sharedStyles).map { (Scene.name($0.id), $0) }, uniquingKeysWith: { a, _ in a }) }
        guard let q = known![id] ?? styles.values.first(where: { Scene.name($0.id) == id }) else { throw AgentRefusal("There is no style \(id.prefix(80)). list_styles has the ids.") }; st = q }
      let stroke = a["on"] as? String == "stroke"; if stroke, st.kind != .fill { throw AgentRefusal("Only colour styles go on a stroke.") }; if st.kind == .text, type != "TEXT" { throw AgentRefusal("That is a text style, and this isn't a text layer.") }
      try flow { try s.wear([n], st.kind == .text ? .text : st.kind == .effect ? .effect : stroke ? .stroke : .fill, st) }
    default: return nil }
    return out }

  /// Turning auto layout on by hand guesses distances from where the layers are. Here only what was left out is guessed, and the frame keeps its size unless told to hug.
  private func layout(_ g: Engine, _ n: Node, _ a: JSON, _ flow: (() throws -> Step) throws -> Void) throws {
    let s = g.scene, was = n.arranges, size = n.p.size ?? .zero, empty = n.children.isEmpty; func num(_ k: String) -> CGFloat? { (a[k] as? NSNumber).map { CGFloat($0.doubleValue) } }
    guard ["FRAME", "SYMBOL"].contains(n.p.type ?? ""), !n.insideInstance, !n.isGroup, !s.isVariantSet(n) else { throw AgentRefusal("Auto layout works on frames.") }
    func set(_ c: FlowChange...) throws { for k in c { try flow { try s.change([(n, [.flow(k)])]) } } }
    let d = a["direction"] as? String
    if d == "none" { if was { try set(.direction(0)) }; return }; if d == nil, !was { throw AgentRefusal("Give a direction to turn auto layout on.") }
    if let d { let v = d == "row" ? 1 : 2; if n.p.stack != v { try set(.direction(v)) } }
    let row = n.p.stack == 1, how = [a["width"] as? String, a["height"] as? String]
    if !was { for d in 0...1 where n.sizing(d) == .hug { try set(.size(d, .fixed)) }
      if let z = n.p.size, abs(z.width - size.width) + abs(z.height - size.height) > 0.005 { try flow { try s.change([(n, [.resize(size)])]) } } }
    if let v = num("gap") ?? (!was && empty ? 0 : nil) { try set(.gap(v)) }
    if let p = (a["padding"] as? [NSNumber])?.map({ CGFloat($0.doubleValue) }) ?? (!was && empty ? [0, 0, 0, 0] : nil) { try set(.pads([p[3], p[0], p[1], p[2]])) }
    let places = ["start": 0, "center": 1, "end": 2]
    if let j = a["justify"] as? String { if j == "between" { try set(.between(true)) } else { if n.spreads { try set(.between(false)) }; try set(.align(main: places[j] ?? 0, cross: nil)) } }
    if let v = a["align"] as? String { try set(.align(main: nil, cross: places[v] ?? 0))
      if v == "stretch" { let c = row ? 1 : 0; for k in n.children where k.p.absolute != true && k.sizing(c) != .fill { try flow { try s.change([(k, [.flow(.size(c, .fill))])]) } } } }
    for d in 0...1 { if let v = how[d] { let w: Sizing = v == "hug" ? .hug : .fixed; if n.sizing(d) != w { try set(.size(d, w)) } } } }
}
