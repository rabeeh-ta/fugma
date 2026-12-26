import Foundation
import CoreGraphics

/// Brings everything that uses a style in line after the style changed. The layer in hand follows at once. The rest is found and rewritten in short
/// turns in the background: what is on screen first, then the page, then components with their copies, then the other pages.
/// All of it belongs to the step that changed the style, so one undo takes it back, even halfway or after other changes.
final class StyleSpread {
  let id: GUID, kind: StyleKind
  /// The step it belongs to. Held until the work is done, so undo always finds everything.
  var step: Step? { didSet { if step != nil { made = step } } }
  func mark(_ s: Step) { made = s }
  private(set) weak var made: Step?
  var live = true, found: [Int]?, asked = false, sorted = false, todo: [Int] = [], at = 0
  /// Layers on the page still have to be painted anew. Their records may be right already, as after undo.
  var paint = true, walk: [Node]?; weak var page: Node?
  /// Components changed, whose copies on the page are built again when all of them are done.
  var parts: [Int] = [], inParts = 0, copies: [Node]?, copyAt = 0
  /// A page away from the screen, with only the layers that are needed.
  var away: (page: Int, node: Node, tops: [Int: Node])?
  /// Frames whose layers are all there, so arranging them again takes one short turn. And what is still to be read of the one being prepared.
  var warm = Set<Int>(), cold: [Node]?
  /// What the last turn worked on, for finding slow ones.
  var last = ""
  var count = 0, ranked: [(Int, Int, Int)] = []
  init(_ g: GUID, _ k: StyleKind) { id = g; kind = k }
  var done: Bool { sorted && at >= todo.count && copies == nil && parts.isEmpty }
}
public enum StyleWork {
  case idle
  /// Looking through the file. Has to run without holding the document, and away from the main thread.
  case search(() -> Void)
  /// Areas of the page that look different now.
  case more([CGRect]) }

extension Scene {
  /// Called when there is work for `styleWork`. Can come on any thread that holds the document.
  public func onStyleWork(_ f: @escaping () -> Void) { styles.wake = f }
  /// The page on screen, so its layers follow along.
  public func show(_ page: Node?) { if shown !== page { shown = page } }
  /// The part of the page on screen, which goes first.
  public func look(at r: CGRect) { styles.looking = r }
  /// Whether some layers still have the old values of a style.
  public var stylesPending: Bool { nextSpread() != nil }
  /// How many layers follow a style change so far, for the test driver.
  public var spreadCount: (done: Int, all: Int) { styles.spreads.last.map { ($0.count, $0.todo.count) } ?? (0, 0) }

  private func nextSpread() -> StyleSpread? {
    styles.spreads.removeAll { $0.step == nil && $0.made == nil }
    // An older change of the same style waits while a newer one stands: it only matters again if that one is undone.
    var seen = Set<GUID>()
    for r in styles.spreads.sorted(by: { ($0.made?.made ?? 0) > ($1.made?.made ?? 0) }) { if r.paint && !r.live { return r }; if r.live, seen.insert(r.id).inserted { if r.paint || !r.done { return r } } }
    return nil }
  /// The next turn, of about `seconds`.
  public func styleWork(_ seconds: Double) -> StyleWork {
    guard let r = nextSpread() else { return .idle }; let end = CFAbsoluteTimeGetCurrent() + seconds; var rects: [CGRect] = []
    if r.live, r.found == nil { if !r.asked { r.asked = true; let f = StyleSearch(self, r); return .search { f.run() } }; r.asked = false; return .more([]) }
    do {
      if r.paint { r.last = "paint"; try repaint(r, end, &rects) }
      else if !r.sorted { r.last = "sort"; sort(r, end) }
      else { try advance(r, end, &rects) }
    } catch { r.at += 1 }
    if r.done, !r.paint, r.live { r.step = nil; r.away = nil }
    return .more(rects)
  }
  /// Does all of it now. For writing the file, away from the main thread.
  public func finishStyles() { while true { switch styleWork(1) { case .idle: return; case .search(let f): f(); case .more: break } } }

  /// A step was taken back or done again: its style changes stop or go on, and the page takes on the colours there are now.
  func turnStyles(_ s: Step, _ back: Step) {
    guard !s.spreads.isEmpty else { return }; back.spreads = s.spreads
    for r in s.spreads { r.live = !back.undone; r.step = r.done ? nil : back; r.mark(back); r.paint = true; r.walk = nil; r.away = nil
      if !styles.spreads.contains(where: { $0 === r }) { styles.spreads.append(r) } }
    styles.wake?() }

  // MARK: On the page
  /// Colours follow the style wherever they are drawn, also inside copies, so those layers only need the new paint.
  private func repaint(_ r: StyleSpread, _ end: Double, _ rects: inout [CGRect]) throws {
    guard r.kind == .fill, let page = shown else { r.paint = false; r.walk = nil; return }
    var l = r.walk ?? [page], n = 0; let new = styled(r.id) ?? []
    while let k = l.popLast() {
      if k.p.fillStyle == r.id { k.p.fills = new; k.dirty(); rects.append(k.extent.applying(k.toPage)) }; if k.p.strokeStyle == r.id { k.p.strokes = new; k.dirty(); rects.append(k.extent.applying(k.toPage)) }
      if !k.isWords, k.p.styleTable != nil, let q = try? shape(k.index) { setRegions(k, q); k.dirty(); rects.append(k.extent.applying(k.toPage)) }
      if k.hasChildren, k.loaded { l += k.children }; n += 1; if n % 64 == 0, CFAbsoluteTimeGetCurrent() > end { break } }
    if l.isEmpty { r.paint = false; r.walk = nil } else { r.walk = l }
  }
  private func sort(_ r: StyleSpread, _ end: Double) {
    guard let l = r.found else { return }; if r.at == 0 { r.ranked = [] }
    var k = r.at; while k < l.count { let i = l[k]; k += 1
      var up = i, part = false, n = 0; while n < 512, kind(up) != "CANVAS", let q = parent(up) { if kind(up) == "SYMBOL" { part = true }; up = q; n += 1 }
      let here = shown?.index == up; var near = false
      if here, let v = styles.looking, let q = locate(i, r) { near = q.extent.applying(q.toPage).intersects(v) }
      r.ranked.append((near ? 0 : here && !part ? 1 : part ? 2 : 3, up, i)); if k % 32 == 0, CFAbsoluteTimeGetCurrent() > end { break } }
    r.at = k; guard k >= l.count else { return }
    r.ranked.sort { ($0.0, $0.1, $0.2) < ($1.0, $1.1, $1.2) }; r.todo = r.ranked.map(\.2); r.inParts = r.ranked.lastIndex { $0.0 == 2 || $0.0 < 2 }.map { $0 + 1 } ?? 0; r.ranked = []; r.at = 0; r.sorted = true
  }

  // MARK: Rewriting records
  /// Some layers right away, as part of the step being made.
  func spread(_ r: StyleSpread, _ l: [Int], _ s: Step) throws { let t = try StyleTurn(self, r); for i in l where kind(i) != "INSTANCE" { _ = try bring(i, t, r, s) } }
  private func advance(_ r: StyleSpread, _ end: Double, _ rects: inout [CGRect]) throws {
    let main = r.step ?? r.made, dummy = Step(), was = recorder; recorder = dummy; defer { recorder = was }; let t = try StyleTurn(self, r)
    func box(_ n: Node) -> CGRect { n.extent.applying(n.toPage) }
    if r.page !== shown { r.page = shown; r.copies = nil }
    if r.copies == nil, r.at < r.todo.count, r.parts.isEmpty || r.at < r.inParts {
      _ = try step { s in
        repeat {
          let i = r.todo[r.at]; if let k = locate(i, r), !warmed(k, r, end) { r.last = "reading"; break }
          r.last = "record \(i)"; let n = shown.flatMap { _ in locate(i, r) }, seen = n.map { $0.top === shown } ?? false, old = seen ? n.map { ($0.parent ?? $0, box($0)) } : nil
          r.at += 1; if let old { rects.append(box(old.0)) }
          if (try? bring(i, t, r, s)) == true { r.count += 1; if r.kind != .fill, r.kind != .grid, mainOf(i) != nil { r.parts.append(i) } }
          if let old { rects.append(old.1); rects.append(box(old.0)) }
          if r.at == r.inParts, !r.parts.isEmpty { break }
        } while r.at < r.todo.count && CFAbsoluteTimeGetCurrent() < end }
    } else {
      if r.copies == nil { let m = Set(r.parts.compactMap(mainOf)); r.copies = shown.map { copies(of: m, on: $0) } ?? []; r.copyAt = 0; if CFAbsoluteTimeGetCurrent() > end { return } }
      r.last = "copies"; let l = r.copies!, texts = r.kind == .text ? Set(r.parts.filter { kind($0) == "TEXT" }) : []
      _ = try step { s in
        while r.copyAt < l.count { let h = l[r.copyAt]; r.copyAt += 1; guard h.top === shown, doc.edits[h.index]?.isEmpty != true else { continue }
          rects.append(box(h)); hold(h, s); let words = try !texts.isEmpty && wordy(h, texts, nil); try renew(h, fold: !(words || doc.edits[h.index] != nil || held?(h) != false)); if words { try reword(h, texts, s) }; rects.append(box(h))
          if CFAbsoluteTimeGetCurrent() > end { break } } }
      if r.copyAt >= l.count { r.copies = nil; r.parts = [] }
    }
    if let main { merge(dummy, into: main, t) }
  }
  /// Reads what a frame around a layer holds, a bit at a time. False while there is more.
  private func warmed(_ n: Node, _ r: StyleSpread, _ end: Double) -> Bool {
    guard r.kind == .text else { return true }; var top = n; while let p = top.parent, p.arranges || p.isGroup { top = p }
    if top === n || r.warm.contains(top.index) { return true }; var l = r.cold ?? [top]
    while let k = l.popLast() { if k.hasChildren, k.p.type != "INSTANCE" { l += k.children }; if CFAbsoluteTimeGetCurrent() > end { r.cold = l; return false } }
    r.cold = nil; r.warm.insert(top.index); return true }
  private func mainOf(_ i: Int) -> Int? { var k: Int? = i, n = 0; while let c = k, n < 200 { if kind(c) == "SYMBOL" { return c }; k = parent(c); n += 1 }; return nil }
  /// Adds what one turn did to the step it belongs to. Steps made since then remember records as they were before them, but after this one:
  /// those memories get the new values too, and this step takes over what they remembered.
  private func merge(_ d: Step, into a: Step, _ t: StyleTurn) {
    let later = steps.allObjects.filter { $0.made > a.made && $0.made < d.made && $0 !== a }.sorted { $0.made < $1.made }
    for (i, r) in d.records where a.records[i] == nil && a.plain[i] == nil {
      var mine = r
      for b in later where b.touches(i) {
        let had: Data?; if let q = b.records[i] { had = q.bytes } else if let q = b.plain[i] { had = q } else { had = nil }
        if !b.undone, mine.bytes == r.bytes { mine = b.records[i] ?? .init(bytes: had, parent: r.parent, order: r.order) }
        let src = had ?? (i < doc.nodes.count ? doc.message.subdata(in: doc.nodes[i]) : Data())
        if !src.isEmpty, let new = try? t.turned(src, whole: true, i) { if b.records[i] != nil { b.records[i]!.bytes = new } else { b.plain[i] = .some(new) } } }
      a.plain[i] = .some(mine.bytes) }
    d.records = [:]; a.absorbBlobs(d)
    if !a.isLoose, let page = shown { for (k, v) in d.props where a.props[k] == nil && v.node.top === page { a.props[k] = v }; for (k, v) in d.hosts where v.top === page { a.hosts[k] = v } }
  }
  /// Gives one record the new values. False if it does not use the style after all.
  private func bring(_ i: Int, _ t: StyleTurn, _ r: StyleSpread, _ s: Step) throws -> Bool {
    let d = doc.bytes(i); guard !d.isEmpty, i != t.node, let new = try t.turned(d, whole: false, i), new != d else { return false }
    let n = locate(i, r)
    func set() { note(i, s); doc.edits[i] = new; cache[i] = nil; tables[i] = nil; reshaped[i] = nil }
    if t.kind == .text, kind(i) == "TEXT", let n {
      let v = try fields("NodeChange", new), m = try textModel(v)
      if m.missingFonts.isEmpty, !m.hasLists, !m.trims {
        func go() throws { note(n, s); set(); try write(n, m) }
        if let p = n.parent, p.arranges || p.isGroup { try fitted(p, s, go) } else { try go() }; return true } }
    if let n, n.top === shown { note(n, s) }; set()
    guard let n else { return true }
    if n.p.type == "INSTANCE" {
      if n.top === shown { hold(n, s); try renew(n) }
      if t.kind == .text { try reset(n, t, s) }
    } else { try refresh(n) }
    return true
  }
  /// Text inside a copy that has the style as one of the copy's own changes.
  private func reset(_ h: Node, _ t: StyleTurn, _ s: Step) throws {
    let want = try overrides(own(h.index)).filter { try t.uses(fields("NodeChange", $0.data)) }.map(\.path); guard !want.isEmpty else { return }
    let ends = Set(want.compactMap(\.last)); var todo = h.children, hit = false
    while let n = todo.popLast() { if n.hasChildren { todo += n.children }
      if n.p.type == "TEXT", let k = try? key(n), ends.contains(k), let at = try? spot(n), want.contains(at.path) { if (try? relay(n)) != true { try relist(h.index) { _, b in try set(&b, at.path, ["derivedTextData": nil as Data?, "size": nil as Data?]) } }; hit = true } }
    if hit, h.top === shown { try renew(h) }
  }
  /// The layer of a record: on the page on screen, or on a page that is only there for this. nil for one that isn't built yet or was deleted.
  private func locate(_ i: Int, _ r: StyleSpread) -> Node? {
    var way = [i], k = i; while way.count < 512, let up = parent(k), kind(up) != "CANVAS" { way.append(up); k = up }
    guard let page = parent(k), kind(page) == "CANVAS" else { return nil }
    var n: Node
    if let p = shown, p.index == page { guard let top = p.children.first(where: { $0.index == k }) else { return nil }; n = top }
    else {
      if r.away?.page != page || r.away!.tops.count > 60 { guard let p = try? load(page) else { return nil }; if let a = r.away { Leftovers.drop(a) }; r.warm = []; r.cold = nil; r.away = (page, Node(p, page), [:]) }
      if let t = r.away!.tops[k] { n = t } else { guard let t = try? layer(k) else { return nil }; r.away!.tops[k] = t; r.away!.node.children = Array(r.away!.tops.values); n = t }
    }
    for q in way.dropLast().reversed() { guard let next = n.children.first(where: { $0.index == q }) else { return nil }; n = next }
    return n
  }
}

/// The values of a style, and how records take them over.
final class StyleTurn {
  let node: Int, kind: StyleKind; private unowned let scene: Scene
  private let values: [String: Data], track: Data?, mark: Data
  private var links: [Data: Bool] = [:]
  init(_ s: Scene, _ r: StyleSpread) throws {
    guard let i = s.byGUID[r.id] else { throw FigError.badSchema("style") }; scene = s; node = i; kind = r.kind; let f = try s.own(i); mark = encoded(guid: r.id)
    let only = r.kind.field; values = r.kind == .text ? f.filter { Scene.textFields.contains($0.key) } : f.filter { $0.key == only }; track = f["textTracking"]
  }
  private func mine(_ d: Data?) -> Bool { guard let d else { return false }; if let k = links[d] { return k }; let k = scene.styleRecord(d) == node; links[d] = k; return k }
  func uses(_ f: [String: Data]) -> Bool { switch kind { case .text: return mine(f["styleIdForText"]); case .effect: return mine(f["styleIdForEffect"]); case .grid: return mine(f["styleIdForGrid"]); case .fill: return mine(f["styleIdForFill"]) || mine(f["styleIdForStrokeFill"]) } }
  /// The record with the new values, or nil if nothing in it follows the style. `whole` also works out the lines of a text, for records no layer is at hand for.
  func turned(_ d: Data, whole: Bool, _ i: Int) throws -> Data? {
    guard d.range(of: mark) != nil else { return nil }
    // A text on a path keeps the font it was written with: its letters can't be put on the line again yet, and they have to match what the record says.
    if kind == .text, scene.kind(i) == "TEXT_PATH" { return nil }
    guard let new = try entry(d, scene.kind(i) == "TEXT" ? .layer : .other) else { return nil }
    guard whole, kind == .text, scene.kind(i) == "TEXT" else { return new }
    let m = try scene.textModel(scene.fields("NodeChange", new)); guard !m.hasLists, !m.trims, let l = TextLayout(m) else { return new }
    return try scene.rewrite("NodeChange", new, ["derivedTextData": scene.derived(m, l, scene.fields("NodeChange", new)["derivedTextData"]), "size": encoded(l.size.width, l.size.height)])
  }
  private enum Place { case layer, letters, change, other }
  private func entry(_ d: Data, _ place: Place) throws -> Data? {
    guard d.range(of: mark) != nil else { return nil }
    let f = try scene.fields("NodeChange", d); var ch: [String: Data?] = [:]
    // Changes to a copy only say what differs, so nothing is added to them.
    func set(_ k: String, _ v: Data?) { guard f[k] != v, place != .change || f[k] != nil else { return }; ch[k] = .some(v) }
    switch kind {
    case .fill: let v = values["fillPaints"] ?? Data([0]); if mine(f["styleIdForFill"]) { set("fillPaints", v) }; if mine(f["styleIdForStrokeFill"]) { set("strokePaints", v) }
    // The record of a scaled copy has everything as large as it is drawn.
    case .effect: if mine(f["styleIdForEffect"]) { let v = values["effects"] ?? Data([0]), k = place == .other ? try scene.factor(f) : 1; set("effects", abs(k - 1) > 1e-6 && v != Data([0]) ? try scene.grow(["effects": v], by: k)["effects"] ?? v : v) }
    case .grid: if mine(f["styleIdForGrid"]) { set("layoutGrids", values["layoutGrids"] ?? Data([0])) }
    case .text: if mine(f["styleIdForText"]), f["isOverrideOverTextStyle"] != Data([1]) { for k in Scene.textFields { set(k, values[k]) }; set("textTracking", track) }
      // Bold letters over the style get the bold of its new font.
      else if mine(f["styleIdForText"]) { let e = scene.emphasis(f); if !e.isPlain { for (k, v) in try scene.emphasized(e, over: values) { set(k, v) } } } }
    if let t = f["textData"], t.range(of: mark) != nil, let list = try scene.fields("TextData", t)["styleOverrideTable"], let l = try many(list, .letters) { ch["textData"] = try scene.rewrite("TextData", t, ["styleOverrideTable": l]) }
    if let t = f["vectorData"], t.range(of: mark) != nil, let list = try scene.fields("VectorData", t)["styleOverrideTable"], let l = try many(list, .other) { ch["vectorData"] = try scene.rewrite("VectorData", t, ["styleOverrideTable": l]) }
    if let b = f["symbolData"], b.range(of: mark) != nil, let list = try scene.fields("SymbolData", b)["symbolOverrides"], let l = try many(list, .change) { ch["symbolData"] = try scene.rewrite("SymbolData", b, ["symbolOverrides": l]) }
    return ch.isEmpty ? nil : try scene.rewrite("NodeChange", d, ch)
  }
  private func many(_ list: Data, _ p: Place) throws -> Data? {
    var hit = false; let l = try scene.items("NodeChange", list).map { d -> Data in guard let n = try entry(d, p) else { return d }; hit = true; return n }; return hit ? encoded(list: l) : nil }
}

/// Finds the records that use a style, straight from the bytes of the file, on several cores.
final class StyleSearch: @unchecked Sendable {
  private let message: Data, area: Range<Int>, starts: [UInt32], edits: [Int: Data], marks: [Data]; private weak var spread: StyleSpread?
  init(_ s: Scene, _ r: StyleSpread) {
    message = s.doc.message; area = s.doc.nodeSection; starts = s.doc.nodes.starts; edits = s.doc.edits; spread = r
    let names = r.kind == .text ? ["styleIdForText"] : r.kind == .effect ? ["styleIdForEffect"] : r.kind == .grid ? ["styleIdForGrid"] : ["styleIdForFill", "styleIdForStrokeFill"], g = (try? s.fieldID("StyleId", "guid")) ?? 1
    marks = names.compactMap { try? s.fieldID("NodeChange", $0) }.map { encoded($0) + encoded(g) + encoded(guid: r.id) } }
  func run() {
    let parts = 8, step = area.count / parts + 1, lock = NSLock(); var hits = Set<Int>(), all: [[Int]] = Array(repeating: [], count: parts)
    message.withUnsafeBytes { raw in guard let b = raw.baseAddress else { return }; let from = b + area.lowerBound, size = area.count
      DispatchQueue.concurrentPerform(iterations: parts) { c in var out: [Int] = []
        for m in marks { var p = c * step; let end = min(size, (c + 1) * step + m.count - 1)
          m.withUnsafeBytes { k in while p < end, let q = memmem(from + p, end - p, k.baseAddress!, k.count) { let at = UnsafeRawPointer(q) - from; out.append(at + area.lowerBound); p = at + 1 } } }
        lock.lock(); all[c] = out; lock.unlock() } }
    for at in all.joined() { var a = 0, b = starts.count; while a < b { let m = (a + b) / 2; if Int(starts[m]) <= at { a = m + 1 } else { b = m } }; if a > 0, edits[a - 1] == nil { hits.insert(a - 1) } }
    for (i, d) in edits where !d.isEmpty && marks.contains(where: { d.range(of: $0) != nil }) { hits.insert(i) }
    let l = hits.sorted(); if spread?.found == nil { spread?.found = l }
  }
}
