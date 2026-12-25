import Foundation
import CoreGraphics

/// Copies that show their component larger or smaller. What someone changed in one is written in the measure of the component,
/// and its own record and everything worked out for the layers in it in the measure it is drawn in.
extension Node {
  /// How much larger than it is written a layer inside a copy is drawn, by all copies around it together. 1 for every other layer.
  public var grown: CGFloat {
    guard insideInstance else { return 1 }; var k: CGFloat = 1, u = nearest
    while let c = u { k *= c.p.factor ?? 1; u = c.insideInstance ? c.nearest : nil }; return k > 0 ? k : 1 }
  /// Whether some copy that shows this layer has another size than its component.
  var isScaled: Bool { abs(grown - 1) > 1e-6 }
  /// Whether something was put into a slot of this copy, or of one in it.
  var isFilledCopy: Bool { hasChildren && children.contains { $0.slotted >= 0 && $0.insideInstance || $0.isFilledCopy } }
  /// How much larger than it is written a layer in a filled slot is drawn, by the scaled copies that hold the slot. 1 for every other layer.
  var inSlots: CGFloat {
    var k: Node? = self, put = false, by: CGFloat = 1
    while let q = k { if put, q !== self, q.p.type == "INSTANCE" { by *= q.p.factor ?? 1 }; if !q.insideInstance || q.slotted >= 0 { put = true }; k = q.parent }; return by > 0 ? by : 1 }
  var inScaledSlot: Bool { abs(inSlots - 1) > 1e-6 }
}
extension Refusal {
  static let slotted = Refusal(message: "Layers in a slot of a scaled instance can't be changed yet")
}

extension Scene {
  /// How much larger than its component a copy is, from its record.
  func factor(_ f: [String: Data]) throws -> CGFloat { try f["symbolData"].flatMap { number(try fields("SymbolData", $0)["uniformScaleFactor"]) } ?? 1 }
  /// The fields of a layer, or of a change to one, with every length times `k`. Paint, outlines and what says where a copy is stay.
  /// `follows`: a length that a style or a variable decides keeps following it. Without that, the link goes where the value is another one now.
  func grow(_ f: [String: Data], by k: CGFloat, follows: Bool = true, size: Bool = false) throws -> [String: Data] {
    guard abs(k - 1) > 1e-6 else { return f }; let g = Growth(self, k, nil); g.links = !follows; var out = f
    for (n, v) in try g.lengths(f.filter { !Self.unmeasured.contains($0.key) || size && $0.key == "size" }) { out[n] = v }; return out }
  /// A whole record as large as it is drawn, with its outlines and the copies in it. Only paint stays.
  func enlarge(_ f: [String: Data], by k: CGFloat, _ s: Step) throws -> [String: Data] {
    guard abs(k - 1) > 1e-6 else { return f }; var out = f; for (n, v) in try Growth(self, k, s).lengths(f.filter { $0.key != "fillPaints" && $0.key != "strokePaints" }) { out[n] = v }; return out }
  /// What decides a layer's values, without what decides lengths.
  func withoutLengths(_ map: Data?) throws -> Data? {
    guard let map else { return nil }; let g = Growth(self, 2, nil), all = try items("VariableDataMapEntry", fields("VariableDataMap", map)["entries"])
    let stay = try all.filter { try fields("VariableDataMapEntry", $0)["variableField"].map { !g.drops.contains(try read($0) { try $0.varuint() }) } ?? true }
    return stay.isEmpty ? nil : stay.count == all.count ? map : try rewrite("VariableDataMap", map, ["entries": encoded(list: stay)]) }
  private static let unmeasured: Set<String> = ["fillPaints", "strokePaints", "fillGeometry", "strokeGeometry", "symbolData", "derivedSymbolData", "size", "transform"]

  /// What a text has now, in the measure of its component, so that its lines break where they do there.
  func worded(_ n: Node, drawn: Bool = true) throws -> [String: Data] {
    var f = try merged(n, drawn: drawn); let k = n.grown; guard abs(k - 1) > 1e-6 else { return f }
    // Copies in copies: a size that one further out gives counts in that one's measure, so the two can't be mixed.
    var path = [try key(n.index)], u = n.nearest; while let c = u { let inside = (c.p.factor ?? 1) * c.grown
      if abs(inside - k) > 1e-6 { for e in try overrides(own(c.index)) where e.path == path { if try measured(fields("NodeChange", e.data).mapValues { .some($0) }) { throw Self.sized } } }
      path.insert(try key(c.index), at: 0); u = c.insideInstance ? c.nearest : nil }
    if let z = n.p.size { f["size"] = encoded(z.width / k, z.height / k) }; return f }
  /// Whether a change holds lengths, and not only words, colors and choices.
  private func measured(_ ch: [String: Data?]) throws -> Bool {
    let f = ch.compactMapValues { $0 }.filter { $0.key != "guidPath" && !Self.unmeasured.contains($0.key) && $0.key != "derivedTextData" }; return try Growth(self, 2, nil).lengths(f).contains { $0.value != f[$0.key] } }
  private static let sized = Refusal(message: "Sizes and distances of text in a scaled instance can't be changed yet")
  /// Refuses what isn't known well enough to write into a scaled copy: lengths of a text.
  func wordsOnly(_ n: Node, _ ch: [String: Data?]) throws { if n.isScaled, try measured(ch) { throw Self.sized } }
  /// An outline taken from a scaled copy, as large as it is drawn there.
  func atDrawnSize(_ blob: Int, _ n: Node) throws -> Int { guard let k = n.p.geoScale, abs(k - 1) > 1e-6, let s = making ?? recorder, let d = outline(blob, k, k) else { return blob }; return addBlob(d, s) }
}
extension Scene {
  /// A copy read anew where it stands. In a slot of a scaled copy it is drawn larger than it is written.
  func again(_ h: Node) throws -> Node {
    let k = h.inSlots; guard abs(k - 1) > 1e-6 else { return try layer(h.index) }
    return try build(h.index, [Scope(over: Table(self, nil), derived: Table(self, nil), path: PathKey(), assigns: [:], inside: k, outside: k, free: true)], 1) }
  /// No file at hand shows how large the contents of a slot are written in a scaled copy. So words there, and beside them, stay as they are.
  func open(toWords n: Node) throws {
    if n.inScaledSlot { throw Refusal.slotted }; guard n.isScaled else { return }
    var u = n.nearest, far: Node?; while let c = u { if abs((c.p.factor ?? 1) - 1) > 1e-6 { far = c }; u = c.insideInstance ? c.nearest : nil }
    if far?.isFilledCopy == true { throw Refusal(message: "Text in a scaled instance with a filled slot can't be changed yet") } }
  /// Why the words of a text in a copy can't be changed, asked before someone types.
  func typable(_ n: Node) throws {
    try open(toWords: n); guard n.isScaled else { return }; let f = try worded(n)
    if let t = f["textData"], try measured(["textData": .some(t)]) { throw Refusal(message: "Text with more than one size in a scaled instance can't be changed yet") } }
  /// Why the letters of a text can't look another way yet, or nil. Asked before something is changed that couldn't be written afterwards.
  public func unfit(_ n: Node, _ c: TextChange) -> Refusal? {
    guard n.isScaled || n.inScaledSlot else { return nil }
    do { try open(toWords: n); let f = try worded(n), was = try textModel(f); var m = was; try restyle(&m, nil, c); try wordsOnly(n, parted(said(m, f, was), f).over); return nil } catch { return error as? Refusal } }
}
extension TextModel {
  /// The same text with every length `k` times as large. A scaled copy arranges its lines this way, at the size they are drawn:
  /// widths and line heights are rounded there, and not where they are written.
  public func enlarged(by k: CGFloat) -> TextModel {
    guard abs(k - 1) > 1e-6 else { return self }; var m = self
    func up(_ s: TextStyle) -> TextStyle { var s = s; s.size *= k; if s.line.units == 1 { s.line.value *= k }; if s.spacing.units == 1 { s.spacing.value *= k }; return s }
    m.base = up(base); m.styles = styles.mapValues(up); m.box = CGSize(width: box.width * k, height: box.height * k); m.paragraphGap *= k; m.indent *= k; m.listGap = listGap.map { $0 * k }; return m }
}
