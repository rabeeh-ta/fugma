import Foundation
import CoreGraphics

/// Two designs beside each other, layer by layer: two frames, or a copy and its main component. Nothing is changed, and neither has to be open.
/// Belongs to the scene it was made with: only while that scene is held.
public final class DesignPair {
  /// Where a layer is: its own record, or that of the outermost copy around it and the way down from there.
  public struct Spot: Equatable, Sendable { public let way: [Int]; public init(_ i: Int) { way = [i] }
    public init(_ n: Node) { var w = [n.index], k = n; while k.insideInstance, let q = k.parent { w.insert(q.index, at: 0); k = q }; way = w } }
  /// One of the two, with its upper left corner at 0, 0 of a page of its own.
  public final class Side { public let page: Node, root: Node, name: String, kind: String, size: CGSize
    /// Read where it is, as values can come from the copies around it.
    fileprivate let real: Node, home: Node?, scene: Scene
    fileprivate init(_ s: Scene, _ at: Spot, ground: Int) throws {
      scene = s; page = Node(try s.load(ground), ground); var r: (Node, Node) = try s.found(at), h = CGRect.zero
      home = at.way.count > 1 ? r.0 : nil; real = r.1; name = real.p.name ?? ""; kind = real.p.type ?? ""
      // One inside a copy is built a second time to be shown alone.
      if home != nil { r = try s.found(at) }; root = r.1; var t = root.p.transform ?? .identity; h = CGRect(origin: .zero, size: root.p.size ?? .zero).applying(t); t.tx -= h.minX; t.ty -= h.minY
      root.p.transform = t; root.p.visible = true; page.children = [root]; root.dirty(); size = root.pageFrame.size }
    /// Where a layer of this side is on its page.
    public func frame(_ n: Node) -> CGRect { home == nil ? n.pageFrame : CGRect(origin: .zero, size: n.p.size ?? .zero).applying(n.toPage.concatenating(real.toPage.inverted()).concatenating(root.toPage)) }
  }
  /// A layer that differs. `inside`: for one that came or went, how many more did with it.
  public struct Change { public let kind: Differing.Kind, name: String, type: String, inside: Int, depth: Int; fileprivate let old: Node?, new: Node?, given: [ValuePair]
    /// What of it differs. Empty for one that is only in one of the two.
    public var values: [ValuePair] { given } }

  public let old: Side, new: Side
  public private(set) var changes: [Change] = [], layers = 0
  private let scene: Scene, look: Painter

  public init(_ g: Engine, old a: Spot, new b: Spot) throws {
    let s = g.scene; scene = s; look = Painter(sharing: g.painter); let ground = s.ground(b.way[0]) ?? s.pages[0]; old = try Side(s, a, ground: ground); new = try Side(s, b, ground: ground) }

  /// Goes through both. `pause` is asked often, and false makes it stop: then it says false too.
  public func compare(_ pause: () -> Bool = { true }) -> Bool { changes = []; layers = 0; return go(old.real, new.real, nil, 0, pause) }
  private func go(_ a: Node, _ b: Node, _ turn: (String, String)?, _ depth: Int, _ pause: () -> Bool) -> Bool {
    guard pause() else { return false }; layers += 1; let whole = depth == 0
    var p = rows(a, whole), q = rows(b, whole)
    // The last of the places it has among the others, told only of one that changed places.
    if let t = turn { p.append(SpecRow("Layer", "Order", t.0)); q.append(SpecRow("Layer", "Order", t.1)) }
    // Two that are compared can be of two kinds. What only one kind can have says nothing.
    if whole, a.p.type != b.p.type { let only = Set((a.p.type == "SYMBOL" ? p : q).filter { $0.section == "Component" }.map(\.name)); if Set([a.p.type, b.p.type]) == ["SYMBOL", "INSTANCE"] { p.removeAll { $0.section == "Component" && !only.contains($0.name) }; q.removeAll { $0.section == "Component" && !only.contains($0.name) } } else { p.removeAll { $0.section == "Component" }; q.removeAll { $0.section == "Component" } } }
    let d = SpecRow.pairs(p, q); if !d.isEmpty { changes.append(Change(kind: .changed, name: b.p.name ?? "", type: b.p.type ?? "", inside: 0, depth: depth, old: a, new: b, given: d)) }
    guard depth < 256 else { return true }; let x = a.children, y = b.children, m = Self.match(x, y); var gone = Set(x.indices), of = [Int?](repeating: nil, count: y.count); for (i, j) in m { of[j] = i; gone.remove(i) }
    let moved = Self.strays(of.enumerated().compactMap { j, i in i.map { ($0, j) } })
    // From the top down as in the list of layers, and one that is gone where it was.
    func lost(_ i: Int) -> Bool { gone.remove(i); return one(.removed, x[i], depth + 1, pause) }
    for j in y.indices.reversed() {
      if let i = of[j] { for g in gone.filter({ $0 > i }).sorted(by: >) { if !lost(g) { return false } }; if !go(x[i], y[j], moved.contains(j) ? ("\(x.count - i) of \(x.count)", "\(y.count - j) of \(y.count)") : nil, depth + 1, pause) { return false } }
      else if !one(.added, y[j], depth + 1, pause) { return false } }
    for g in gone.sorted(by: >) { if !lost(g) { return false } }; return true }
  private func one(_ k: Differing.Kind, _ n: Node, _ depth: Int, _ pause: () -> Bool) -> Bool {
    var count = 0, todo = [n]; while let q = todo.popLast(), count < 100_000 { if count % 64 == 0, !pause() { return false }; let c = q.children; count += c.count; todo += c }
    changes.append(Change(kind: k, name: n.p.name ?? "", type: n.p.type ?? "", inside: count, depth: depth, old: k == .removed ? n : nil, new: k == .added ? n : nil, given: [])); return true }
  private func rows(_ n: Node, _ whole: Bool) -> [SpecRow] { (try? scene.specs(n, around: false)).map { scene.rows(n, $0, whole: whole, look) } ?? [] }

  // MARK: Which layer is which
  /// Pairs of layers that are the same one in both: first by their record, which copies share with their main component, then by kind and name, then by what they say or where they are.
  static func match(_ a: [Node], _ b: [Node]) -> [(Int, Int)] {
    var out: [(Int, Int)] = [], x = Array(a.indices), y = Array(b.indices)
    func pair<K: Hashable>(_ alone: Bool = false, _ key: (Node) -> K?) {
      guard !x.isEmpty, !y.isEmpty else { return }; var at: [K: [Int]] = [:]; for i in x.reversed() { if let k = key(a[i]) { at[k, default: []].append(i) } }
      var many: [K: Int] = [:]; if alone { for j in y { if let k = key(b[j]) { many[k, default: 0] += 1 } } }; var used = Set<Int>(), done = Set<Int>()
      for j in y { guard let k = key(b[j]), let i = at[k]?.last else { continue }; if alone, at[k]!.count != 1 || many[k] != 1 { continue }; at[k]!.removeLast(); out.append((i, j)); used.insert(i); done.insert(j) }
      x.removeAll(where: used.contains); y.removeAll(where: done.contains) }
    struct Named: Hashable { let type: String, name: String }; struct Said: Hashable { let type: String, text: String }; struct Placed: Hashable { let type: String, x: Int, y: Int, w: Int, h: Int }
    pair { $0.index }; pair { Named(type: $0.p.type ?? "", name: $0.p.name ?? "") }; pair(true) { n in n.p.text.map { Said(type: "TEXT", text: $0) } }
    pair(true) { n in let f = CGRect(origin: .zero, size: n.p.size ?? .zero).applying(n.p.transform ?? .identity); func r(_ v: CGFloat) -> Int { v.isFinite ? Int(min(max(v, -1e9), 1e9).rounded()) : 0 }; return Placed(type: n.p.type ?? "", x: r(f.minX), y: r(f.minY), w: r(f.width), h: r(f.height)) }
    pair(true) { $0.p.name }; return out.sorted { $0.1 < $1.1 } }
  /// Of layers in their new order with their old places: the ones that have to move for the others to stay in line. Gives the new places.
  static func strays(_ l: [(Int, Int)]) -> Set<Int> {
    var tails: [Int] = [], back = [Int](repeating: -1, count: l.count)
    for (k, e) in l.enumerated() { var a = 0, b = tails.count; while a < b { let m = (a + b) / 2; if l[tails[m]].0 < e.0 { a = m + 1 } else { b = m } }; if a > 0 { back[k] = tails[a - 1] }; if a == tails.count { tails.append(k) } else { tails[a] = k } }
    var keep = Set<Int>(), k = tails.last ?? -1; while k >= 0 { keep.insert(k); k = back[k] }; return Set(l.indices.filter { !keep.contains($0) }.map { l[$0].1 }) }

  // MARK: One of them
  /// Every value of a layer that differs in one of the two ways: what differs, or everything of one that is only there once.
  public func values(_ c: Change) -> [ValuePair] { c.kind == .changed ? c.given : SpecRow.pairs(c.old.map { rows($0, false) } ?? [], c.new.map { rows($0, false) } ?? []) }
  /// The code of a layer in both, as Inspect writes it.
  public func code(_ c: Change, _ l: Specs.Code, in u: Specs.Unit) -> (old: String?, new: String?) { func one(_ n: Node?) -> String? { n.flatMap { try? scene.specs($0) }?.code(l, in: u) }; return (one(c.old), one(c.new)) }
  public func frame(_ c: Change, old o: Bool) -> CGRect? { (o ? c.old : c.new).map((o ? old : new).frame) }
}

extension Scene {
  /// The page a record is on, also one that isn't listed.
  func ground(_ i: Int) -> Int? { guard heads.indices.contains(i) else { return nil }; var k = i, n = 0; while n < 512 { if kind(k) == "CANVAS" { return k }; guard let up = parent(k) else { return nil }; k = up; n += 1 }; return nil }
  /// The outermost layer on the way to a spot, and the one that is there, built anew.
  func found(_ s: DesignPair.Spot) throws -> (Node, Node) {
    guard let i = s.way.first, heads.indices.contains(i), !isGone(i) else { throw Refusal(message: "That isn’t there any more") }
    // Modes count from the moment one is read, and nothing around the layer has been read yet.
    var up = parent(i), deep = 0; while let q = up, deep < 512 { _ = try? load(q); if kind(q) == "CANVAS" { break }; up = parent(q); deep += 1 }; modes.check(); let top = try layer(i); modes.settle(top); var n = top
    for k in s.way.dropFirst() { guard let c = n.children.first(where: { $0.index == k }) else { throw Refusal(message: "That isn’t there any more") }; n = c }; return (top, n) }

  /// The main component a layer can be compared with: that of a copy, or the one a detached frame was once a copy of.
  public func origin(of n: Node) -> (main: Int, detached: Bool)? {
    if n.p.type == "INSTANCE" { return component(of: n).map { ($0, false) } }; guard n.p.type == "FRAME", !n.insideInstance, let d = (try? own(n.index))?["detachedSymbolId"], let g = (try? fields("SymbolId", d))?["guid"].flatMap({ try? read($0) { try $0.guid() } }) else { return nil }
    return position(g).flatMap { kind($0) == "SYMBOL" ? ($0, true) : nil } }
  /// Forgets which component a frame was once a copy of.
  public func forgetOrigin(_ n: Node) throws -> Step { guard origin(of: n)?.detached == true else { throw Refusal(message: "Its component isn’t known any more") }; return try step { s in note(n, s); try patch(n.index, ["detachedSymbolId": nil]) } }

  /// Everything there is to say about a record, wherever it is: a layer, a style or a variable. nil for what has no values, such as a page.
  func told(_ i: Int, _ look: Painter) -> (rows: [SpecRow], specs: Specs?)? {
    guard heads.indices.contains(i), !isGone(i) else { return nil }
    if kind(i) == "VARIABLE" {
      guard let v = modes.variable(guid(of: i)) else { return nil }; let names = v.set.map { modes.modes(of: $0) } ?? []; var o = [SpecRow("Variable", "Name", v.name)]
      for x in v.values { let n = names.first { $0.id == x.mode }?.name ?? "Value"
        switch x.value { case .color(let c): o.append(SpecRow("Variable", n, Specs.hex(c) + (c.count > 3 && c[3] < 0.995 ? "  \(Specs.num(c[3] * 100))%" : ""), color: c)); case .number(let k): o.append(SpecRow("Variable", n, Specs.num(CGFloat(k)))); case .text(let t): o.append(SpecRow("Variable", n, t))
        case .bool(let b): o.append(SpecRow("Variable", n, b ? "True" : "False")); case .link(let g): o.append(SpecRow("Variable", n, token(g)?.name ?? "Another variable", key: "\(g)")); case .formula(let f): o.append(SpecRow("Variable", n, "Expression", key: "\(f)")); case .motion(let m): o.append(SpecRow("Variable", n, "Motion", key: "\(m)")) } }
      return (o, nil) }
    guard !isPage(i), kind(i) != "VARIABLE_SET" else { return nil }
    // A style is kept as a layer that nobody sees. Only what it hands on counts.
    if (try? own(i))?["styleType"] != nil { guard let n = try? layer(i), let s = try? specs(n, around: false) else { return nil }; let words = n.p.type == "TEXT"; return (rows(n, s, whole: true).filter { words ? $0.section == "Typography" && !["Content", "Align"].contains($0.name) : ["Fill", "Effects"].contains($0.section) }, nil) }
    guard let top = climb(i)?.chain.dropLast().last ?? ground(i).map({ _ in i }), let home = try? found(.init(top)).0 else { return nil }; var n = home; for k in (climb(i)?.chain.dropLast().dropLast().reversed() ?? []) { guard let c = n.children.first(where: { $0.index == k }) else { return nil }; n = c }
    return withExtendedLifetime(home) { (try? specs(n)).map { (rows(n, $0, whole: false, look), $0) } } }
}
extension Engine {
  /// Everything there is to say about a record, see `Scene.told`. Takes the document for as long as reading that layer takes.
  public func told(_ i: Int) -> (rows: [SpecRow], specs: Specs?)? { sync { scene.told(i, Painter(sharing: painter)) } }
}

/// Two texts line by line.
public struct CodeDiff: Equatable, Sendable {
  public enum Side: UInt8, Sendable { case both, old, new }
  public struct Line: Equatable, Sendable { public let side: Side, text: String }
  public let lines: [Line]
  public var isSame: Bool { lines.allSatisfy { $0.side == .both } }
  /// nil: there is nothing on that side, and every line of the other is its own.
  public init(_ old: String?, _ new: String?) {
    func cut(_ s: String?) -> [Substring] { s.map { $0.split(separator: "\n", omittingEmptySubsequences: false) } ?? [] }
    let a = cut(old), b = cut(new); var head = 0; while head < min(a.count, b.count), a[head] == b[head] { head += 1 }
    var tail = 0; while tail < min(a.count, b.count) - head, a[a.count - 1 - tail] == b[b.count - 1 - tail] { tail += 1 }
    let x = Array(a[head..<(a.count - tail)]), y = Array(b[head..<(b.count - tail)]); var out = a.prefix(head).map { Line(side: .both, text: String($0)) }
    // The longest run of lines both have. Too much of it is told as gone and new.
    if x.count * y.count <= 4_000_000, !x.isEmpty, !y.isEmpty {
      let w = y.count + 1; var t = [Int32](repeating: 0, count: (x.count + 1) * w); for i in x.indices.reversed() { for j in y.indices.reversed() { t[i * w + j] = x[i] == y[j] ? t[(i + 1) * w + j + 1] + 1 : max(t[(i + 1) * w + j], t[i * w + j + 1]) } }
      var i = 0, j = 0; while i < x.count || j < y.count {
        if i < x.count, j < y.count, x[i] == y[j] { out.append(Line(side: .both, text: String(x[i]))); i += 1; j += 1 }
        else if j >= y.count || i < x.count && t[(i + 1) * w + j] >= t[i * w + j + 1] { out.append(Line(side: .old, text: String(x[i]))); i += 1 } else { out.append(Line(side: .new, text: String(y[j]))); j += 1 } }
    } else { out += x.map { Line(side: .old, text: String($0)) } + y.map { Line(side: .new, text: String($0)) } }
    lines = out + a.suffix(tail).map { Line(side: .both, text: String($0)) } }
}
