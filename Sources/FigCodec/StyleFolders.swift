import Foundation

/// Something in the list of styles that can be chosen, moved or deleted: a style, or a folder with everything in it.
public enum StylePick: Hashable, Sendable { case style(GUID), folder([String]) }
/// A line of that list. Folders are where the first of their styles is, and hold all of them, however the file orders them.
public enum StyleRow { case folder([String], count: Int, open: Bool), style(SharedStyle, deep: Int)
  public var pick: StylePick { switch self { case .folder(let p, _, _): return .folder(p); case .style(let s, _): return .style(s.id) } }
  public var deep: Int { switch self { case .folder(let p, _, _): return p.count - 1; case .style(_, let n): return n } }
}

extension SharedStyle {
  /// The folders it is in, from the outside in, and its own name last. Empty parts don't count.
  public var parts: [String] { Self.parts(name) }
  public var folders: [String] { Array(parts.dropLast()) }
  static func parts(_ s: String) -> [String] { let l = s.split(separator: "/").map { $0.trimmingCharacters(in: .whitespaces) }.filter { !$0.isEmpty }; return l.isEmpty ? [s] : l }
  /// The list with folders kept together. Those in `shut` say how much they hold and don't show it.
  public static func rows(_ l: [SharedStyle], shut: Set<[String]> = []) -> [StyleRow] {
    var out: [StyleRow] = []
    func go(_ l: [(s: SharedStyle, p: [String])], _ at: [String]) {
      let n = at.count; var held: [String: [(s: SharedStyle, p: [String])]] = [:]; for x in l where x.p.count > n + 1 { held[x.p[n], default: []].append(x) }
      for x in l { guard x.p.count > n + 1 else { out.append(.style(x.s, deep: n)); continue }; let f = x.p[n]; guard let all = held.removeValue(forKey: f) else { continue }
        let path = at + [f], open = !shut.contains(path); out.append(.folder(path, count: all.count, open: open)); if open { go(all, path) } } }
    go(l.map { ($0, $0.parts) }, []); return out }
  /// The styles in the order of that list.
  static func arranged(_ l: [SharedStyle]) -> [SharedStyle] { rows(l).compactMap { if case .style(let s, _) = $0 { return s }; return nil } }
}

/// Several styles at once, and folders of them. A folder is only a part of the names of its styles.
extension Scene {
  /// Whether a step is about the styles themselves, so that lists of them are out of date.
  public func touchesStyles(_ s: Step) -> Bool {
    func isStyle(_ i: Int) -> Bool { guard ["TEXT", "ROUNDED_RECTANGLE", "RECTANGLE", "FRAME"].contains(kind(i)), let p = parent(i) else { return false }; return kind(p) == "CANVAS" && !pages.contains(p) }
    return s.records.count > 5000 || s.records.keys.contains(where: isStyle) }
  private func own(styles k: StyleKind) -> [SharedStyle] { SharedStyle.arranged(sharedStyles(k).filter(\.isOwn)) }
  private func inside(_ p: [String], _ s: SharedStyle) -> Bool { s.folders.starts(with: p) }
  /// The styles behind what is chosen, in the order of the list. What lies in a chosen folder counts once.
  public func styles(_ l: [StylePick], _ k: StyleKind) -> [SharedStyle] {
    let ids = Set(l.compactMap { if case .style(let g) = $0 { return g }; return nil } as [GUID]), folders = l.compactMap { if case .folder(let p) = $0 { return p }; return nil } as [[String]]
    return own(styles: k).filter { s in ids.contains(s.id) || folders.contains { inside($0, s) } } }
  /// A name in a folder, written the way the styles there are: "A / B" or "A/B".
  private func named(_ parts: [String], _ like: SharedStyle, _ all: [SharedStyle]) -> String {
    let near = parts.dropLast().isEmpty ? nil : all.first { $0.id != like.id && inside(Array(parts.dropLast()), $0) } ?? all.first { $0.id != like.id && inside(Array(parts.prefix(1)), $0) }
    let model = near?.name ?? like.name; return parts.joined(separator: model.contains(" / ") ? " / " : "/") }
  /// Writes new names and a new order. `order` is the whole list of a kind as it should be: only styles that are not where they belong get another place.
  private func write(_ names: [GUID: String], _ order: [SharedStyle], moved: Set<GUID>, _ s: Step) throws {
    var last = ""
    for (i, x) in order.enumerated() { var ch: [String: Data?] = [:]; if let n = names[x.id], n != x.name { ch["name"] = encoded(text: n) }
      func after(_ a: String, _ b: String) -> Bool { b.utf8.lexicographicallyPrecedes(a.utf8) }
      if moved.contains(x.id) || !after(x.order, last) { let next = order[(i + 1)...].first { !moved.contains($0.id) && after($0.order, last) }?.order; last = Self.between(last, next); ch["sortPosition"] = encoded(text: last) } else { last = x.order }
      if !ch.isEmpty { note(x.node, s); try patch(x.node, ch) } } }
  private func mine(_ l: [StylePick], _ k: StyleKind) throws -> [SharedStyle] {
    let all = styles(l, k); guard !all.isEmpty else { throw Refusal(message: sharedStyles(k).contains { s in !s.isOwn && l.contains(.style(s.id)) } ? "These styles come from another file and are changed there" : "Those styles aren't there any more") }; return all }

  /// Puts what is chosen in a new folder, inside the folders all of it is in already. The folder is where the first of it was.
  public func group(styles l: [StylePick], _ k: StyleKind, _ name: String = "New folder") throws -> (Step, [String]) {
    let l = l.filter { p in !l.contains { q in if case .folder(let f) = q, q != p { switch p { case .folder(let x): return x.starts(with: f); case .style: return false } }; return false } }
    let some = try mine(l, k), all = own(styles: k), ids = Set(some.map(\.id)), chosen = l.compactMap { if case .folder(let p) = $0 { return Array(p.dropLast()) }; return nil } as [[String]]
    let homes = some.filter { s in !l.contains { if case .folder(let p) = $0 { return inside(p, s) }; return false } }.map(\.folders) + chosen
    var up = homes[0]; for h in homes { while !h.starts(with: up) { up.removeLast() } }
    let taken = Set(all.filter { inside(up, $0) && $0.folders.count > up.count }.map { $0.folders[up.count] }), plain = SharedStyle.parts(name); var n = plain, i = 2; while n.count == 1, taken.contains(n[0]) { n = ["\(plain[0]) \(i)"]; i += 1 }
    let to = up + n, names = Dictionary(uniqueKeysWithValues: some.map { ($0.id, named(to + $0.parts.dropFirst(up.count), $0, all)) }); var order = all.filter { !ids.contains($0.id) || $0.id == some[0].id }
    if let at = order.firstIndex(where: { $0.id == some[0].id }) { order.insert(contentsOf: some.dropFirst(), at: at + 1) }
    // Beside the folder it was the first of, when it leaves the middle of another one.
    return (try step { s in try write(names, order, moved: order.map(\.id) == all.map(\.id) ? [] : ids, s) }, to) }

  /// Moves what is chosen into the folder `path`, which is empty for the list itself: in front of `before`, or behind everything there.
  /// Folders go with everything in them, and with one of the same name they become one.
  public func move(styles l: [StylePick], _ k: StyleKind, into path: [String], before: StylePick?) throws -> (Step, [StylePick]) {
    let some = try mine(l, k), all = own(styles: k), ids = Set(some.map(\.id)), folders = (l.compactMap { if case .folder(let p) = $0 { return p }; return nil } as [[String]]).sorted { $0.count < $1.count }
    for f in folders where path.starts(with: f) { throw Refusal(message: "A folder can't go into itself") }
    func new(_ s: SharedStyle) -> [String] { if let f = folders.first(where: { inside($0, s) }) { return path + s.parts.dropFirst(f.count - 1) }; return path + s.parts.suffix(1) }
    let rest = all.filter { !ids.contains($0.id) }
    func at(_ p: StylePick) -> Int? { switch p { case .style(let g): return rest.firstIndex { $0.id == g }; case .folder(let f): return rest.firstIndex { inside(f, $0) } } }
    // What it should go in front of may be one of those that move: then the next that stays.
    var spot = before.flatMap(at); if spot == nil, let b = before { let from: Int? = switch b { case .style(let g): all.firstIndex { $0.id == g }; case .folder(let f): all.firstIndex { inside(f, $0) } }
      if let from, let stays = all[from...].first(where: { !ids.contains($0.id) && inside(path, $0) }) { spot = rest.firstIndex { $0.id == stays.id } } }
    // Behind everything in the folder, or where the folder was when all of it moves.
    let place = spot ?? rest.lastIndex { inside(path, $0) }.map { $0 + 1 } ?? (path.isEmpty ? nil : all.firstIndex { inside(path, $0) }.map { k in all[..<k].filter { !ids.contains($0.id) }.count }) ?? rest.count; var order = rest; order.insert(contentsOf: some, at: place)
    let names = Dictionary(uniqueKeysWithValues: some.map { s in let p = new(s); return (s.id, p == s.parts ? s.name : named(p, s, rest)) })
    let step = try step { s in try write(names, order, moved: order.map(\.id) == all.map(\.id) ? [] : ids, s) }
    return (step, l.map { p in if case .folder(let f) = p { return .folder(path + f.suffix(1)) }; return p }) }

  /// A new name for one folder. "A/B" makes it a folder in a folder.
  public func rename(folder p: [String], _ k: StyleKind, to name: String) throws -> (Step, [String]) {
    let new = SharedStyle.parts(name); guard !p.isEmpty, name.contains(where: { $0 != "/" && !$0.isWhitespace }) else { throw Refusal(message: "A folder needs a name") }
    let all = own(styles: k), some = try mine([.folder(p)], k), to: [String] = Array(p.dropLast()) + new
    return (try step { s in for x in some { let n: [String] = to + Array(x.parts.dropFirst(p.count)); if n == x.parts { continue }; note(x.node, s); try patch(x.node, ["name": encoded(text: named(n, x, [x] + all))]) } }, to) }
  /// Deletes what is chosen. Layers keep how they look.
  public func delete(styles l: [StylePick], _ k: StyleKind) throws -> (Step, Int) { let some = try mine(l, k); return (try recorded { for s in some { _ = try delete(s) } }, some.count) }
  /// Copies of what is chosen, right below it.
  public func duplicate(styles l: [StylePick], _ k: StyleKind) throws -> (Step, [SharedStyle]) {
    let some = try mine(l, k); var made: [GUID] = []
    let s = try recorded { for s in some { made.append(try duplicate(style: s).1.id) }; guard some.count > 1 else { return }
      let ids = Set(made), all = own(styles: k).filter { !ids.contains($0.id) }, new = made.compactMap { g in sharedStyles(k).first { $0.id == g } }; var order = all; order.insert(contentsOf: new, at: (all.firstIndex { $0.id == some.last!.id } ?? all.count - 1) + 1)
      try write([:], order, moved: ids, recorder!) }
    return (s, sharedStyles(k).filter { made.contains($0.id) }) }
}
