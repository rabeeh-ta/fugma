import Foundation
extension Scene {
  static let dumpLimit = Int(ProcessInfo.processInfo.environment["FIG_DUMP"] ?? "") ?? 12
  /// Debug view of any value, driven by the schema. Long arrays are shortened.
  func dump(_ t: Int, _ r: inout Reader, _ skip: Set<String>) throws -> String {
    switch t {
    case -1: return try r.bool() ? "true" : "false"
    case -2: return "\(try r.byte())"
    case -3: return "\(try r.varint())"
    case -4: return "\(try r.varuint())"
    case -5: return String(format: "%g", Double(try r.float()))
    case -6: return "\"\(try r.string().prefix(60))\""
    case -7, -8: try doc.schema.skipOne(t, &r); return "int64"
    default: break }
    let d = doc.schema.defs[t]
    if d.kind == .enumeration { let v = try r.varuint(); return d.fields.first { $0.id == v }?.name ?? "\(v)" }
    if d.name == "GUID" { let g = try r.guid(); return "\(g >> 32):\(g & 0xffffffff)" }
    func one(_ f: Field, _ r: inout Reader) throws -> String {
      if skip.contains(f.name) { try doc.schema.skip(f, &r); return "" }
      if !f.isArray { return "\(f.name)=\(try dump(f.type, &r, skip))" }
      let n = try r.varuint()
      if f.type == -2 { try r.advance(n); return "\(f.name)=<\(n) bytes>" }
      var out: [String] = []
      for i in 0..<n { let s = try dump(f.type, &r, skip); if i < Self.dumpLimit { out.append(s) } }
      return "\(f.name)[\(n)]=[\(out.joined(separator: ", "))]"
    }
    var parts: [String] = []
    if d.kind == .structure { for f in d.fields { parts.append(try one(f, &r)) } }
    else { while true { let id = try r.varuint(); if id == 0 { break }; let s = try one(doc.schema.field(t, id), &r); if !s.isEmpty { parts.append(s) } } }
    return "{\(parts.joined(separator: " "))}"
  }
  public func dump(node i: Int, skip: Set<String> = []) throws -> String {
    try doc.message.withUnsafeBytes { raw in
      var r = Reader(raw.bindMemory(to: UInt8.self).baseAddress!, count: doc.nodes[i].upperBound, pos: doc.nodes[i].lowerBound)
      return try dump(doc.schema.index["NodeChange"]!, &r, skip) }
  }
}
