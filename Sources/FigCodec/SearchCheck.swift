import Foundation

/// A slow second opinion on `FileSearch`: reads every field of every layer through the schema, with none of its shortcuts.
extension Scene {
  private func strings(_ t: Int, _ r: inout Reader, _ path: String, _ out: inout [(String, String)]) throws {
    if t == -6 { out.append((path, try r.string())); return }
    if t < 0 { try doc.schema.skipOne(t, &r); return }
    let d = doc.schema.defs[t]
    if d.kind == .enumeration { _ = try r.varuint(); return }
    func field(_ f: Field) throws {
      if f.isArray { if f.type == -2 { try doc.schema.skip(f, &r) } else { for _ in 0..<(try r.varuint()) { try strings(f.type, &r, path + "/" + f.name, &out) } } }
      else { try strings(f.type, &r, path + "/" + f.name, &out) }
    }
    if d.kind == .structure { for f in d.fields { try field(f) }; return }
    while true { let id = try r.varuint(); if id == 0 { return }; guard let f = d.fields.first(where: { $0.id == id }) else { throw FigError.bad("field \(id)") }; try field(f) }
  }
  /// Matches per word, counted the way the search panel counts them.
  public func countSlowly(_ words: [String]) throws -> [Int] {
    var up: [GUID: Int] = [:]; for (i, h) in heads.enumerated() { up[h.guid] = i }
    let roots = Set(pages), low = words.map { $0.lowercased() }; var n = words.map { _ in 0 }
    for i in heads.indices where !roots.contains(i) {
      var k = i, on = false; for _ in 0..<4096 { guard let p = up[heads[k].parent] else { break }; if roots.contains(p) { on = true; break }; k = p }
      guard on else { continue }
      try autoreleasepool {
        var all: [(String, String)] = []
        try doc.message.withUnsafeBytes { raw in var r = Reader(raw.bindMemory(to: UInt8.self).baseAddress!, count: doc.nodes[i].upperBound, pos: doc.nodes[i].lowerBound); try strings(doc.schema.index["NodeChange"]!, &r, "", &all) }
        let type = typeNames[heads[i].type], name = all.first { $0.0 == "/name" }?.1.lowercased() ?? ""
        let kept = type == "TEXT" ? ["/textData/characters"] : type == "INSTANCE" ? ["/symbolData/symbolOverrides/textData/characters", "/componentPropAssignments/value/textValue/characters", "/componentPropAssignments/varValue/value/textDataValue/characters", "/componentPropAssignments/varValue/value/textValue"] : []
        let texts = all.filter { kept.contains($0.0) }.map { $0.1.lowercased() }
        for (k, w) in low.enumerated() { let a = texts.contains { $0.contains(w) }, b = name.contains(w); n[k] += type == "INSTANCE" ? (a ? 1 : 0) + (b ? 1 : 0) : a || b ? 1 : 0 }
      }
    }
    return n
  }
}
