import Foundation
import CoreGraphics

/// Reading a document without opening it up: layers are looked at one at a time and nothing is kept afterwards.
extension Scene {
  public static func name(_ g: GUID) -> String { "\(g >> 32):\(g & 0xffffffff)" }
  public static func guid(_ s: some StringProtocol) -> GUID? {
    let q = s.split(separator: ":", omittingEmptySubsequences: false); guard q.count == 2, let a = UInt32(q[0]), let b = UInt32(q[1]) else { return nil }
    return GUID(a) << 32 | GUID(b)
  }
  /// Runs `f`, then forgets every layer it decoded, so a long read cannot fill memory.
  public func passing<T>(_ f: () throws -> T) rethrows -> T { let c = cache, t = tables; defer { cache = c; tables = t }; return try f() }

  public func isGone(_ i: Int) -> Bool { doc.edits[i]?.isEmpty ?? false }
  public func position(_ g: GUID) -> Int? { byGUID[g].flatMap { isGone($0) ? nil : $0 } }
  // The columns answer these without reading any names, which matters when walking a whole file.
  func inFile(_ i: Int) -> Bool { i < doc.columns.guid.count }
  public func guid(of i: Int) -> GUID { inFile(i) ? doc.columns.guid[i] : heads[i].guid }
  public func inside(_ i: Int) -> [Int] { (kids[guid(of: i)] ?? []).map { Int($0) } }
  /// nil for the document itself: it names no parent, which reads as its own number, and a walk up from a layer would never end.
  public func parent(_ i: Int) -> Int? { let p = byGUID[inFile(i) ? newParent[i] ?? doc.columns.parent[i] : heads[i].parent]; return p == i ? nil : p }
  func parentID(_ i: Int) -> GUID { inFile(i) ? newParent[i] ?? doc.columns.parent[i] : heads[i].parent }
  func kindNumber(_ i: Int) -> Int { inFile(i) ? (newType.isEmpty ? nil : newType[i]) ?? Int(doc.columns.type[i]) : heads[i].type }
  public func kind(_ i: Int) -> String { typeNames[kindNumber(i)] ?? "UNKNOWN" }
  /// The name as it is now, including a rename that is not exported yet.
  public func title(_ i: Int) -> String { doc.edits[i] == nil ? heads[i].name : (try? fields(i, ["name"]))?["name"] as? String ?? heads[i].name }
  /// The layers from `i` up to its page, and which page that is. nil for anything not on a visible page.
  public func climb(_ i: Int) -> (chain: [Int], page: Int)? {
    var c = [i], k = i
    while let p = parent(k), c.count < 200 { if let n = pages.firstIndex(of: k) { return (c, n) }; if isGone(k) { return nil }; c.append(p); k = p }
    return pages.firstIndex(of: k).map { (c, $0) }
  }

  func record<T>(_ i: Int, _ f: (inout Reader) throws -> T) throws -> T {
    if let e = doc.edits[i] { return try e.withUnsafeBytes { raw in guard let b = raw.bindMemory(to: UInt8.self).baseAddress else { throw FigError.truncated }; var r = Reader(b, count: raw.count); return try f(&r) } }
    let at = doc.nodes[i]
    return try doc.message.withUnsafeBytes { raw in var r = Reader(raw.bindMemory(to: UInt8.self).baseAddress!, count: at.upperBound, pos: at.lowerBound); return try f(&r) }
  }
  /// The named fields of one record as plain values: numbers, text, true or false, lists and dictionaries. Ids read "1:2".
  public func fields(_ i: Int, _ wanted: Set<String>) throws -> [String: Any] {
    let def = doc.schema.index["NodeChange"]!; var out: [String: Any] = [:]
    try record(i) { r in while true { let id = try r.varuint(); if id == 0 { return }
      let f = try doc.schema.field(def, id); if wanted.contains(f.name) { out[f.name] = try plain(f, &r) } else { try doc.schema.skip(f, &r) } } }
    return out
  }
  func value(_ f: Field, _ r: inout Reader) throws -> Any { try plain(f, &r) }
  private func plain(_ f: Field, _ r: inout Reader) throws -> Any {
    guard f.isArray else { return try plain(f.type, &r) }
    let n = try r.varuint(); if f.type == -2 { try r.advance(n); return "\(n) bytes" }
    var o: [Any] = []; for _ in 0..<n { o.append(try plain(f.type, &r)) }; return o
  }
  private func plain(_ t: Int, _ r: inout Reader) throws -> Any {
    switch t {
    case -1: return try r.byte() != 0
    case -2: return Int(try r.byte())
    case -3: return try r.varint()
    case -4: return try r.varuint()
    case -5: let v = Double(try r.float()); return v.isFinite ? v : 0
    case -6: return try r.string()
    case -7, -8: try doc.schema.skipOne(t, &r); return 0
    default: break }
    let d = doc.schema.defs[t]
    if d.kind == .enumeration { let v = try r.varuint(); return d.fields.first { $0.id == v }?.name ?? "\(v)" }
    if d.name == "GUID" { return Self.name(try r.guid()) }
    var o: [String: Any] = [:]
    if d.kind == .structure { for f in d.fields { o[f.name] = try plain(f, &r) } }
    else { while true { let id = try r.varuint(); if id == 0 { break }; let f = try doc.schema.field(t, id); o[f.name] = try plain(f, &r) } }
    return o
  }

  private static let inspectedText: Set<String> = ["textData", "symbolData", "symbolOverrides", "componentPropAssignments", "varValue", "value", "textDataValue", "textValue", "characters"]
  /// Text written on this layer: its own, or what an instance changes inside its component.
  public func words(_ i: Int) -> [String] {
    var out: [String] = []
    func go(_ def: Int, _ r: inout Reader) throws {
      while true { let id = try r.varuint(); if id == 0 { return }
        let f = try doc.schema.field(def, id)
        guard Self.inspectedText.contains(f.name) else { try doc.schema.skip(f, &r); continue }
        if f.type == -6, !f.isArray { let s = try r.string(); if !s.isEmpty, !out.contains(s) { out.append(s) }; continue }
        guard f.type >= 0, doc.schema.defs[f.type].kind == .message else { try doc.schema.skip(f, &r); continue }
        if f.isArray { for _ in 0..<(try r.varuint()) { try go(f.type, &r) } } else { try go(f.type, &r) } }
    }
    try? record(i) { try go(doc.schema.index["NodeChange"]!, &$0) }; return out
  }

  /// One layer built on its own, with where its parent sits on the page. Layers inside an instance have ids like "I1:2;3:4".
  public struct Found { public let root: Node, node: Node, up: CGAffineTransform, page: Int
    public var place: CGAffineTransform { node === root ? (node.p.transform ?? .identity).concatenating(up) : node.toPage.concatenating(up) }
    public var box: CGRect { CGRect(origin: .zero, size: node.p.size ?? .zero).applying(place) } }
  public func lookUp(_ id: String) throws -> Found? {
    let steps = id.hasPrefix("I") ? id.dropFirst().split(separator: ";", omittingEmptySubsequences: false) : [Substring(id)]
    guard let g = Self.guid(steps[0]), let i = position(g), let (chain, page) = climb(i), steps.count == 1 || kind(i) == "INSTANCE" else { return nil }
    var up = CGAffineTransform.identity; for k in chain.dropFirst() { if let t = try load(k).transform { up = up.concatenating(t) } }
    let root = i == pages[page] ? try self.page(page) : try layer(i); var n = root
    for s in steps.dropFirst() {
      guard let want = Self.guid(s) else { return nil }
      var next: Node?, queue = n.children, k = 0
      while k < queue.count, k < 20_000 { let q = queue[k]; k += 1; if guid(of: q.index) == want { next = q; break }; if q.p.type != "INSTANCE" { queue += q.children } }
      guard let found = next else { return nil }; n = found
    }
    return Found(root: root, node: n, up: up, page: page)
  }
  public func id(_ n: Node) -> String {
    let own = Self.name(guid(of: n.index)); guard n.insideInstance else { return own }
    var steps = [own], k = n.parent; while let q = k { if q.p.type == "INSTANCE" { steps.append(Self.name(guid(of: q.index))) }; if !q.insideInstance { break }; k = q.parent }
    return "I" + steps.reversed().joined(separator: ";")
  }
  /// Layers of one record type anywhere in the document, in stored order.
  public func all(_ type: String) -> [Int] { guard let t = typeNames.first(where: { $0.value == type })?.key else { return [] }; return (0..<heads.count).filter { kindNumber($0) == t && !isGone($0) } }
  /// Shared styles are kept with the variables, on a page that is never shown.
  public func styleRecords() -> [Int] { all("CANVAS").filter { !pages.contains($0) }.flatMap(inside).filter { !["VARIABLE", "VARIABLE_SET"].contains(kind($0)) && !isGone($0) } }
  /// A layer's own values, before anything an instance changes.
  public func look(_ i: Int) throws -> Props { try load(i) }
  public func total() -> Int { heads.count }
}

/// Draws a layer by itself in strips, so nothing else waits long for the document.
public final class StripPicture {
  private let painter: Painter, node: Node, c: CGContext, box: CGRect, scale: CGFloat; private var y = 0, held: Painter.Decoded = [:], missing = Set<Painter.ImageRequest>()
  public let width: Int, height: Int
  /// `up` places the layer's parent, so a turned parent turns the picture as it does on the page.
  public init?(_ p: Painter, _ f: Scene.Found, scale s: CGFloat) {
    p.wear(p.scene.profile); let isPage = f.node.p.type == "CANVAS", b = isPage ? Painter.bounds(f.node) : f.node.pageFrame
    let w = Int((b.width * s).rounded(.up)), h = Int((b.height * s).rounded(.up))
    guard !b.isNull, w > 0, h > 0, w <= 4100, h <= 4100, let c = CGContext(data: nil, width: w, height: h, bitsPerComponent: 8, bytesPerRow: 0, space: p.space, bitmapInfo: CGImageAlphaInfo.premultipliedFirst.rawValue | CGBitmapInfo.byteOrder32Little.rawValue) else { return nil }
    painter = p; node = f.node; box = b; scale = s; width = w; height = h; self.c = c
    if isPage { c.setFillColor(CGColor(gray: 0.9, alpha: 1)); c.fill(CGRect(x: 0, y: 0, width: w, height: h)) }
  }
  /// Decodes the images the last strip lacked. Needs no access to the document, so the person can go on meanwhile.
  public func fetch() { guard !missing.isEmpty else { return }; held.merge(painter.decode(missing)) { $1 }; missing = [] }
  /// Draws the next strip, or the same one again when it lacked images: call `fetch` in between. False when the picture is finished.
  public func step(_ rows: Int = 96) -> Bool {
    let n = min(rows, height - y); guard n > 0 else { return false }; let strip = CGRect(x: 0, y: height - y - n, width: width, height: n), outer = painter.job
    painter.job = Painter.Job(held: held, hurry: true, root: node); defer { painter.job = outer }
    let kept = painter.stores.allPaths; defer { painter.stores.allPaths = kept }
    c.saveGState(); c.clip(to: strip)
    c.translateBy(x: 0, y: CGFloat(height)); c.scaleBy(x: scale, y: -scale); c.translateBy(x: -box.minX, y: -box.minY)
    if let up = node.parent?.toPage { c.concatenate(up) }
    painter.draw(node, c); c.restoreGState(); held.merge(painter.job.held) { $1 }; missing = painter.job.missing
    if !missing.isEmpty { c.clear(strip); if node.p.type == "CANVAS" { c.setFillColor(CGColor(gray: 0.9, alpha: 1)); c.fill(strip) }; return true }
    y += n; return y < height
  }
  public func png() -> Data? { c.makeImage().flatMap(Painter.png) }
}
