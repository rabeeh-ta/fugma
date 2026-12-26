import Foundation
import CoreGraphics

/// Links to variables and modes on copies, as real files have them. The record of a copy holds what is in force: its component's, with what the copy says itself in the place
/// of that (4,036 of 4,036 copies in real files that say something about variables, and 357 of 357 that say something about modes). What the copy says is among its changes,
/// where a number or a set without anything behind it stands for "nothing decides this here".
extension Scene {
  /// One entry of a list of links: the number it is about, whether it leads nowhere, and whether a property of the component around it decides, which is no link to a variable.
  struct Tie { let field: Int, raw: Data, bare: Bool, prop: Bool }
  func ties(_ d: Data?) throws -> [Tie] {
    guard let d else { return [] }
    return try items("VariableDataMapEntry", fields("VariableDataMap", d)["entries"]).compactMap { e in let f = try fields("VariableDataMapEntry", e); guard let k = f["variableField"] else { return nil }
      let v = try f["variableData"].flatMap { try fields("VariableData", $0)["value"] }.map { try fields("VariableAnyValue", $0) }; return Tie(field: try read(k) { try $0.varuint() }, raw: e, bare: f["variableData"] == nil, prop: v?["propRefValue"] != nil) } }
  func list(_ l: [Data], like all: [Data?]) throws -> Data? {
    guard !l.isEmpty else { return nil }
    for d in all { if let d, try Set(items("VariableDataMapEntry", fields("VariableDataMap", d)["entries"])) == Set(l) { return d } }
    return try rewrite("VariableDataMap", Data([0]), ["entries": encoded(list: l)]) }
  /// Files of format 110 have the newer of the two lists alone, on all 55,026 components and instances with links in a real one. Files of 101 and 106 have both, and both say the same.
  var newerAlone: Bool { doc.version >= 110 && knows("NodeChange", Self.maps[1]) }
  /// What a record or a change says about links, in both lists, whichever it has them in. Where they differ the newer one counts, as in drawing.
  func both(_ f: [String: Data]) throws -> [String: Data] {
    let m = Self.maps; guard f[m[0]] != nil || f[m[1]] != nil else { return f }; let a = try ties(f[m[0]]).filter { !$0.prop }, b = try ties(f[m[1]]), plain = b.filter { !$0.prop }, all = Set(b.map(\.field)), some = Set(plain.map(\.field)); var out = f
    out[m[0]] = try list((plain + a.filter { !some.contains($0.field) }).map(\.raw), like: [f[m[0]]]); out[m[1]] = try list((b + a.filter { !all.contains($0.field) }).map(\.raw), like: [f[m[1]]]); return out }
  /// Changes to a record or an entry that has the fields `has`, without the older list where the file writes only the newer one. A list that is there stays, and says the same.
  func lean(_ ch: [String: Data?], _ has: [String: Data]) throws -> [String: Data?] {
    let m = Self.maps; guard newerAlone else { return ch }
    if let old = has[m[0]] { guard !ch.keys.contains(m[0]), let n = ch[m[1]] else { return ch }; let same = try list(ties(n).filter { !$0.prop }.map(\.raw), like: [old]); return same == old ? ch : ch.merging([m[0]: same]) { $1 } }
    guard let v = ch[m[0]], let v else { return ch }; let new: Data? = if let n = ch[m[1]] { n } else { has[m[1]] }, there = Set(try ties(new).map(\.field))
    guard try ties(v).allSatisfy({ there.contains($0.field) }) else { return ch }; var out = ch; out.removeValue(forKey: m[0]); return out }
  /// Numbers that grow with a scaled copy. Its limits aren't among them: no real file has a link for one there.
  static let lengths: Set<Int> = [1, 4, 5, 6, 7, 8, 9, 12, 13, 14, 15, 16, 17, 18, 19, 20, 21, 23]
  /// The variable and the number in a link that multiplies. The record of a scaled copy has its lengths that way: size, corners, padding and gap (1,225 of 1,225 such links in real files: 16 times 0.875 for one drawn 14 wide),
  /// while the copy itself names the variable alone, which speaks of the component's measure.
  func times(_ any: [String: Data]) throws -> (alias: Data, by: CGFloat)? {
    guard let e = any["expressionValue"] else { return nil }; let x = try fields("Expression", e); guard x["expressionFunction"] == enumeration("ExpressionFunction", "MULTIPLY") else { return nil }; var a: Data?, by: CGFloat?
    for d in try items("VariableData", x["expressionArguments"]) { guard let v = try fields("VariableData", d)["value"] else { return nil }; let f = try fields("VariableAnyValue", v); if let q = f["alias"] { a = q } else if let q = f["floatValue"] { by = number(q) } }
    return a.flatMap { a in by.map { (a, $0) } } }
  /// The same entry for a record drawn `k` times as large as its component, or with 1 the plain one.
  func scaled(tie raw: Data, _ k: CGFloat) throws -> Data {
    let f = try fields("VariableDataMapEntry", raw); guard let c = f["variableField"], Self.lengths.contains(try read(c) { try $0.varuint() }), let d = f["variableData"], let v = try fields("VariableData", d)["value"] else { return raw }
    let any = try fields("VariableAnyValue", v), was = try times(any); guard let a = any["alias"] ?? was?.alias else { return raw }; if let was, abs(was.by - k) < 1e-5 { return raw }; if was == nil, abs(k - 1) < 1e-6 { return raw }
    let plain = try rewrite("VariableData", Data([0]), ["value": rewrite("VariableAnyValue", Data([0]), ["alias": a]), "dataType": enumeration("VariableDataType", "ALIAS"), "resolvedDataType": enumeration("VariableResolvedDataType", "FLOAT")]); if abs(k - 1) < 1e-6 { return try rewrite("VariableDataMapEntry", raw, ["variableData": plain]) }
    guard doc.schema.index["ExpressionFunction"].flatMap({ doc.schema.defs[$0].id("MULTIPLY") }) != nil else { return raw }
    let by = try rewrite("VariableData", Data([0]), ["value": rewrite("VariableAnyValue", Data([0]), ["floatValue": encoded(k)]), "dataType": enumeration("VariableDataType", "FLOAT"), "resolvedDataType": enumeration("VariableResolvedDataType", "FLOAT")])
    let e = try rewrite("Expression", Data([0]), ["expressionFunction": enumeration("ExpressionFunction", "MULTIPLY"), "expressionArguments": encoded(list: [by, plain])])
    return try rewrite("VariableDataMapEntry", raw, ["variableData": rewrite("VariableData", Data([0]), ["value": rewrite("VariableAnyValue", Data([0]), ["expressionValue": e]), "dataType": enumeration("VariableDataType", "EXPRESSION"), "resolvedDataType": enumeration("VariableResolvedDataType", "FLOAT")])]) }
  /// A list with its lengths for a record drawn `k` times as large. What is there already in that way keeps its bytes.
  func scaled(ties d: Data?, _ k: CGFloat, like has: [Data?] = []) throws -> Data? {
    guard let d else { return nil }; let l = try ties(d).map(\.raw), new = try l.map { try scaled(tie: $0, k) }; return new == l ? d : try list(new, like: has) }
  static let linkLists: Set<String> = Set(maps + ["variableModeBySetMap"])
  /// What stands on a copy's record. `has`: what is there now, whose properties stay. `bare` keeps what leads nowhere, for a layer in a copy, which has no record of its own.
  func inForce(_ base: Data?, _ said: Data?, _ has: Data? = nil, bare: Bool = false) throws -> Data? {
    let own = try ties(said).filter { !$0.prop }, gone = Set(own.map(\.field)); return try list(ties(base).filter { (bare || !$0.bare && !$0.prop) && !gone.contains($0.field) }.map(\.raw) + own.filter { bare || !$0.bare }.map(\.raw) + ties(has).filter(\.prop).map(\.raw), like: [has, base, said]) }
  /// The links `base` without those of numbers that a change `g` gives a value and doesn't name a variable for: such a number follows nothing. Real files say so each time for widths and heights (608 of 608), and have no other case;
  /// older versions of this program didn't.
  func silenced(_ base: Data?, _ g: [String: Data], _ m: String) throws -> Data? {
    let codes = Set(g.keys.flatMap { Bound.fields[$0] ?? [] }); guard base != nil, !codes.isEmpty else { return base }; let named = Set(try ties(g[m]).map(\.field)), all = try ties(base), stay = all.filter { !codes.contains($0.field) || named.contains($0.field) || $0.prop }
    return stay.count == all.count ? base : try list(stay.map(\.raw), like: []) }
  /// What component `f` hands on to its copies: all its links but the one for whether it shows. That is each copy's own, as whether it is hidden is: in real files 410 copies are hidden
  /// beside a component that shows, and none of them says so among its changes. No real file has a component that follows a variable there.
  func handed(_ f: [String: Data]) throws -> [String: Data] {
    var out = f; for m in Self.maps { guard let d = f[m] else { continue }; let l = try ties(d); if l.contains(where: { $0.field == 10 && !$0.prop }) { out[m] = try list(l.filter { $0.field != 10 || $0.prop }.map(\.raw), like: []) } }; return out }
  /// All three lists on a record `out`, from the component's and what the copy says: `said` has all of that. `f` is the record as it was.
  func stand(_ out: inout [String: Data], _ main: [String: Data], _ said: [String: Data], _ f: [String: Data]) throws {
    let m = Self.maps, base = try both(handed(main)), own = try both(said), now = try both(f); for n in m { out[n] = try inForce(silenced(base[n], own, n), own[n], n == m[1] ? now[n] : nil) }; out["variableModeBySetMap"] = try modesInForce(main["variableModeBySetMap"], said["variableModeBySetMap"])
    let k = try factor(f); if abs(k - 1) > 1e-6 { for n in m { out[n] = try scaled(ties: out[n], k, like: [f[n]]) } }
    if newerAlone, f[m[0]] == nil { out[m[0]] = nil } }
  /// What copy `f` says about itself.
  func saidLinks(_ f: [String: Data], _ s: Int) throws -> [String: Data] {
    let names = try selves(s); return try overrides(f).filter { names.contains($0.path) }.reduce(into: [:]) { o, e in for (n, v) in try fields("NodeChange", e.data) { o[n] = v } } }
  /// The record of a copy with its links and modes as they are in force, also where an older version of Fugma left some of them out.
  func standingLinks(_ f: [String: Data]) throws -> [String: Data] {
    guard let g = try f["symbolData"].flatMap({ try fields("SymbolData", $0)["symbolID"] }).map({ try read($0) { try $0.guid() } }), let s = byGUID[g] else { return f }
    var out = f; try stand(&out, own(s), saidLinks(f, s), f); return out }
  /// What a copy has to say about itself after its record got the lists in `ch`. nil takes a list out of its changes.
  func says(_ ch: [String: Data?], _ f: [String: Data], _ main: [String: Data], _ was: [String: Data], valued: Set<String> = []) throws -> [String: Data?] {
    var out: [String: Data?] = [:]; let m = "variableModeBySetMap"; if let v = ch[m] { out[m] = .some(try modesToSay(v, over: main[m], was[m])) }
    // Properties of the component around it stand in the second list alone. When only those change, nothing about variables does.
    guard ch.keys.contains(where: Self.maps.contains) else { return out }; let scale = try factor(f); do { let main = try both(handed(main)), was = try both(was); var f = try both(f); if abs(scale - 1) > 1e-6 { for n in Self.maps { f[n] = try scaled(ties: f[n], 1, like: [main[n], was[n]]) } }
      let codes = Set(valued.flatMap { Bound.fields[$0] ?? [] }), k = Self.maps[0]
      if ch[k] == nil, try codes.isDisjoint(with: ties(main[k]).map(\.field)), try Set(ties(inForce(main[k], was[k])).map(\.raw)) == Set(ties(f[k]).map(\.raw)) { return out }
      for n in Self.maps where knows("NodeChange", n) { var l = try toSay(f[n], over: main[n], was[n])
        // Beside a value of its own the same variable as the component's has to be named, or the value would stand for itself.
        if l == nil, !codes.isEmpty { let now = try ties(f[n]).filter { !$0.bare && !$0.prop }; if now.contains(where: { codes.contains($0.field) }) { l = try list(now.map(\.raw), like: [was[n]]) } }
        out[n] = .some(l) } }
    return out }
  /// Whether what a copy says decides its width or its height in another way than its component.
  func tiesSize(_ said: Data?, over base: Data?) throws -> Bool { let b = Set(try ties(base).map(\.raw)); return try ties(said).contains { ($0.field == 12 || $0.field == 13) && !b.contains($0.raw) } }
  /// The links a copy says itself about component `a`, for when it shows `b` instead: what it only repeated goes. `off`: numbers it says nothing about any more.
  func rebased(_ e: [String: Data], from a: [String: Data], to b: [String: Data], without off: Set<Int> = []) throws -> [String: Data?] {
    var out: [String: Data?] = [:]; let had = e, e = try both(e), a = try both(a), b = try both(b)
    for n in Self.maps where knows("NodeChange", n) { let v = e[n], old = try ties(a[n]).filter { !$0.bare && !$0.prop }, raws = Set(old.map(\.raw)), has = Set(old.map(\.field))
      let mine = try ties(v).filter { !$0.prop && !off.contains($0.field) && ($0.bare ? has.contains($0.field) : !raws.contains($0.raw)) }.map(\.raw)
      // A value of its own stays, whatever the new component has a variable for.
      let said = try list(mine, like: []); var g = e; g[n] = said; let now = try inForce(silenced(b[n], g, n), said), codes = Set(e.keys.flatMap { Bound.fields[$0] ?? [] }); var new = try toSay(now, over: b[n], v)
      if new == nil, try ties(said).contains(where: { !$0.bare && codes.contains($0.field) }) { new = now }; if new != v { out[n] = .some(new) } }
    return try lean(out, had) }
  /// What a copy has to say itself so that `now` is in force. nil when that is what its component has. Like in real files it names every link then, not only its own.
  func toSay(_ now: Data?, over base: Data?, _ was: Data?) throws -> Data? {
    let a = try ties(now).filter { !$0.bare && !$0.prop }, b = try ties(base).filter { !$0.bare && !$0.prop }, there = Set(a.map(\.field)); if Set(a.map(\.raw)) == Set(b.map(\.raw)) { return nil }
    let none = Set(b.map(\.field)).union(try ties(was).filter(\.bare).map(\.field)).subtracting(there)
    return try list(a.map(\.raw) + none.sorted().map { try rewrite("VariableDataMapEntry", Data([0]), ["variableField": encoded($0)]) }, like: [was]) }

  // MARK: Modes
  private func chosen(_ d: Data?) throws -> [(set: Data, mode: Data?, raw: Data)] {
    guard let d else { return [] }; return try items("VariableModeBySetMapEntry", fields("VariableModeBySetMap", d)["entries"]).compactMap { e in let f = try fields("VariableModeBySetMapEntry", e); return f["variableSetID"].map { ($0, f["variableModeID"], e) } } }
  private func modeList(_ l: [Data], like all: [Data?]) throws -> Data? {
    guard !l.isEmpty else { return nil }; for d in all { if let d, try Set(chosen(d).map(\.raw)) == Set(l) { return d } }; return try rewrite("VariableModeBySetMap", Data([0]), ["entries": encoded(list: l)]) }
  func modesInForce(_ base: Data?, _ said: Data?, bare: Bool = false) throws -> Data? {
    let own = try chosen(said), gone = Set(own.map(\.set)); return try modeList(chosen(base).filter { (bare || $0.mode != nil) && !gone.contains($0.set) }.map(\.raw) + own.filter { bare || $0.mode != nil }.map(\.raw), like: [base, said]) }
  /// Which modes a copy has to name so that `now` is in force. A set without a mode is Auto, though the component has a mode for it.
  func modesToSay(_ now: Data?, over base: Data?, _ was: Data?) throws -> Data? {
    let a = try chosen(now).filter { $0.mode != nil }, b = try chosen(base).filter { $0.mode != nil }, there = Set(a.map(\.set)), same = Set(b.map(\.raw))
    let none = Set(b.map(\.set)).union(try chosen(was).filter { $0.mode == nil }.map(\.set)).subtracting(there)
    // A set that is named and says the same as the component stays named.
    let named = Set(try chosen(was).map(\.set)), own = a.filter { !same.contains($0.raw) || named.contains($0.set) }
    if own.isEmpty, Set(b.map(\.set)).subtracting(there).isEmpty, !own.contains(where: { !same.contains($0.raw) }) { return nil }
    return try modeList(own.map(\.raw) + none.sorted { $0.lexicographicallyPrecedes($1) }.map { try rewrite("VariableModeBySetMapEntry", Data([0]), ["variableSetID": $0]) }, like: [was]) }

  /// The interactions on the record of a copy that shows component `s`: those of the component and its own, without the ones it took away.
  func played(_ f: [String: Data], as s: Int) throws -> Data? {
    let names = try selves(s), says = try overrides(f).filter { names.contains($0.path) }.flatMap { try items("PrototypeInteraction", fields("NodeChange", $0.data)["prototypeInteractions"]) }
    return try played(f, items("PrototypeInteraction", own(s)["prototypeInteractions"]), says) }
  func played(_ f: [String: Data], _ its: [Data], _ says: [Data]) throws -> Data? {
    guard !says.isEmpty else { return its.isEmpty ? nil : encoded(list: its) }
    let gone = Set(try says.filter { try fields("PrototypeInteraction", $0)["isDeleted"].map { $0 != Data([0]) } ?? false }.compactMap { try linkID($0) }), mine = Set(try says.compactMap { try linkID($0) }), has = Dictionary(try items("PrototypeInteraction", f["prototypeInteractions"]).compactMap { d in try linkID(d).map { ($0, d) } }, uniquingKeysWith: { a, _ in a })
    var out: [Data] = [], seen = Set<Data>(); for d in its { guard let id = try linkID(d) else { out.append(d); continue }; seen.insert(id); if !gone.contains(id) { out.append(mine.contains(id) ? has[id] ?? d : d) } }
    // One that only says where the component's leads instead has nothing to change here: the component was another one.
    for d in says { if let id = try linkID(d), !gone.contains(id), try fields("PrototypeInteraction", d)["event"] != nil, seen.insert(id).inserted { out.append(has[id] ?? d) } }
    return out.isEmpty ? nil : encoded(list: out) }

  /// A layer that belongs to no copy any more says only what it follows, not what it doesn't.
  func plainLinks(_ r: inout [String: Data]) throws {
    for m in Self.maps { if let v = r[m] { r[m] = try list(ties(v).filter { !$0.bare }.map(\.raw), like: [v]) } }; if let v = r["variableModeBySetMap"] { r["variableModeBySetMap"] = try modesInForce(nil, v) } }
  /// What a layer in copy `host` has before that one says anything: its links alone.
  func merged(_ n: Node, without host: Node) throws -> [String: Data] {
    var f = try own(n.index), path = [try key(n)], k = n.nearest; if let s = component(of: n), n.p.symbol == guid(of: s) { f = try dressed(f, as: s) }
    var out = try both(f).filter { Self.linkLists.contains($0.key) }
    while let c = k, c !== host { for e in try overrides(own(c.index)) where e.path == path { let g = try both(fields("NodeChange", e.data)); for m in Self.maps { out[m] = try silenced(out[m], g, m); if let v = g[m] { out[m] = try inForce(out[m], v, bare: true) } } }; path.insert(try key(c), at: 0); k = c.insideInstance ? c.nearest : nil }
    return out }

  /// The links of a main component's layer `f` once it takes over what a copy says in `e` about these numbers.
  func taken(over e: [String: Data], _ codes: Set<Int>, by f: [String: Data]) throws -> [String: Data?] {
    var out: [String: Data?] = [:]; let e = try both(e), f = try both(f)
    for m in Self.maps { let said = try ties(e[m]).filter { codes.contains($0.field) && !$0.prop }; guard !said.isEmpty else { continue }; let gone = Set(said.map(\.field))
      out[m] = .some(try list(ties(f[m]).filter { $0.prop || !gone.contains($0.field) }.map(\.raw) + said.filter { !$0.bare }.map(\.raw), like: [f[m]])) }
    return out }

  /// The names of the fields that a copy says about this layer, itself or one in it.
  func saidFields(_ n: Node) throws -> [String] {
    if n.insideInstance { let at = try spot(n); return try overrides(own(at.host.index)).filter { $0.path == at.path }.flatMap { try parts("NodeChange", $0.data).map(\.name) } }
    guard let s = component(of: n) else { return [] }; let names = try selves(s); return try overrides(own(n.index)).filter { names.contains($0.path) }.flatMap { try parts("NodeChange", $0.data).map(\.name) } }
  /// Fields of a layer in a copy from the measure of the component to the one it is drawn in, which is how `put` takes them.
  func atDrawn(_ ch: [String: Data?], _ n: Node) throws -> [String: Data?] { guard n.isScaled else { return ch }; return ch.merging(try grow(ch.compactMapValues { $0 }, by: n.grown, size: true).mapValues { .some($0) }) { $1 } }

  /// The numbers that variables decide for a layer in a copy, or a copy, when its own values aren't looked at.
  func beneath(_ n: Node) throws -> Set<Int> {
    guard n.insideInstance || component(of: n) != nil else { return Set(bindings(n).keys) }
    let m = Self.maps[0]; var out: [Tie] = []
    if n.insideInstance { let at = try spot(n); out = try ties(merged(n, without: at.host)[m]) + saidEntries(n).flatMap { try ties($0[m]) } }
    else if let s = component(of: n) { out = try ties(both(handed(own(s)))[m]) + ties(both(own(n.index))[m]) + saidEntries(n).flatMap { try ties($0[m]) } }
    return Set(out.filter { !$0.bare && !$0.prop }.map(\.field)) }
  private func saidEntries(_ n: Node) throws -> [[String: Data]] {
    if n.insideInstance { let at = try spot(n); return try overrides(own(at.host.index)).filter { $0.path == at.path }.map { try both(fields("NodeChange", $0.data)) } }
    guard let s = component(of: n) else { return [] }; let names = try selves(s); return try overrides(own(n.index)).filter { names.contains($0.path) }.map { try both(fields("NodeChange", $0.data)) } }

  // MARK: Name and size
  /// Lets a copy say its name and size itself where they are its own, after its record was written as a whole.
  func avow(_ i: Int) throws {
    let f = try own(i); guard let raw = f["symbolData"], let g = try fields("SymbolData", raw)["symbolID"].map({ try read($0) { try $0.guid() } }), let s = byGUID[g] else { return }
    let main = try own(s), names = try selves(s), k = try factor(f); var list = try overrides(f), ch: [String: Data?] = [:]; let has = Set(try list.filter { names.contains($0.path) }.flatMap { try parts("NodeChange", $0.data).map(\.name) })
    if !has.contains("name"), let n = f["name"], try ownName(n, s, main) { ch["name"] = n }
    if !has.contains("size"), let z = f["size"], try saysSize(z, f, main, k) { let p = try read(z) { try $0.point() }; ch["size"] = encoded(p.x / k, p.y / k) }
    guard !ch.isEmpty else { return }; let path = try list.first { try names.contains($0.path) && fields("NodeChange", $0.data)["overrideLevel"] == nil }?.path ?? [key(s)]
    try set(&list, path, ch); try patch(i, ["symbolData": with(raw, list)]) }
  /// Whether a copy has to say its size itself. Every size that somebody set, or that the frame around it gives, is said in real files (7,005 of 7,005).
  /// One that follows from its contents needn't be (423 of 995 are not), and neither does one that a variable decides.
  func saysSize(_ z: Data, _ f: [String: Data], _ main: [String: Data], _ k: CGFloat) throws -> Bool {
    guard let a = try? read(z, { try $0.point() }), let b = try main["size"].map({ try read($0) { try $0.point() } }) else { return false }
    let way = try main["stackMode"].map { try read($0) { try $0.varuint() } } ?? 0, tied = Set(try ties(both(f)[Self.maps[0]] ?? both(main)[Self.maps[0]]).filter { !$0.bare }.map(\.field))
    func hugs(_ d: Int) throws -> Bool { guard way == 1 || way == 2 else { return false }; let main1 = d == way - 1, v = f[main1 ? "stackPrimarySizing" : "stackCounterSizing"] ?? main[main1 ? "stackPrimarySizing" : "stackCounterSizing"]
      return try v.map { try read($0) { try $0.varuint() } != 0 } ?? main1 }
    return try abs(a.x - b.x * k) > 0.05 && !hugs(0) && !tied.contains(12) || abs(a.y - b.y * k) > 0.05 && !hugs(1) && !tied.contains(13) }
  /// Whether this is a name of the copy's own: not its component's, and not that of the set around it.
  func ownName(_ n: Data, _ s: Int, _ main: [String: Data]) throws -> Bool {
    // A variant that was deleted lies apart from its set, but knows where it was.
    let set = try setOf(s) ?? main["ancestorPathBeforeDeletion"].flatMap { try items("GUID", $0).last }.flatMap { byGUID[try read($0) { try $0.guid() }] }; return try n != main["name"] && set.map { try own($0)["name"] } != n }
}

extension Scene {
  /// Another mode for a layer, or with nil the one around it. In a copy what the component says has to be taken back in so many words: the set stands there without a mode.
  func pick(_ mode: Data?, of set: Data, _ same: (Data) -> Bool, _ n: Node) throws -> Bool {
    let m = "variableModeBySetMap"; func swapped(_ d: Data?, bare: Bool) throws -> Data? {
      var l = try items("VariableModeBySetMapEntry", d.map { try fields("VariableModeBySetMap", $0)["entries"] } ?? nil); let at = try l.firstIndex { try fields("VariableModeBySetMapEntry", $0)["variableSetID"].map(same) == true }
      if let mode { if let at { l[at] = try rewrite("VariableModeBySetMapEntry", l[at], ["variableModeID": mode]) } else { l.append(try rewrite("VariableModeBySetMapEntry", Data([0]), ["variableSetID": set, "variableModeID": mode])) } }
      else { if let at { l.remove(at: at) }; if bare { l.append(try rewrite("VariableModeBySetMapEntry", Data([0]), ["variableSetID": set])) } }
      return l.isEmpty ? nil : try rewrite("VariableModeBySetMap", d ?? Data([0]), ["entries": encoded(list: l)]) }
    func has(_ d: Data?) throws -> Bool { try chosen(d).contains { $0.mode != nil && same($0.set) } }
    guard n.insideInstance else { let f = try own(n.index), was = try component(of: n) == nil ? f[m] : standingLinks(f)[m]; guard try mode != nil || has(was) else { return false }; let now = try swapped(was, bare: false); if now != f[m] { try patch(n.index, [m: now]) }; return true }
    // What the layer has before the outermost copy says anything.
    let at = try spot(n); var under = try own(n.index)[m], path = [try key(n)], k = n.nearest, said: Data?
    while let c = k { for e in try overrides(own(c.index)) where e.path == path { if let v = try fields("NodeChange", e.data)[m] { if c === at.host { said = v } else { under = try modesInForce(under, v) } } }; path.insert(try key(c), at: 0); k = c.insideInstance ? c.nearest : nil }
    guard try mode != nil || has(under) || has(said) else { return false }; let now = try swapped(said, bare: has(under)); if now != said { try put(n, [m: now]) }; return true }
}
