import Foundation
import CoreGraphics
import CoreText

extension Painter {
  /// Emoji are stored as characters, not outlines. Below about 24 points macOS draws them up to a quarter larger than their font size,
  /// which the format does not, so they are drawn at a size where that stops and scaled down.
  func emoji(_ g: Glyph, _ c: CGContext) {
    var s = String.UnicodeScalarView(); s.append(contentsOf: g.emoji.compactMap { Unicode.Scalar($0) })
    let real = max(g.size, 64), k = g.size / real; guard k > 0 else { return }
    let l = CTLineCreateWithAttributedString(NSAttributedString(string: String(s), attributes: [kCTFontAttributeName as NSAttributedString.Key: CTFontCreateWithName("Apple Color Emoji" as CFString, real, nil)]))
    c.saveGState(); c.translateBy(x: g.position.x, y: g.position.y); c.rotate(by: g.rotation); c.scaleBy(x: k, y: -k); c.textMatrix = .identity; c.textPosition = .zero; CTLineDraw(l, c); c.restoreGState()
  }
}

/// One message split into its fields, each with its raw bytes. Slower than `props`, so only used for the layer being edited.
extension Scene {
  public func index(_ g: GUID) -> Int? { byGUID[g] }
  func fields(_ type: String, _ src: Data) throws -> [String: Data] {
    guard let def = doc.schema.index[type] else { throw FigError.badSchema(type) }
    var out: [String: Data] = [:]; let plan = doc.schema.plan, list = doc.schema.defs[def].byID
    try src.withUnsafeBytes { raw in
      guard let base = raw.bindMemory(to: UInt8.self).baseAddress else { throw FigError.truncated }
      var r = Reader(base, count: raw.count); if raw.count > 200 { out.reserveCapacity(48) }
      while true { let id = try r.varuint(); if id == 0 { break }
        let o = try plan.op(def, id), s = r.pos; try r.skip(plan, o); guard id < list.count, let name = list[id]?.name else { throw FigError.unknownField(type, id) }; out[name] = Data(bytes: base + s, count: r.pos - s) }
    }
    return out
  }
  /// The items of a list of messages, each with its raw bytes.
  func items(_ type: String, _ src: Data?) throws -> [Data] {
    guard let src, let def = doc.schema.index[type] else { return [] }
    var out: [Data] = []
    try read(src) { r in for _ in 0..<(try r.varuint()) { let s = r.pos; try doc.schema.skipOne(def, &r); out.append(Data(bytes: r.base + s, count: r.pos - s)) } }
    return out
  }
  func read<T>(_ d: Data, _ f: (inout Reader) throws -> T) throws -> T {
    try d.withUnsafeBytes { raw in
      guard let base = raw.bindMemory(to: UInt8.self).baseAddress else { throw FigError.truncated }
      var r = Reader(base, count: raw.count); return try f(&r) }
  }
}
