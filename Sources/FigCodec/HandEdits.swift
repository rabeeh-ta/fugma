import Foundation
import CoreGraphics

extension Scene {
  /// Whether what is in a frame can stay put while the frame gets another size. A frame that lines up its layers always moves them.
  public func canStay(_ n: Node) -> Bool { ["FRAME", "SYMBOL"].contains(n.p.type ?? "") && !n.isGroup && !n.insideInstance && n.hasChildren && !n.arranges && (n.p.stack ?? 0) == 0 }
  /// Gives a frame another box, measured on the page. Whatever is in it keeps its size and its place on the page, whatever it holds on to.
  public func resizeAlone(_ n: Node, to f: CGRect) throws -> Step {
    if let o = obstacle(n) { throw o }; let q = f.applying((n.parent?.toPage ?? .identity).inverted()), t = n.p.transform ?? .identity, free = !seated(n), d = free ? CGPoint(x: q.minX - t.tx, y: q.minY - t.ty) : .zero
    let z = CGSize(width: max(q.width, 0), height: max(q.height, 0)), up = [n.parent].compactMap { $0 }
    return try step { s in
      watch(up + [n], s); note(n, s); try pin(n, z, s); try setSize(n, z, s)
      if abs(d.x) > 0.001 || abs(d.y) > 0.001 {
        try setTransform(n, t.concatenating(.init(translationX: d.x, y: d.y)), s)
        for k in n.children { try setTransform(k, (k.p.transform ?? .identity).concatenating(.init(translationX: -d.x, y: -d.y)), s) } }
      try refit(up, s) } }

  /// Whether a frame can take the size of what is in it.
  public func canFit(_ n: Node) -> Bool { ["FRAME", "SYMBOL"].contains(n.p.type ?? "") && !n.isGroup && !n.insideInstance && n.hasChildren }
  /// Gives frames the box around what is in them, which stays where it is on the page. A frame with auto layout hugs its contents from now on.
  public func fit(_ l: [Node]) throws -> Step {
    let l = l.filter(canFit); guard !l.isEmpty else { throw Refusal(message: "Select a frame with layers in it") }
    return try recorded { for n in l { if (n.p.stack ?? 0) != 0 { _ = try change([(n, [.flow(.size(0, .hug)), .flow(.size(1, .hug))])]) } else { _ = try fit(n) } } } }
  private func fit(_ n: Node) throws -> Step {
    if let o = obstacle(n) { throw o }; let all = n.children.filter { $0.p.size != nil }, seen = all.filter { $0.p.visible != false }
    let b = (seen.isEmpty ? all : seen).reduce(CGRect.null) { $0.union(CGRect(origin: .zero, size: $1.p.size!).applying($1.p.transform ?? .identity)) }; guard !b.isNull else { throw Refusal(message: "Select a frame with layers in it") }
    let z = CGSize(width: max(b.width, 0), height: max(b.height, 0)), up = [n.parent].compactMap { $0 }, back = CGAffineTransform(translationX: -b.minX, y: -b.minY)
    return try step { s in
      watch(up + [n], s); note(n, s); try pin(n, z, s); try setSize(n, z, s)
      if abs(b.minX) > 0.001 || abs(b.minY) > 0.001 {
        if !seated(n) { try setTransform(n, back.inverted().concatenating(n.p.transform ?? .identity), s) }
        for k in n.children { try setTransform(k, (k.p.transform ?? .identity).concatenating(back), s) } }
      try refit(up, s) } }

  /// Fills become strokes and strokes fills: colours, gradients and pictures, with the variables and styles they follow.
  public func swapPaints(_ l: [Node]) throws -> Step {
    let l = l.filter { !["CANVAS", "SECTION", "LINE"].contains($0.p.type ?? "") && !$0.isGroup }; guard !l.isEmpty else { throw Refusal(message: "These layers have no fill and stroke to swap") }
    return try recorded { for n in l { try swapPaints(of: n) } } }
  private func swapPaints(of n: Node) throws {
    let f = try merged(n), a = f["fillPaints"], b = f["strokePaints"], none = Data([0]); guard (a ?? none) != none || (b ?? none) != none else { return }
    if let r = recorder { note(n, r) }; let isBox = Painter.boxes.contains(n.p.type ?? "")
    var ch: [String: Data?] = ["fillPaints": b ?? none, "strokePaints": a ?? none]; ch["styleIdForFill"] = .some(f["styleIdForStrokeFill"]); ch["styleIdForStrokeFill"] = .some(f["styleIdForFill"])
    if (n.p.strokeWeight ?? 0) == 0 { ch["strokeWeight"] = encoded(1.0 as CGFloat); n.p.strokeWeight = 1 }
    if isBox { ch["fillGeometry"] = .some(nil); ch["strokeGeometry"] = .some(nil) }
    try put(n, ch); (n.p.fillStyle, n.p.strokeStyle) = (n.p.strokeStyle, n.p.fillStyle)
    n.p.fills = shownPaints(n, .fills) ?? []; n.p.strokes = shownPaints(n, .strokes) ?? []; if isBox { n.p.fillGeo = nil; n.p.strokeGeo = nil }
    if n.isShape, !n.insideInstance, n.p.fillGeo?.isEmpty ?? true || n.p.strokeGeo?.isEmpty ?? true { try redraw(shape: n) }; n.dirty() }
}

/// The kinds of layer the list can be narrowed to.
public enum LayerKind: String, CaseIterable, Sendable { case frame, group, section, component, instance, text, image, shape, other }
extension Scene {
  /// Layers of one kind on a page whose name has some words in it, front to back as the list shows them. Reads records only, so nothing is built but what is found and what is around it.
  /// Call with the document to yourself. `total` goes on counting after `most`.
  public func sift(_ page: Node, _ kind: LayerKind, _ words: String = "", most: Int = 2000) -> (nodes: [Node], total: Int) {
    let shapes: Set = ["ROUNDED_RECTANGLE", "RECTANGLE", "ELLIPSE", "VECTOR", "LINE", "STAR", "REGULAR_POLYGON", "BOOLEAN_OPERATION"]; var total = 0
    func fits(_ i: Int) -> Bool {
      let t = typeNames[heads[i].type] ?? ""
      switch kind {
      case .frame, .group: guard t == "FRAME", ((try? fields(i, ["resizeToFit"]))?["resizeToFit"] as? Bool == true) == (kind == .group) else { return false }
      case .section: guard t == "SECTION" else { return false }
      case .component: guard t == "SYMBOL" else { return false }
      case .instance: guard t == "INSTANCE" else { return false }
      case .text: guard t == "TEXT" else { return false }
      case .shape: guard shapes.contains(t) else { return false }
      case .image: guard shapes.contains(t) || t == "FRAME", isPictured(i) else { return false }
      case .other: guard FileSearch.isOther(t) else { return false } }
      return words.isEmpty || title(i).localizedCaseInsensitiveContains(words) }
    // The way down to each layer that is found, so that its node is reached without opening anything else.
    var hits: [[Int]] = []; func go(_ i: Int, _ way: [Int]) { guard way.count < 400 else { return }
      for k in kids[guid(of: i)] ?? [] where !isGone(k) { let w = way + [k]; if fits(k) { total += 1; if hits.count < most { hits.append(w) } }; go(k, w) } }
    go(page.index, [])
    let nodes = hits.compactMap { w -> Node? in var n = page; for i in w { guard let k = n.children.first(where: { $0.index == i }) else { return nil }; n = k }; return n }
    return (nodes, total) }
}

extension Scene {
  private func isPictured(_ i: Int) -> Bool {
    func has(_ l: [Paint]?) -> Bool { l?.contains { $0.type == 5 && $0.visible } == true }
    // The message only has what was there when the file was opened.
    guard doc.edits[i] != nil else { return has(try? paints(i)) }
    return (try? own(i))?["fillPaints"].flatMap { d in has(try? read(d) { r in try r.list { try self.paint(&$0) } }) } ?? false }
}

/// A link to a layer in a design on this Mac.
public struct LayerLink: Equatable {
  public static let scheme = "fugma"; public let file: String, layer: GUID?
  /// The prototype starts at the layer.
  public let plays: Bool
  /// The layer opens alone, in the focus view.
  public let focus: Bool
  public init(file: String, layer: GUID?, plays: Bool = false, focus: Bool = false) { self.file = file; self.layer = layer; self.plays = plays && layer != nil; self.focus = focus && !plays && layer != nil }
  /// Only whole paths of design files. Links come from anywhere.
  public init?(_ u: URL) {
    guard u.scheme?.lowercased() == Self.scheme, u.host?.lowercased() == "open", let l = URLComponents(url: u, resolvingAgainstBaseURL: false)?.queryItems, let f = l.first(where: { $0.name == "file" })?.value else { return nil }
    guard f.hasPrefix("/"), f.lowercased().hasSuffix(".fig"), !f.contains("\0"), f.utf8.count < 4096 else { return nil }
    file = URL(fileURLWithPath: f).standardizedFileURL.path; layer = l.first { $0.name == "layer" }?.value.flatMap { Scene.guid($0) }; plays = layer != nil && l.contains { $0.name == "play" && $0.value == "1" }; focus = !plays && layer != nil && l.contains { $0.name == "focus" && $0.value == "1" } }
  public var url: URL? { var c = URLComponents(); c.scheme = Self.scheme; c.host = "open"; c.path = ""; c.queryItems = [URLQueryItem(name: "file", value: file)] + (layer.map { [URLQueryItem(name: "layer", value: Scene.name($0))] } ?? []) + (plays ? [URLQueryItem(name: "play", value: "1")] : []) + (focus ? [URLQueryItem(name: "focus", value: "1")] : []); return c.url }
}

/// Bringing a layer into view after it was picked from a list.
public enum Sight {
  /// Where to look from, or nil when all of it is in view already. The zoom stays, unless the layer doesn't fit: then it goes out just far enough. One too small to make out comes closer, up to its real size.
  /// `room` is the free part of the canvas in points, from its top left corner.
  public static func of(_ r: CGRect, from o: CGPoint, zoom: CGFloat, room: CGSize) -> (origin: CGPoint, zoom: CGFloat)? {
    guard !r.isNull, r.width >= 0, r.height >= 0, max(abs(r.minX), abs(r.minY), abs(r.maxX), abs(r.maxY)) < 1e11, room.width > 100, room.height > 100, zoom > 0 else { return nil }
    let v = CGRect(x: o.x, y: o.y, width: room.width / zoom, height: room.height / zoom)
    let most = min((room.width - 80) / max(r.width, 1e-6), (room.height - 80) / max(r.height, 1e-6)), near = min(most, 1), tiny = max(r.width, r.height) * zoom < 40 && near > zoom * 1.5
    if !tiny, r.minX >= v.minX, r.minY >= v.minY, r.maxX <= v.maxX, r.maxY <= v.maxY { return nil }
    let z = max(tiny ? near : min(zoom, most), 0.003)
    return (CGPoint(x: r.midX - room.width / 2 / z, y: r.midY - room.height / 2 / z), z) }
  /// All of it in the middle, as large as fits but never above its real size. nil when there is nothing to look at.
  public static func whole(_ r: CGRect, room: CGSize) -> (origin: CGPoint, zoom: CGFloat)? {
    guard !r.isNull, r.width > 0, r.height > 0, max(abs(r.minX), abs(r.minY), abs(r.maxX), abs(r.maxY)) < 1e11 else { return nil }
    let z = min(max(min((room.width - 80) / r.width, (room.height - 80) / r.height), 0.003), 1)
    return (CGPoint(x: r.midX - room.width / 2 / z, y: r.midY - room.height / 2 / z), z) }
  /// Whether there is room for the name above a screen, all in points on the display. A name that fits whole needs less than one that is cut.
  public static func named(width: CGFloat, height: CGFloat, name: CGFloat) -> Bool { height >= 16 && (width >= 40 || width >= 20 && name <= width) }
}

/// The views someone jumped away from, to go back to and forward again. Moving about by hand is not a jump.
public struct ViewTrail {
  public struct Place: Equatable { public let page: Int, origin: CGPoint, zoom: CGFloat; public init(page: Int, origin: CGPoint, zoom: CGFloat) { self.page = page; self.origin = origin; self.zoom = zoom }
    func isNear(_ o: Place) -> Bool { page == o.page && abs(zoom / o.zoom - 1) < 0.01 && hypot(origin.x - o.origin.x, origin.y - o.origin.y) * zoom < 8 } }
  public private(set) var back: [Place] = [], ahead: [Place] = []; private var last = -Double.infinity
  static let most = 50, quick = 0.5
  public init() {}
  /// Call before a jump. Several jumps in quick succession, such as stepping through screens, are one.
  public mutating func leave(_ p: Place, at t: Double) { defer { last = t }; guard t - last > Self.quick || back.isEmpty, p.zoom > 0, back.last?.isNear(p) != true else { return }; back.append(p); ahead = []; if back.count > Self.most { back.removeFirst() } }
  /// Where to go from here, or nil at the end of the trail.
  public mutating func step(_ way: Int, from now: Place) -> Place? {
    var to: Place?; repeat { to = way < 0 ? back.popLast() : ahead.popLast() } while to?.isNear(now) == true
    if to != nil { if way < 0 { ahead.append(now) } else { back.append(now) } }; return to }
}
