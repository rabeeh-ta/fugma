import Foundation
import CoreGraphics

extension Specs.Token {
  /// In CSS. A name for the web that was given to it is used as it is; one that is only a property still has to be read with var().
  func css(_ fallback: String?) -> String {
    let own = code["WEB"].flatMap { $0.isEmpty ? nil : $0 }; if let own, !own.hasPrefix("--") { return own }; return "var(" + (own ?? Specs.cssName(name)) + (fallback.map { ", " + $0 } ?? "") + ")" }
  /// The part of the code that stands for it.
  func called(_ c: Specs.Code) -> [String] {
    let own = code[c == .css ? "WEB" : c == .swiftUI || c == .uiKit ? "iOS" : "ANDROID"].flatMap { $0.isEmpty ? nil : $0 }; switch c { case .css: return [own ?? Specs.cssName(name)]; default: return (own.map { [$0] } ?? []) + [Specs.remark(name, c)] } }
}
extension Specs.Tint {
  /// The variable a stop of a gradient follows, and the name it was given for a platform.
  public func mark(_ i: Int) -> Specs.Token? { marks.indices.contains(i) ? marks[i] : nil }
  func own(_ i: Int, _ platform: String) -> String? { mark(i)?.code[platform].flatMap { $0.isEmpty ? nil : $0 } }
  /// Every variable in it once, with the color it stands for here.
  var named: [(Specs.Token, [CGFloat])] { var seen = Set<GUID>(); return ((token.map { [($0, color)] } ?? []) + marks.enumerated().compactMap { i, k in k.map { ($0, stops.indices.contains(i) ? stops[i].0 : color) } }).filter { seen.insert($0.0.id).inserted } }
}
extension Specs {
  /// Every variable the code of this layer names, and the words it is named with.
  public func mentions(_ c: Code) -> [(text: String, id: GUID)] {
    var seen = Set<GUID>(); let all = (fills + strokes).flatMap { $0.named.map(\.0) } + shades.compactMap(\.token) + bound.sorted { $0.key < $1.key }.map(\.value)
    return all.filter { seen.insert($0.id).inserted }.flatMap { t in t.called(c).map { (text: $0, id: t.id) } } }
  /// The name a variable was given for a platform, where one of these fields follows one. Otherwise `v`.
  func own(_ v: String, _ platform: String, _ fields: String...) -> String { fields.lazy.compactMap { self.bound[$0]?.code[platform] }.first { !$0.isEmpty } ?? v }
}
extension Scene {
  /// The words an enumeration of the file has for its numbers.
  func fieldNames(_ type: String) -> [Int: String] { doc.schema.index[type].map { Dictionary(doc.schema.defs[$0].fields.map { ($0.id, $0.name) }, uniquingKeysWith: { a, _ in a }) } ?? [:] }
}
extension Modes {
  func isVariable(_ g: GUID) -> Bool { scene.byGUID[g].map { scene.kind($0) == "VARIABLE" } ?? false }
  /// What `offered` calls the place a field of a layer is, such as "STACK_SPACING".
  public static func use(field f: String) -> String? {
    if f.hasSuffix("CORNER_RADIUS") { return "CORNER_RADIUS" }; if f.hasPrefix("STACK_") || f.hasPrefix("GRID_") { return "GAP" }
    switch f { case "WIDTH", "HEIGHT", "MIN_WIDTH", "MAX_WIDTH", "MIN_HEIGHT", "MAX_HEIGHT": return "WIDTH_HEIGHT"; case "STROKE_WEIGHT": return "STROKE_FLOAT"; case "OPACITY", "FONT_SIZE", "LINE_HEIGHT", "LETTER_SPACING", "PARAGRAPH_SPACING", "PARAGRAPH_INDENT", "FONT_FAMILY", "FONT_STYLE", "TEXT_CONTENT": return f; default: return nil } }
}
extension Modes.Group {
  /// The same set, only to look at.
  public var locked: Self { var g = Self(id: id, name: name, modes: modes, library: true, items: items); g.fixed = true; return g }
}
