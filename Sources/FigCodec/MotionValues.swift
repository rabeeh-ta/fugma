import Foundation
import CoreGraphics

/// Variables that say how something moves: how long it takes, and how it speeds up and slows down.
/// They are shown and taken along as they are. What they hold isn't changed here.
extension Modes {
  /// What such a variable holds in one mode, as the file has it, and in words.
  public struct Motion: Equatable, @unchecked Sendable {
    public let kind: Kind, text: String; let data: Data, schema: Schema?
    public static func == (a: Motion, b: Motion) -> Bool { a.kind == b.kind && a.data == b.data } }
  /// A value that isn't a link stays as it was read, so nothing in it is lost.
  func moving(_ d: Data, _ k: Kind) -> Value? {
    guard let f = try? scene.fields("VariableAnyValue", scene.fields("VariableData", d)["value"] ?? Data([0])) else { return nil }; if f["alias"] != nil { return value(d) }
    let number = f["floatValue"].flatMap { x in try? scene.read(x) { Double(try $0.float()) } }
    return .motion(Motion(kind: k, text: k == .easing ? curve(f["easingValue"]) : number.map(Self.plain) ?? "–", data: d, schema: scene.doc.schema)) }
  private func curve(_ d: Data?) -> String {
    guard let d, let t = (try? scene.fields("EasingData", d))?["easingType"], let n = try? scene.read(t, { try $0.varuint() }), let l = scene.doc.schema.index["EasingType"] else { return "–" }
    return scene.doc.schema.defs[l].fields.first { $0.id == n }.flatMap { Pace.names[$0.name] } ?? "Easing" }
  /// Whether this file can have variables of the kind.
  func knows(_ k: Kind) -> Bool {
    guard k.isMotion else { return true }; guard let t = scene.doc.schema.index["VariableResolvedDataType"] else { return false }; return scene.doc.schema.defs[t].fields.contains { $0.name == (k == .easing ? "EASING" : "TIMING") } }
  /// The same value for this file, field by field when it came from another one.
  func stored(_ m: Motion, _ k: Kind) throws -> Data {
    guard m.kind == k else { throw Refusal(message: "That variable holds something else") }; let old = Refusal(message: "This file is too old for timing and easing variables")
    guard let from = m.schema, let t = from.index["VariableData"], knows(k) else { throw old }; let c = Carrier(from, scene.doc.schema)
    let d = try m.data.withUnsafeBytes { raw in var r = Reader(raw.bindMemory(to: UInt8.self).baseAddress!, count: raw.count), w = Writer(); try c.value(t, "", &r, &w, 0); return w.d }
    guard c.lost.isEmpty else { throw old }; return d }
}
extension Modes.Kind {
  /// Kinds that are only shown here.
  public var isMotion: Bool { self == .timing || self == .easing } }
extension Pace {
  /// The curves in words, by the names the format has for them.
  static let names = ["LINEAR": "Linear", "IN_CUBIC": "Ease in", "EASE_IN": "Ease in", "OUT_CUBIC": "Ease out", "INOUT_CUBIC": "Ease in and out", "IN_BACK_CUBIC": "Ease in back", "OUT_BACK_CUBIC": "Ease out back", "INOUT_BACK_CUBIC": "Ease in and out back",
    "CUSTOM_CUBIC": "Custom bezier", "GENTLE_SPRING": "Gentle", "SPRING_PRESET_ONE": "Quick", "SPRING_PRESET_TWO": "Bouncy", "SPRING_PRESET_THREE": "Slow", "CUSTOM_SPRING": "Custom spring", "SPRING": "Spring", "HOLD": "Hold"]
}
