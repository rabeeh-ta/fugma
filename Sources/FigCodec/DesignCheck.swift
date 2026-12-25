import Foundation
import CoreGraphics

/// Values written by hand that the file has a variable or a text style for, and components that lost their source.
/// Nothing is guessed about what a design means: only how close two values are, where a variable may be used, and how often it already is.
/// https://help.figma.com/hc/en-us/articles/39592284074263
public struct DesignCheck {
  public enum Tab: Int, CaseIterable, Sendable { case colors, dimensions, typography, components
    public var title: String { ["Colors", "Dimensions", "Typography", "Components"][rawValue] } }
  /// One thing that could stand there instead.
  public struct Idea {
    public enum What { case variable(GUID), style(SharedStyle) }
    public let what: What, name: String, text: String, color: [CGFloat]?, isMatch: Bool
    /// How well a color can be read then, where that is what the row is about.
    public var ratio: Double?
    public var key: String { switch what { case .variable(let g): "v\(g)"; case .style(let s): "s\(s.id)" } } }
  /// Where a value stands: in a paint of a layer, in one of its numbers, in its letters, or the layer itself.
  public struct Seat { public let node: Node; public enum Place: Hashable { case paint(PaintList, Int), number([Int]), letters(Range<Int>?), layer }; public let place: Place }
  /// The same value in the same kind of place, in all the layers that have it.
  public struct Row {
    public let tab: Tab, section: String, now: String, color: [CGFloat]?, seats: [Seat], ideas: [Idea]
    /// The contrast it has and the one it needs, for a color that is hard to read.
    public let contrast: (now: Double, least: Double)?
    public let key: String
    /// The same row for some of its places.
    public func only(_ l: [Seat]) -> Row { .init(tab: tab, section: section, now: now, color: color, seats: l, ideas: ideas, contrast: contrast, key: key) }
    /// Every layer once.
    public var layers: [Node] { var seen = Set<ObjectIdentifier>(); return seats.map(\.node).filter { seen.insert(ObjectIdentifier($0)).inserted } } }
  public let rows: [Row], layers: Int
  public func rows(_ t: Tab) -> [Row] { rows.filter { $0.tab == t } }
  /// More layers than this aren't looked at together.
  public static let most = 25_000
}

extension Scene {
  /// How many layers there are in these, not counting further than what can be checked.
  public func checkable(_ l: [Node]) -> Int { var n = 0, todo = l; while let k = todo.popLast(), n <= DesignCheck.most { n += 1; todo += k.children }; return n }

  /// Looks through layers and everything in them. `read`: how well a text can be read, for the check of contrast; without it that isn't looked at.
  /// nil when `pause` ended it. Needs the document, see `Engine.shared`.
  public func check(designs l: [Node], least: ((Node) -> Double)? = nil, backdrop: ((Node) -> [CGFloat]?)? = nil, _ pause: () -> Bool) -> DesignCheck? {
    // A layer in another mode sees other values, so every row belongs to one set of modes.
    var ways: [[GUID: GUID]] = []; func way(_ n: Node) -> Int { let w = modes.picks(at: n); if let i = ways.firstIndex(of: w) { return i }; ways.append(w); return ways.count - 1 }
    var all: [(node: Node, way: Int)] = [], todo = l.reversed().map { ($0, way($0)) }, seen = Set<ObjectIdentifier>()
    while let (n, w) = todo.popLast() {
      guard seen.insert(ObjectIdentifier(n)).inserted else { continue }; all.append((n, w)); if all.count > DesignCheck.most { break }; if all.count % 64 == 0, !pause() { return nil }
      todo += n.children.reversed().filter { $0.p.visible != false }.map { k in (k, k.p.modes?.isEmpty == false ? way(k) : w) } }
    struct Key: Hashable { let way: Int, tab: Int, section: String, now: String, use: String }
    struct Found { var seats: [DesignCheck.Seat] = [], color: [CGFloat]?, number: CGFloat = 0, letters: TextStyle?, contrast: (now: Double, least: Double)?, ground: [CGFloat]?, fade: CGFloat = 1, styled = false }
    var found: [Key: Found] = [:], order: [Key] = []
    func put(_ k: Key, _ s: DesignCheck.Seat, _ f: (inout Found) -> Void) { if found[k] == nil { found[k] = Found(); order.append(k) }; found[k]!.seats.append(s); f(&found[k]!) }
    var used: [GUID: Int] = [:]
    for (i, (n, way)) in all.enumerated() {
      if i % 32 == 0, !pause() { return nil }; let p = n.p; guard let type = p.type, type != "CANVAS" else { continue }
      // What a component decides is looked at in the component.
      let own = !n.insideInstance, copy = type == "INSTANCE", worn = Set(styleUses(n).compactMap { k, u -> StyleSlot? in if case .none = u { return nil }; return k }), binds = bindings(n), text = own && type == "TEXT" ? try? textModel(n) : nil, shows = text.map { m in m.ids.isEmpty || Set(m.ids).contains { $0 == 0 || m.style($0).color == nil } } ?? true; for g in binds.values { used[g, default: 0] += 1 }
      for (list, paints, slot, section) in [(PaintList.fills, p.fills ?? [], StyleSlot.fill, type == "TEXT" ? "Text" : ["FRAME", "SYMBOL", "INSTANCE", "SECTION"].contains(type) ? "Frame fill" : "Shape fill"), (.strokes, p.strokes ?? [], .stroke, "Stroke")] {
        let use = list == .strokes ? "STROKE" : Modes.fill(of: n); for q in paints { if let g = q.colorVar { used[g, default: 0] += 1 } }
        guard !worn.contains(slot), own, list == .strokes || shows else { continue }; if copy, !says(n, list) { continue }
        for (k, q) in paints.enumerated() where q.type == 0 && q.visible && q.colorVar == nil && q.opacity > 0 {
          let c = Array(q.color.prefix(3)) + [q.opacity * (q.color.count > 3 ? q.color[3] : 1)]; put(Key(way: way, tab: 0, section: section, now: Self.word(c), use: use), .init(node: n, place: .paint(list, k))) { $0.color = c } } }
      if own, shows, let least, let backdrop, type == "TEXT", let q = p.fills?.last(where: { $0.visible && $0.opacity > 0 }), q.type == 0, let k = p.fills?.lastIndex(where: { $0.visible && $0.opacity > 0 }), let ground = backdrop(n) {
        let c = Array(q.color.prefix(3)), see = q.opacity * (q.color.count > 3 ? q.color[3] : 1), fade = p.opacity ?? 1, r = ContrastField.ratio(c, see * fade, on: ground), need = least(n)
        if Contrast(r, large: false).shown < need { let c4 = c + [see]; put(Key(way: way, tab: 0, section: "Contrast", now: Self.word(c4), use: "TEXT_FILL \(Self.word(ground + [1])) \(need) \(Self.word(fade))\(worn.contains(.fill) ? " style" : "")"), .init(node: n, place: .paint(.fills, k))) { $0.color = c4; $0.contrast = (r, need); $0.ground = ground; $0.fade = fade; $0.styled = worn.contains(.fill) } } }
      guard own else { continue }
      if ["INSTANCE", "FRAME", "SYMBOL"].contains(type), lost(n) { put(Key(way: way, tab: 3, section: type == "INSTANCE" ? "Component isn’t in this file" : "Detached from its component", now: p.name ?? "", use: ""), .init(node: n, place: .layer)) { _ in } }
      func number(_ v: CGFloat?, _ codes: [Int], _ section: String) { guard let v, v > 0.0005, !codes.contains(where: { binds[$0] != nil }) else { return }
        put(Key(way: way, tab: 1, section: section, now: Self.word(v), use: Bound.use(codes) ?? ""), .init(node: n, place: .number(codes))) { $0.number = v } }
      if !copy {
        if let r = p.radii, r.count == 4, Set(r).count > 1 { for k in 0..<4 { number(r[k], Bound.corner[k], "Corner radius") } } else if type != "TEXT", type != "ELLIPSE", type != "LINE" { number(p.radii?.first, Bound.radius, "Corner radius") }
        if n.arranges {
          if n.isGrid { number(n.gridGaps.column, Bound.columnGap, "Gap"); number(n.gridGaps.row, Bound.rowGap, "Gap") } else { if !n.spreads { number(p.gap, Bound.gap, "Gap") }; if p.flow?.wrap == true { number(n.rowGap, Bound.crossGap, "Gap") } }; let pads = n.pads; for k in 0..<min(pads.count, 4) { number(pads[k], Bound.pads[k], "Padding") } } }
      if let m = text, !m.chars.isEmpty, !m.hasLists, !m.trims {
        for id in Set(m.ids).sorted() {
          guard let a = m.ids.firstIndex(of: id), let b = m.ids.lastIndex(of: id) else { continue }
          if id == 0 { if worn.contains(.text) || binds.keys.contains(where: Self.lettered.contains) { continue } }
          else if let raw = m.raw[id], let f = try? fields("NodeChange", raw) { if f["parameterConsumptionMap"] != nil || f["variableConsumptionMap"] != nil { continue }; if let k = f["styleIdForText"] { if case .one = use(k) { continue } } else if worn.contains(.text), !f.keys.contains(where: Self.textFields.contains) { continue } }
          // The same look in several places of one text counts once for each stretch.
          var from = a; while from <= b { guard m.ids[from] == id else { from += 1; continue }; var to = from; while to < m.ids.count, m.ids[to] == id { to += 1 }
            let t = m.style(id); put(Key(way: way, tab: 2, section: "Text", now: Self.words(t), use: "\(Self.word(t.spacing.value)) \(t.spacing.units) \(t.textCase)"), .init(node: n, place: .letters(from == 0 && to == m.ids.count ? nil : from..<to))) { $0.letters = t }; from = to } } } }
    guard pause() else { return nil }
    // What could stand there, with the values it has in the modes of the layers. What is hidden from publishing isn't offered, as in Figma.
    let texts = sharedStyles(.text), offered = modes.choices([.color, .number], at: nil) { _ = pause() }.filter { !$0.about.gone && !hides($0) }; guard pause() else { return nil }
    var known: [Int: [Modes.Choice]] = [:]; func list(_ w: Int, _ k: Modes.Kind) -> [Modes.Choice] { if known[w] == nil { known[w] = offered.compactMap { c in modes.about(c.id, ways[w]).map { .init(about: $0, uses: c.uses) } } }; return known[w]!.filter { $0.about.kind == k } }
    /// A variable that is meant for this place, by where it is offered or by a word in its name, goes before one that fits everywhere.
    func meant(_ v: Modes.Choice, _ section: String) -> Int { let n = v.about.name.lowercased() + " " + v.about.setName.lowercased(); return (v.uses.count < Modes.places.count ? 2 : 0) + (Self.hints[section] ?? []).filter(n.contains).prefix(1).count }
    func likes(_ g: GUID) -> Int { used[g] ?? 0 }
    var rows: [DesignCheck.Row] = []
    for k in order { guard let f = found[k] else { continue }; var ideas: [(DesignCheck.Idea, Double, Int, Int)] = []
      switch k.tab {
      case 0:
        guard let c = f.color else { continue }; let use = String(k.use.prefix { $0 != " " })
        for v in Modes.fitting(list(k.way, .color), for: use) { guard case .color(let w)? = v.about.value, w.count >= 3 else { continue }; let a = w.count > 3 ? w[3] : 1, d = Self.away(c, Array(w.prefix(3)) + [a])
          if let need = f.contrast, let ground = f.ground { if f.styled { break }; let r = ContrastField.ratio(Array(w.prefix(3)), a * f.fade, on: ground); guard Contrast(r, large: false).shown >= need.least else { continue }
            var i = DesignCheck.Idea(what: .variable(v.id), name: v.about.name, text: v.about.text, color: w, isMatch: false); i.ratio = r; ideas.append((i, d, meant(v, k.section), likes(v.id))) }
          else if d < 12 { ideas.append((.init(what: .variable(v.id), name: v.about.name, text: v.about.text, color: w, isMatch: Self.bytes(c) == Self.bytes(Array(w.prefix(3)) + [a])), d, meant(v, k.section), likes(v.id))) } }
      case 1:
        for v in Modes.fitting(list(k.way, .number), for: k.use) { guard case .number(let e)? = v.about.value else { continue }; let w = CGFloat(e), d = abs(w - f.number); guard d <= max(f.number * 0.25, 2), w > 0 || f.number < 1 else { continue }
          ideas.append((.init(what: .variable(v.id), name: v.about.name, text: v.about.text, color: nil, isMatch: d < 0.0005), Double(d), meant(v, k.section), likes(v.id))) }
      case 2:
        guard let t = f.letters else { continue }
        for s in texts { let x = s.text; guard x.family == t.family else { continue }; let d = Double(abs(x.size - t.size)) / Double(max(t.size, 1)) * 10 + (x.style == t.style ? 0 : 1.5) + (Self.high(x) == Self.high(t) ? 0 : 0.75) + (x.spacing == t.spacing ? 0 : 0.5); guard d < 4 else { continue }
          ideas.append((.init(what: .style(s), name: s.name, text: Self.words(x), color: nil, isMatch: d == 0 && x.textCase == t.textCase && x.decoration == t.decoration), d, 0, 0)) }
      default: break }
      // A value that nothing in the file comes near isn't a mistake.
      if k.tab != 3, ideas.isEmpty, k.section != "Contrast" { continue }
      // The closest first; of equals the one that is meant for this, then the one that is used most here.
      ideas.sort { a, b in if a.1 != b.1 { return a.1 < b.1 }; if a.2 != b.2 { return a.2 > b.2 }; if a.3 != b.3 { return a.3 > b.3 }; return (a.0.name.count, a.0.name) < (b.0.name.count, b.0.name) }
      rows.append(.init(tab: DesignCheck.Tab(rawValue: k.tab)!, section: k.section, now: k.now, color: f.color, seats: f.seats, ideas: ideas.prefix(8).map(\.0), contrast: f.contrast, key: "\(k.way) \(k.tab) \(k.section) \(k.now) \(k.use)")) }
    let names = ["Text", "Frame fill", "Shape fill", "Stroke", "Contrast", "Corner radius", "Gap", "Padding"]
    rows = rows.enumerated().sorted { a, b in let x = names.firstIndex(of: a.element.section) ?? 99, y = names.firstIndex(of: b.element.section) ?? 99; return (a.element.tab.rawValue, x, a.offset) < (b.element.tab.rawValue, y, b.offset) }.map(\.element)
    return DesignCheck(rows: rows, layers: all.count) }

  /// Puts what was chosen in its place, as one step. A layer that can't take it stays as it is and says why.
  public func mend(_ l: [(row: DesignCheck.Row, idea: DesignCheck.Idea)]) throws -> (step: Step, refused: [Refusal]) {
    var no: [Refusal] = []
    func put(_ at: DesignCheck.Seat.Place, _ what: DesignCheck.Idea.What, _ n: [Node]) throws {
      switch (at, what) {
      case (.paint(let list, let k), .variable(let g)): _ = try change(n.map { ($0, [.paint(list, .follow(k, g))]) })
      case (.number(let c), .variable(let g)): _ = try bind(n, c, to: g)
      case (.letters(nil), .style(let t)): _ = try wear(n, .text, t)
      case (.letters(let part?), .style(let t)): for q in n { _ = try changeText(q) { s in var m = try s.textModel(q); try s.wear(&m, part, t); try s.write(q, m) } }
      default: break } }
    let s = try recorded { for (r, i) in l {
      var by: [DesignCheck.Seat.Place: [Node]] = [:], order: [DesignCheck.Seat.Place] = []; for seat in r.seats { if by[seat.place] == nil { order.append(seat.place) }; by[seat.place, default: []].append(seat.node) }
      // All at once; one by one only when some of them can't take it.
      for at in order { let n = by[at]!; do { try put(at, i.what, n) } catch let e as Refusal { if n.count == 1 { no.append(e) } else { for q in n { do { try put(at, i.what, [q]) } catch let e as Refusal { no.append(e) } } } } } } }
    return (s, no) }

  /// Words in names that say what a variable is for.
  private static let hints: [String: [String]] = ["Text": ["text", "foreground", "content", "ink", "label"], "Contrast": ["text", "foreground", "content", "ink", "label"], "Frame fill": ["background", "surface", "bg", "fill", "ground"], "Shape fill": ["icon", "fill", "shape"], "Stroke": ["border", "stroke", "outline", "line", "divider"], "Corner radius": ["radius", "round", "corner"], "Gap": ["gap", "space", "spacing"], "Padding": ["padding", "inset", "space", "spacing"]]
  /// What decides letters, among the places a variable can be.
  private static let lettered: Set<Int> = [28, 29, 32, 34, 36]
  private func hides(_ c: Modes.Choice) -> Bool { modes.details(c.id)?.hidden == true || c.about.setName.hasPrefix(".") || c.about.setName.hasPrefix("_") }
  /// Whether a copy has paints of its own instead of its component's.
  private func says(_ n: Node, _ l: PaintList) -> Bool { guard let f = try? overrides(own(n.index)), let names = component(of: n).flatMap({ try? selves($0) }) else { return false }
    return f.contains { e in names.contains(e.path) && ((try? fields("NodeChange", e.data)[l.rawValue]) ?? nil) != nil } }
  /// A frame that was a copy once, or a copy whose component is gone.
  private func lost(_ n: Node) -> Bool {
    if n.p.type == "INSTANCE" { return component(of: n) == nil }; guard let d = (try? own(n.index))?["detachedSymbolId"], let g = (try? fields("SymbolId", d))?["guid"].flatMap({ try? read($0) { try $0.guid() } }) else { return false }; return g != 0 && g != Self.noStyle }

  static func word(_ c: [CGFloat]) -> String { Modes.say(.color(c)) { _ in "" } }
  static func word(_ v: CGFloat) -> String { Modes.say(.number((Double(v) * 1000).rounded() / 1000)) { _ in "" } }
  private static func bytes(_ c: [CGFloat]) -> [Int] { c.map { Int((min(max($0, 0), 1) * 255).rounded()) } }
  /// How different two colors look: the distance in CIELAB, and what is seen of the ground through them.
  static func away(_ a: [CGFloat], _ b: [CGFloat]) -> Double {
    func lab(_ c: [CGFloat]) -> [Double] { let l = c.prefix(3).map { v -> Double in let v = Double(min(max(v, 0), 1)); return v <= 0.04045 ? v / 12.92 : pow((v + 0.055) / 1.055, 2.4) }
      let x = (0.4124 * l[0] + 0.3576 * l[1] + 0.1805 * l[2]) / 0.95047, y = 0.2126 * l[0] + 0.7152 * l[1] + 0.0722 * l[2], z = (0.0193 * l[0] + 0.1192 * l[1] + 0.9505 * l[2]) / 1.08883
      func f(_ t: Double) -> Double { t > 0.008856 ? cbrt(t) : 7.787 * t + 16 / 116 }; return [116 * f(y) - 16, 500 * (f(x) - f(y)), 200 * (f(y) - f(z))] }
    let x = lab(a), y = lab(b), d = (0..<3).reduce(0.0) { $0 + pow(x[$1] - y[$1], 2) }; return sqrt(d) + Double(abs((a.count > 3 ? a[3] : 1) - (b.count > 3 ? b[3] : 1))) * 60 }
  /// The height of a line in pixels, whatever it is written in.
  private static func high(_ t: TextStyle) -> CGFloat { let v = t.line.units == 1 ? t.line.value : t.line.units == 0 ? t.line.value * t.size : t.line.value == 100 ? 0 : t.line.value / 100 * t.size; return (v * 100).rounded() / 100 }
  static func words(_ t: TextStyle) -> String { let h = high(t); return "\(t.family) \(t.style) · \(Self.word(t.size))/\(h == 0 ? "Auto" : Self.word(h))" }
}
