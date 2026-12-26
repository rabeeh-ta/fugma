import Foundation
import CoreGraphics
import CryptoKit

/// What Figma puts on the clipboard when layers are copied there: a line of HTML with two comments in it. One says which file they are from.
/// The other holds the layers, written like the design in a .fig file, with the components they show on a hidden page.
/// What can be worked out isn't in it (outlines, letters, what copies show), and neither are pictures: only their names come along.
public final class FigmaClip {
  public let parcel: Parcel, copied: Scene.Copied, box: CGRect
  /// How many pictures didn't come along, the fonts that aren't on this Mac, and how many texts on a path have no letters or those of other words: where they go on the line isn't known.
  public let pictures: Int, fonts: [String], bare: Int
  private static func part(_ d: Data, _ name: String) -> Data? {
    guard let a = d.range(of: Data("(\(name))".utf8)), let b = d.range(of: Data("(/\(name))".utf8), in: a.upperBound..<d.endIndex) else { return nil }
    return Data(base64Encoded: d[a.upperBound..<b.lowerBound], options: .ignoreUnknownCharacters) }
  /// Whether some HTML was written by Figma. Only looks for its marks.
  public static func isOne(_ html: Data) -> Bool { html.range(of: Data("(figma)".utf8)) != nil && html.range(of: Data("(/figma)".utf8)) != nil }

  public init(_ html: Data) throws {
    let odd = Refusal(message: "What was copied in Figma can’t be read")
    guard let d = Self.part(html, "figma") else { throw odd }
    let about = Self.part(html, "figmeta").flatMap { try? JSONSerialization.jsonObject(with: $0) as? [String: Any] }
    let doc: FigDocument, s: Scene; do { doc = try FigDocument(canvas: d); s = try Scene(doc) } catch { throw odd }
    // The hidden page isn't among these.
    guard let at = try s.pages.indices.first(where: { try !s.page($0).children.isEmpty }) else { throw Refusal(message: "There are no layers in what was copied in Figma") }
    let a = Archive(); (fonts, bare) = try s.complete()
    // The layers as they were completed. They only know their page for as long as somebody holds it.
    let home = try s.page(at), l = home.children.filter { $0.p.size != nil }; defer { withExtendedLifetime((s, home)) {} }; guard !l.isEmpty else { throw Refusal(message: "There are no layers in what was copied in Figma") }
    copied = try s.copied(l); parcel = try s.parcel(copied, a); box = l.reduce(CGRect.null) { $0.union($1.pageFrame) }; pictures = parcel.absent.count
    parcel.marks = try Self.marks(s, parcel, about?["fileKey"] as? String ?? "")
  }

  /// Layers the way Figma puts them on the clipboard, so that they can be pasted there. `bare` leaves out what Figma leaves out: outlines, letters, and what copies show.
  /// `words`: what the layers say when all of them are texts, for apps that only take words.
  public static func html(_ c: Parcel, bare: Bool = false, words: String? = nil) throws -> Data {
    let said = (words ?? "").replacingOccurrences(of: "&", with: "&amp;").replacingOccurrences(of: "<", with: "&lt;").replacingOccurrences(of: ">", with: "&gt;").components(separatedBy: .newlines).joined(separator: "<br />")
    let doc = try FigDocument(canvas: Blank.canvas(page: "Page 1")), s = try Scene(doc), a = Archive(), page = try s.page(0); var made: [Node] = []
    _ = try s.recorded(a) { made = try s.paste(c, into: page, above: nil, a) { $0 }.1 }; guard !made.isEmpty else { throw Refusal(message: "Copy a layer first") }
    if bare { _ = try s.recorded { let drop = ["fillGeometry", "strokeGeometry", "derivedTextData", "derivedSymbolData"].filter { s.knows("NodeChange", $0) }
      for i in s.heads.indices where !s.isGone(i) { let f = try s.own(i), ch = Dictionary(uniqueKeysWithValues: drop.filter { f[$0] != nil }.map { ($0, nil as Data?) }); if !ch.isEmpty { try s.patch(i, ch) } } } }
    let id = Int.random(in: 1...0x7fffffff), here = encoded(guid: s.guid(of: s.pages[0])), nodes = made.map { encoded(guid: s.guid(of: $0.index)) }
    func word(_ type: String, _ name: String) throws -> Data { guard let d = doc.schema.index[type], let f = doc.schema.defs[d].fields.first(where: { $0.name == name }) else { throw FigError.badSchema(name) }; return encoded(f.id) }
    var w = Writer(); w.uint(id << 1); let whole = doc.encodeMessage()      // a signed number
    let region = try s.rewrite("ClipboardSelectionRegion", Data([0]), ["parent": here, "nodes": encoded(list: nodes), "pasteIsPartiallyOutsideEnclosingFrame": Data([0]), "focusType": try word("SelectionRegionFocusType", "NONE")])
    let body = try s.rewrite("Message", whole, ["pasteID": w.d, "pasteFileKey": encoded(text: ""), "pasteIsPartiallyOutsideEnclosingFrame": Data([0]), "pastePageId": here, "isCut": Data([0]), "pasteEditorType": try word("EditorType", "DESIGN"),
      "publishedAssetGuids": Data([0]), "clipboardSelectionRegions": encoded(list: [region]), "pasteAssetType": try word("PasteAssetType", "UNKNOWN")].filter { s.knows("Message", $0.key) }.mapValues { .some($0) })
    var out = Data("fig-kiwi".utf8); func put(_ d: Data) { for k in 0..<4 { out.append(UInt8(truncatingIfNeeded: d.count >> (8 * k))) }; out.append(d) }
    for k in 0..<4 { out.append(UInt8(truncatingIfNeeded: Int(doc.version) >> (8 * k))) }; put(doc.schemaChunk); put(try deflateRaw(body))
    let about = Data("{\"fileKey\":\"\",\"pasteID\":\(id),\"dataType\":\"scene\"}\n".utf8)
    return Data("<meta charset=\"utf-8\"><span data-metadata=\"<!--(figmeta)\(about.base64EncodedString())(/figmeta)-->\"></span><span data-buffer=\"<!--(figma)\(out.base64EncodedString())(/figma)-->\"></span><span style=\"white-space:pre-wrap;\">\(said)</span>".utf8) }

  /// A name for each component that stays the same while the component looks the same. So copying another layer that shows it doesn't bring it into a file a second time,
  /// and one that was changed in Figma in between comes along anew.
  private static func marks(_ s: Scene, _ c: Parcel, _ file: String) throws -> [GUID: UUID] {
    var out: [GUID: UUID] = [:], known: [Int: Data] = [:], open = Set<Int>()
    func digest(_ i: Int) throws -> Data {
      if let d = known[i] { return d }; guard open.insert(i).inserted else { return Data() }; defer { open.remove(i) }
      // Outlines have other numbers each time, so what they hold counts.
      let p = Packer(s); p.links = true; p.looks = { b in s.doc.blobRecord(b).map { Int(Insecure.SHA1.hash(data: $0).prefix(4).reduce(0) { $0 << 8 | UInt32($1) }) } ?? 0 }
      var h = SHA256(); h.update(data: Data(file.utf8)); for j in s.kind(i) == "SYMBOL" ? s.family(i) : [i] { h.update(data: try p.pack(s.steady(s.doc.bytes(j), s.heads[j]))) }
      for j in p.symbols where j != i { h.update(data: try digest(j)) }
      let d = Data(h.finalize()); known[i] = d; return d }
    for l in c.components { guard out[l.head.guid] == nil, let i = s.byGUID[l.head.guid], s.kind(i) == "SYMBOL" || s.byGUID[l.head.parent].map({ s.kind($0) }) == "CANVAS" else { continue }
      let b = Array(try digest(i).prefix(16)), u = UUID(uuid: (b[0], b[1], b[2], b[3], b[4], b[5], b[6], b[7], b[8], b[9], b[10], b[11], b[12], b[13], b[14], b[15]))
      for j in s.kind(i) == "SYMBOL" ? s.family(i) : [i] { out[s.guid(of: j)] = u } }
    return out }
}

extension Scene {
  /// Works out what Figma leaves out when it copies: letters, outlines, and what copies show in their own size and words. Gives the fonts that aren't on this Mac, and how many texts on a path are left without letters of their own.
  func complete() throws -> (fonts: [String], bare: Int) {
    let all = heads.indices.filter { !isGone($0) }, kinds = Dictionary(grouping: all) { kind($0) }; var gone: [String] = [], bald = 0
    func deep(_ i: Int) -> Int { var k = heads[i].parent, d = 0; while d < 512, let q = byGUID[k] { d += 1; k = heads[q].parent }; return d }
    func bare(_ i: Int) throws -> Bool { let f = try own(i); return f["fillGeometry"] == nil && f["strokeGeometry"] == nil }
    _ = try recorded { let s = recorder!
      for i in kinds["TEXT"] ?? [] { for f in try complete(text: i) where !gone.contains(f) { gone.append(f) } }
      for i in kinds["TEXT_PATH"] ?? [] { let n = try layer(i); if n.p.glyphs?.isEmpty != false, n.p.text?.isEmpty == false { bald += 1 } }
      for i in kinds["INSTANCE"] ?? [] where try derived(own(i)).isEmpty { bald += try reworded(layer(i)) { $0.isPathText }.count }
      for k in ["VECTOR", "STAR", "REGULAR_POLYGON"] { for i in kinds[k] ?? [] where try bare(i) { try? redraw(shape: layer(i)) } }
      for i in kinds["LINE"] ?? [] where try own(i)["strokeGeometry"] == nil { let n = try layer(i); if n.p.strokes?.isEmpty == false { try? redraw(line: n) } }
      // A combined shape is made of what is in it, so the innermost come first.
      let mixed = try (kinds["BOOLEAN_OPERATION"] ?? []).filter(bare).sorted { deep($0) > deep($1) }; for i in mixed { try? redraw(shape: layer(i)) }
      var done = Set<Int>(), copies = false
      func settle(_ i: Int) throws { guard done.insert(i).inserted else { return }
        if let m = try component(of: layer(i)) { for j in family(m) where kind(j) == "INSTANCE" { try settle(j) } }
        if try complete(copy: i, s) { copies = true } }
      for i in kinds["INSTANCE"] ?? [] { try settle(i) }
      if copies { for i in mixed where family(i).contains(where: { kind($0) == "INSTANCE" }) { try? redraw(shape: layer(i)) } }
    }
    return (gone.sorted(), bald)
  }
  /// The letters of a text. Its box stays the one Figma worked out, unless the words really take another one here.
  private func complete(text i: Int) throws -> [String] {
    guard try own(i)["derivedTextData"] == nil else { return [] }
    let n = try layer(i), z = n.p.size ?? .zero, t = n.p.transform ?? .identity; guard let m = try? textModel(n), !m.text.isEmpty else { return [] }; let gone = m.missingFonts
    if gone.isEmpty { guard (try? write(n, m)) != nil else { return [] }; let now = n.p.size ?? .zero
      if now != z, abs(now.width - z.width) <= 1.5, abs(now.height - z.height) <= 1.5 { try patch(i, ["size": encoded(z.width, z.height), "transform": matrix(t)]) }
      return [] }
    // Without its font a text would be invisible. It is shown in another one, and keeps the name of its own.
    if let (q, l) = instead(m) { try patch(i, ["derivedTextData": finished(draft(q, l, fontFacts(q, nil)))]) }
    return gone }
  /// The same text in a font that is on every Mac.
  private func instead(_ m: TextModel) -> (TextModel, TextLayout)? {
    for f in ["Inter", "Helvetica Neue", "Helvetica"] { var q = m; try? restyle(&q, nil, .font(f, nil)); if q.missingFonts.isEmpty, let l = laid(q) { return (q, l) } }; return nil }
  /// The words of a text in a copy whose font isn't here. Or it would go on showing those of the component.
  private func stand(in t: Node) throws { let m = try textModel(worded(t)).enlarged(by: t.grown); guard !m.missingFonts.isEmpty, !m.text.isEmpty, let (q, l) = instead(m) else { return }; let at = try spot(t)
    let ch = try moved(t, m.box, l.size, m, finished(draft(q, l, fontFacts(q, nil)))); try relist(at.host.index) { _, b in try set(&b, at.path, ch) } }
  /// A copy in a copy that shows another component than the one it was made of. Picked by hand, it is as large as that one, unless somebody gave it a size.
  /// Picked through a property it keeps the room of the one it takes the place of, and what is in it fits itself to that. Real files show both.
  /// Whether what a copy shows still has the size and the place it has in the component. If not, a copy further in has fitted it already.
  func untouched(_ t: Node, _ k: CGFloat) -> Bool {
    t.children.allSatisfy { c in guard let r = try? load(c.index), let a = r.size, let b = c.p.size, let v = r.transform, let w = c.p.transform else { return true }; return [a.width * k - b.width, a.height * k - b.height, v.tx * k - w.tx, v.ty * k - w.ty].allSatisfy { abs($0) < 0.02 } } }
  private func resized(_ t: Node, _ s: Step) throws -> Bool {
    guard t.p.type == "INSTANCE", let now = component(of: t), let was = try load(t.index).symbol.flatMap({ byGUID[$0] }) else { return false }
    // The same component in another size than the layer has in the component around it: a change says so, or a variable.
    if was == now { guard t.insideInstance, (try load(now).stack ?? 0) == 0, let r = try load(t.index).size, let z = t.p.size else { return false }; return try fit(t, from: CGSize(width: r.width * t.enlargement, height: r.height * t.enlargement), to: z, s) }
    guard let a = try load(was).size, let b = try load(now).size, let z = t.p.size else { return false }
    let k = t.enlargement * (t.insideInstance ? t.p.factor ?? 1 : 1)
    if keepsRoom(t, now), t.nearest?.p.assigns?[linked(t, "OVERRIDDEN_SYMBOL_ID")!] != nil { return try untouched(t, k) && fit(t, from: CGSize(width: b.width * k, height: b.height * k), to: z, s) }
    let to = CGSize(width: abs(z.width - a.width * k) < 0.5 ? b.width * k : z.width, height: abs(z.height - a.height * k) < 0.5 ? b.height * k : z.height)
    guard abs(to.width - z.width) + abs(to.height - z.height) > 0.01 else { return false }; let at = try spot(t); try relist(at.host.index) { _, l in try set(&l, at.path, ["size": encoded(to.width, to.height)]) }; t.p.size = to; return true }
  /// What a copy shows, from its component, its own size and its own words. False when nothing had to be worked out.
  /// The texts in a copy that have words or a font of their own there.
  private func reworded(_ h: Node, _ which: (Node) -> Bool) throws -> [Node] {
    let l = below(h).filter(which); if l.isEmpty { return [] }
    let mine = Set(try overrides(own(h.index)).filter { e in try parts("NodeChange", e.data).contains { $0.name == "textData" || Self.textFields.contains($0.name) || $0.name == "styleIdForText" } }.map(\.path))
    return l.filter { t in linked(t, "TEXT_DATA").map { t.nearest?.p.assigns?[$0]?.text != nil } == true || (try? spot(t)).map { mine.contains($0.path) } == true } }
  private func complete(copy i: Int, _ s: Step) throws -> Bool {
    let f = try own(i); guard try derived(f).isEmpty else { return false }; let kept = fitsBare; fitsBare = false; defer { fitsBare = kept }
    var h = try layer(i); guard let main = component(of: h), let z = h.p.size, let one = try load(main).size else { return false }
    // One that was scaled shows its component that much larger. What it was made wider or higher by comes on top of that.
    let was = CGSize(width: one.width * (h.p.factor ?? 1), height: one.height * (h.p.factor ?? 1))
    var hit = false
    for t in try reworded(h, { $0.p.type == "TEXT" }) where (try? spot(t)) != nil { hit = true; if (try? relay(t)) != true { try? stand(in: t) } }
    let drawn = try own(i)["derivedSymbolData"]; try? reoutline(h); if try own(i)["derivedSymbolData"] != drawn { hit = true }
    for t in below(h) where t.p.type == "INSTANCE" { if (try? resized(t, s)) == true { hit = true } }
    // What is hidden, shown or swapped in it can move the rest too.
    let stirs = try h.p.assigns?.isEmpty == false || overrides(f).contains { e in try parts("NodeChange", e.data).contains { ["visible", "size", "componentPropAssignments", "overriddenSymbolID", "strokeWeight"].contains($0.name) || $0.name.hasPrefix("stack") } }
    let moved = abs(z.width - was.width) > 0.01 || abs(z.height - was.height) > 0.01; guard hit || stirs || moved else { return false }; h = try layer(i)
    func arrange(_ n: Node, _ w: CGFloat?, _ v: CGFloat?) { let flow = Reflow(self, s); flow.words = true; try? flow.arrange(n, w, v, touched: below(n)) }
    if h.arranges {
      // Layers placed by hand hold on to its sides, so they have to see it grow from the size of the component.
      if moved { try patch(i, ["size": encoded(was.width, was.height)]); h = try layer(i) }; arrange(h, z.width, z.height)
      if moved, let now = try load(i).size, abs(now.width - z.width) + abs(now.height - z.height) > 0.01 { try patch(i, ["size": encoded(z.width, z.height)]) }; return true }
    if moved { try patch(i, ["size": encoded(was.width, was.height)]); h = try layer(i); do { try resize(h, to: z, s) } catch { try patch(i, ["size": encoded(z.width, z.height)]) }; h = try layer(i) }
    var todo = h.children; while let k = todo.popLast() { if k.arranges { if hit || stirs, let q = k.p.size { arrange(k, k.hugs(0) ? nil : q.width, k.hugs(1) ? nil : q.height) } } else if k.hasChildren { todo += k.children } }
    return true }
}
