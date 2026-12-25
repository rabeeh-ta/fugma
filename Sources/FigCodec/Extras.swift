import Foundation
import CoreGraphics

/// What a design carries beside its layers: the designer's notes, layout grids and guides. None of it is decoded when a file is opened.
/// It is looked for when someone asks to see it, and read from the records it is on.

/// A grid laid over a frame, to line things up with.
public struct LayoutGrid: Equatable {
  public enum Shape: Int { case squares, columns, rows }
  /// Where columns and rows sit. The numbers are the format's own.
  public enum Fit: Int { case start, center, stretch, end }
  public var shape = Shape.columns, fit = Fit.stretch, shown = true, count = 5, offset: CGFloat = 0, size: CGFloat = 10, gutter: CGFloat = 20, color: [CGFloat] = [1, 0, 0, CGFloat(Float(0.1))]
  /// The variables that decide some of these numbers. A number typed by hand takes its variable away here, see `written`.
  public var links: [GuideNumber: GUID] = [:]
  public init(_ s: Shape = .columns) { shape = s; if s == .squares { fit = .start } }
  /// As many as fit.
  public var isAuto: Bool { shape != .squares && !(1...1000).contains(count) }
  /// Where each column or row is on a frame that is `length` long in that direction. Parts outside the frame are cut off by whoever draws them.
  public func strips(_ length: CGFloat) -> [(at: CGFloat, size: CGFloat)] {
    guard shape != .squares, length > 0 else { return [] }
    if fit == .stretch {
      let n = isAuto ? 1 : count, w = (length - 2 * offset - CGFloat(n - 1) * gutter) / CGFloat(n)
      return w > 0 ? (0..<n).map { (offset + CGFloat($0) * (w + gutter), w) } : [] }
    let step = size + gutter; guard size > 0, step > 0.01 else { return [] }
    let n = isAuto ? min(max(Int(((length - (fit == .center ? 0 : offset) + gutter) / step).rounded(.down)), 0), 1000) : count
    switch fit {
    case .start: return (0..<n).map { (offset + CGFloat($0) * step, size) }
    case .end: return (0..<n).map { (length - offset - size - CGFloat($0) * step, size) }
    default: let all = CGFloat(n) * step - gutter; return (0..<n).map { ((length - all) / 2 + CGFloat($0) * step, size) } }
  }
  init(_ v: [String: Any]) {
    func num(_ k: String) -> CGFloat { CGFloat(v[k] as? Double ?? 0) }
    shape = v["pattern"] as? String == "GRID" ? .squares : v["axis"] as? String == "Y" ? .rows : .columns
    fit = ["MIN": .start, "CENTER": .center, "STRETCH": .stretch, "MAX": .end][v["type"] as? String ?? "MIN"] ?? .start
    shown = v["visible"] as? Bool ?? true; count = v["numSections"] as? Int ?? 0; offset = num("offset"); size = num("sectionSize"); gutter = num("gutterSize")
    if let c = v["color"] as? [String: Any] { color = ["r", "g", "b", "a"].map { CGFloat(c[$0] as? Double ?? 0) } }
  }
}
public enum GridChange { case add(LayoutGrid), set(Int, LayoutGrid), remove(Int), follow(GUID), detach, insert(Int, [Data]), move([Int], Int) }

/// A line across a page or a frame. An upright one says how far it is from the left, a flat one how far from the top.
public struct Guide: Equatable { public var upright: Bool, at: CGFloat; public init(upright: Bool, at: CGFloat) { self.upright = upright; self.at = at } }
public enum GuideChange { case add(Guide), move(Int, CGFloat), remove(Int) }

/// What the designer wrote beside a layer.
public struct LayerNote: Equatable {
  public var text = "", category: GUID?
  /// Kinds of values pinned to it, in the format's own words, such as WIDTH.
  public var pins: [String] = []
  /// The side of the layer it was put on, if it says.
  public var side: String?
  public init(text: String = "", category: GUID? = nil, pins: [String] = []) { self.text = text; self.category = category; self.pins = pins }
  public var isEmpty: Bool { pins.isEmpty && text.allSatisfy(\.isWhitespace) }
}
public enum NoteChange { case add(LayerNote), set(Int, LayerNote), remove(Int) }
public struct NoteCategory: Equatable {
  public let id: GUID?, name: String, preset: String?
  /// 0 to 7: yellow, orange, red, pink, violet, blue, teal, green. nil when it has a colour of its own, or none.
  public let tint: Int?, color: [CGFloat]?
}

/// Notes keep their words as a small piece of a web page, or as they are.
enum NoteText {
  static func isMarked(_ s: String) -> Bool { let t = s.trimmingCharacters(in: .whitespacesAndNewlines); return t.hasPrefix("<") && t.hasSuffix(">") && t.contains("</") }
  static func plain(_ s: String) -> String {
    guard isMarked(s) else { return s }
    // Every paragraph, heading and point of a list is a line of its own.
    var out = "", rest = s[...], begun = false, bare = false, point = false
    while let a = rest.firstIndex(of: "<") {
      if a > rest.startIndex { out += rest[..<a]; bare = false }
      guard let b = rest[a...].firstIndex(of: ">") else { rest = ""; break }
      let tag = rest[rest.index(after: a)..<b].lowercased(), name = String(tag.prefix { $0.isLetter || $0.isNumber })
      if ["p", "div", "li", "h1", "h2", "h3", "h4", "h5", "h6", "blockquote", "pre"].contains(name) {
        if begun, !(bare && point) { out += "\n" }; begun = true; bare = true; point = name == "li"; if point { out += "• " }
      } else if name == "br", !bare { out += "\n" }
      rest = rest[rest.index(after: b)...] }
    out += rest
    for (k, v) in [("&lt;", "<"), ("&gt;", ">"), ("&quot;", "\""), ("&#39;", "'"), ("&#x27;", "'"), ("&nbsp;", " "), ("&amp;", "&")] { out = out.replacingOccurrences(of: k, with: v) }
    return out
  }
  static func marked(_ s: String) -> String { s.components(separatedBy: "\n").map(paragraph).joined() }
  private static func paragraph(_ l: String) -> String {
    let t = l.replacingOccurrences(of: "&", with: "&amp;").replacingOccurrences(of: "<", with: "&lt;").replacingOccurrences(of: ">", with: "&gt;")
    return t.isEmpty ? "<p><br></p>" : "<p><span style=\"white-space: pre-wrap;\">\(t)</span></p>" }
  /// New words in the way the old ones were kept. Lines that stay the same keep their bold and italic parts.
  static func written(_ s: String, over old: String?) -> String {
    guard let old, !old.isEmpty else { return marked(s) }; if s == plain(old) { return old }; guard isMarked(old) else { return s }
    var had: [String: String] = [:]; for p in old.components(separatedBy: "</p>") where p.hasPrefix("<p") && !p.contains("<br") { had[plain(p + "</p>")] = p + "</p>" }
    return s.components(separatedBy: "\n").map { had[$0] ?? paragraph($0) }.joined()
  }
}

/// Which records of a file carry any of this, from one quick pass over its bytes. Records changed since are looked at each time instead.
public final class ExtraIndex {
  public let notes: [Int], grids: [Int], guides: [Int]
  /// Reads only what never changes while a file is open, so nobody has to wait for it. For a background thread.
  public init(_ s: Scene) {
    let doc = s.doc, count = doc.nodes.count, def = doc.schema.index["NodeChange"]!
    func id(_ n: String) -> Int? { doc.schema.defs[def].fields.first { $0.name == n }?.id }
    // A field starts with its number, and a list that is not empty goes on with its length. Most records are ruled out by that alone.
    let kinds: [(field: Int, set: Int, list: Bool)] = [("annotations", 0, true), ("layoutGrids", 1, true), ("styleIdForGrid", 1, false), ("guides", 2, true)].compactMap { n, k, l in id(n).map { ($0, k, l) } }
    let marks = kinds.map { k -> (UInt8, UInt8?, Bool) in k.field < 128 ? (UInt8(k.field), nil, k.list) : (UInt8(k.field & 127 | 128), UInt8(k.field >> 7), k.list) }
    var first = [Bool](repeating: false, count: 256); for m in marks { first[Int(m.0)] = true }
    let parts = max(1, min(count / 2000, 16)), lock = NSLock(); var found: [[Int]] = [[], [], []]
    doc.message.withUnsafeBytes { raw in
      guard let base = raw.bindMemory(to: UInt8.self).baseAddress, count > 0 else { return }; let total = raw.count
      DispatchQueue.concurrentPerform(iterations: parts) { part in
        var mine: [[Int]] = [[], [], []]
        first.withUnsafeBufferPointer { first in marks.withUnsafeBufferPointer { marks in
          for i in count * part / parts..<count * (part + 1) / parts {
            let r = doc.nodes[i]; var p = base + r.lowerBound, maybe = false; let end = base + min(r.upperBound, total) - 2
            while p < end, !maybe {
              if first[Int(p.pointee)] { for m in marks where m.0 == p.pointee {
                if let b = m.1 { if p[1] == b, !m.2 || p + 2 >= end || p[2] != 0 { maybe = true } } else if p[1] != 0, p[1] > 127 || p[2] < 14 { maybe = true } } }
              p += 1 }
            guard maybe else { continue }
            var q = Reader(base, count: r.upperBound, pos: r.lowerBound), has = [false, false, false]
            while let f = try? q.varuint(), f != 0 { guard let d = try? doc.schema.field(def, f) else { break }
              if let k = kinds.first(where: { $0.field == f }) { if !k.list { has[k.set] = true } else { var o = q; if let n = try? o.varuint(), n > 0 { has[k.set] = true } } }
              guard (try? doc.schema.skip(d, &q)) != nil else { break } }
            for k in 0..<3 where has[k] { mine[k].append(i) } } } }
        lock.lock(); for k in 0..<3 { found[k] += mine[k] }; lock.unlock() } }
    notes = found[0].sorted(); grids = found[1].sorted(); guides = found[2].sorted()
  }
}

/// One page's grids, guides and notes with their places, as plain values. Everything is measured on the page.
public struct PageExtras {
  public struct Grid { public let layer: Int, size: CGSize, toPage: CGAffineTransform, seen: CGRect, grids: [LayoutGrid] }
  public struct Line { public let owner: Int, at: Int, guide: Guide
    /// The frame it belongs to. nil for a guide of the page itself.
    public let frame: CGRect? }
  public struct Mark { public let layer: Int, box: CGRect, notes: [LayerNote]; public init(layer: Int, box: CGRect, notes: [LayerNote]) { self.layer = layer; self.box = box; self.notes = notes } }
  public var grids: [Grid] = [], lines: [Line] = [], marks: [Mark] = []
  public init() {}
}
public struct NotedLayer { public let layer: Int, page: Int, title: String, notes: [LayerNote]; public init(layer: Int, page: Int, title: String, notes: [LayerNote]) { self.layer = layer; self.page = page; self.title = title; self.notes = notes } }

extension Scene {
  // MARK: Reading
  private func alive(_ found: [Int]) -> [Int] { doc.edits.isEmpty ? found : (Set(found).union(doc.edits.keys)).filter { !isGone($0) }.sorted() }
  private func link(_ v: Any?) -> Int? {
    let o = v as? [String: Any]; if let s = o?["guid"] as? String { return Self.guid(s).flatMap(position) }
    return ((o?["assetRef"] as? [String: Any])?["key"] as? String).flatMap { varKeys[$0] }.flatMap(position) }
  /// The grids kept in a record.
  func gridsOf(_ i: Int) -> [LayoutGrid] { worth(gridList((try? fields(i, ["layoutGrids"])) ?? [:]), modes.picks(on: i)) }
  private func gridList(_ f: [String: Any]) -> [LayoutGrid] { (f["layoutGrids"] as? [[String: Any]] ?? []).map(guide) }
  /// The grids of a frame, and the shared grid they come from if there is one. Layers in copies show what the copy makes of them.
  /// Variables count with the modes the layer has. `around`: the modes where a layer belongs that stands by itself.
  public func grids(_ n: Node, around: [GUID: GUID] = [:]) -> (list: [LayoutGrid], style: Int?) {
    guard let f = try? shown(n, ["layoutGrids", "styleIdForGrid"]) else { return ([], nil) }; let r = resolved(f); return (worth(r.list, modes.picks(at: n, around: around)), r.style) }
  /// The style the guides come from. Not one that was deleted: its frames keep what they have.
  private func source(_ f: [String: Any]) -> Int? { link(f["styleIdForGrid"]).flatMap { i in let d = try? fields(i, ["isSoftDeleted", "isSoftDeletedStyle"]); return d?.values.contains { $0 as? Bool == true } == true ? nil : i } }
  private func resolved(_ f: [String: Any]) -> (list: [LayoutGrid], style: Int?) {
    if let s = source(f) { let l = gridList((try? fields(s, ["layoutGrids"])) ?? [:]); return (l.isEmpty ? gridList(f) : l, s) }
    return (gridList(f), nil) }
  /// Grids shared by the whole file.
  public func sharedGrids() -> [(id: GUID, name: String)] { sharedStyles(.grid).map { ($0.id, $0.name) } }
  public func notes(_ i: Int) -> [LayerNote] {
    ((try? fields(i, ["annotations"]))?["annotations"] as? [[String: Any]] ?? []).map { v in
      let a = v["label"] as? String ?? "", b = v["labelV2"] as? String ?? ""
      var n = LayerNote(text: NoteText.plain(a.isEmpty ? b : a), category: (v["categoryId"] as? String).flatMap(Self.guid), pins: (v["properties"] as? [[String: Any]] ?? []).map { $0["type"] as? String ?? "FILL" }); n.side = v["side"] as? String; return n } }
  public func guides(_ i: Int) -> [Guide] {
    ((try? fields(i, ["guides"]))?["guides"] as? [[String: Any]] ?? []).map { Guide(upright: $0["axis"] as? String ?? "X" != "Y", at: CGFloat($0["offset"] as? Double ?? 0)) } }

  private static let usualCategories = [("DEVELOPMENT", 5), ("INTERACTION", 4), ("ACCESSIBILITY", 7), ("CONTENT", 1)]
  /// What notes can be filed under. A file that never had any gets the usual four once one is used; one where all were deleted has none.
  public func noteCategories() -> [NoteCategory] { ((try? categoryRecords()) ?? nil)?.compactMap(category) ?? Self.usualCategories.map { Self.usual($0.0, nil) } }
  private static func usual(_ p: String, _ id: GUID?) -> NoteCategory { NoteCategory(id: id, name: p.capitalized, preset: p, tint: usualCategories.first { $0.0 == p }?.1 ?? 6, color: nil) }
  func category(_ d: Data) -> NoteCategory? {
    guard let v = try? plainMessage("AnnotationCategory", d), let id = (v["id"] as? String).flatMap(Self.guid) else { return nil }
    if let c = v["custom"] as? [String: Any] {
      let own = (c["customColor"] as? [String: Any]).map { o in ["r", "g", "b", "a"].map { CGFloat(o[$0] as? Double ?? 0) } }
      return NoteCategory(id: id, name: c["label"] as? String ?? "Other", preset: nil, tint: Self.categoryColors.firstIndex { $0.uppercased() == c["color"] as? String }, color: own) }
    return Self.usual(v["preset"] as? String ?? "NONE", id) }

  /// Where a record is on its page, from the records alone, so it works for pages nobody has opened. nil when it can't be seen.
  /// `seen` is what the frames around it let through.
  /// The same for what else is marked on a page.
  func spotOnPage(_ i: Int) -> (page: Int, toPage: CGAffineTransform, size: CGSize, seen: CGRect)? { place(i) }
  private func place(_ i: Int) -> (page: Int, toPage: CGAffineTransform, size: CGSize, seen: CGRect)? {
    guard let (chain, page) = climb(i), let own = try? load(i), own.visible != false else { return nil }
    var t = own.transform ?? .identity, seen = CGRect.infinite
    for k in chain.dropFirst().dropLast() { guard let p = try? load(k), p.visible != false else { return nil }; let up = p.transform ?? .identity
      if !seen.isInfinite { seen = seen.applying(up) }; t = t.concatenating(up)
      if p.type != "SECTION", p.resizeToFit != true, p.noClip != true { seen = seen.intersection(CGRect(origin: .zero, size: p.size ?? .zero).applying(up)) } }
    return (page, t, own.size ?? .zero, seen)
  }

  /// What one page carries. Call it from a background thread with the document to yourself; `pause` lets others in between two layers.
  public func extras(page i: Int, _ x: ExtraIndex, notes: Bool, grids: Bool, guides: Bool, pause: () -> Void) -> PageExtras {
    var out = PageExtras(); guard let number = pages.firstIndex(of: i) else { return out }
    // What is decoded on the way is let go of again, one layer at a time, so a pause never finds half of it.
    func each(_ l: [Int], _ f: (Int) -> Void) { for k in l { pause(); guard k < total(), climb(k)?.page == number else { continue }; passing { f(k) } } }
    if notes { each(alive(x.notes)) { k in let l = self.notes(k); if !l.isEmpty, let p = place(k) { out.marks.append(.init(layer: k, box: CGRect(origin: .zero, size: p.size).applying(p.toPage), notes: l)) } } }
    if guides {
      for (n, g) in self.guides(i).enumerated() { out.lines.append(.init(owner: i, at: n, guide: g, frame: nil)) }
      each(alive(x.guides).filter { !isPage($0) }) { k in let l = self.guides(k); if !l.isEmpty, let p = place(k), abs(p.toPage.b) < 1e-6, p.toPage.a > 0, p.toPage.d > 0 { let box = CGRect(origin: .zero, size: p.size).applying(p.toPage)
        for (n, g) in l.enumerated() { out.lines.append(.init(owner: k, at: n, guide: g, frame: box)) } } } }
    if grids {
      let all = alive(x.grids).filter { k in pause(); return (try? fields(k, ["layoutGrids", "styleIdForGrid"]))?.isEmpty == false }
      each(all) { k in guard kind(k) != "INSTANCE", let v = try? fields(k, ["layoutGrids", "styleIdForGrid"]) else { return }
        let l = worth(resolved(v).list.filter(\.shown), modes.picks(on: k)); if !l.isEmpty, let p = place(k) { out.grids.append(.init(layer: k, size: p.size, toPage: p.toPage, seen: p.seen, grids: l)) } }
      copies(on: i, number, Set(all), &out, pause) }
    return out
  }
  /// Grids that come from a component show in its copies too.
  private func copies(on page: Int, _ number: Int, _ all: Set<Int>, _ out: inout PageExtras, _ pause: () -> Void) {
    var holds: [Int: Bool] = [:]     // components with a grid somewhere inside
    for k in all { var u: Int? = k, n = 0; while let i = u, n < 200 { if kind(i) == "SYMBOL" { holds[i] = true }; u = parent(i); n += 1 } }
    let own = all.filter { kind($0) == "INSTANCE" }; guard !holds.isEmpty || !own.isEmpty else { return }
    func component(_ i: Int) -> Int? { passing { (try? load(i)).flatMap { $0.swapped ?? $0.symbol } }.flatMap(position) }
    func has(_ s: Int, _ deep: Int) -> Bool {
      if let h = holds[s] { return h }; guard deep < 30 else { return false }; holds[s] = false
      let h = family(s).contains { kind($0) == "INSTANCE" && component($0).map { has($0, deep + 1) } == true }; holds[s] = h; return h }
    var n = 0
    for k in family(page) where kind(k) == "INSTANCE" && !isGone(k) { n += 1; if n % 20 == 0 { pause() }
      guard own.contains(k) || component(k).map({ has($0, 0) }) == true else { continue }; pause()
      passing {
        guard let p = place(k), let root = try? layer(k) else { return }; let up = (root.p.transform ?? .identity).inverted().concatenating(p.toPage); lazy var around = modes.any ? modes.picks(on: k) : [:]
        func go(_ n: Node, _ seen: CGRect) {
          guard n.p.visible != false, out.grids.count < 5000 else { return }; let t = n.toPage.concatenating(up), s = n.p.size ?? .zero
          if ["FRAME", "INSTANCE"].contains(n.p.type ?? "") { let l = self.grids(n, around: around).list.filter(\.shown); if !l.isEmpty { out.grids.append(.init(layer: k, size: s, toPage: t, seen: seen, grids: l)) } }
          let inner = n.clips ? seen.intersection(CGRect(origin: .zero, size: s).applying(t)) : seen
          for c in n.children { go(c, inner) } }
        go(root, p.seen) } }
  }
  /// Every note in the file, page by page in the order of the pages.
  public func allNotes(_ x: ExtraIndex, pause: () -> Void) -> [NotedLayer] {
    var out: [NotedLayer] = []
    for k in alive(x.notes) { pause(); guard k < total(), let c = climb(k) else { continue }; let l = notes(k); if !l.isEmpty { out.append(NotedLayer(layer: k, page: c.page, title: title(k), notes: l)) } }
    return out.enumerated().sorted { ($0.element.page, $0.offset) < ($1.element.page, $1.offset) }.map(\.element)
  }

  // MARK: Pinned values
  /// What can be pinned to a note, in the order it is offered, with a plain name for each.
  public static let pins: [(kind: String, name: String)] = [("WIDTH", "Width"), ("HEIGHT", "Height"), ("MIN_WIDTH", "Smallest width"), ("MAX_WIDTH", "Largest width"), ("MIN_HEIGHT", "Smallest height"), ("MAX_HEIGHT", "Largest height"),
    ("FILL", "Fill"), ("STROKE", "Stroke"), ("STROKE_WIDTH", "Stroke width"), ("CORNER_RADIUS", "Corner radius"), ("OPACITY", "Opacity"), ("EFFECT", "Effect"), ("TEXT_STYLE", "Text style"), ("FONT_FAMILY", "Font"), ("FONT_STYLE", "Font style"), ("FONT_SIZE", "Font size"), ("FONT_WEIGHT", "Font weight"), ("LINE_HEIGHT", "Line height"), ("LETTER_SPACING", "Letter spacing"), ("TEXT_ALIGN_HORIZONTAL", "Text position"),
    ("STACK_MODE", "Direction"), ("STACK_SPACING", "Gap"), ("STACK_PADDING", "Padding"), ("STACK_ALIGNMENT", "Position of layers"), ("COMPONENT", "Component"),
    ("GRID_ROW_COUNT", "Rows"), ("GRID_COLUMN_COUNT", "Columns"), ("GRID_ROW_GAP", "Gap between rows"), ("GRID_COLUMN_GAP", "Gap between columns"), ("GRID_ROW_ANCHOR_INDEX", "Row"), ("GRID_COLUMN_ANCHOR_INDEX", "Column"), ("GRID_ROW_SPAN", "Rows covered"), ("GRID_COLUMN_SPAN", "Columns covered")]
  public static func pinName(_ k: String) -> String { pins.first { $0.kind == k }?.name ?? k.replacingOccurrences(of: "_", with: " ").capitalized }
  /// The values as they are now. nil where the layer has none.
  public func pinned(_ n: Node, _ kinds: [String]) -> [String?] {
    guard !kinds.isEmpty, let s = try? specs(n) else { return kinds.map { _ in nil } }; let num = Specs.num
    func many(_ v: [CGFloat]) -> String { Set(v.map(num)).count == 1 ? num(v[0]) : v.map(num).joined(separator: ", ") }
    func paint(_ l: [Specs.Tint], _ st: Specs.Token?) -> String? { st?.name ?? (l.isEmpty ? nil : l.reversed().map { t in t.token?.name ?? (t.kind == 0 ? Specs.hex(t.color) + (t.opacity < 0.995 ? " \(num(t.opacity * 100))%" : "") : t.kind == 5 ? "Image" : (1...4).contains(t.kind) ? "Gradient" : "Other") }.joined(separator: ", ")) }
    let ends = ["MIN": "start", "CENTER": "center", "MAX": "end", "BASELINE": "baseline", "SPACE_BETWEEN": "spread out", "SPACE_EVENLY": "spread out"], lo = n.p.flow?.least, hi = n.p.flow?.most, k = s.stack, w = s.words
    func limit(_ v: CGFloat?) -> String? { v.flatMap { $0 > 0 && $0.isFinite && $0 < 1e9 ? num($0) : nil } }
    let seat = kinds.contains { $0.hasPrefix("GRID_") } ? (try? shown(n, ["gridRows", "gridColumns", "gridRowSpan", "gridColumnSpan", "gridRowAnchor", "gridColumnAnchor"])) ?? [:] : [:]
    func tracks(_ v: Any?) -> [[String: Any]] { ((v as? [String: Any])?["entries"] as? [[String: Any]] ?? []).sorted { ($0["position"] as? String ?? "") < ($1["position"] as? String ?? "") } }
    func track(_ list: String, _ v: Any?) -> String? {
      guard let id = v as? String, let q = n.parent, let l = try? shown(q, [list]) else { return nil }; return tracks(l[list]).firstIndex { $0["id"] as? String == id }.map { "\($0 + 1)" } }
    return kinds.map { kind in
      switch kind {
      case "WIDTH": return num(s.size.width)
      case "HEIGHT": return num(s.size.height)
      case "MIN_WIDTH": return limit(lo?.width)
      case "MIN_HEIGHT": return limit(lo?.height)
      case "MAX_WIDTH": return limit(hi?.width)
      case "MAX_HEIGHT": return limit(hi?.height)
      case "FILL": return paint(s.fills, s.fillStyle)
      case "STROKE": return paint(s.strokes, s.strokeStyle)
      case "STROKE_WIDTH": return s.strokes.isEmpty ? nil : many(s.strokeWidths)
      case "CORNER_RADIUS": return many(s.radii)
      case "OPACITY": return num(s.opacity * 100) + "%"
      case "EFFECT": return s.effectStyle?.name ?? (s.shades.isEmpty ? nil : s.shades.reversed().map { [0: "Inner shadow", 1: "Drop shadow", 2: "Layer blur", 3: "Background blur"][$0.type] ?? "Effect" }.joined(separator: ", "))
      case "TEXT_STYLE": return w.map { $0.style?.name ?? "\($0.family) \($0.face) \(num($0.size))" }
      case "TEXT_ALIGN_HORIZONTAL": return w?.align.capitalized
      case "FONT_FAMILY": return w?.family
      case "FONT_STYLE": return w?.face
      case "FONT_SIZE": return w.map { num($0.size) }
      case "FONT_WEIGHT": return w.map { "\($0.weight)" }
      case "LINE_HEIGHT": return w.map { $0.lineHeight.map(num) ?? "Automatic" }
      case "LETTER_SPACING": return w.map { num($0.tracking) }
      case "STACK_MODE": return k.map { ["", "Across", "Down", "Grid"][min($0.axis, 3)] + ($0.wraps ? ", wraps" : "") }
      case "STACK_SPACING": return k.map { $0.main.hasPrefix("SPACE") ? "Even" : num($0.gap) }
      case "STACK_PADDING": return k.map { many($0.padding) }
      case "STACK_ALIGNMENT": return k.map { "\((ends[$0.main] ?? $0.main).capitalized), \(ends[$0.cross] ?? $0.cross)" }
      case "COMPONENT": return s.component
      case "GRID_ROW_GAP": return k.flatMap { $0.axis == 3 ? num($0.crossGap) : nil }
      case "GRID_COLUMN_GAP": return k.flatMap { $0.axis == 3 ? num($0.gap) : nil }
      case "GRID_ROW_COUNT": return seat["gridRows"].map { "\(tracks($0).count)" }
      case "GRID_COLUMN_COUNT": return seat["gridColumns"].map { "\(tracks($0).count)" }
      case "GRID_ROW_SPAN": return (seat["gridRowSpan"] as? Int).map(String.init)
      case "GRID_COLUMN_SPAN": return (seat["gridColumnSpan"] as? Int).map(String.init)
      case "GRID_ROW_ANCHOR_INDEX": return track("gridRows", seat["gridRowAnchor"])
      case "GRID_COLUMN_ANCHOR_INDEX": return track("gridColumns", seat["gridColumnAnchor"])
      default: return nil } }
  }

  // MARK: Writing
  // An entry that is changed keeps everything in it that nobody here knows about, and the ones beside it keep their bytes.
  private func choice(_ type: String, _ name: String) throws -> Data {
    guard let d = doc.schema.index[type], let f = doc.schema.defs[d].fields.first(where: { $0.name == name }) else { throw FigError.badSchema(name) }; return encoded(f.id) }
  private func whole(_ v: Int) -> Data { encoded(v >= 0 ? v * 2 : -v * 2 - 1) }
  private func string(_ s: String) -> Data { var w = Writer(); w.string(s); return w.d }
  private func at(_ i: Int, _ l: [Data]) throws { guard l.indices.contains(i) else { throw Refusal(message: "That isn't there any more") } }

  private func written(_ g: LayoutGrid, over old: Data?) throws -> Data {
    let was = try old.map { d -> LayoutGrid in guide(try plainMessage("LayoutGrid", d)) }; var ch: [String: Data?] = [:]
    func put(_ name: String, _ same: Bool, _ v: @autoclosure () throws -> Data) rethrows { if was == nil || !same { ch[name] = .some(try v()) } }
    /// A number that goes on following its variable stays as it is stored. One that lost it has the value it showed.
    func number(_ k: GuideNumber, _ v: Data) throws {
      let a = was?.links[k], b = g.links[k]; if a != nil, a == b { return }; if was == nil || was![k] != g[k] || a != b { ch[k.rawValue] = v; if was != nil { ch[k.link] = .some(nil) } }
      if let b { guard let old, let d = try fields("LayoutGrid", old)[k.link] else { throw Refusal(message: "A variable can't decide that yet") }; ch[k.link] = try led(d, to: b) } }
    let fits = ["MIN", "CENTER", "STRETCH", "MAX"], turned = was.map { $0.shape != g.shape } ?? true
    try put("type", was?.fit == g.fit && !turned, try choice("LayoutGridType", g.shape == .squares ? "MIN" : fits[g.fit.rawValue])); try put("axis", !turned, try choice("Axis", g.shape == .rows ? "Y" : "X")); try put("pattern", !turned, try choice("LayoutGridPattern", g.shape == .squares ? "GRID" : "STRIPES"))
    put("visible", was?.shown == g.shown, Data([g.shown ? 1 : 0])); try number(.count, whole(g.count)); try number(.offset, encoded(g.offset)); try number(.size, encoded(g.size)); try number(.gutter, encoded(g.gutter))
    put("color", was?.color == g.color, g.color.reduce(into: Data()) { $0.append(encoded($1)) })
    return try rewrite("LayoutGrid", old ?? Data([0]), ch)
  }
  func plainMessage(_ type: String, _ d: Data) throws -> [String: Any] {
    guard let def = doc.schema.index[type] else { throw FigError.badSchema(type) }; var out: [String: Any] = [:]
    try read(d) { r in while true { let id = try r.varuint(); if id == 0 { return }; let f = try doc.schema.field(def, id); out[f.name] = try value(f, &r) } }
    return out }

  /// A change to a list of guides, of a frame or of a style. A number given to a variable is stored with what that is worth in these modes.
  func turn(_ l: inout [Data], _ c: GridChange, _ picks: @autoclosure () -> [GUID: GUID] = [:]) throws {
    switch c {
    case .add(let g): l.append(try written(g, over: nil))
    case .set(let i, let g): try at(i, l); l[i] = try written(worth([g], picks())[0], over: l[i])
    case .remove(let i): try at(i, l); l.remove(at: i)
    case .insert(let i, let d): l.insert(contentsOf: d, at: min(max(i, 0), l.count))
    case .move(let k, let to): l.shift(k, to: to)
    case .detach, .follow: break } }
  /// Why the grids of a layer can't be changed, or nil.
  public func gridRefusal(_ n: Node) -> String? {
    if n.insideInstance || n.p.type == "INSTANCE" { return "This is an instance. Change the guides on the component itself" }
    return ["FRAME", "SYMBOL"].contains(n.p.type ?? "") && !n.isGroup ? nil : "Only frames can have a layout guide" }
  public func change(grids n: Node, _ c: GridChange) throws -> Step { try step { s in try regrid(n, c, s) } }
  /// The same as part of a step.
  func regrid(_ n: Node, _ c: GridChange, _ s: Step) throws {
    if let r = gridRefusal(n) { throw Refusal(message: r) }
    do {
      let was = try own(n.index), f = try fields(n.index, ["layoutGrids", "styleIdForGrid"]), style = source(f); var l = try items("LayoutGrid", was["layoutGrids"]), ch: [String: Data?] = [:]
      // Changing a shared grid on one frame gives that frame its own.
      func free() throws { if let i = style { let o = try items("LayoutGrid", own(i)["layoutGrids"]); if !o.isEmpty { l = o } }; if was["styleIdForGrid"] != nil { ch["styleIdForGrid"] = .some(nil) }; if was["inheritGridStyleID"] != nil { ch["inheritGridStyleID"] = .some(nil) } }
      if case .detach = c, style == nil, was["styleIdForGrid"] == nil, was["inheritGridStyleID"] == nil { return }     // nothing to let go of
      switch c {
      case .set: try free(); let old = l; try turn(&l, c, modes.picks(at: n)); if l == old, style == nil { return }
      case .add, .remove, .detach, .insert, .move: try free(); try turn(&l, c)
      case .follow(let g): guard let i = position(g), kind(i) != "CANVAS" else { throw Refusal(message: "That guide style isn't there any more") }
        l = try items("LayoutGrid", own(i)["layoutGrids"]); if let st = self.style(at: i) { ch["styleIdForGrid"] = try link(st) as Data } else { ch["styleIdForGrid"] = try rewrite("StyleId", Data([0]), ["guid": encoded(guid: g)]) }; if was["inheritGridStyleID"] != nil { ch["inheritGridStyleID"] = .some(nil) } }
      ch["layoutGrids"] = .some(l.isEmpty ? nil : encoded(list: l)); note(n, s); try patch(n.index, ch) }
  }
  public func guideCount(_ i: Int) throws -> Int { try items("Guide", own(i)["guides"]).count }
  public func change(guides i: Int, _ c: GuideChange) throws -> Step {
    guard !isGone(i) else { throw Refusal(message: "That isn't there any more") }
    return try step { s in
      var l = try items("Guide", own(i)["guides"])
      switch c {
      case .add(let g): l.append(try rewrite("Guide", Data([0]), ["axis": try choice("Axis", g.upright ? "X" : "Y"), "offset": encoded(g.at), "guid": knows("Guide", "guid") ? encoded(guid: fresh()) : nil as Data?]))
      case .move(let k, let v): try at(k, l); let d = try rewrite("Guide", l[k], ["offset": encoded(v)]); if number(try fields("Guide", l[k])["offset"]) == v { return }; l[k] = d
      case .remove(let k): try at(k, l); l.remove(at: k) }
      // The format keeps an empty list where guides have been.
      note(i, s); try patch(i, ["guides": encoded(list: l)]) }
  }
  /// Why a layer can't have notes, or nil.
  public func noteRefusal(_ n: Node) -> String? { n.insideInstance ? "Annotations go on the instance itself, or on the main component" : n.p.type == "CANVAS" ? "Annotations go on layers" : nil }
  public func change(notes n: Node, _ c: NoteChange) throws -> Step {
    if let r = noteRefusal(n) { throw Refusal(message: r) }
    return try step { s in
      var l = try items("Annotation", own(n.index)["annotations"])
      switch c {
      case .add(let v): guard !v.isEmpty else { throw Refusal(message: "Write something first") }; l.append(try written(v, over: nil, s))
      case .set(let i, let v): try at(i, l); guard !v.isEmpty else { l.remove(at: i); break }; let d = try written(v, over: l[i], s); if d == l[i] { return }; l[i] = d
      case .remove(let i): try at(i, l); l.remove(at: i) }
      let list = l.isEmpty ? nil : encoded(list: l); note(n, s); try patch(n.index, ["annotations": list]) }
  }
  private func written(_ v: LayerNote, over old: Data?, _ s: Step) throws -> Data {
    let had = try old.map { try plainMessage("Annotation", $0) }, raw = try old.map { try fields("Annotation", $0) } ?? [:]; var ch: [String: Data?] = [:]
    let label = had?["label"] as? String ?? "", newer = had?["labelV2"] as? String ?? "", words = label.isEmpty ? newer : label
    if old == nil || v.text != NoteText.plain(words) {
      if old == nil || raw["label"] != nil || newer.isEmpty { ch["label"] = string(v.text.isEmpty ? "" : NoteText.written(v.text, over: label)) }
      if raw["labelV2"] != nil { ch["labelV2"] = string(NoteText.written(v.text, over: newer)) } }
    let pins = (had?["properties"] as? [[String: Any]] ?? []).map { $0["type"] as? String ?? "FILL" }
    if old == nil || pins != v.pins {
      var left = try items("AnnotationProperty", raw["properties"]).enumerated().map { ($0.offset < pins.count ? pins[$0.offset] : "", $0.element) }
      ch["properties"] = encoded(list: try v.pins.map { k in if let i = left.firstIndex(where: { $0.0 == k }) { return left.remove(at: i).1 }; return try rewrite("AnnotationProperty", Data([0]), ["type": try choice("AnnotationPropertyType", k)]) }) }
    if (had?["categoryId"] as? String).flatMap(Self.guid) != v.category { ch["categoryId"] = .some(v.category.map { encoded(guid: $0) }) }
    return ch.isEmpty ? old! : try rewrite("Annotation", old ?? Data([0]), ch)
  }
  /// The usual categories get their place in a file that has none. Returns the one that was meant.
  public func adopt(category preset: String) throws -> GUID {
    if let c = noteCategories().first(where: { $0.preset == preset }), let id = c.id { return id }
    guard try categoryRecords() == nil, Self.usualCategories.contains(where: { $0.0 == preset }) else { throw Refusal(message: "There is no such category") }
    try adoptUsual(); guard let id = noteCategories().first(where: { $0.preset == preset })?.id else { throw Refusal(message: "There is no such category") }; return id }
  func adoptUsual() throws {
    let l = try Self.usualCategories.map { p, _ in try rewrite("AnnotationCategory", Data([0]), ["id": encoded(guid: fresh()), "preset": try choice("AnnotationCategoryPreset", p)]) }
    try patch(0, ["annotationCategories": try rewrite("AnnotationCategories", Data([0]), ["version": encoded(3), "items": encoded(list: l)])]) }
}
extension Scene {
  /// One ruler guide of a frame that is only being made.
  func newRecord(_ g: Guide) throws -> Data { try rewrite("Guide", Data([0]), ["axis": try choice("Axis", g.upright ? "X" : "Y"), "offset": encoded(g.at), "guid": knows("Guide", "guid") ? encoded(guid: fresh()) : nil as Data?]) }
}
