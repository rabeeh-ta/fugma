import Foundation
import CoreGraphics

/// Why a Sketch file can't be opened, in words for the person who chose it.
public enum SketchTrouble: Error, Equatable {
  case stranger, old, locked, damaged, outside, huge, stopped
  public var title: String { switch self {
    case .stranger: "This isn't a Sketch file"
    case .old: "This Sketch file is too old"
    case .locked: "This Sketch file is locked with a password"
    case .damaged: "This Sketch file is damaged"
    case .outside: "This Sketch file isn't safe to open"
    case .huge: "This Sketch file is too large"
    case .stopped: "Stopped" } }
  public var detail: String { switch self {
    case .stranger: "It has no Sketch design in it."
    case .old: "It was saved before version 43 of Sketch. Open it in a newer version of Sketch, save it, and try again."
    case .locked: "Save it without a password in Sketch, and try again."
    case .damaged: "Part of it is missing or can't be read. Try another copy of the file."
    case .outside: "It has parts whose names lead out of the file."
    case .huge: "It says it holds more than Fugma can read. Split it into smaller files in Sketch, and try again."
    case .stopped: "The file wasn't opened." } }
}

/// The parts of a Sketch file. It comes from outside, so nothing it says about itself is trusted: every part is checked before it is read,
/// and no part can become larger than the list at its end says.
struct SketchParts {
  private struct Part { let at, packed, size, method, sum: Int }
  private let d: Data, parts: [String: Part]
  /// The most that all parts may hold together, and one with layers in it. Pictures shrink little; layers shrink to a tenth or so.
  static let most = 4 << 30, layers = 512 << 20, picture = 256 << 20

  init(_ d: Data) throws {
    self.d = d; let n = d.count
    if d.starts(with: Data("SQLite format 3\0".utf8)) { throw SketchTrouble.old }
    guard n > 22, d.starts(with: [0x50, 0x4b]) else { throw n < 200 ? SketchTrouble.damaged : SketchTrouble.stranger }
    func u(_ o: Int, _ k: Int) throws -> Int { guard o >= 0, o + k <= n else { throw SketchTrouble.damaged }; return (0..<k).reduce(0) { $0 | Int(d[d.startIndex + o + $1]) << (8 * $1) } }
    var e = n - 22; while try u(e, 4) != 0x06054b50 { e -= 1; if e < 0 || n - e > 66_000 { throw SketchTrouble.damaged } }
    let count = try u(e + 10, 2); var p = try u(e + 16, 4), all: [String: Part] = [:], total = 0; guard count < 0xffff, p < 0xffff_ffff else { throw SketchTrouble.huge }
    for _ in 0..<count {
      guard try u(p, 4) == 0x02014b50 else { throw SketchTrouble.damaged }
      let flags = try u(p + 8, 2), method = try u(p + 10, 2), long = try u(p + 28, 2), skip = try u(p + 30, 2) + u(p + 32, 2), part = Part(at: try u(p + 42, 4), packed: try u(p + 20, 4), size: try u(p + 24, 4), method: method, sum: try u(p + 16, 4))
      guard p + 46 + long <= n else { throw SketchTrouble.damaged }; let raw = d[(d.startIndex + p + 46)..<(d.startIndex + p + 46 + long)]; p += 46 + long + skip
      if flags & 0x41 != 0 || method == 99 { throw SketchTrouble.locked }
      guard let name = String(data: raw, encoding: .utf8), !name.isEmpty else { throw SketchTrouble.damaged }
      if name.hasPrefix("/") || name.contains("\\") || name.contains("\0") || name.split(separator: "/", omittingEmptySubsequences: false).contains("..") { throw SketchTrouble.outside }
      if name.hasSuffix("/") { continue }
      // Nothing can shrink to less than a thousandth in the way these files are packed.
      guard method == 0 || method == 8, method != 0 || part.size == part.packed, part.size <= part.packed * 1100 + 64, part.at + part.packed <= n, all[name] == nil else { throw SketchTrouble.damaged }
      total += part.size; if total > Self.most { throw SketchTrouble.huge }; all[name] = part }
    parts = all
    guard all["document.json"] != nil else { throw SketchTrouble.stranger }
  }
  func has(_ name: String) -> Bool { parts[name] != nil }
  /// One part, unpacked. nil when there is none of that name.
  func read(_ name: String, most: Int) throws -> Data? {
    guard let p = parts[name] else { return nil }; guard p.size <= most else { throw SketchTrouble.huge }; let o = d.startIndex + p.at
    guard p.at + 30 <= d.count, d[o..<o + 4].elementsEqual([0x50, 0x4b, 3, 4]) else { throw SketchTrouble.damaged }
    let from = p.at + 30 + Int(d[o + 26]) + Int(d[o + 27]) << 8 + Int(d[o + 28]) + Int(d[o + 29]) << 8; guard from + p.packed <= d.count else { throw SketchTrouble.damaged }
    let raw = d[(d.startIndex + from)..<(d.startIndex + from + p.packed)]; if p.size == 0 { return Data() }
    let out: Data; do { out = p.method == 0 ? Data(raw) : try inflateRaw(Data(raw), most: p.size + 1) } catch { throw SketchTrouble.damaged }
    var sum = Checksum(); sum.add(out); guard out.count == p.size, sum.value == p.sum else { throw SketchTrouble.damaged }; return out }
  /// The words and numbers in one part. What shrinks this much is no design but a trap.
  func json(_ name: String) throws -> SketchValue? {
    guard let p = parts[name] else { return nil }; if p.size > 32 << 20, p.size / max(p.packed, 1) > 200 { throw SketchTrouble.huge }
    guard let d = try read(name, most: Self.layers) else { return nil }
    guard let v = try? JSONSerialization.jsonObject(with: d) else { throw SketchTrouble.damaged }; return SketchValue(v) }
}

/// A value from a Sketch file. Asking for something that isn't there, or is of another kind, gives nil.
struct SketchValue {
  let raw: Any?
  init(_ v: Any?) { raw = v }
  subscript(_ k: String) -> SketchValue { SketchValue((raw as? NSDictionary)?[k]) }
  var list: [SketchValue] { (raw as? NSArray)?.map { SketchValue($0) } ?? [] }
  var names: [String] { (raw as? NSDictionary)?.allKeys.compactMap { $0 as? String }.sorted() ?? [] }
  var isThere: Bool { raw != nil && !(raw is NSNull) }
  var text: String? { raw as? String }
  var on: Bool? { (raw as? NSNumber)?.boolValue }
  /// Never infinite and never larger than a design can be.
  var number: CGFloat? { (raw as? NSNumber).flatMap { Self.sane($0.doubleValue) } }
  var int: Int? { number.map { Int($0.rounded()) } }
  static func sane(_ v: Double) -> CGFloat? { v.isFinite ? CGFloat(min(max(v, -1e7), 1e7)) : nil }
  /// "{0.5, 1}"
  var point: CGPoint? {
    guard let s = text, s.count < 200 else { return nil }; let l = s.split { "{}, ".contains($0) }; guard l.count == 2, let x = Double(l[0]).flatMap(Self.sane), let y = Double(l[1]).flatMap(Self.sane) else { return nil }
    return CGPoint(x: x, y: y) }
  var kind: String { self["_class"].text ?? "" }
  var box: CGRect { CGRect(x: self["x"].number ?? 0, y: self["y"].number ?? 0, width: max(self["width"].number ?? 0, 0), height: max(self["height"].number ?? 0, 0)) }
}
