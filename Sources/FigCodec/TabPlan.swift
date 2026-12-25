import Foundation

/// A group of tabs: its name, its color and whether it is folded.
public struct TabGroup: Codable, Equatable, Sendable {
  public var id: String, name: String, color: Int, folded: Bool
  public init(id: String = UUID().uuidString, name: String = "", color: Int = 0, folded: Bool = false) { self.id = id; self.name = name; self.color = color; self.folded = folded }
  public static let colors = ["Gray", "Blue", "Purple", "Pink", "Red", "Green", "Teal"]
}

/// The order of the tabs. Pinned ones come first and are in no group. The tabs of a group stand together, and a group without tabs goes away.
public struct TabPlan: Equatable, Sendable {
  public struct Item: Equatable, Sendable { public var id: Int, pinned: Bool, group: String?
    public init(_ id: Int, pinned: Bool = false, group: String? = nil) { self.id = id; self.pinned = pinned; self.group = group } }
  public private(set) var items: [Item], groups: [TabGroup]
  public init(_ l: [Item], _ g: [TabGroup] = []) { items = l; groups = g; settle() }

  public func at(_ id: Int) -> Int? { items.firstIndex { $0.id == id } }
  public func group(_ g: String?) -> TabGroup? { g.flatMap { g in groups.first { $0.id == g } } }
  public func members(_ g: String) -> [Int] { items.filter { $0.group == g }.map(\.id) }
  public func isShown(_ i: Int) -> Bool { group(items[i].group)?.folded != true }
  private var pins: Int { items.prefix { $0.pinned }.count }

  private mutating func settle() {
    for i in items.indices where items[i].pinned || group(items[i].group) == nil { items[i].group = nil }
    var out = items.filter(\.pinned), seen: Set<String> = []
    for t in items where !t.pinned { guard let g = t.group else { out.append(t); continue }; if seen.insert(g).inserted { out += items.filter { $0.group == g } } }
    items = out; groups.removeAll { !seen.contains($0.id) }
  }
  /// The place behind the group a tab stands in, or behind the tab itself.
  private func behind(_ i: Int) -> Int { guard let g = items[i].group, let l = items.lastIndex(where: { $0.group == g }) else { return max(i + 1, pins) }; return l + 1 }

  // MARK: What people do

  /// A file just opened stands behind the one in front, but in no group.
  public mutating func add(_ id: Int, after: Int?) { items.removeAll { $0.id == id }; let k = after.flatMap(at).map(behind) ?? items.count; items.insert(Item(id), at: k); settle() }
  public mutating func drop(_ id: Int) { items.removeAll { $0.id == id }; settle() }
  /// The last of the pinned ones, or, let go, the first of the rest.
  public mutating func pin(_ id: Int, _ on: Bool) { guard let i = at(id), items[i].pinned != on else { return }; items.remove(at: i); items.insert(Item(id, pinned: on), at: pins); settle() }
  /// Into a group, at its end. A pinned tab is let go for that.
  public mutating func join(_ id: Int, _ g: String) {
    guard let i = at(id), items[i].group != g, let l = items.lastIndex(where: { $0.group == g }) else { return }
    items.remove(at: i); items.insert(Item(id, group: g), at: i < l ? l : l + 1); settle() }
  /// A group of its own, where the tab stands. Taken out of another one it stands behind that.
  public mutating func found(_ g: TabGroup, with id: Int) {
    guard let i = at(id), group(g.id) == nil else { return }; let k = items[i].group == nil ? max(i, pins - (items[i].pinned ? 1 : 0)) : behind(i) - 1
    items.remove(at: i); groups.append(g); items.insert(Item(id, group: g.id), at: k); settle() }
  /// Out of its group, to the place behind it.
  public mutating func leave(_ id: Int) { guard let i = at(id), items[i].group != nil else { return }; let k = behind(i) - 1; items.remove(at: i); items.insert(Item(id), at: k); settle() }
  /// The group goes, its tabs stay open where they are.
  public mutating func ungroup(_ g: String) { groups.removeAll { $0.id == g }; settle() }
  public mutating func change(_ g: String, _ f: (inout TabGroup) -> Void) { guard let i = groups.firstIndex(where: { $0.id == g }) else { return }; let id = groups[i].id; f(&groups[i]); groups[i].id = id }
  /// To a place among the others, counted without it, and into the group that is there.
  public mutating func move(_ id: Int, to k: Int, _ g: String?) {
    guard let i = at(id) else { return }; var t = items.remove(at: i); let p = pins; t.group = t.pinned ? nil : g
    items.insert(t, at: t.pinned ? min(max(k, 0), p) : min(max(k, p), items.count)); settle() }
  /// The whole group to a place among the others, counted without its tabs. It never lands inside another group.
  public mutating func move(group g: String, to k: Int) {
    let l = items.filter { $0.group == g }; guard !l.isEmpty else { return }; items.removeAll { $0.group == g }; var k = min(max(k, pins), items.count)
    while k > 0, k < items.count, let h = items[k].group, items[k - 1].group == h { k += 1 }; items.insert(contentsOf: l, at: k); settle() }

  // MARK: Which one is in front

  /// The next or the one before, around the ends. Tabs of folded groups are passed over.
  public func turn(_ id: Int?, _ d: Int) -> Int? {
    let l = items.indices.filter { isShown($0) || items[$0].id == id }.map { items[$0].id }; guard !l.isEmpty else { return nil }
    guard let id, let i = l.firstIndex(of: id) else { return d > 0 ? l.first : l.last }; return l[((i + d) % l.count + l.count) % l.count] }
  /// Which one takes over from one that is folded away or closed: the next that shows, or the last before it.
  public func heir(_ id: Int) -> Int? {
    guard let i = at(id) else { return nil }; return (items.indices.dropFirst(i + 1).first { isShown($0) } ?? items.indices.prefix(i).last { isShown($0) }).map { items[$0].id } }
}

/// Where everything stands in the bar of tabs: the pinned ones, the names of groups and the tabs, before anything is scrolled.
public struct TabLayout: Sendable {
  public enum Kind: Equatable, Sendable { case tab(Int), group(String) }
  public struct Part: Equatable, Sendable { public var kind: Kind, group: String?, x: CGFloat, wide: CGFloat; public var end: CGFloat { x + wide }; public var middle: CGFloat { x + wide / 2 } }
  public private(set) var parts: [Part] = [], whole: CGFloat = 0, lead: CGFloat = 0, each: CGFloat = 0
  public static let small: CGFloat = 40, most: CGFloat = 190, least: CGFloat = 92
  /// `names`: how wide the name of a group is. `open`: how far a group is unfolded, from 0 to 1, while it moves.
  public init(_ p: TabPlan, room: CGFloat, names: (TabGroup) -> CGFloat, open: (TabGroup) -> CGFloat = { $0.folded ? 0 : 1 }) {
    let part = Dictionary(p.groups.map { ($0.id, max(0, min(1, open($0)))) }, uniquingKeysWith: { a, _ in a }), chips = Dictionary(p.groups.map { ($0.id, names($0)) }, uniquingKeysWith: { a, _ in a })
    lead = CGFloat(p.items.prefix { $0.pinned }.count) * Self.small; let count = p.items.reduce(CGFloat(0)) { $0 + ($1.pinned ? 0 : $1.group.flatMap { part[$0] } ?? 1) }
    each = min(Self.most, max(Self.least, (room - lead - chips.values.reduce(0, +)) / max(count, 1))); var x: CGFloat = 0, last: String?
    for (i, t) in p.items.enumerated() {
      if let g = t.group, g != last { let w = chips[g] ?? 0; parts.append(Part(kind: .group(g), group: g, x: x, wide: w)); x += w }; last = t.group
      let w = t.pinned ? Self.small : each * (t.group.flatMap { part[$0] } ?? 1); parts.append(Part(kind: .tab(i), group: t.group, x: x, wide: w)); x += w }
    whole = x }
  public func tab(_ i: Int) -> Part? { parts.first { $0.kind == .tab(i) } }
  /// The whole of a group, from its name to its last tab.
  public func reach(_ g: String) -> ClosedRange<CGFloat>? { guard let a = parts.first(where: { $0.group == g }), let b = parts.last(where: { $0.group == g }) else { return nil }; return a.x...max(b.end, a.x) }

  /// Where a dragged tab goes: its place among the others and the group there. Made for the bar without that tab, so a tab that has moved doesn't jump back.
  /// Between the name of a group and the end of its last tab it is in the group. A folded group is passed over.
  public static func spot(_ id: Int, at x: CGFloat, _ p: TabPlan, room: CGFloat, names: (TabGroup) -> CGFloat) -> (to: Int, group: String?) {
    guard let i = p.at(id) else { return (0, nil) }; var q = p; let pinned = p.items[i].pinned; q.drop(id); let l = TabLayout(q, room: room, names: names)
    if pinned { let n = q.items.prefix { $0.pinned }.count; return (min(max(Int(x / small), 0), n), nil) }
    var to = q.items.prefix { $0.pinned }.count, g: String?, k = 0
    while k < l.parts.count { let a = l.parts[k]; defer { k += 1 }
      switch a.kind {
      case .tab(let n): if q.items[n].pinned { continue }; guard x > a.middle else { return (to, g) }; to = n + 1; g = nil; if let h = a.group, x < a.end || l.parts.indices.contains(k + 1) && l.parts[k + 1].group == h { g = h }
      case .group(let h): guard x > a.middle else { return (to, nil) }
        if q.group(h)?.folded == true { let n = q.members(h).count; to += n; k += n; g = nil } else { g = h } } }
    return (to, g) }
  /// Where a dragged group goes, among the others.
  public static func spot(group g: String, at x: CGFloat, _ p: TabPlan, room: CGFloat, names: (TabGroup) -> CGFloat) -> Int {
    var q = p; for id in p.members(g) { q.drop(id) }; let l = TabLayout(q, room: room, names: names); var to = q.items.prefix { $0.pinned }.count, k = to
    while k < q.items.count { if let h = q.items[k].group, let r = l.reach(h) { guard x > (r.lowerBound + r.upperBound) / 2 else { break }; k += q.members(h).count } else { guard let t = l.tab(k), x > t.middle else { break }; k += 1 }; to = k }
    return to }
}
