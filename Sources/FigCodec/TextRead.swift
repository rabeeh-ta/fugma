import Foundation
import CoreGraphics

/// One message split into its fields, each with its raw bytes. Slower than `props`, so only used for the layer being edited.
extension Scene {
  func fields(_ type: String, _ src: Data) throws -> [String: Data] {
    guard let def = doc.schema.index[type] else { throw FigError.badSchema(type) }
    var out: [String: Data] = [:]
    try src.withUnsafeBytes { raw in
      guard let base = raw.bindMemory(to: UInt8.self).baseAddress else { throw FigError.truncated }
      var r = Reader(base, count: raw.count)
      while true { let id = try r.varuint(); if id == 0 { break }
        let f = try doc.schema.field(def, id), s = r.pos; try doc.schema.skip(f, &r); out[f.name] = Data(bytes: base + s, count: r.pos - s) }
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
