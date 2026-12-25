import Foundation
import CoreGraphics

/// The numbers of an effect a variable can decide. Each has a field for its value and one beside it for the link, which stands in the effect and not in the layer.
/// The values are the ones the format gives the links, so they can be told apart from the link of a color, which is 10.
public enum EffectNumber: UInt8, CaseIterable, Sendable {
  case blur = 9, spread = 11, x = 12, y = 13, depth = 37, angle = 38, light = 39, parting = 40, bend = 42, start = 45, wide = 50, high = 51, density = 52, strength = 53
  /// The field the link is written to.
  var link: String {
    switch self { case .blur: "radiusVar"; case .spread: "spreadVar"; case .x: "xVar"; case .y: "yVar"; case .depth: "refractionRadiusVar"; case .angle: "specularAngleVar"; case .light: "specularIntensityVar"; case .parting: "chromaticAberrationVar"
    case .bend: "refractionIntensityVar"; case .start: "startRadiusVar"; case .wide: "noiseSizeXVar"; case .high: "noiseSizeYVar"; case .density: "densityVar"; case .strength: "effectOpacityVar" } }
  static func of(_ f: F) -> EffectNumber? {
    switch f { case .radiusVar: .blur; case .spreadVar: .spread; case .xVar: .x; case .yVar: .y; case .refractionRadiusVar: .depth; case .specularAngleVar: .angle; case .specularIntensityVar: .light; case .chromaticAberrationVar: .parting
    case .refractionIntensityVar: .bend; case .startRadiusVar: .start; case .noiseSizeXVar: .wide; case .noiseSizeYVar: .high; case .densityVar: .density; case .effectOpacityVar: .strength; default: nil } }
  /// Parts of a whole are kept from 0 to 1 and shown in percent. Whether a variable for one holds 50 or 0.5 isn't known yet, so a link that is there is kept as it is, and none is made.
  public var isKnown: Bool { ![.light, .parting, .bend, .density, .strength].contains(self) }
  /// For the tests: makes links Figma's pages don't name, to see that those a file has are followed.
  nonisolated(unsafe) public static var everywhere = false
  /// Whether it grows with the layer. An angle doesn't.
  var grows: Bool { self != .angle }
  /// For `Field.codes`, away from the numbers of a layer, see `Bound`.
  public var code: Int { 1000 + Int(rawValue) }
  /// What the format keeps when a variable is worth this.
  func kept(_ v: CGFloat) -> CGFloat {
    switch self { case .blur, .start, .depth: max(v, 0); case .wide, .high: min(max(v, 0.1), 100); case .angle: min(max(v, -180), 180); default: v } }
  func put(_ v: CGFloat, in e: inout Effect) {
    switch self { case .blur: e.radius = v; return; case .spread: e.spread = v; return; case .x: e.offset.x = v; return; case .y: e.offset.y = v; return; default: break }
    // Copies of a layer share the rest, so it is changed in a record of its own.
    guard isKnown, let x = e.extra?.copy() else { return }; e.extra = x
    switch self { case .start: x.startRadius = v; case .depth: x.depth = v; case .angle: x.angle = v; case .wide: x.grain.x = v; case .high: x.grain.y = v; default: break } }
}
extension Effect {
  /// Whether a variable can be chosen for a number of it. Figma names X, Y, blur and spread, for shadows and blurs. What a file links beyond that is kept and followed.
  public func canFollow(_ q: EffectNumber) -> Bool { q.isKnown && (EffectNumber.everywhere || type < 2 && [.x, .y, .blur, .spread].contains(q) || (type == 2 || type == 3) && q == .blur) }
  /// The variable that decides a number of it.
  public func link(_ n: EffectNumber) -> GUID? { vars?.first { $0.0 == n.rawValue }?.1 }
}
extension Scene {
  /// What letting a variable decide a number of an effect writes: its value here, and the link beside it. nil lets go and keeps the value.
  func bound(_ e: Effect, _ q: EffectNumber, _ g: GUID?, _ n: Node) throws -> [String: Data?] {
    guard let g else { return [q.link: nil] }
    guard e.canFollow(q) else { throw Refusal(message: "A variable can't decide this yet") }; guard knows("Effect", q.link) else { throw Refusal(message: "This file is too old for a variable here") }
    guard modes.variable(g)?.kind == .number else { throw Refusal(message: "That variable holds something else") }; guard case .number(let d)? = modes.worth(g, at: n) else { throw Refusal(message: "That variable has no value here") }
    let v = q.kept(CGFloat(d)) * (q == .angle ? 1 : n.enlargement); var ch: [String: Data?]
    switch q {
    case .blur: ch = ["radius": encoded(v)]
    case .spread: ch = ["spread": encoded(v)]
    case .x: ch = ["offset": encoded(v, e.offset.y)]
    case .y: ch = ["offset": encoded(e.offset.x, v)]
    default: guard let x = e.extra else { throw Refusal(message: "This effect doesn't have that") }
      switch q { case .start: ch = ["startRadius": encoded(v)]; case .depth: ch = ["refractionRadius": encoded(v)]; case .angle: ch = ["specularAngle": encoded(v)]; case .wide: ch = ["noiseSize": encoded(v, x.grain.y)]; case .high: ch = ["noiseSize": encoded(x.grain.x, v)]; default: ch = [:] } }
    ch[q.link] = try follows(g, "FLOAT"); return ch }
  /// Every link an effect can have, for one that becomes something else.
  static let effectLinks: [String: Data?] = Dictionary(uniqueKeysWithValues: EffectNumber.allCases.map { ($0.link, nil as Data?) })
}
