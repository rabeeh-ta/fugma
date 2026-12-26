import Foundation
import CoreGraphics

/// What a shared style holds.
public enum StyleKind: Int, Sendable { case fill = 1, text = 3, effect = 4, grid = 6 }
/// The places on a layer where a shared style can go.
public enum StyleSlot: Int, CaseIterable, Sendable { case text, fill, stroke, effect, grid
  public var kind: StyleKind { self == .text ? .text : self == .effect ? .effect : self == .grid ? .grid : .fill }
  var link: String { ["styleIdForText", "styleIdForFill", "styleIdForStrokeFill", "styleIdForEffect", "styleIdForGrid"][rawValue] }
  var values: String { ["", "fillPaints", "strokePaints", "effects", "layoutGrids"][rawValue] } }
/// A style kept with the file and used by any number of layers. It is a record of its own on a page that files keep out of sight.
public struct SharedStyle {
  public let node: Int, id: GUID, kind: StyleKind, name: String, note: String
  /// A style that came along from another file has a key. It can be used here, but only changed there.
  let key: String?, version: String, order: String
  public var isOwn: Bool { key == nil }
  public var paints: [Paint] = [], effects: [Effect] = [], text = TextStyle(), grids: [LayoutGrid] = []
  /// "Folder/Sub/Name" is shown as a name in a folder.
  public var title: String { name.split(separator: "/").last.map { $0.trimmingCharacters(in: .whitespaces) } ?? name }
  public var folder: String { name.split(separator: "/").dropLast().map { $0.trimmingCharacters(in: .whitespaces) }.joined(separator: " / ") }
}
public enum StyleUse { case none, one(SharedStyle), lost }
public enum StyleChange { case name(String), note(String), paint(PaintChange), text(TextChange), effect(EffectChange), grid(GridChange)
  /// Takes over what a layer has now.
  case like(Node, StyleSlot) }

/// What the scene remembers about styles.
final class StyleShelf {
  /// Records of the file that are styles. Worked out once; ones made since are looked for among the new records.
  var first: [Int]?, byKey: [String: Int] = [:]
  var spreads: [StyleSpread] = [], looking: CGRect?, wake: (() -> Void)?
}

extension Scene {
  private func text(_ d: Data?) -> String { d.flatMap { try? read($0) { try $0.string() } } ?? "" }
  private func knows(_ f: String) -> Bool { (try? fieldID("NodeChange", f)) != nil }
  private func words(_ s: String) -> Data { var w = Writer(); w.string(s); return w.d }

  // MARK: Finding styles
  private var hidden: Set<GUID> { Set(heads.indices.lazy.filter { [self] i in kind(i) == "CANVAS" && !pages.contains(i) }.map { [self] i in guid(of: i) }) }
  /// Reads which records are styles. Only looks at what lies on the pages out of sight.
  func findStyles() -> [Int] {
    if let f = styles.first { return f }
    let c = doc.columns, n = doc.nodes.count, can = Set(typeNames.filter { ["TEXT", "ROUNDED_RECTANGLE", "RECTANGLE", "FRAME"].contains($0.value) }.map { Int32(truncatingIfNeeded: $0.key) }), canvas = typeNames.first { $0.value == "CANVAS" }.map { Int32(truncatingIfNeeded: $0.key) }
    let seen = Set(pages), away = Set((0..<n).lazy.filter { c.type[$0] == canvas && !seen.contains($0) }.map { c.guid[$0] }); var out: [Int] = []
    for i in 0..<n where can.contains(c.type[i]) && away.contains(c.parent[i]) {
      var kind = 0, key = ""; try? doc.visit(i) { f, r in if f.name == "styleType" { kind = try r.varuint() } else if f.name == "key" { key = try r.string() } }
      if StyleKind(rawValue: kind) != nil { out.append(i); if !key.isEmpty { styles.byKey[key] = i } } }
    styles.first = out; return out
  }
  /// Whether the styles were looked up. The first time it reads part of the file, so do that away from the main thread.
  public var stylesReady: Bool { styles.first != nil }
  public func readyStyles() { _ = findStyles() }
  /// One style, or nil if the record is none or was deleted.
  func style(at i: Int) -> SharedStyle? {
    guard doc.edits[i]?.isEmpty != true, let f = try? own(i), let t = f["styleType"].flatMap({ try? read($0) { try $0.varuint() } }), let k = StyleKind(rawValue: t), f["isSoftDeleted"] != Data([1]), f["isSoftDeletedStyle"] != Data([1]), let p = try? load(i) else { return nil }
    let key = text(f["key"]); var s = SharedStyle(node: i, id: guid(of: i), kind: k, name: p.name ?? "", note: text(f["styleDescription"] ?? f["description"]), key: key.isEmpty ? nil : key, version: text(f["version"]), order: text(f["sortPosition"]))
    switch k { case .fill: s.paints = p.fills ?? []; case .effect: s.effects = p.effects ?? []; case .grid: s.grids = gridsOf(i)
    case .text: let own = f.filter { Self.textFields.contains($0.key) }; try? apply(own, to: &s.text) }
    return s
  }
  /// All styles of a kind: those of this file first, in their own order.
  public func sharedStyles(_ k: StyleKind) -> [SharedStyle] {
    let new = heads.count > doc.nodes.count ? (doc.nodes.count..<heads.count).filter { doc.edits[$0]?.isEmpty == false && ["TEXT", "ROUNDED_RECTANGLE", "FRAME"].contains(kind($0)) && byGUID[heads[$0].parent].map { [self] p in kind(p) == "CANVAS" && !pages.contains(p) } == true } : []
    return (findStyles() + new).compactMap(style).filter { $0.kind == k }.sorted { a, b in
      a.isOwn != b.isOwn ? a.isOwn : a.isOwn && a.order != b.order ? a.order.utf8.lexicographicallyPrecedes(b.order.utf8) : a.name.localizedStandardCompare(b.name) == .orderedAscending } }
  /// The record a link to a style points at.
  func styleRecord(_ link: Data?) -> Int? {
    guard let link, let f = try? fields("StyleId", link) else { return nil }
    if let g = f["guid"].flatMap({ try? read($0) { try $0.guid() } }) { return g == Self.noStyle ? nil : byGUID[g] }
    guard let a = f["assetRef"], let k = (try? fields("AssetRef", a))?["key"] else { return nil }; _ = findStyles(); let key = text(k); return twins[key] == nil ? styles.byKey[key] : keyed(key, version(a)).flatMap { byGUID[$0] }
  }
  func use(_ link: Data?) -> StyleUse {
    guard let link, link != Data([0]) else { return .none }
    guard let i = styleRecord(link) else { return (try? fields("StyleId", link))?["guid"] == encoded(guid: Self.noStyle) ? .none : .lost }
    return style(at: i).map { .one($0) } ?? .none
  }
  /// The styles a layer uses.
  public func styleUses(_ n: Node) -> [StyleSlot: StyleUse] {
    guard let f = try? merged(n) else { return [:] }; var out: [StyleSlot: StyleUse] = [:]
    for s in StyleSlot.allCases where s != .text || n.p.type == "TEXT" { out[s] = use(f[s.link]) }; return out }
  public func styleUse(_ m: TextModel, _ r: Range<Int>?) -> StyleUse? {
    guard let r, !r.isEmpty else { return use(m.sharedID) }
    let l = Set(m.ids[r].map { id -> Data? in guard let raw = m.raw[id], let f = try? fields("NodeChange", raw), let s = f["styleIdForText"] else { return m.sharedID }; return s }); return l.count == 1 ? use(l.first!) : nil }
  /// How layers point at a style: by number when it belongs to this file, by key when it came from another.
  func link(_ s: SharedStyle) throws -> Data {
    guard let k = s.key else { return try rewrite("StyleId", Data([0]), ["guid": encoded(guid: s.id)]) }
    return try rewrite("StyleId", Data([0]), ["assetRef": rewrite("AssetRef", Data([0]), ["key": words(k), "version": words(s.version)])]) }
  /// Which places on a layer can have a style, or nil if its style can't be changed.
  public func slots(_ n: Node) -> [StyleSlot] {
    guard !["CANVAS", "SECTION"].contains(n.p.type ?? "") else { return [] }
    return n.p.type == "TEXT" ? [.text, .fill, .stroke, .effect] : n.p.type == "LINE" ? [.stroke, .effect] : gridRefusal(n) == nil ? [.fill, .stroke, .effect, .grid] : [.fill, .stroke, .effect] }

  // MARK: Using and leaving a style
  /// Fields of a text style with nothing left out, so that what a layer had before does not show through.
  func textValues(_ i: Int) throws -> [String: Data] { try own(i).filter { Self.textFields.contains($0.key) } }
  static let textVariables: Set<String> = ["FONT_FAMILY", "FONT_STYLE", "FONT_VARIATIONS", "FONT_SIZE", "LINE_HEIGHT", "LETTER_SPACING", "PARAGRAPH_SPACING", "PARAGRAPH_INDENT"]
  private func flag(_ d: Data?) -> Bool { d == Data([1]) }
  /// An entry for some letters without anything a text style decides. Lines, links, bold and italic stay, on top of the new style.
  private func bare(_ raw: Data, over id: Data?, _ v: [String: Data] = [:]) throws -> Data {
    let f = try fields("NodeChange", raw), line = f["textDecoration"].flatMap { try? read($0) { try $0.varuint() } } ?? 0
    var ch: [String: Data?] = ["styleIdForText": nil as Data?, "isOverrideOverTextStyle": nil as Data?, "textTracking": nil as Data?, "parameterConsumptionMap": nil as Data?, "variableConsumptionMap": nil as Data?, "semanticWeight": nil as Data?, "semanticItalic": nil as Data?]
    for k in Self.textFields { ch[k] = .some(nil) }
    if line != 0 || f["hyperlink"] != nil { if line != 0 { ch["textDecoration"] = f["textDecoration"] }; if let id, knows("isOverrideOverTextStyle") { ch["styleIdForText"] = id; ch["isOverrideOverTextStyle"] = Data([1]) } }
    if let id { let e = emphasis(f); if !e.isPlain, !v.isEmpty { for (k, d) in try emphasized(e, over: v) where d != nil { ch[k] = d }; ch["styleIdForText"] = id; ch["isOverrideOverTextStyle"] = Data([1]) } }
    return try rewrite("NodeChange", raw, ch)
  }
  /// Gives text, or a stretch of it, a shared text style.
  public func wear(_ m: inout TextModel, _ r: Range<Int>?, _ s: SharedStyle) throws {
    let id = try link(s), v = try textValues(s.node), track = try own(s.node)["textTracking"]
    if let r, !r.isEmpty, r != 0..<m.chars.count {
      for k in Set(m.ids[r]).sorted() {
        let mine = k != 0 && !m.ids.indices.contains { m.ids[$0] == k && !r.contains($0) }, to = mine ? k : (m.raw.keys.max() ?? 0) + 1
        var ch: [String: Data?] = v.mapValues { .some($0) }; ch["styleIdForText"] = id; ch["styleID"] = encoded(to); if let track { ch["textTracking"] = track }
        let old = try bare(m.raw[k] ?? Data([0]), over: nil); if let d = try fields("NodeChange", old)["textDecoration"] { ch["textDecoration"] = d }
        var look = m.base; look.color = m.styles[k]?.color; look.link = m.styles[k]?.link; look.under = m.style(k).under; try apply(ch.compactMapValues { $0 }.filter { Self.textFields.contains($0.key) }, to: &look)
        m.raw[to] = try rewrite("NodeChange", old, ch); m.styles[to] = look; if !mine { m.fresh.insert(to); for i in r where m.ids[i] == k { m.ids[i] = to } } }
      return
    }
    let line = m.base.decoration
    try clothe(&m, v, id, track: track)
    // A line under the whole text was the layer's own, not the old style's.
    if line != 0, v["textDecoration"] == nil { _ = try adorn(&m, nil, .decoration(line)) }
  }
  /// Sets a whole text with these values, and with a link to the shared style they are from, if any.
  func clothe(_ m: inout TextModel, _ v: [String: Data], _ id: Data?, track: Data?) throws {
    let color = m.base.color, was = m.base.link, under = m.base.under
    for k in Self.textFields { m.layer[k] = .some(v[k]) }; m.layer["textTracking"] = .some(track); m.layer["styleIdForText"] = .some(id)
    m.shared = id == nil ? [:] : v; m.sharedID = id; m.sharesStyle = id != nil; m.unlinked.formUnion(Self.textVariables)
    m.base = TextStyle(); m.base.color = color; m.base.link = was; m.base.under = under; try apply(v, to: &m.base)
    func float(_ k: String) throws -> CGFloat? { try v[k].map { try read($0) { try $0.float() } } }
    m.paragraphGap = try float("paragraphSpacing") ?? 0; m.indent = try float("paragraphIndent") ?? 0; m.listGap = try float("listSpacing"); m.hangsMarks = v["hangingPunctuation"] == Data([1]); m.hangsList = v["hangingList"] == Data([1]); let trim = try v["leadingTrim"].map { try read($0) { try $0.varuint() } } ?? 0; m.snug = trim == 1; m.trims = trim > 1
    for (k, raw) in m.raw { let new = try bare(raw, over: id, v), f = try fields("NodeChange", new); var look = m.base; look.color = m.styles[k]?.color; look.link = nil; try apply(try settled(f).merging(f.filter { Self.ownWords.contains($0.key) }) { a, _ in a }, to: &look); m.raw[k] = new; m.styles[k] = look }
  }
  /// Leaves the shared text style. The text keeps looking as it does.
  public func leave(_ m: inout TextModel) throws {
    guard m.sharesStyle, let id = m.sharedID else { return }
    for (k, v) in m.shared { m.layer[k] = v }; m.layer["styleIdForText"] = .some(nil); m.sharesStyle = false; m.sharedID = nil; m.shared = [:]
    for (k, raw) in m.raw { let f = try fields("NodeChange", raw); if f["styleIdForText"] == id, flag(f["isOverrideOverTextStyle"]) { m.raw[k] = try rewrite("NodeChange", raw, ["styleIdForText": nil as Data?, "isOverrideOverTextStyle": nil as Data?, "semanticWeight": nil as Data?, "semanticItalic": nil as Data?]) } }
  }
  /// Writes fields of a layer that nothing has to be worked out from, wherever they belong, and reads the layer back.
  func place(_ n: Node, _ ch: [String: Data?], _ s: Step) throws {
    note(n, s); let shape = ch.keys.contains("strokePaints") && Painter.boxes.contains(n.p.type ?? "") ? ["fillGeometry": nil as Data?, "strokeGeometry": nil as Data?] : [:]
    if n.insideInstance {
      let at = try spot(n); try relist(at.host.index) { a, b in try set(&a, at.path, ch); if !shape.isEmpty { try set(&b, at.path, shape) } }; try renew(at.host)
    } else { try patch(n.index, ch.merging(shape) { a, _ in a }); if n.p.type == "INSTANCE" { try renew(n) } else { try refresh(n) } }
  }
  private func steadySize(_ n: Node, _ slot: StyleSlot) throws {
    if n.inScaledSlot { throw Refusal.slotted }
    if slot == .effect { try measurable(n) } }
  func wear(_ n: Node, _ slot: StyleSlot, _ st: SharedStyle, _ s: Step) throws {
    guard slot.kind == st.kind else { throw Refusal(message: "That style is for something else") }
    if slot == .grid { return try regrid(n, .follow(st.id), s) }
    guard slot == .text else { try steadySize(n, slot); var v = try own(st.node)[st.kind.field] ?? Data([0])
      // A scaled copy's own record has everything as large as it is drawn.
      if slot == .effect, !n.insideInstance, n.p.type == "INSTANCE", v != Data([0]) { v = try grow(["effects": v], by: n.p.factor ?? 1)["effects"] ?? v }
      return try place(n, [slot.link: link(st), slot.values: v], s) }
    guard n.p.type == "TEXT" else { throw Refusal(message: "Text styles work on text") }
    var m = try textModel(n); try wear(&m, nil, st); try fit(n, m, s)
  }
  /// Writes text whose look changed, and arranges the frame around it again.
  func fit(_ n: Node, _ m: TextModel, _ s: Step) throws {
    if let f = m.missingFonts.first { throw Refusal(message: "\(f) isn't on this Mac") }; if m.hasLists || m.trims { throw Refusal(message: "This text can't be laid out here yet") }
    func go() throws { note(n, s); do { try write(n, m) } catch let r as Refusal { throw r } catch { throw Refusal(message: "This text couldn't be changed") } }
    if let p = n.parent { try fitted(p, s) { if n.insideInstance { s.flow!.words = true }; try go() } } else { try go() }
  }
  /// Gives layers a style.
  public func wear(_ l: [Node], _ slot: StyleSlot, _ st: SharedStyle) throws -> Step { try step { s in for n in l { try wear(n, slot, st, s) } } }
  /// Layers stop following their style and keep how they look.
  public func leave(_ l: [Node], _ slot: StyleSlot) throws -> Step {
    try step { s in for n in l { if slot == .grid { try regrid(n, .detach, s); continue }
      let f = try merged(n); guard case .some = f[slot.link] else { continue }; let st = styleRecord(f[slot.link])
      let none: Data? = try n.insideInstance ? nobody() : nil
      if slot == .text { var m = try textModel(n); if m.sharesStyle { try leave(&m); try fit(n, m, s) } else { try place(n, [slot.link: none], s) }; continue }
      let field = slot.kind.field, kept: Data? = try st.flatMap { try own($0)[field] }
      try place(n, [slot.link: none, slot.values: kept ?? f[slot.values] ?? Data([0])], s) } } }
  func nobody() throws -> Data { try rewrite("StyleId", Data([0]), ["guid": encoded(guid: Self.noStyle)]) }

  // MARK: Making, changing and deleting styles
  /// Makes a style from what a layer has, and gives it to that layer.
  public func newStyle(_ name: String, from n: Node, _ slot: StyleSlot) throws -> (Step, SharedStyle) { var d = try draft(slot, from: n); d.name = name; return try newStyle(d, for: [n], slot) }
  /// The record of a new style, at the end of those of its kind. `f` is what it holds.
  func record(style k: StyleKind, _ name: String, _ note: String, _ v: [String: Data?], _ s: Step) throws -> Int {
      let home = try attic(s), id = fresh(), key = newOrders(inRecord: home, 1)[0], last = sharedStyles(k).filter(\.isOwn).map(\.order).max { $0.utf8.lexicographicallyPrecedes($1.utf8) } ?? ""
      let type = k == .text ? "TEXT" : k == .grid ? "FRAME" : "ROUNDED_RECTANGLE", one = Data([1]), mark = "\(id >> 32):\(id & 0xffffffff)"
      var f: [String: Data?] = ["guid": encoded(guid: id), "phase": Data([0]), "parentIndex": parentField(home, key), "type": encoded(try typeID(type)), "name": words(name), "isPublishable": one, "styleType": encoded(k.rawValue), "version": words(mark), "userFacingVersion": words(mark),
        "sortPosition": words(Self.between(last, nil)), "visible": one, "opacity": encoded(1.0 as CGFloat), "size": encoded(100.0 as CGFloat, 100.0 as CGFloat), "transform": matrix(.identity), "strokeWeight": encoded(k == .text ? 0.0 as CGFloat : 1.0 as CGFloat),
        "strokeAlign": encoded(code("StrokeAlign", "INSIDE")), "strokeJoin": encoded(code("StrokeJoin", "MITER"))]
      if !note.isEmpty { f[knows("styleDescription") ? "styleDescription" : "description"] = words(note) }; if k == .grid { f["frameMaskDisabled"] = Data([0]) }
      func solid(_ v: CGFloat) throws -> Data { try encoded(list: [rewrite("Paint", Data([0]), ["type": Data([0]), "color": encoded(v, v, v, 1.0 as CGFloat), "opacity": encoded(1.0 as CGFloat), "visible": one, "blendMode": one])]) }
      if k != .fill { f["fillPaints"] = try solid(k == .text ? 0 : k == .grid ? 1 : 0.77) }; f.merge(v) { $1 }
      if k != .text {
        let box = addBlob(Self.record(CGPath(rect: CGRect(x: 0, y: 0, width: 100, height: 100), transform: nil), 1), s); f["fillGeometry"] = encoded(list: [try rewrite("Path", Data([0]), ["windingRule": Data([0]), "commandsBlob": encoded(box), "styleID": encoded(0)])]) }
      let made = insert(try rewrite("NodeChange", Data([0]), f.filter { knows($0.key) }), Head(guid: id, parent: home, order: key, type: try typeID(type), name: name), s); listRecords([made]); return made }
  private func code(_ type: String, _ name: String) -> Int { doc.schema.index[type].flatMap { doc.schema.defs[$0].fields.first { $0.name == name }?.id } ?? 0 }
  /// The fields of a text style: how the layer's text is set, on two letters of its own.
  func sample(of n: Node) throws -> [String: Data?] { let v = try merged(n); return try sample(settled(v), v) }
  /// The same for these values. `v` has what else a text says about how it is laid out.
  func sample(_ set: [String: Data], _ v: [String: Data]) throws -> [String: Data?] {
    var m = TextModel(); try apply(set, to: &m.base); m.autoSize = 1; m.replace(0..<0, with: "Ag", style: 0)
    var f: [String: Data?] = set.filter { !["textDecoration", "textCase"].contains($0.key) || $0.value != Data([0]) }.mapValues { .some($0) }; f["textTracking"] = v["textTracking"]; f["autoRename"] = Data([0]); f["textAutoResize"] = encoded(1)
    for (k, d) in [("textUserLayoutVersion", encoded(5)), ("textExplicitLayoutVersion", encoded(1)), ("textBidiVersion", encoded(1))] { f[k] = v[k] ?? d }
    f["textAlignVertical"] = encoded(0); f["textData"] = try textData(m, Data([0]), TextModel())
    if let l = TextLayout(m) { f["derivedTextData"] = try derived(m, l, nil); f["size"] = encoded(l.size.width, l.size.height) }
    return f
  }
  /// Changes a style. The layers in `first` follow at once, everything else that uses it a little later: see `StyleSpread`.
  public func change(_ st: SharedStyle, _ c: StyleChange, first: [Node] = []) throws -> Step {
    guard st.isOwn else { throw Refusal(message: "This style comes from another file and is changed there") }
    var same = false
    return try step { s in
      note(st.node, s); let was = doc.bytes(st.node), n = try layer(st.node)
      switch c {
      case .name(let t): let t = t.trimmingCharacters(in: .whitespacesAndNewlines); guard !t.isEmpty else { throw Refusal(message: "A style needs a name") }; try patch(st.node, ["name": words(t)]); same = true
      case .note(let t): try patch(st.node, [knows("styleDescription") ? "styleDescription" : "description": words(t)]); same = true
      case .paint(let p): try edit(n, .paint(.fills, p))
      case .effect(let e): try edit(n, .effect(e))
      case .grid(let c): var l = try items("LayoutGrid", own(st.node)["layoutGrids"]); try turn(&l, c, modes.picks(on: st.node)); try patch(st.node, ["layoutGrids": encoded(list: l)])
      case .text(let t): var m = try textModel(st.node); try restyle(&m, nil, t); if let f = m.missingFonts.first { throw Refusal(message: "\(f) isn't on this Mac") }; try write(n, m)
      case .like(let k, let slot):
        guard slot.kind == st.kind else { throw Refusal(message: "That style is for something else") }
        if slot == .text { var ch = try sample(of: k).filter { $0.key != "textData" }; for f in Self.textFields where ch[f] == nil { ch[f] = .some(nil) }; try patch(st.node, ch.filter { knows($0.key) }) }
        else { try patch(st.node, [slot.kind.field: merged(k)[slot.values] ?? Data([0])]) } }
      guard !same, doc.bytes(st.node) != was else { return }
      let r = StyleSpread(st.id, st.kind); (recorder ?? s).spreads.append(r); r.step = recorder ?? s; styles.spreads.append(r)
      if case .like(let k, let slot) = c { try wear(k, slot, style(at: st.node)!, s) }
      try spread(r, first.map(\.index), s); styles.wake?()
    }
  }
  /// Deleting leaves the record in the file, marked, as layers still point at it and keep their look.
  public func delete(_ st: SharedStyle) throws -> Step {
    guard st.isOwn else { throw Refusal(message: "This style comes from another file and can't be deleted here") }
    return try step { s in note(st.node, s); try patch(st.node, [knows("isSoftDeleted") ? "isSoftDeleted" : "isSoftDeletedStyle": Data([1])]) } }
}
