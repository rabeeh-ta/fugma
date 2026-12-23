import Foundation

public enum FigError: Error { case truncated, badHeader, badSchema(String), decompress(String), unknownField(String, Int) }

/// Bounds-checked cursor over bytes owned by someone else.
public struct Reader {
  public let base: UnsafePointer<UInt8>
  public let count: Int
  public var pos: Int
  public init(_ base: UnsafePointer<UInt8>, count: Int, pos: Int = 0) { self.base = base; self.count = count; self.pos = pos }
  @inline(__always) public mutating func byte() throws -> UInt8 {
    guard pos < count else { throw FigError.truncated }
    defer { pos += 1 }; return base[pos]
  }
  @inline(__always) public mutating func varuint() throws -> Int {
    var r = 0, s = 0
    while true { let b = Int(try byte()); r |= (b & 127) << s; s += 7; if b & 128 == 0 || s >= 35 { return r } }
  }
  public mutating func varint() throws -> Int { let v = try varuint(); return v & 1 != 0 ? ~(v >> 1) : v >> 1 }
  @inline(__always) public mutating func advance(_ n: Int) throws {
    guard n >= 0, n <= count - pos else { throw FigError.truncated }; pos += n
  }
  public mutating func skipString() throws { while try byte() != 0 {} }
  public mutating func string() throws -> String {
    let s = pos; try skipString()
    return String(decoding: UnsafeBufferPointer(start: base + s, count: pos - 1 - s), as: UTF8.self)
  }
}

public struct Field { public let name: String; public let type: Int; public let isArray: Bool; public let id: Int }
public enum Kind: UInt8 { case enumeration, structure, message }
public struct Definition { public let name: String; public let kind: Kind; public let fields: [Field]; let byID: [Field?]
  /// Numbers by name, only for long lists. Short ones are quicker to go through.
  private let ids: [String: Int]
  init(name: String, kind: Kind, fields: [Field], byID: [Field?]) { self.name = name; self.kind = kind; self.fields = fields; self.byID = byID
    ids = fields.count > 40 ? Dictionary(fields.map { ($0.name, $0.id) }, uniquingKeysWith: { a, _ in a }) : [:] }
  func id(_ name: String) -> Int? { ids.isEmpty ? fields.first { $0.name == name }?.id : ids[name] }
}

/// The schema travels inside every .fig, so new format versions need no code change.
public struct Schema {
  public let defs: [Definition]
  public let index: [String: Int]
  let plan: Plan
  public init(_ data: Data) throws {
    defs = try data.withUnsafeBytes { raw in
      guard let base = raw.bindMemory(to: UInt8.self).baseAddress else { throw FigError.truncated }
      var r = Reader(base, count: raw.count), out: [Definition] = [], room = 1 << 20     // places in all lookup tables together
      for _ in 0..<(try r.varuint()) {
        let name = try r.string()
        guard let kind = Kind(rawValue: try r.byte()) else { throw FigError.badSchema(name) }
        var fields: [Field] = []
        for _ in 0..<(try r.varuint()) {
          let n = try r.string(), t = try r.varint(), a = try r.byte() & 1 == 1
          fields.append(Field(name: n, type: t, isArray: a, id: try r.varuint()))
        }
        var table: [Field?] = []
        if kind == .message {
          let top = fields.map(\.id).max() ?? 0
          room -= top + 1; guard top < 65536, room > 0 else { throw FigError.badSchema(name) }
          table = Array(repeating: nil, count: top + 1)
          for f in fields { table[f.id] = f }
        }
        out.append(Definition(name: name, kind: kind, fields: fields, byID: table))
      }
      let n = out.count
      for d in out where d.kind != .enumeration { for f in d.fields where f.type >= n || f.type < -8 { throw FigError.badSchema(d.name) } }
      return out
    }
    index = Dictionary(defs.enumerated().map { ($1.name, $0) }, uniquingKeysWith: { a, _ in a })
    plan = Plan(defs, index)
  }
  public func field(_ def: Int, _ id: Int) throws -> Field {
    let t = defs[def].byID
    guard id < t.count, let f = t[id] else { throw FigError.unknownField(defs[def].name, id) }
    return f
  }
  public func skip(_ f: Field, _ r: inout Reader) throws { var o = plan.one(f.type); o.array = f.isArray; try r.skip(plan, o) }
  func skipOne(_ t: Int, _ r: inout Reader) throws { try r.skip(plan, plan.one(t)) }
}
