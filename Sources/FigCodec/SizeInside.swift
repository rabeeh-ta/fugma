import Foundation
import CoreGraphics

/// How layers inside a copy get their size. The main component stays as it is: the copy keeps what differs, and there every choice is
/// written down, since what is left out comes from the component.
extension Scene {
  func maySize(_ n: Node) throws {
    guard n.insideInstance, n.slot == nil, !n.isGroup, n.p.size != nil, n.p.type != "LINE", n.lane != nil || n.parent?.lane != nil && n.p.absolute != true else { throw Refusal.instance }
    _ = try spot(n); if n.p.type == "TEXT" { let m = try textModel(n); guard m.missingFonts.isEmpty else { throw Refusal(message: "\(m.missingFonts[0]) isn't on this Mac") }; guard relaid(m) != nil else { throw Refusal(message: "Text with quotes or checklists can't be changed yet") } }
    try measurable(n)
    // Only frames whose layers stand where they should are put in order again.
    for q in [n.lane == nil ? nil : n, n.parent?.lane == nil ? nil : n.parent] { if let q, q.arranges, !Solver.agrees(q) { throw Refusal.grid } } }
  /// Whether a layer in a copy can be made fixed, as large as its contents, or as large as the room there is.
  public func canSize(_ n: Node) -> Bool { n.insideInstance && (try? maySize(n)) != nil }

  private func option(_ type: String, _ name: String) throws -> (Data, Int) {
    guard let i = doc.schema.index[type], let f = doc.schema.defs[i].fields.first(where: { $0.name == name }) else { throw FigError.badSchema(name) }; return (encoded(f.id), f.id) }
  func sizeInside(_ n: Node, _ d: Int, _ how: Sizing, _ s: Step, _ flow: Reflow) throws {
    note(n, s); flow.words = true; let f = n.p.flow?.copy() ?? Flow(); var ch: [String: Data?] = [:]
    if let m = n.lane, n.hugs(d) != (how == .hug) { let v = try option("StackSize", how == .hug ? "RESIZE_TO_FIT_WITH_IMPLICIT_SIZE" : "FIXED")
      if d == m - 1 { f.sizeMain = v.1; ch["stackPrimarySizing"] = v.0 } else { f.sizeCross = v.1; ch["stackCounterSizing"] = v.0 } }
    if n.p.type == "TEXT" { let a = f.autoSize ?? 0, to = d == 0 ? (how == .hug ? 1 : a == 1 ? 2 : a) : how == .hug ? (a == 1 ? 1 : 2) : 0
      if to != a { f.autoSize = to; ch["textAutoResize"] = encoded(to); flow.renew(text: n, to) } }
    if let q = n.parent, let m = q.lane, n.p.absolute != true {
      if d == m - 1 { if ((f.grow ?? 0) > 0) != (how == .fill) { f.grow = how == .fill ? 1 : 0; ch["stackChildPrimaryGrow"] = encoded(f.grow!) } }
      else if (f.alignSelf == 3) != (how == .fill) { let v = try option("StackCounterAlign", how == .fill ? "STRETCH" : "AUTO"); f.alignSelf = v.1; ch["stackChildAlignSelf"] = v.0 }
      // A layer can't fill a frame that is as large as its layers, so the frame keeps the size it has now.
      if how == .fill, q.hugs(d) { if q.insideInstance { try sizeInside(q, d, .fixed, s, flow) } else { try flowEdit(q, .size(d, .fixed), s, flow) } } }
    guard !ch.isEmpty else { return }; if how == .fixed, let z = n.p.size { ch["size"] = encoded(z.width, z.height) }
    try put(n, ch); n.p.flow = f; n.dirty() }
  /// A size by hand. It stays, whatever decided it before.
  func resizeInside(_ n: Node, to z: CGSize, _ s: Step, _ flow: Reflow) throws {
    let was = n.p.size ?? .zero, moved = [abs(z.width - was.width) > 0.005, abs(z.height - was.height) > 0.005]; guard moved[0] || moved[1] else { return }
    guard z.width.isFinite, z.height.isFinite, z.width >= 0, z.height >= 0 else { throw Refusal(message: "That size isn't possible") }
    note(n, s); flow.words = true; for d in 0...1 where moved[d] && n.sizing(d) != .fixed { try sizeInside(n, d, .fixed, s, flow) }
    let thin = Self.thinnest(n), to = CGSize(width: max(Solver.clamp(z.width, Solver.limits(n, 0)), thin), height: max(Solver.clamp(z.height, Solver.limits(n, 1)), thin)); try put(n, ["size": encoded(to.width, to.height)]); try flow.resize(n, to: to) }
}
extension Scene {
  /// The letters a text in a copy has now, as they are written: beside the copy, or with the component.
  private func lettersNow(_ n: Node, _ at: Spot) throws -> Data? {
    for e in try derived(own(at.host.index)) where e.path == at.path { if let d = try fields("NodeChange", e.data)["derivedTextData"] { return d } }; return try own(n.index)["derivedTextData"] }
  /// The view has moved while step `s` is only being tried: texts that come into view get their new letters. Gives back which ones.
  public func letters(in r: CGRect, of s: Step) throws -> [Node] {
    let l = lettersLeft.filter { $0.node.pageFrame.intersects(r) }; guard !l.isEmpty else { return [] }; lettersLeft.removeAll { $0.node.pageFrame.intersects(r) }
    let was = (making, glance); making = s; glance = nil; defer { (making, glance) = was }; try shelved { try reset(texts: l) }; return l.map(\.node) }
  /// What was tried is over.
  public func forgetLetters() { lettersLeft = [] }
  /// Lays out texts in copies for the boxes they have now, and shows them. Each copy is read and written once, however many texts there are in it: this happens with every step of a drag.
  func reset(texts l: [(node: Node, model: TextModel)]) throws {
    let l = glance.map { r in lettersLeft += l.filter { !$0.node.pageFrame.intersects(r) }; return l.filter { $0.node.pageFrame.intersects(r) } } ?? l; guard !l.isEmpty else { return }; var out: [Int: [([GUID], Data)]] = [:]
    try Memo.during(self) { for (n, m) in l { guard let q = laid(m) else { continue }; let at = try spot(n), d = finished(try draft(m, q, fontFacts(m, lettersNow(n, at)))); out[at.host.index, default: []].append((at.path, d))
      let r = try rewrite("NodeChange", Data([0]), ["derivedTextData": d]), p = try read(r) { try props(&$0, r) }; n.p.glyphs = p.glyphs; n.p.decorations = p.decorations; n.dirty() } }
    for (i, new) in out { try relist(i) { _, b in for (path, d) in new { try set(&b, path, ["derivedTextData": d]) } } } }
}
extension Scene {
  /// Layers that got the component's way to size themselves back: the copy is put in order as a whole.
  func unsize(_ l: [Difference], _ host: Node, _ s: Step) throws {
    let sized = Set(l.filter { $0.what == "Size" }.map(\.path)); guard !sized.isEmpty else { return }
    func all(_ n: Node) -> [Node] { n.children.flatMap { [$0] + all($0) } }
    let back = all(host).filter { k in (try? spot(k)).map { sized.contains($0.path) } == true }, z = host.p.size ?? .zero, flow = Reflow(self, s); flow.words = true
    try flow.arrange(host, host.hugs(0) ? nil : z.width, host.hugs(1) ? nil : z.height, touched: back.flatMap { [$0] + $0.children }) }
}
