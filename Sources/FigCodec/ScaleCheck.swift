import Foundation

extension Scene {
  /// Other letters stored beside a text style, as in files where the style was changed later. The style is what counts.
  public func outdate(_ n: Node, size: CGFloat) throws { try patch(n.index, ["fontSize": encoded(size), "lineHeight": nil as Data?]) }
  /// Notes in a copy how long everything in it is drawn, the way files from Figma do. For tests.
  public func noteDrawnLengths(in copy: Node) throws -> Step {
    try step { s in note(copy, s); var todo = copy.children, all: [([GUID], [String: Data?])] = []
      while let n = todo.popLast() { todo += n.children; guard let at = try? spot(n) else { continue }; let p = n.p; var ch: [String: Data?] = [:]
        if let v = p.strokeWeight { ch["strokeWeight"] = encoded(v) }; if let v = p.radii?.first { ch["cornerRadius"] = encoded(v) }; if let v = p.gap { ch["stackSpacing"] = encoded(v) }; if let v = p.fontSize { ch["fontSize"] = encoded(v) }
        if let e = try merged(n)["effects"] { ch["effects"] = try grow(["effects": e], by: n.grown)["effects"] }; if !ch.isEmpty { all.append((at.path, ch)) } }
      try relist(copy.index) { _, b in for (path, ch) in all { try set(&b, path, ch) } } } }
  /// Takes the strokes off a copy the way some files from Figma have it: an empty list among its changes, and not a word about the style its component uses. For tests.
  public func emptyStrokes(of copy: Node) throws -> Step {
    guard let main = component(of: copy) else { throw Refusal.instance }
    return try step { s in note(copy, s); try relist(copy.index) { a, _ in try set(&a, [key(main)], ["strokePaints": encoded(0)]) }; try renew(copy) } }
  /// Which of them a copy has noted for a layer in it.
  public func drawnLengths(of n: Node) throws -> Set<String> { let at = try spot(n); return Set(try derived(own(at.host.index)).filter { $0.path == at.path }.flatMap { try parts("NodeChange", $0.data).map(\.name) }).intersection(Self.worked) }
  /// Whether scaling lets go of shared styles and variables exactly where it changes what they gave. Makes layers on `page`, for tests.
  public func scaleLinks(on page: Node) throws -> [(what: String, good: Bool)] {
    var out: [(what: String, good: Bool)] = []; let far = CGPoint(x: 9000, y: 9000)
    func box(_ name: String, _ ch: [String: Data?]) throws -> Node { let n = try create("ROUNDED_RECTANGLE", name: name, in: page, frame: CGRect(origin: far, size: CGSize(width: 40, height: 40))); _ = try step { s in note(n, s); try patch(n.index, ch) }; reload(n); return n }
    func field(_ n: Node, _ k: String) throws -> Data? { try fields("NodeChange", doc.bytes(n.index))[k] }
    /// Scales a layer, says which of these fields it still has, and takes it back.
    func kept(_ n: Node, _ k: CGFloat, _ names: [String]) throws -> [Bool] {
      let was = doc.bytes(n.index), (_, new) = try scale([n], by: k, about: far), now = try names.map { try field(new[0], $0) != nil }; _ = try step { s in note(new[0], s); doc.edits[n.index] = was }; cache[n.index] = nil; return now }
    func effects(_ r: CGFloat) throws -> Data { encoded(list: [try rewrite("Effect", Data([0]), ["type": enumeration("EffectType", "DROP_SHADOW"), "radius": encoded(r), "offset": encoded(0, r), "visible": Data([1])])]) }
    func grids(_ gap: CGFloat) throws -> Data { encoded(list: [try rewrite("LayoutGrid", Data([0]), ["gutterSize": encoded(gap), "offset": encoded(0), "visible": Data([1])])]) }
    func link(_ n: Node) throws -> Data { try rewrite("StyleId", Data([0]), ["guid": encoded(guid: guid(of: n.index))]) }
    for (name, list, id, none, some) in [("effect style", "effects", "styleIdForEffect", try effects(0), try effects(6)), ("grid style", "layoutGrids", "styleIdForGrid", try grids(0), try grids(6))] where knows("NodeChange", id) {
      for (v, stays) in [(none, true), (some, false)] { let style = try box("Style", [list: v]), n = try box("Scaled", [list: v, id: try link(style)])
        out.append(("\(name) \(stays ? "without lengths stays" : "with lengths goes")", try kept(n, 2, [id]) == [stays])); out.append(("\(name) stays at factor 1", try kept(n, 1, [id]) == [true])) } }
    // A style that has changed since can have lengths that the layer doesn't show yet.
    let late = try box("Late", ["effects": try effects(6)]), behind = try box("Behind", ["effects": try effects(0), "styleIdForEffect": try link(late)]); out.append(("a style that has lengths by now goes", try kept(behind, 2, ["styleIdForEffect"]) == [false]))
    let paint = try box("Paint", [:]), filled = try box("Filled", ["styleIdForFill": try link(paint)]); out.append(("fill style stays", try kept(filled, 2, ["styleIdForFill"]) == [true]))
    if knows("NodeChange", "variableConsumptionMap") { let one = try rewrite("VariableDataMapEntry", Data([0]), ["variableField": enumeration("VariableField", "STROKE_WEIGHT")]), map = try rewrite("VariableDataMap", Data([0]), ["entries": encoded(list: [one])])
      for (w, stays) in [(CGFloat(0), true), (3, false)] { let n = try box("Variable", ["strokeWeight": encoded(w), "variableConsumptionMap": map]); out.append(("a variable for a length of \(Int(w)) \(stays ? "stays" : "goes")", try kept(n, 2, ["variableConsumptionMap"]) == [stays])) } }
    return out
  }
}
