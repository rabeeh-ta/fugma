import Foundation

/// When a layer was changed last. Files say it in `editInfo`: seconds since 1970, beside who did it. Layers without one say nothing.
extension Scene {
  /// nil when the file doesn't say and nothing was changed here. In a copy the layers belong to the component, so only the copy itself has a time.
  public func edited(_ n: Node) -> Date? {
    guard !n.insideInstance else { return nil }; var out = written(edited: n.index)
    // Something in it that was changed since the file was opened counts for it too.
    if !doc.touched.isEmpty { var steps = 0; for (i, t) in doc.touched where doc.edits[i] != nil && t > out ?? 0 && steps < 50_000 { var k: Int? = i, up = 0; while let q = k, q != n.index, up < 200 { k = parent(q); up += 1; steps += 1 }; if k == n.index { out = t } } }
    return out.map { Date(timeIntervalSince1970: TimeInterval($0)) } }
  private func written(edited i: Int) -> UInt32? {
    guard knows("NodeChange", "editInfo"), let d = (try? own(i))?["editInfo"], let v = (try? fields("EditInfo", d))?["lastEditedAt"], let s = try? read(v, { try $0.varuint() }), (1_000_000_000...4_000_000_000).contains(s) else { return nil }; return UInt32(s) }

  /// What is written out: a layer that was changed here and says when it was last edited says the time of that change. All others stay as they are.
  func stamped(_ c: FigDocument.Changes) throws -> FigDocument.Changes {
    guard knows("NodeChange", "editInfo"), !c.touched.isEmpty else { return c }; let n = doc.nodes.count; var edits = c.edits, any = false
    for (i, t) in c.touched where i < n { guard let d = c.edits[i], !d.isEmpty, let e = try fields("NodeChange", d)["editInfo"], try fields("EditInfo", e)["lastEditedAt"] != nil, d != doc.message.subdata(in: doc.nodes[i]) else { continue }
      edits[i] = try rewrite("NodeChange", d, ["editInfo": rewrite("EditInfo", e, ["lastEditedAt": encoded(Int(t))])]); any = true }
    return any ? FigDocument.Changes(edits: edits, added: c.added, blobs: c.blobs, touched: c.touched) : c }

  /// For tests: writes the time on a layer the way files have it.
  public func plant(edited n: Node, at t: Int) throws -> Step { try step { s in note(n, s); try patch(n.index, ["editInfo": rewrite("EditInfo", Data([0]), ["userId": encoded(text: "1"), "lastEditedAt": encoded(t), "createdAt": encoded(t - 100)])]) } }
  /// The bytes of a layer's record as they are in the file.
  public func record(_ n: Node) -> Data { Data(doc.bytes(n.index)) }
}
