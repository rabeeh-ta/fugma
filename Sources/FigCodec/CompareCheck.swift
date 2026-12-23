import Foundation

/// For checking comparisons: designs are saved by newer and newer programs, whose format knows more fields than ours.
extension Versions {
  /// The same design as if a newer program had saved it: the format has one more kind of record in front, one more field, and every tenth record uses it.
  public static func newer(_ canvas: Data) throws -> Data {
    let d = try FigDocument(canvas: canvas), schema = d.schemaChunk, plain = try schema.prefix(4) == Data([0x28, 0xb5, 0x2f, 0xfd]) ? unzstd(schema) : inflateRaw(schema)
    // All numbers of record kinds move up by one.
    var w = Writer(); func number(_ v: Int) { w.uint(v < 0 ? ~v << 1 | 1 : v << 1) }
    w.uint(d.schema.defs.count + 1); w.string("Unheard"); w.d.append(Kind.message.rawValue); w.uint(1); w.string("of"); number(-6); w.d.append(0); w.uint(1)
    for x in d.schema.defs { let extra = x.name == "NodeChange"; w.string(x.name); w.d.append(x.kind.rawValue); w.uint(x.fields.count + (extra ? 1 : 0))
      for f in x.fields { w.string(f.name); number(f.type < 0 ? f.type : f.type + 1); w.d.append(f.isArray ? 1 : 0); w.uint(f.id) }
      if extra { w.string("neverSeenBefore"); number(-6); w.d.append(0); w.uint(x.byID.count) } }
    guard w.d.count > plain.count else { throw FigError.badSchema("test") }
    func file(_ schema: Data, _ message: Data) -> Data { var o = Data("fig-kiwi".utf8); func put(_ v: Int) { for s in 0..<4 { o.append(UInt8(truncatingIfNeeded: v >> (8 * s))) } }; put(Int(d.version)); put(schema.count); o.append(schema); put(message.count); o.append(message); return o }
    let head = try zstd(w.d), n = try FigDocument(canvas: file(head, zstd(d.message))), s = try Scene(n); var note = Writer(); note.string("new")
    for i in stride(from: 0, to: n.nodes.count, by: 10) { n.edits[i] = try s.rewrite("NodeChange", n.bytes(i), ["neverSeenBefore": note.d]) }
    return try file(head, zstd(n.encodeMessage()))
  }
}
