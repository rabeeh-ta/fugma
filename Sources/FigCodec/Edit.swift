import Foundation
import CoreGraphics

public enum Edit { case move(CGPoint), resize(CGSize), opacity(CGFloat), visible(Bool), rename(String), fill([CGFloat])
  case transform(CGAffineTransform), radius(CGFloat), strokeWeight(CGFloat), paint(PaintList, PaintChange), effect(EffectChange), line(LineChange), flow(FlowChange), shape(ShapeChange), look(LookChange) }
public enum PaintList: String { case fills = "fillPaints", strokes = "strokePaints" }
public enum PaintChange { case add, remove(Int), color(Int, [CGFloat]), opacity(Int, CGFloat), visible(Int, Bool)
  /// Another kind of paint, the colours along a gradient, and where the gradient runs.
  case kind(Int, Int), stops(Int, [([CGFloat], CGFloat)]), transform(Int, CGAffineTransform)
  /// Lets a variable decide a colour, or one of the colours along a gradient. nil lets go of it.
  case follow(Int, GUID?), followStop(Int, Int, GUID?)
  /// How it mixes with what is under it, see `Blend`, and the settings of a repeated layer.
  case blend(Int, Int), pattern(Int, PatternChange)
  /// Paints as they are written in the file, put in at a place, and paints moved to before another one.
  case insert(Int, [Data]), move([Int], Int) }
public struct Snapshot { let bytes: Data?; let cached: Props?; let shown: Props; let home: Int; let host: Node? }

struct Writer {
  var d = Data()
  mutating func uint(_ v: Int) { var n = v; repeat { let b = UInt8(n & 127); n >>= 7; d.append(n > 0 ? b | 128 : b) } while n > 0 }
  mutating func float(_ v: CGFloat) {
    let b = Float(v).bitPattern, r = b >> 23 | b << 9
    if r & 255 == 0 { d.append(0) } else { for s in 0..<4 { d.append(UInt8(truncatingIfNeeded: r >> (8 * UInt32(s)))) } }
  }
  mutating func string(_ s: String) { d.append(contentsOf: s.utf8.filter { $0 != 0 }); d.append(0) }
}

extension Scene {
  func fieldID(_ def: String, _ name: String) throws -> Int {
    guard let i = doc.schema.index[def], let f = doc.schema.defs[i].id(name) else { throw FigError.badSchema(name) }
    return f
  }
  /// Copies one message, replacing or removing only the named fields.
  func rewrite(_ type: String, _ src: Data, _ changes: [String: Data?]) throws -> Data {
    guard let def = doc.schema.index[type] else { throw FigError.badSchema(type) }
    return try src.withUnsafeBytes { try spliced(def, $0, changes) }
  }
  /// The message in `src` without the fields in `changes`, and then their new values in order of their names.
  func spliced(_ def: Int, _ src: UnsafeRawBufferPointer, _ changes: [String: Data?]) throws -> Data {
    guard let base = src.bindMemory(to: UInt8.self).baseAddress else { throw FigError.truncated }
    let d = doc.schema.defs[def], plan = doc.schema.plan; guard d.kind == .message else { throw FigError.unknownField(d.name, 0) }
    var gone: [Int] = [], new: [(name: String, id: Int, v: Data)] = [], size = 1
    for (name, v) in changes { let i = d.id(name); if let i { gone.append(i) }; if let v { guard let i else { throw FigError.badSchema(name) }; new.append((name, i, v)); size += v.count + 5 } }
    if new.count > 1 { new.sort { $0.name < $1.name } }
    // Neighbours that stay are copied in one go.
    var keep: [(at: Int, count: Int)] = [], from = 0, r = Reader(base, count: src.count)
    while true { let s = r.pos, id = try r.varuint(); if id == 0 { if s > from { keep.append((from, s - from)); size += s - from }; break }
      try r.skip(plan, plan.op(def, id)); if gone.contains(id) { if s > from { keep.append((from, s - from)); size += s - from }; from = r.pos } }
    return withUnsafeTemporaryAllocation(byteCount: size, alignment: 1) { out in
      let p = out.baseAddress!; var n = 0
      for k in keep { memcpy(p + n, base + k.at, k.count); n += k.count }
      for f in new { var i = f.id; repeat { let b = UInt8(i & 127); i >>= 7; p.storeBytes(of: i > 0 ? b | 128 : b, toByteOffset: n, as: UInt8.self); n += 1 } while i > 0
        f.v.withUnsafeBytes { if let q = $0.baseAddress { memcpy(p + n, q, $0.count) } }; n += f.v.count }
      p.storeBytes(of: 0, toByteOffset: n, as: UInt8.self); return Data(bytes: p, count: n + 1) }
  }
  func rawPaints(_ i: Int, _ list: PaintList) throws -> [Data] {
    let src = doc.edits[i] ?? doc.message.subdata(in: doc.nodes[i]), pd = doc.schema.index["Paint"]!, nd = doc.schema.index["NodeChange"]!
    var out: [Data] = []
    try src.withUnsafeBytes { raw in
      let base = raw.bindMemory(to: UInt8.self).baseAddress!; var r = Reader(base, count: raw.count)
      while true { let id = try r.varuint(); if id == 0 { break }
        let f = try doc.schema.field(nd, id)
        if f.name == list.rawValue { for _ in 0..<(try r.varuint()) { let s = r.pos; try doc.schema.skipOne(pd, &r); out.append(Data(bytes: base + s, count: r.pos - s)) } } else { try doc.schema.skip(f, &r) } }
    }
    return out
  }
  /// Rewrites only the named fields of one node. Everything else is copied byte for byte. nil removes a field.
  func patch(_ i: Int, _ changes: [String: Data?]) throws {
    // The step that is being made hears of it too: what isn't noted stays changed after undo.
    if let r = making ?? recorder { note(i, r) }
    let changes = try changes.keys.contains(where: Self.maps.contains) ? lean(changes, own(i)) : changes, def = doc.schema.index["NodeChange"]!; var d: Data, put = changes
    // A layer without fills, strokes, effects or dashes just doesn't have the field: in real files no record holds an empty list. Only among the changes of an instance does one say that there are none.
    // A main component says it too: where it says nothing about its paint, its instances show what their own records had last.
    let main = kind(i) == "SYMBOL"; for (k, v) in changes where v == Data([0]) && Self.lists.contains(k) && !(main && k.hasSuffix("Paints")) { put.updateValue(nil, forKey: k) }
    if let e = doc.edits[i] { d = try e.withUnsafeBytes { try spliced(def, $0, put) } }
    else { let n = doc.nodes[i]; d = try doc.message.withUnsafeBytes { try spliced(def, UnsafeRawBufferPointer(rebasing: $0[n]), put) } }
    d = try alsoOwn(i, d, changes)
    let fresh: Props = try d.withUnsafeBytes { var q = Reader($0.bindMemory(to: UInt8.self).baseAddress!, count: $0.count); return try props(&q, d) }
    doc.edits[i] = d; cache[i] = fresh; tables[i] = nil; reshaped[i] = nil
  }
  @discardableResult public func edit(_ n: Node, _ e: Edit) throws -> Snapshot {
    if n.insideInstance, n.p.type == "LINE" {
      switch e { case .resize: throw Refusal.instance
      case .line(let c): if let r = recorder { note(n, r) }; let old = state(n); try change(lineInside: n, c); return old
      case .strokeWeight(let v): if let r = recorder { note(n, r) }; let old = state(n); try change(lineInside: n, weight: v); return old
      default: break } }
    switch e { case .opacity, .rename, .fill, .paint(.fills, _): break; default: if n.inScaledSlot { throw Refusal.slotted } }
    if n.isSlice { switch e { case .fill, .paint, .effect, .radius: throw Refusal(message: "A slice has no color, stroke or effects of its own"); default: break } }
    if case .resize = e { try offPath(n) }
    if let r = recorder { note(n, r) }
    let old = state(n)
    if try shaped(n, e) { if let h = old.host { try renew(h) }; n.dirty(); return old }     // or the canvas keeps the picture it has
    var w = Writer()
    switch e {
    case .move(let o):
      var t = n.p.transform ?? .identity; t.tx = o.x; t.ty = o.y
      for v in [t.a, t.c, t.tx, t.b, t.d, t.ty] { w.float(v) }
      try put(n, ["transform": w.d]); n.p.transform = t
    case .resize(let s):
      if n.p.type == "LINE" { w.float(max(s.width, 0)); w.float(0); try patch(n.index, ["size": w.d]); n.p.size = CGSize(width: max(s.width, 0), height: 0); try redraw(line: n); break }
      let thin = Self.thinnest(n), z = CGSize(width: max(s.width, thin), height: max(s.height, thin)); w.float(z.width); w.float(z.height)
      try put(n, ["size": w.d, "fillGeometry": nil as Data?, "strokeGeometry": nil as Data?])
      n.p.size = z; n.p.fillGeo = nil; n.p.strokeGeo = nil
    case .effect(let c): try change(n, c)
    case .line(let c): try change(n, c)
    case .opacity(let v): w.float(min(max(v, 0), 1)); try put(n, ["opacity": w.d]); n.p.opacity = min(max(v, 0), 1)
    case .visible(let v): w.d.append(v ? 1 : 0); try put(n, ["visible": w.d]); n.p.visible = v
    case .rename(let s): w.string(s); var ch = ["name": w.d]
      // A text with a name of its own isn't named after its words any more.
      if n.isWords, !n.insideInstance, let a = try own(n.index)["autoRename"], a != Data([0]) { ch["autoRename"] = Data([0]) }
      try put(n, ch); n.p.name = s
    case .transform(let t):
      for v in [t.a, t.c, t.tx, t.b, t.d, t.ty] { w.float(v) }
      try put(n, ["transform": w.d]); n.p.transform = t
    case .radius(let v):
      let r = max(v, 0); w.float(r); var ch: [String: Data?] = ["cornerRadius": w.d, "fillGeometry": nil as Data?, "strokeGeometry": nil as Data?]
      for k in ["TopLeft", "TopRight", "BottomLeft", "BottomRight"] { ch["rectangle\(k)CornerRadius"] = .some(w.d) }
      ch["rectangleCornerRadiiIndependent"] = .some(Data([0]))
      try put(n, ch); n.p.radii = [r, r, r, r]; n.p.fillGeo = nil; n.p.strokeGeo = nil
    case .strokeWeight(let v):
      let r = max(v, 0); w.float(r)
      try put(n, ["strokeWeight": w.d, "borderStrokeWeightsIndependent": Data([0]), "fillGeometry": nil as Data?, "strokeGeometry": nil as Data?])
      n.p.strokeWeight = r; n.p.sided = false; n.p.fillGeo = nil; n.p.strokeGeo = nil; try centre(n)
      if n.p.type == "LINE" { try redraw(line: n) }
    case .paint(let list, let change):
      var raw = try rawPaints(n, list)
      func edit(_ i: Int, _ ch: [String: Data?]) throws { guard raw.indices.contains(i) else { throw FigError.truncated }; raw[i] = try rewrite("Paint", raw[i], ch) }
      switch change {
      case .add:
        // White on a frame: "Click the plus in the Fill section to add a #FFFFFF fill": https://help.figma.com/hc/en-us/articles/39989625366423
        let gray: CGFloat = ["FRAME", "SYMBOL", "INSTANCE"].contains(n.p.type ?? "") ? 1 : 0.85
        var c = Writer(), o = Writer(); for v: CGFloat in list == .fills ? [gray, gray, gray, 1] : [0, 0, 0, 1] { c.float(v) }; o.float(1)
        raw.append(try rewrite("Paint", Data([0]), ["type": Data([0]), "color": c.d, "opacity": o.d, "visible": Data([1]), "blendMode": Data([1])]))
      case .remove(let i): guard raw.indices.contains(i) else { throw FigError.truncated }; raw.remove(at: i)
      case .insert(let i, let l): raw.insert(contentsOf: l, at: min(max(i, 0), raw.count))
      case .move(let l, let to): raw.shift(l, to: to)
      case .color(let i, let v): var c = Writer(); for x in [v[0], v[1], v[2], 1] { c.float(x) }; try edit(i, ["color": c.d, "colorVar": nil as Data?, "authoredColor": nil as Data?])
      case .opacity(let i, let v): var o = Writer(); o.float(min(max(v, 0), 1)); try edit(i, ["opacity": o.d, "authoredColor": nil as Data?])
      case .visible(let i, let v): try edit(i, ["visible": Data([v ? 1 : 0])])
      case .blend(let i, let v): try edit(i, ["blendMode": encoded(min(max(v, 1), 18))])
      case .pattern(let i, let c): let shown = (list == .fills ? n.p.fills : n.p.strokes) ?? []; guard shown.indices.contains(i) else { throw FigError.truncated }; try edit(i, woven(shown[i], c, n).filter { knows("Paint", $0.key) })
      case .follow(let i, let g), .followStop(let i, _, let g):
        let shown = (list == .fills ? n.p.fills : n.p.strokes) ?? []; guard shown.indices.contains(i), raw.indices.contains(i) else { throw FigError.truncated }
        if case .followStop(_, let k, _) = change { try edit(i, tinted(stop: k, g, raw[i], shown[i], n).filter { knows("Paint", $0.key) }) } else { try edit(i, tinted(g, shown[i], n)) }
      case .kind(let i, _), .stops(let i, _), .transform(let i, _):
        let shown = (list == .fills ? n.p.fills : n.p.strokes) ?? []; guard shown.indices.contains(i), raw.indices.contains(i) else { throw FigError.truncated }
        try edit(i, gradient(raw[i], shown[i], change).filter { (try? fieldID("Paint", $0.key)) != nil }) }
      w.uint(raw.count); for q in raw { w.d.append(q) }
      var ch: [String: Data?] = [list.rawValue: w.d, list == .fills ? "styleIdForFill" : "styleIdForStrokeFill": nil as Data?]
      let isBox = Painter.boxes.contains(n.p.type ?? "")
      if list == .strokes, isBox { ch["fillGeometry"] = .some(nil as Data?); ch["strokeGeometry"] = .some(nil as Data?) }
      try put(n, ch)
      if list == .fills { n.p.fills = shownPaints(n, .fills) ?? []; n.p.fillStyle = nil }
      else { n.p.strokes = shownPaints(n, .strokes) ?? []; n.p.strokeStyle = nil; if isBox { n.p.fillGeo = nil; n.p.strokeGeo = nil } }
      if n.isShape, (list == .fills ? n.p.fillGeo : n.p.strokeGeo)?.isEmpty ?? true { if n.insideInstance { try redraw(inside: n) } else { try redraw(shape: n) } }
    case .flow(let c): try setFlow(n, c)
    case .shape: break
    case .look(let c): try change(n, c)
    case .fill(let c):
      // Replace the first solid paint, or add one, keeping any other paints as they were.
      var paints = try rawPaints(n, .fills)
      let at = (n.p.fills ?? []).firstIndex { $0.type == 0 }
      let old = at.map { n.p.fills![$0] } ?? Paint()
      var p = Writer()
      p.uint(try fieldID("Paint", "type")); p.uint(0)
      p.uint(try fieldID("Paint", "color")); for v in [c[0], c[1], c[2], 1] { p.float(v) }
      p.uint(try fieldID("Paint", "opacity")); p.float(old.opacity)
      p.uint(try fieldID("Paint", "visible")); p.d.append(1)
      p.uint(try fieldID("Paint", "blendMode")); p.uint(old.blend); p.uint(0)
      if let at, at < paints.count { paints[at] = p.d } else { paints.append(p.d) }
      w.uint(paints.count); for q in paints { w.d.append(q) }
      try put(n, ["fillPaints": w.d, "styleIdForFill": nil as Data?])
      n.p.fills = shownPaints(n, .fills); n.p.fillStyle = nil; if n.isShape, n.p.fillGeo?.isEmpty ?? true { if n.insideInstance { try redraw(inside: n) } else { try redraw(shape: n) } }
    }
    if let h = old.host { try renew(h) }; n.dirty(); return old
  }
  public func state(_ n: Node) -> Snapshot { let h = n.insideInstance ? n.outer : nil, i = h?.index ?? n.index; return Snapshot(bytes: doc.edits[i], cached: cache[i], shown: n.p, home: i, host: h) }
  public func restore(_ n: Node, _ s: Snapshot) { dropTrials(); doc.edits[s.home] = s.bytes; cache[s.home] = s.cached; tables[s.home] = nil; reshaped[s.home] = nil; n.p = s.shown; n.dirty(); if let h = s.host { try? renew(h) } }

  /// Writes a complete new .fig. Images are copied from the source archive unchanged.
  /// `cover` is the small picture file lists show. It is used only for designs started here; other files keep theirs.
  public func export(from src: Archive, to place: URL, changes: FigDocument.Changes? = nil, cover: Data? = nil) throws {
    let url = place.resolvingSymlinksInPath()     // the file itself, not a link to it
    // Moving a file into the place of a folder would take the folder away with everything in it.
    var folder: ObjCBool = false; if FileManager.default.fileExists(atPath: url.path, isDirectory: &folder), folder.boolValue { throw Refusal(message: "There is a folder with that name. Choose another name") }
    // Written piece by piece beside the target, then moved into place, so a large file never sits in memory or half finished.
    let fm = FileManager.default, dirURL = try fm.url(for: .itemReplacementDirectory, in: .userDomainMask, appropriateFor: url, create: true), temp = dirURL.appendingPathComponent("export.fig")
    defer { try? fm.removeItem(at: dirURL) }
    guard fm.createFile(atPath: temp.path, contents: nil) else { throw CocoaError(.fileWriteUnknown) }
    let file = try FileHandle(forWritingTo: temp); defer { try? file.close() }
    var written = 0, dir = Data(), count = 0; let own = src.own
    func send(_ d: Data) throws { try file.write(contentsOf: d); written += d.count }
    func put(_ d: inout Data, _ v: Int, _ n: Int) { for s in 0..<n { d.append(UInt8(truncatingIfNeeded: v >> (8 * s))) } }
    // Designs started here before they carried a picture get one now, or Figma would not open them.
    let bare = own && src.entries["thumbnail.png"] == nil, names = Array(src.entries.keys) + Array(src.added.keys) + (bare ? ["thumbnail.png"] : [])
    let order = names.sorted { ($0 == "canvas.fig" ? 0 : 1, $0) < ($1 == "canvas.fig" ? 0 : 1, $1) }
    // Pictures are read and summed on other cores while the layers are being packed.
    let ahead = Sums(src, order.filter { src.entries[$0]?.method == 0 && $0 != "canvas.fig" }); defer { ahead.stop() }
    for name in order {
      try autoreleasepool {
        let at = written, path = Data(name.utf8); var sum = Checksum(), size = 0
        func common(_ d: inout Data) { put(&d, 20, 2); put(&d, 0x800, 2); put(&d, 0, 2); put(&d, 0, 2); put(&d, 0x5C21, 2); put(&d, sum.value, 4); put(&d, size, 4); put(&d, size, 4); put(&d, path.count, 2); put(&d, 0, 2) }
        func head() -> Data { var h = Data(); put(&h, 0x04034b50, 4); common(&h); h.append(path); return h }
        if name == "canvas.fig" {
          // Its size and checksum are known only once it is written, so the header is filled in afterwards.
          try send(head()); let start = written; var first: Data?, rest = Checksum()
          let s = try doc.stream(tidied(restated(stamped(changes ?? doc.changes)))) { if first == nil { first = $0 } else { rest.add($0) }; try send($0) }; size = s.size
          var n = Data(); put(&n, s.length, 4); try file.seek(toOffset: UInt64(start + s.lengthAt)); try file.write(contentsOf: n)
          // The first piece is as it was before the length went in; everything after it has been summed on the way.
          var top = first ?? Data(); top.replaceSubrange(top.startIndex + s.lengthAt..<top.startIndex + s.lengthAt + 4, with: n); sum.add(top); sum.add(rest)
          try file.seek(toOffset: UInt64(at)); try file.write(contentsOf: head()); try file.seek(toOffset: UInt64(written))
        } else { let drawn = own && name == "thumbnail.png" ? cover : nil
          // A sum worked out ahead belongs to what the file had before. What is written anew gets its own, or other programs find the file damaged.
          let fresh = own && name == "meta.json" ? try Blank.note(url.deletingPathExtension().lastPathComponent) : drawn ?? (bare && name == "thumbnail.png" ? Blank.picture : nil)
          let body = try fresh ?? src.view(name) ?? Data(); size = body.count; if fresh == nil, let s = ahead.take(name), s.count == size { sum = s } else { sum.add(body) }; try send(head()); try send(body) }
        put(&dir, 0x02014b50, 4); put(&dir, 20, 2); common(&dir); put(&dir, 0, 2); put(&dir, 0, 2); put(&dir, 0, 2); put(&dir, 0, 4); put(&dir, at, 4); dir.append(path)
        count += 1
      }
    }
    let start = written; var out = dir
    put(&out, 0x06054b50, 4); put(&out, 0, 4); put(&out, count, 2); put(&out, count, 2); put(&out, dir.count, 4); put(&out, start, 4); put(&out, 0, 2)
    try send(out); try file.synchronize(); try file.close()
    if fm.fileExists(atPath: url.path) { _ = try fm.replaceItemAt(url, withItemAt: temp) } else { try fm.moveItem(at: temp, to: url) }
  }
}
extension Scene {
  /// A layer's box on its parent, without building its contents.
  public func frame(_ i: Int) throws -> CGRect { let p = try load(i); return p.visible == false ? .null : CGRect(origin: .zero, size: p.size ?? .zero).applying(p.transform ?? .identity) }
  /// Where on the page the last of these layers is. They go from the outermost one in, and none of them has to be built.
  public func frame(along way: [Int]) throws -> CGRect {
    guard let last = way.last else { return .null }; let own = CGRect(origin: .zero, size: try load(last).size ?? .zero); var t = CGAffineTransform.identity
    for i in way.reversed() { t = t.concatenating(try load(i).transform ?? .identity) }
    return own.applying(t) }
}
