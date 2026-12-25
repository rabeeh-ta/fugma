import Foundation

/// How much room the layers of a page take: their records and outlines, each with everything in it. Pictures and fonts are shared by many layers and don't count.
public struct Weights: Sendable {
  fileprivate(set) var all: [Int: Int] = [:]
  public subscript(_ i: Int) -> Int { all[i] ?? 0 }
  public var count: Int { all.count }
}

extension Scene {
  /// Weighs a record and everything in it. Each `turn` is a short piece of work, so that whoever needs the document in between gets it.
  public func weights(under root: Int, turn: (() -> Void) -> Void = { $0() }) -> Weights {
    var out = Weights(), l: [Int] = [], up: [Int: Int] = [:]; turn { l = family(root) }
    for from in stride(from: 0, to: l.count, by: 2048) { turn { autoreleasepool { for i in l[from..<min(from + 2048, l.count)] { if let p = parent(i), i != root { up[i] = p }; out.all[i] = isGone(i) ? 0 : weight(i) } } } }
    // What lies in a layer comes after it in the list, so going backwards every sum is complete before it is passed on.
    for i in l.reversed() { if let p = up[i], out.all[p] != nil { out.all[p]! += out.all[i]! } }
    return out }
  /// One record without what lies in it.
  private func weight(_ i: Int) -> Int {
    var sum = 0
    func shapes(_ r: inout Reader) throws { for _ in 0..<(try r.varuint()) { try each(.Path, &r) { f, r in if f == .commandsBlob { sum += doc.blobSize(try r.varuint()) } } } }
    func look(_ r: inout Reader) throws { try each(.NodeChange, &r) { f, r in switch f {
      case .fillGeometry, .strokeGeometry: try shapes(&r)
      case .derivedSymbolData: for _ in 0..<(try r.varuint()) { try look(&r) }
      default: break } } }
    if let d = doc.edits[i] { sum += d.count; try? d.withUnsafeBytes { raw in guard let b = raw.bindMemory(to: UInt8.self).baseAddress else { return }; var r = Reader(b, count: raw.count); try look(&r) } }
    else if inFile(i) { let at = doc.nodes[i]; sum += at.count; try? doc.message.withUnsafeBytes { raw in var r = Reader(raw.bindMemory(to: UInt8.self).baseAddress!, count: at.upperBound, pos: at.lowerBound); try look(&r) } }
    return sum }
}
