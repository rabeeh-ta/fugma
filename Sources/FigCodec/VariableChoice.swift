import Foundation

/// Which variables can go in one place, with what there is to say about each.
extension Bound {
  /// What `Modes.offered` calls the place these numbers belong to. Nil for a switch, which has only one use.
  public static func use(_ codes: [Int]) -> String? {
    switch codes.first ?? 0 {
    case 1, 14...17: "CORNER_RADIUS"; case 12, 13, 24...27: "WIDTH_HEIGHT"; case 5...9, 23, 41, 42: "GAP"; case 4, 18...21: "STROKE_FLOAT"; case 31: "OPACITY"
    case 32: "FONT_SIZE"; case 36: "LINE_HEIGHT"; case 34: "LETTER_SPACING"; case 2: "PARAGRAPH_SPACING"; case 3: "PARAGRAPH_INDENT"; case 11: "TEXT_CONTENT"; case 28: "FONT_FAMILY"; case 29: "FONT_STYLE"; case 1000...: "EFFECT_FLOAT"
    default: nil } }
}
extension Modes {
  public struct Choice: Sendable { public let about: About; /// Codes of `places` it is offered for.
    public let uses: Set<String>; public var id: GUID { about.id } }
  /// The place a fill of this layer is.
  public static func fill(of n: Node) -> String { switch n.p.type ?? "" { case "TEXT": "TEXT_FILL"; case "FRAME", "SYMBOL", "INSTANCE", "SECTION", "CANVAS": "FRAME_FILL"; default: "SHAPE_FILL" } }
  /// Where it is offered, the narrow places of a wide one included.
  public func uses(_ g: GUID) -> Set<String> {
    guard let l = details(g)?.scopes else { return [] }; let all = l.contains(Self.everywhere); return Set(Self.places.filter { p in all || l.contains(p.code) || p.within.map(l.contains) ?? false }.map(\.code)) }
  /// All variables of a kind as they are at a layer: those of the file first, then those from libraries. Needs the document.
  public func choices(_ kinds: [Kind], at n: Node?, _ pause: () -> Void = {}) -> [Choice] {
    let all = groups(items: true, pause), way = picks(at: n); var out: [Choice] = [], k = 0
    for g in all.filter({ !$0.library }) + all.filter(\.library) { for i in g.items where kinds.contains(i.kind) { k += 1; if k % 32 == 0 { pause() }; if let a = about(i.id, way) { out.append(.init(about: a, uses: uses(i.id))) } } }
    return out }
  /// The ones to show for a place. The one that is there now stays, whatever it is offered for.
  public static func fitting(_ l: [Choice], for use: String?, keep: GUID? = nil) -> [Choice] { use.map { u in l.filter { $0.uses.contains(u) || $0.id == keep } } ?? l }
}
extension Modes.About {
  /// Everything on a few lines, for a tooltip: its name, its value and where that comes from, its set, and what it is for.
  public var told: String {
    let worth = [text, source.flatMap { $0 == text || $0 == "Formula" ? nil : "from " + $0 } ?? "", mode.map { "in " + $0 } ?? ""].filter { !$0.isEmpty }.joined(separator: ", ")
    return [name, worth, home, note].filter { !$0.isEmpty }.joined(separator: "\n") }
  /// Its value, or what it follows when that can't be worked out.
  public var brief: String { !text.isEmpty ? text : source.map { $0 == "Formula" ? "Not known here" : $0 } ?? "No value" }
}
