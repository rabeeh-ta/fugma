import Foundation
import CoreGraphics

/// Lines in an instance: the width of their stroke and their dashes can differ from the component, as for any other layer with a stroke.
/// "Change the fill or stroke of any layers": https://help.figma.com/hc/en-us/articles/360039150733
/// The width and the dashes are among the overrides. The outline that is painted is kept beside them, as for the texts of an instance.
extension Scene {
  /// The ends a line shows, also in an instance, where only a line without ends of its own takes other ones.
  func shownCaps(_ n: Node) -> (start: Int, end: Int) {
    let c = caps(n.index); guard n.insideInstance, let v = n.p.strokeCap.map(Int.init), let was = try? load(n.index).strokeCap ?? 0, c.start == Int(was), c.end == Int(was) else { return c }; return (v, v) }
  func change(lineInside n: Node, _ c: LineChange) throws {
    guard case .dash(let raw) = c else { throw Refusal(message: "The ends and the length of a line in an instance can't be changed yet") }
    let d = raw.map { max($0, 0) }, on = d.contains { $0 > 0 }
    // An empty pattern has to be spelled out, or the component's own would show.
    try put(n, ["dashPattern": on ? encoded(list: d.map { encoded($0) }) : encoded(0)]); n.p.dash = on ? d : nil; try redraw(lineInside: n) }
  func change(lineInside n: Node, weight: CGFloat) throws { let w = max(weight, 0); try put(n, ["strokeWeight": encoded(w)]); n.p.strokeWeight = w; try redraw(lineInside: n) }
  /// Writes the outline that belongs to the line as this instance shows it.
  func redraw(lineInside n: Node) throws {
    let w = n.p.strokeWeight ?? 1, c = shownCaps(n), at = try spot(n)
    let p = w > 0 ? Self.outline(length: n.p.size?.width ?? 0, weight: w, start: c.start, end: c.end, dash: n.p.dash ?? [], cap: n.p.dashCap, rough(n)) : CGMutablePath(), k = shared(Self.record(p, 1))
    let d = encoded(list: [try rewrite("Path", Data([0]), ["windingRule": encoded(0), "commandsBlob": encoded(k), "styleID": encoded(0)])])
    try relist(at.host.index) { _, b in try set(&b, at.path, ["strokeGeometry": d]) }
    var g = PathRef(); g.blob = k; n.p.strokeGeo = [g]; n.p.geoScale = nil; n.dirty() }

  /// After lines in a component changed: instances with a width or dashes of their own for one of them get their outline anew.
  func reline(_ l: [Node], _ s: Step) throws {
    let lines = s.records.keys.filter { kind($0) == "LINE" && !isGone($0) }; guard !lines.isEmpty else { return }
    let keys = Set(try lines.map(key)), own: Set = ["strokeWeight", "dashPattern", "strokeCap"]
    for h in l where doc.edits[h.index] != nil || !h.insideInstance {
      guard let f = try? self.own(h.index), let mine = try? overrides(f), case let paths = Set(try mine.filter { e in try e.path.last.map(keys.contains) == true && parts("NodeChange", e.data).contains { own.contains($0.name) } }.map(\.path)), !paths.isEmpty else { continue }
      note(h.index, s); hold(h, s); try renew(h); for n in below(h) where n.p.type == "LINE" { if let at = try? spot(n), at.host === h, paths.contains(at.path) { try redraw(lineInside: n) } } } }
}
