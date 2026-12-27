import Foundation
import CoreGraphics

/// Why something was not done, in words for the person using the app.
public struct Refusal: Error, Equatable { public let message: String
  public init(message: String) { self.message = message }
  public static let instance = Refusal(message: "Layers in an instance can't be moved, added or deleted")
  public static let stack = Refusal(message: "This frame decides where its layers go")
  static let grid = Refusal(message: "This frame arranges its layers in a way that can't be redone yet")
  public static let combined = Refusal(message: "Parts of a combined shape can't be changed yet")
  static let variants = Refusal(message: "Component sets can only contain components")
  static let nested = Refusal(message: "A component can't be placed inside itself")
  public static let rough = Refusal(message: "This line has a hand-drawn look, which can't be redone yet")
  /// "You can scale any object, with the exception of locked layers": https://help.figma.com/hc/en-us/articles/360040451453
  public static let locked = Refusal(message: "This layer is locked. Unlock it with ⇧⌘L")
  static let resize = Refusal(message: "This layer can't be resized by hand yet")
  static let onPath = Refusal(message: "Text on a path can't be changed like this yet") }

/// Everything one action touched, as it was before. Reverting gives back the opposite step.
public final class Step {
  public init() {}
  struct Record { var bytes: Data?, parent: GUID, order: String, type: Int? = nil }
  /// Bytes of records that keep their place, as when a whole page goes. Much lighter than `records` for tens of thousands of them.
  var plain: [Int: Data?] = [:]
  /// What was selected before and after, for undo. Paths take over when the layers themselves are let go of.
  public var picks: (before: [Node]?, after: [Node]?) = (nil, nil), paths: (before: [[Int]], after: [[Int]]) = ([], [])
  /// Made on a page that has been left since. It still holds every record, but not the layers that were on screen.
  public internal(set) var isLoose = false
  /// Layers all over the file may look different: the whole page has to be brought up to date, see `Relook`.
  public internal(set) var wide = false
  /// The order steps were made in, whether this one takes another back, and style changes that are still being carried through.
  var made = Step.next(), undone = false, spreads: [StyleSpread] = []
  nonisolated(unsafe) private static var last = 0; private static let door = NSLock(); private static func next() -> Int { door.lock(); defer { door.unlock() }; last += 1; return last }
  /// Its letters and outlines stay when it is taken back. Whoever asks for that lets go of them later.
  func leaveBlobs() -> [Int] { defer { blobs = [:] }; return Array(blobs.keys) }
  func absorbBlobs(_ s: Step) { blobs.merge(s.blobs) { a, _ in a } }
  var records: [Int: Record] = [:], props: [ObjectIdentifier: (node: Node, p: Props)] = [:], lists: [ObjectIdentifier: (node: Node, children: [Node])] = [:]
  /// Layers that stood for another record before a slot was filled.
  var seats: [ObjectIdentifier: (node: Node, index: Int, slotted: Int, inside: Bool)] = [:]
  /// In a very large change the layers themselves are let go of while it is still going on. The records stay, and they are what undo needs.
  func shed() -> Any { let all = (props, lists, hosts, seats); props = [:]; seats = [:]; lists = [:]; hosts = [:]; snug = []; return all }
  /// Frames that arrange their layers and got a new one. They are put in order when the step is done.
  var arriving: [Node] = []
  var hasLayers: Bool { !props.isEmpty || !lists.isEmpty || !hosts.isEmpty }
  /// Whether any of its layers stands on this page.
  func knows(_ page: Node) -> Bool {
    func here(_ n: Node) -> Bool { var k = n; while let p = k.parent { k = p }; return k === page }
    return lists.values.contains { here($0.node) } || props.values.contains { here($0.node) } || hosts.values.contains(where: here) }
  func loosen() {
    guard !isLoose else { return }; isLoose = true; props = [:]; seats = [:]; tops = []; lists = [:]; hosts = [:]; snug = []; kept = []
    paths = ((picks.before ?? []).map(\.path), (picks.after ?? []).map(\.path)); picks = (nil, nil)
  }
  fileprivate var blobs: [Int: Data] = [:], images: [String: Data?] = [:]
  /// Keeps frames that arrange their layers in order.
  var flow: Reflow?
  /// Texts that kept their lines, because their font is missing or they can't be laid out here.
  public internal(set) var kept: [Node] = []
  /// Only colours changed: no text in a copy has to be arranged again, and the window reads what changed by itself. So nothing has to follow.
  var arranged = false
  /// Works on layers of its own beside the ones in the window.
  var aside = false
  /// Those of its pages whose copies still have to follow.
  var tops: [Node] = []
  /// How often a component got another size.
  var swelled = 0
  /// Copies whose contents have to be built again.
  public internal(set) var hosts: [ObjectIdentifier: Node] = [:]
  /// Groups that fitted their contents before the change. Others were sized some other way and are left alone.
  fileprivate var snug = Set<ObjectIdentifier>()
  /// A layer that has just become a group is to be fitted to its contents, though it wasn't before.
  func hug(_ g: Node) { snug.insert(ObjectIdentifier(g)) }
  /// Layers whose own values changed.
  public var changed: [Node] { props.values.map(\.node) }
  /// Layers whose contents changed, with what they held before.
  public var parents: [(node: Node, before: [Node])] { lists.values.map { ($0.node, $0.children) } }
  /// Nothing happened, so there is nothing to undo.
  public var isEmpty: Bool { records.isEmpty && plain.isEmpty }
  public func touches(_ i: Int) -> Bool { records[i] != nil || plain[i] != nil }
  /// Takes in what another step noted while this one was being made.
  func absorb(_ s: Step) {
    for (i, r) in s.records where records[i] == nil { var r = r; if let first = plain.removeValue(forKey: i) { r.bytes = first }; records[i] = r }; plain.merge(s.plain) { a, _ in a }; props.merge(s.props) { a, _ in a }; seats.merge(s.seats) { a, _ in a }; lists.merge(s.lists) { a, _ in a }
    blobs.merge(s.blobs) { a, _ in a }; images.merge(s.images) { a, _ in a }; hosts.merge(s.hosts) { a, _ in a }; for r in s.spreads where !spreads.contains(where: { $0 === r }) { spreads.append(r) } }
  /// How many layers it touched.
  public var count: Int { records.count + plain.count }
}

extension Node {
  /// A group is a frame that always fits its contents.
  public var isGroup: Bool { p.type == "FRAME" && p.resizeToFit == true }
  /// This frame decides where its layers go.
  public var arranges: Bool { (p.stack ?? 0) != 0 }
  public func isInside(_ o: Node) -> Bool { var n = parent; while let k = n { if k === o { return true }; n = k.parent }; return false }
  /// Its place among its siblings, from the page down. Later is in front.
  var place: [Int] { var out: [Int] = [], n = self; while let q = n.parent { out.append(q.children.firstIndex { $0 === n } ?? 0); n = q }; return out.reversed() }
  public func ancestor(_ type: String) -> Node? { var n = parent; while let k = n { if k.p.type == type { return k }; n = k.parent }; return nil }
}

extension Scene {
  // MARK: What is allowed

  /// Leaves out layers whose parent is selected too, and sorts from back to front.
  public func tops(_ l: [Node]) -> [Node] {
    if l.count < 2 { return l }
    let set = Set(l.map(ObjectIdentifier.init)); var seen = Set<ObjectIdentifier>(), at: [ObjectIdentifier: [ObjectIdentifier: Int]] = [:], ways: [(Node, [Int])] = []
    for n in l where seen.insert(ObjectIdentifier(n)).inserted {
      var k = n.parent, inside = false; while let q = k { if set.contains(ObjectIdentifier(q)) { inside = true; break }; k = q.parent }
      if inside { continue }
      var way: [Int] = [], c = n
      while let q = c.parent { let id = ObjectIdentifier(q); if at[id] == nil { at[id] = Dictionary(q.children.enumerated().map { (ObjectIdentifier($1), $0) }, uniquingKeysWith: { a, _ in a }) }; way.append(at[id]![ObjectIdentifier(c)] ?? 0); c = q }
      ways.append((n, way.reversed()))
    }
    return ways.sorted { $0.1.lexicographicallyPrecedes($1.1) }.map(\.0)
  }
  /// Changing this layer would move others around in a way Tern can't work out.
  public func obstacle(_ n: Node) -> Refusal? {
    if n.insideInstance { return .instance }; if n.inScaledSlot { return .slotted }
    var k = n
    while let q = k.parent {
      if q.arranges, k.p.absolute != true { return arranges(q) ? nil : .grid }
      guard q.isGroup || q.isCombined else { break }; k = q      // a group changes size with its contents
    }
    return nil
  }
  /// Whether `parent` can take more layers.
  public func obstacle(into parent: Node) -> Refusal? {
    if parent.inScaledSlot { return .slotted }
    if parent.insideInstance, canFill(parent) { return parent.arranges && !Solver.agrees(parent) ? .grid : nil }
    if parent.insideInstance || parent.p.type == "INSTANCE" { return .instance }
    if parent.arranges { return arranges(parent) ? nil : .grid }
    return parent.isGroup || parent.isCombined ? obstacle(parent) : nil
  }
  public func holds(_ n: Node) -> Bool { (!n.insideInstance || canFill(n)) && ["CANVAS", "FRAME", "SECTION", "SYMBOL"].contains(n.p.type ?? "") }
  private func typed(_ i: Int) -> String { kind(i) }

  // MARK: Steps

  /// A record remembered in `plain` was changed before: what it held then counts, not what it holds now.
  func note(_ i: Int, _ s: Step) { doc.touched[i] = UInt32(Date().timeIntervalSince1970); if s.records[i] == nil { let h = heads[i], first = s.plain.removeValue(forKey: i) ?? doc.edits[i]; s.records[i] = .init(bytes: first, parent: h.parent, order: h.order, type: h.type) }; if let r = recorder, r !== s { note(i, r) } }
  func note(_ n: Node, _ s: Step) { if n.insideInstance, let h = n.outer { note(h.index, s); hold(h, s) } else { note(n.index, s) }; let id = ObjectIdentifier(n); if s.props[id] == nil { s.props[id] = (n, n.p) }; if let r = recorder, r !== s { note(n, r) } }
  func note(list n: Node, _ s: Step) { let id = ObjectIdentifier(n); if s.lists[id] == nil { s.lists[id] = (n, n.children) }; if let r = recorder, r !== s { note(list: n, r) } }
  /// A copy whose contents have to be built again when this step is undone.
  func hold(_ h: Node, _ s: Step) { s.hosts[ObjectIdentifier(h)] = h; if let r = recorder, r !== s { hold(h, r) } }
  func addImage(_ name: String, _ d: Data, _ s: Step, _ a: Archive) { guard a.entries[name] == nil, a.added[name] == nil else { return }; s.images.updateValue(nil, forKey: name); if let r = recorder, r !== s { r.images.updateValue(nil, forKey: name) }; a.added[name] = d }
  func addBlob(_ d: Data, _ s: Step) -> Int { let i = doc.addBlob(record: d); s.blobs[i] = Data(); if let r = recorder, r !== s { r.blobs[i] = Data() }; return i }

  /// Runs `f`; if it fails part of the way, everything goes back as it was.
  func step(_ a: Archive? = nil, _ f: (Step) throws -> Void) throws -> Step {
    let s = Step(), was = making; making = s; defer { making = was }; steps.add(s); do { try shelved { try f(s); s.flow = nil; if recorder == nil || recorder === s { modes.changed(s); try pinFront(s); try agree(s); let had = Set(s.records.keys); try named(s); try tiedAlong(s); try grown(s, had); try follow(s); modes.redress(s) } } } catch {
      // Nothing of it is left, so a larger step around it must not hear of it: it would remember the half-changed records as they were in the middle.
      s.flow = nil; let around = recorder; recorder = nil; _ = revert(s, a); recorder = around; throw error }
    if let r = recorder, r !== s { r.kept += s.kept }; return s
  }
  /// Puts everything back and returns the step that does it again.
  public func revert(_ s: Step, _ a: Archive? = nil) -> Step {
    let back = Step(); steps.add(back); for i in s.records.keys { note(i, back) }; back.made = s.made; back.undone = !s.undone; back.wide = s.wide; defer { turnStyles(s, back) }
    back.isLoose = s.isLoose; back.picks = (s.picks.after, s.picks.before); back.paths = (s.paths.after, s.paths.before)
    for (i, b) in s.plain { back.plain[i] = .some(doc.edits[i]); doc.edits[i] = b; cache[i] = nil; tables[i] = nil; reshaped[i] = nil }
    for v in s.props.values { back.props[ObjectIdentifier(v.node)] = (v.node, v.node.p) }
    for (k, v) in s.seats { let n = v.node; back.seats[k] = (n, n.index, n.slotted, n.insideInstance); n.index = v.index; n.slotted = v.slotted; n.insideInstance = v.inside }
    for v in s.lists.values { back.lists[ObjectIdentifier(v.node)] = (v.node, v.node.children) }
    for (i, d) in s.blobs { back.blobs[i] = doc.blobRecord(i) ?? Data(); doc.setBlob(i, d) }
    if let a { for (k, d) in s.images { back.images.updateValue(a.added[k], forKey: k); a.added[k] = d } }
    var moved: [Int] = []
    for (i, r) in s.records { let h = heads[i]; if h.parent != r.parent || h.order != r.order || (doc.edits[i]?.isEmpty ?? false) != (r.bytes?.isEmpty ?? false) { moved.append(i) } }
    unlist(moved)
    for (i, r) in s.records { doc.edits[i] = r.bytes; cache[i] = nil; tables[i] = nil; reshaped[i] = nil; if let t = r.type, t != heads[i].type { setHeadType(i, t) } }
    for i in moved { setHeadParent(i, s.records[i]!.parent); setHeadOrder(i, s.records[i]!.order) }
    enlist(moved.filter { doc.edits[$0]?.isEmpty != true })
    modes.changed(s); for v in s.props.values { v.node.p = v.p; v.node.dirty() }
    for v in s.lists.values { v.node.children = v.children }
    // With many copies, those nobody has open or remembers a layer of are built again only when they are drawn, as after the change itself.
    let many = s.hosts.count > 40, tied = many ? remembered() : []
    var old: [[Node]] = []; defer { if !old.isEmpty { Leftovers.drop(old) } }
    back.hosts = s.hosts; var all = Array(s.hosts.values)
    if all.count > 300, let view = near?() { let l = sorted(all, view); all = l.now; waiting += l.later }
    for h in all { let free = many && !tied.contains(ObjectIdentifier(h)) && held?(h) == false; try? refresh(h, free: free, own: s.records[h.index] != nil || component(of: h).map { s.records[$0] != nil } ?? true, &old) }
    if s.records.keys.contains(where: isPage) { findPages() }
    modes.redress(s, was: back); return back
  }
  /// Copies that some step still knows a layer inside of.
  func remembered() -> Set<ObjectIdentifier> {
    var out = Set<ObjectIdentifier>()
    func add(_ n: Node) { if n.insideInstance, let h = n.outer { out.insert(ObjectIdentifier(h)) } }
    for s in steps.allObjects { out.formUnion(s.hosts.keys); if s.hosts.isEmpty { s.props.values.forEach { add($0.node) } }; s.lists.values.forEach { add($0.node) }; s.picks.before?.forEach(add); s.picks.after?.forEach(add); s.kept.forEach(add) }
    return out
  }
  /// Takes layers out of their parents' lists.
  func unlist(_ l: [Int]) {
    let gone = Set(l); for g in Set(l.map { heads[$0].parent }) { if let k = kids[g] { kids[g] = k.filter { !gone.contains($0) } } }
  }
  /// Puts layers into their parents' lists, in the order the file would give them when opened again.
  func enlist(_ l: [Int]) {
    var by: [GUID: [Int]] = [:]; for i in l { let h = heads[i]
      // A record that is gone gives its id to the one that has it now: a component pasted again after the first paste was taken back.
      if byGUID[h.guid].map({ $0 != i && isGone($0) }) ?? true { byGUID[h.guid] = i }; by[h.parent, default: []].append(i) }
    for (g, new) in by {
      let all = heads, keyed = ((kids[g] ?? []) + new).map { ($0, Array(all[$0].order.utf8)) }
      kids[g] = keyed.sorted { $0.1 == $1.1 ? $0.0 < $1.0 : $0.1.lexicographicallyPrecedes($1.1) }.map(\.0)
    }
  }
  /// Matches the layers shown to the list.
  func arrange(_ parent: Node, adding new: [Node] = []) {
    let by = Dictionary((parent.children + new).map { ($0.index, $0) }, uniquingKeysWith: { $1 }); parent.children = (kids[holder(parent)] ?? []).compactMap { by[$0] }
  }
  /// `n` positions strictly between two others, as short as they can be.
  static func spread(_ a: String, _ b: String?, _ n: Int) -> [String] {
    guard n > 0 else { return [] }
    let m = between(a, b); return spread(a, m, n / 2) + [m] + spread(m, b, n - 1 - n / 2)
  }
  /// Positions for a run of layers that goes in front of the first `at` layers of `rest`.
  func orders(_ rest: [Int], _ at: Int, _ n: Int) -> [String] {
    let lo = at > 0 ? heads[rest[at - 1]].order : ""; var up = at; while up < rest.count, heads[rest[up]].order == lo { up += 1 }   // equal positions leave no room between them
    return Self.spread(lo, up < rest.count ? heads[rest[up]].order : nil, n)
  }

  // MARK: Values

  func matrix(_ t: CGAffineTransform) -> Data { var w = Writer(); for v in [t.a, t.c, t.tx, t.b, t.d, t.ty] { w.float(v) }; return w.d }
  /// Whether the layers around this one, or in it, may have to move.
  private func matters(_ e: Edit) -> Bool { switch e { case .opacity, .rename, .radius, .fill, .effect: return false; case .paint(let l, _): return l == .strokes; case .look(.side), .look(.sides): return true; case .look: return false; case .line(.ends): return true; case .line: return false; case .shape(.maskKind): return false; default: return true } }
  private func moves(_ e: Edit) -> Bool { switch e { case .move, .resize, .transform, .line(.ends): return true; default: return false } }
  /// Keeps the point a layer is turned about in the file, as Figma does: as a share of its width and height. The middle is what a layer has without that.
  /// Layers in copies and files of an older kind have none of their own.
  public func canKeepTurningPoint(_ n: Node) -> Bool { !n.insideInstance && n.p.type != "CANVAS" && knows("NodeChange", "rotationOrigin") }
  public func setTurningPoint(_ n: Node, _ q: CGPoint?) throws -> Step {
    guard canKeepTurningPoint(n) else { throw Refusal(message: "The point this layer turns about can’t be kept") }
    let q = q.flatMap { abs($0.x - 0.5) < 1e-6 && abs($0.y - 0.5) < 1e-6 ? nil : $0 }; guard q != n.p.turnsAbout else { return Step() }
    return try step { s in note(n, s); try patch(n.index, ["rotationOrigin": q.map { encoded($0.x, $0.y) }]); n.p.turnsAbout = q } }
  /// Changes any number of layers. Groups around them are fitted again.
  public func change(_ list: [(node: Node, edits: [Edit])]) throws -> Step {
    for (n, edits) in list {
      if n.insideInstance { for e in edits { switch e { case .resize: try maySize(n); case .move, .transform: throw Refusal.instance; case .line(.dash): break; case .line: throw Refusal(message: "The ends and the length of a line in an instance can't be changed yet"); case .flow(let c): try mayFlow(n, c); default: break } }; continue }
      var turned = false      // what follows a new direction speaks of the frame as it is by then
      for e in edits { if moves(e) { if let o = obstacle(n) { throw o }; if case .move = e, seated(n) { throw Refusal.stack } }; if case .visible = e, let o = obstacle(n), o == .combined, !n.isGroupPart { throw o }; if case .flow(let c) = e, !turned { try mayFlow(n, c); switch c { case .direction, .start, .grid: turned = true; default: break } } }
    }
    // Groups that get another size, and the ones in them, are fitted to their layers again.
    let soft = list.filter { x in x.node.isGroup && x.edits.contains { if case .resize = $0 { return true }; return false } }.flatMap { groups(in: $0.node) }
    let pulled = list.filter { x in x.node.isGroup && soft.contains { $0 === x.node } }.map { (node: $0.node, at: $0.node.p.transform ?? .identity, size: $0.node.p.size ?? .zero) }
    return try step { s in
      watch(list.filter { !$0.node.insideInstance }.flatMap { [$0.node.parent, $0.node].compactMap { $0 } } + soft, s); let flow = s.flow!
      for (n, edits) in list { note(n, s); for e in edits { let was = n.p.size ?? .zero
        switch e {
        case .resize(let z): try offPath(n); if n.insideInstance { flow.stir(n.children.first(where: \.flows) ?? n); try resizeInside(n, to: z, s, flow) } else { try resize(n, to: z, s) }
        case .flow(let c): if n.insideInstance { flow.stir(n.children.first(where: \.flows) ?? n) }; try flowEdit(n, c, s, flow)
        // In a copy too, what is hidden gives up its room.
        case .visible(let v): if n.insideInstance, v != (n.p.visible != false) { flow.words = true; flow.stir(n) }; try edit(n, e)
        default: try edit(n, e) }
        try loosen(n, e, from: was) } }
      if !pulled.isEmpty { try keepSides(pulled, soft, s) }
      let around = list.filter { !$0.node.insideInstance && ($0.edits.contains(where: matters) || $0.node.parent?.isCombined == true) }
      try refit(around.compactMap(\.node.parent) + around.filter { $0.node.arranges || $0.node.isCombined && $0.edits.contains { e in switch e { case .move, .transform, .visible, .flow: false; default: true } } }.map(\.node) + soft, s)
    }
  }
  /// Rewrites one text layer. Groups around it are fitted again.
  public func changeText(_ n: Node, _ f: (Scene) throws -> Void) throws -> Step {
    try step { s in watch([n.parent].compactMap { $0 }, s); if n.insideInstance { s.flow!.words = true }; note(n, s); try f(self); try refit([n.parent].compactMap { $0 }, s) } }
  /// The same change to every text in the list. `f` says what to do with each; nil leaves one as it is. Lengths are as large as they are drawn.
  public func changeTexts(_ l: [Node], _ f: (TextModel) -> TextChange?) throws -> Step {
    var seen = Set<ObjectIdentifier>(); let up = l.compactMap(\.parent).filter { seen.insert(ObjectIdentifier($0)).inserted }
    return try step { s in watch(up, s); for n in l { var m = try textModel(n); let k = n.grown; if let c = f(m.enlarged(by: k)) { note(n, s); try restyle(&m, nil, c.written(at: k)); try write(n, m) } }; try refit(up, s) } }
  func watch(_ l: [Node], _ s: Step) {
    if s.flow == nil { s.flow = Reflow(self, s) }; l.forEach { s.flow!.look($0) }
    for n in l { var g: Node? = n; while let q = g, q.isGroup || q.isCombined, !s.snug.contains(ObjectIdentifier(q)) { if !q.isCombined, fits(q) { s.snug.insert(ObjectIdentifier(q)) }; g = q.parent } }
  }
  /// Puts everything around a change in order again.
  func refit(_ l: [Node], _ s: Step) throws { try refitGroups(l, s); try recombine(around: l, s); try s.flow?.settle(l) }
  func reflow(_ s: Step) -> Reflow { if s.flow == nil { s.flow = Reflow(self, s) }; return s.flow! }
  /// Fits groups to their contents again, and removes empty ones. Layers stay where they are on the page.
  func refitGroups(_ l: [Node], _ s: Step) throws {
    try refitRepeats(l, s); var seen = Set<ObjectIdentifier>()
    for g in l.filter({ $0.isGroup && !$0.insideInstance && seen.insert(ObjectIdentifier($0)).inserted }).map({ ($0, $0.place.count) }).sorted(by: { $0.1 > $1.1 }).map(\.0) {
      guard let up = g.parent else { continue }
      let shown = g.children.filter { $0.p.size != nil }
      if shown.isEmpty { try drop([g], s); try refitGroups([up], s); continue }
      let r = box(g.children), z = g.p.size ?? .zero; guard s.snug.contains(ObjectIdentifier(g)) else { continue }
      guard r.minX.isFinite, r.minY.isFinite, r.width.isFinite, r.height.isFinite, z.width.isFinite, z.height.isFinite else { continue }
      let shift = abs(r.minX) > 0.002 || abs(r.minY) > 0.002
      guard shift || abs(r.width - z.width) > 0.002 || abs(r.height - z.height) > 0.002 else { continue }
      if shift {
        for k in shown { try setTransform(k, (k.p.transform ?? .identity).concatenating(.init(translationX: -r.minX, y: -r.minY)), s) }
        try setTransform(g, CGAffineTransform(translationX: r.minX, y: r.minY).concatenating(g.p.transform ?? .identity), s)
      }
      try setSize(g, r.size, s); try refitGroups([up], s)
    }
  }
  /// The box a group has around these layers. A mask counts for everything it hides.
  func box(_ l: [Node]) -> CGRect {
    var r = CGRect.null, masked = false
    for n in l { guard let z = n.p.size else { continue }; if n.p.mask == true { masked = true } else if masked { continue }
      r = r.union(CGRect(origin: .zero, size: z).applying(n.p.transform ?? .identity)) }
    return r
  }
  func setTransform(_ n: Node, _ t: CGAffineTransform, _ s: Step) throws {
    note(n, s); try put(n, ["transform": matrix(t)]); n.p.transform = t; n.dirty() }
  /// Boxes are drawn from their size. Other shapes keep their outline.
  func setSize(_ n: Node, _ z: CGSize, _ s: Step, keeping: Bool = false) throws {
    if n.p.type == "SYMBOL" { s.swelled += 1; making?.swelled += 1; recorder?.swelled += 1 }
    note(n, s); var w = Writer(); w.float(z.width); w.float(z.height)
    if keeping { try put(n, ["size": w.d]); n.p.size = z; n.dirty(); return }
    try put(n, ["size": w.d, "fillGeometry": nil as Data?, "strokeGeometry": nil as Data?]); n.p.size = z; n.p.fillGeo = nil; n.p.strokeGeo = nil; n.dirty() }

  // MARK: Structure

  public func delete(_ nodes: [Node]) throws -> Step {
    let l = tops(nodes); try removable(l); return try step { s in watch(l.compactMap(\.parent), s); try drop(l, s); try refit(l.compactMap(\.parent), s) }
  }
  private func removable(_ l: [Node]) throws {
    for n in l { if let o = obstacle(n) { throw o }; if n.parent == nil { throw Refusal.instance } }
  }
  func drop(_ l: [Node], _ s: Step) throws {
    for p in unique(l.compactMap(\.parent)) { note(list: p, s) }
    let mains = try l.flatMap { try mainsIn($0.index) }, kept = Set(mains.flatMap(family)), all = l.flatMap { family($0.index) }.filter { !kept.contains($0) }; for i in all { note(i, s) }
    unlist(l.map(\.index).filter { !kept.contains($0) }); try shelve(mains, s)
    for i in all { doc.edits[i] = Data(); cache[i] = nil; tables[i] = nil }
    for p in unique(l.compactMap(\.parent)) { let gone = Set(l.map(\.index)); p.children = p.children.filter { !gone.contains($0.index) } }
    if !mains.isEmpty { for p in unique(l.compactMap(\.parent)) where !isGone(p.index) && p.p.type == "FRAME" { if try isSet(p.index) { try thinned(p, s) } } }
  }
  func unique(_ l: [Node]) -> [Node] { var seen = Set<ObjectIdentifier>(); return l.filter { seen.insert(ObjectIdentifier($0)).inserted } }

  /// Copies layers in front of the ones they came from. Returns the copies, back to front.
  public func duplicate(_ nodes: [Node], by d: CGPoint) throws -> (Step, [Node]) {
    let l = tops(nodes); if allVariants(l) { return try twins(l, by: d == .zero ? nil : d) }
    try copyable(l); if l.contains(where: { holdsMain($0.index) }) { return try duplicateMains(l, by: d) }
    for n in l { if let o = obstacle(n) { throw o } }
    var made: [Node] = []
    let s = try recorded { _ = try step { s in
      watch(l.compactMap(\.parent), s)
      for p in unique(l.compactMap(\.parent)) {
        let mine = l.filter { $0.parent === p }, rest = kids[holder(p)] ?? [], at = rest.lastIndex { i in mine.contains { $0.index == i } }! + 1
        var up = p.toPage; up.tx = 0; up.ty = 0; let v = d.applying(up.inverted())
        made += try clone(mine.map(\.index), into: p, orders(rest, at, mine.count), s) { $0.concatenating(.init(translationX: v.x, y: v.y)) }
      }
      try refit(l.compactMap(\.parent), s)
    }; try countOn(made) }
    return (s, made)
  }
  /// "Because we're duplicating an object with a number in the name, Figma will automatically name the new frames Shape 2, Shape 3, and so on": https://help.figma.com/hc/en-us/articles/31130266267287
  /// A text is called what it says, and an instance as its component, so those keep their names.
  func countOn(_ l: [Node]) throws {
    var next: [String: Int] = [:]
    for n in l where !["TEXT", "INSTANCE", "SYMBOL"].contains(n.p.type ?? "") {
      guard let p = n.parent, let name = n.p.name, let cut = name.lastIndex(of: " "), cut > name.startIndex, case let end = name[name.index(after: cut)...], (1...6).contains(end.count), end.allSatisfy({ $0.isASCII && $0.isNumber }) else { continue }
      let base = String(name[..<cut]), k = next[base] ?? numbered(base, near: p).split(separator: " ").last.flatMap { Int($0) } ?? 1; next[base] = k + 1; try edit(n, .rename("\(base) \(k)")) } }
  /// Copying a main component gives a copy of it. A copy can't go inside a set, so it lands on the page or frame around that.
  func duplicateMains(_ l: [Node], by d: CGPoint) throws -> (Step, [Node]) {
    let c = try copied(l); var into = l[0].parent!, above: Node? = l.last
    while try into.p.type == "SYMBOL" || (into.p.type == "FRAME" && isSet(into.index)) || obstacle(into: into) != nil, let p = into.parent { above = into; into = p }
    return try paste(c, into: into, above: above) { $0.concatenating(.init(translationX: d.x, y: d.y)) }
  }
  /// Records for a paste into the same file, taken when copying, so later edits don't change what is pasted.
  public struct Copied { let records: [(index: Int, bytes: Data, head: Head)], roots: [(index: Int, home: Int, owner: Int, toPage: CGAffineTransform)]
    public func isFrom(_ n: Node) -> Bool { roots.contains { $0.index == n.index } }
    public func isBeside(_ parent: Node) -> Bool { roots.allSatisfy { $0.home == parent.index } } }
  public func copyable(_ l: [Node]) throws {
    if l.contains(where: \.insideInstance) { throw Refusal.instance }
  }
  /// Adds copies of whole families of records. Layers that belong to a component stop belonging to it when they leave it.
  func clone(_ roots: [Int], into p: Node, _ keys: [String], leaving: Bool = false, from given: [Int: (Data, Head)]? = nil, _ s: Step, _ t: (CGAffineTransform) -> CGAffineTransform) throws -> [Node] {
    note(list: p, s); let home = holder(p); var tops: [Int] = []
    var below: [GUID: [Int]] = [:]; if let given { for i in given.keys.sorted() { below[given[i]!.1.parent, default: []].append(i) } }
    func whole(_ i: Int) -> [Int] { given == nil ? family(i) : [i] + (below[given![i]!.1.guid] ?? []).flatMap(whole) }
    var added: [Int] = []
    for (r, key) in zip(roots, keys) {
      let all = whole(r), names = Dictionary(uniqueKeysWithValues: all.map { (given?[$0]?.1.guid ?? heads[$0].guid, fresh()) })
      for i in all {
        var h = given?[i]?.1 ?? heads[i]; let top = i == r; h.guid = names[h.guid]!; h.parent = top ? home : names[h.parent]!; if top { h.order = key }
        var g = Writer(); g.uint(Int(h.guid >> 32)); g.uint(Int(h.guid & 0xffffffff))
        // A copy with the same override key would answer to changes meant for the original.
        var ch: [String: Data?] = ["guid": g.d, "parentIndex": parentField(h.parent, h.order), "overrideKey": nil as Data?]
        let src = given?[i]?.0 ?? doc.bytes(i)
        ch["sectionStatusInfo"] = .some(nil as Data?)     // a copy isn't marked: the page's list doesn't have it either
        if leaving { ch["componentPropRefs"] = .some(nil as Data?); ch["parameterConsumptionMap"] = .some(try unowned(fields("NodeChange", src)["parameterConsumptionMap"])) }
        if top { ch["transform"] = .some(matrix(t(try transform(src)))); if p.isGrid { for f in ["gridRowAnchor", "gridColumnAnchor"] { ch[f] = .some(nil as Data?) } } }
        added.append(insert(try ownSlots(rewrite("NodeChange", src, ch), s), h, s)); if top { tops.append(added.last!) }
      }
    }
    enlist(added); let new = try tops.map { try layer($0) }; arrange(p, adding: new); return new
  }
  private func transform(_ d: Data) throws -> CGAffineTransform { try d.withUnsafeBytes { raw in var r = Reader(raw.bindMemory(to: UInt8.self).baseAddress!, count: raw.count); return try props(&r, d).transform ?? .identity } }
  /// A new record that nobody lists yet.
  func insert(_ b: Data, _ h: Head, _ s: Step) -> Int { let i = doc.addSlot(); doc.edits[i] = Data(); appendHead(h); note(i, s); doc.edits[i] = b; return i }
  func include(_ i: [Int], in p: Node, _ s: Step) throws -> [Node] { note(list: p, s); enlist(i); let new = try i.filter { heads[$0].parent == holder(p) }.map { try layer($0) }; arrange(p, adding: new); return new }
  func newOrders(in p: Node, above n: Node?, _ count: Int) -> [String] { let rest = kids[holder(p)] ?? []; return orders(rest, n.flatMap { n in rest.firstIndex(of: n.index).map { $0 + 1 } } ?? rest.count, count) }
  func newOrders(inRecord g: GUID, _ count: Int) -> [String] { let rest = kids[g] ?? []; return orders(rest, rest.count, count) }
  func listRecords(_ i: [Int]) { enlist(i) }
  func fitted(_ p: Node, _ s: Step, _ f: () throws -> Void) throws { try fitted([p], s, f) }
  func fitted(_ l: [Node], _ s: Step, _ f: () throws -> Void) throws { watch(l, s); try f(); try refit(l, s); s.flow = nil }
  /// Whether a group's stored size is the one Tern would give it.
  public func fits(_ g: Node) -> Bool {
    let r = box(g.children), z = g.p.size ?? .zero; return g.children.isEmpty || (abs(r.minX) < 0.05 && abs(r.minY) < 0.05 && abs(r.width - z.width) < 0.05 && abs(r.height - z.height) < 0.05) }

  /// The component a layer belongs to, or -1.
  private static func main(around n: Node) -> Int { (n.p.type == "SYMBOL" ? n : n.ancestor("SYMBOL"))?.index ?? -1 }
  public func copied(_ nodes: [Node]) throws -> Copied {
    // What a slot shows from its component has records of its own only while they are read here.
    if canTake(nodes) { var out: Copied!; let s = try recorded { for n in nodes { try fill(n) }; out = try copied(nodes) }; _ = revert(s); return out }
    if nodes.contains(where: \.insideInstance) { return try takenOut(nodes) }
    let l = tops(nodes); try copyable(l)
    return Copied(records: try l.flatMap { try taken($0.index) }, roots: l.map { ($0.index, $0.parent!.index, Self.main(around: $0.parent!), $0.toPage) })
  }
  /// Pastes into the same file. `place` is where each layer goes on the page.
  public func paste(_ c: Copied, into p: Node, above: Node?, place: (CGAffineTransform) -> CGAffineTransform) throws -> (Step, [Node]) {
    if let o = obstacle(into: p) { throw o }
    if let owner = p.p.type == "SYMBOL" ? p : p.ancestor("SYMBOL") { try notNested(c.records.map { $0.bytes }, in: owner) }
    var made: [Node] = []; let given = Dictionary(uniqueKeysWithValues: c.records.map { ($0.index, ($0.bytes, $0.head)) }), down = p.toPage.inverted()
    let s = try step { s in
      try fill(p, itself: true); watch([p], s); let keys = newOrders(in: p, above: above, c.roots.count)
      for (r, key) in zip(c.roots, keys) { made += try clone([r.index], into: p, [key], leaving: r.owner != Self.main(around: p), from: given, s) { _ in place(r.toPage).concatenating(down) } }
      try refit([p], s)
    }
    return (s, made)
  }

  /// Moves layers into `parent`, in front of its first `at` layers, without moving them on the page.
  public func move(_ nodes: [Node], into parent: Node, at: Int) throws -> Step {
    let l = tops(nodes); if let o = obstacle(into: parent) { throw o }
    for n in l {
      if n === parent || parent.isInside(n) { throw Refusal(message: "A layer can't go inside itself") }
      if n.parent !== parent, let o = obstacle(n) { throw o } else if n.insideInstance { throw Refusal.instance }
      if n.parent !== parent { try canLeave(n, for: parent) }
    }
    if crosses(l, parent) { return try step { s in try cross(l, into: parent, at: at, s) } }
    return try step { s in
      try fill(parent, itself: true); let old = l.compactMap(\.parent); watch(old + [parent], s); try put(l, in: parent, at: at, s); try refit(old + [parent], s) }
  }
  func canLeave(_ n: Node, for parent: Node) throws {
    if let o = unwelcome([n], in: parent) { throw o }
    guard let owner = parent.p.type == "SYMBOL" ? parent : parent.ancestor("SYMBOL") else { return }
    let all = family(n.index); if all.contains(where: { typed($0) == "SYMBOL" }) { throw Refusal(message: "A main component can't go inside another one") }
    if n.p.type == "SECTION" { throw Refusal(message: "A section can't go inside a component") }
    try notNested(all.map { doc.bytes($0) }, in: owner)
  }
  /// Throws if any of these records is a copy of `owner`, directly or through other components.
  func notNested(_ records: [Data], in owner: Node) throws {
    var todo = Set<Int>(), seen = Set<Int>()
    func look(_ d: Data) throws { try d.withUnsafeBytes { raw in var r = Reader(raw.bindMemory(to: UInt8.self).baseAddress!, count: raw.count); let p = try props(&r, d)
      for g in [p.symbol, p.swapped].compactMap({ $0 }) { if let i = byGUID[g] { todo.insert(i) } } } }
    for d in records { try look(d) }
    while let i = todo.popFirst() { if i == owner.index { throw Refusal.nested }; guard seen.insert(i).inserted else { continue }; for k in family(i) where typed(k) == "INSTANCE" { try look(doc.bytes(k)) } }
  }
  func put(_ l: [Node], in parent: Node, at: Int, _ s: Step) throws {
    let home = holder(parent), mine = Set(l.map(\.index)), all = kids[home] ?? [], rest = all.filter { !mine.contains($0) }, spot = all.prefix(at).filter { !mine.contains($0) }.count
    let down = parent.toPage.inverted(), keys = orders(rest, spot, l.count), places = l.map { $0.parent === parent ? nil : $0.toPage.concatenating(down) }
    let owner = { (n: Node?) -> Int in (n?.p.type == "SYMBOL" ? n : n?.ancestor("SYMBOL"))?.index ?? -1 }, to = owner(parent)
    for q in unique(l.compactMap(\.parent) + [parent]) { note(list: q, s) }
    let leaves = l.map { owner($0.parent) != to }
    for n in l { note(n, s) }; let was = l.map(\.parent)
    unlist(l.map(\.index))
    for (k, n) in l.enumerated() {
      var ch: [String: Data?] = ["parentIndex": parentField(home, keys[k])]
      if places[k] != nil, n.p.flow?.grid != nil { for f in Self.cellFields { ch[f] = .some(nil as Data?) }; n.p.flow = n.p.flow.map { let f = $0.copy(); f.grid = f.grid?.tracks; return f } }
      if let t = places[k] { ch["transform"] = .some(matrix(t)); if n.p.absolute == true, !parent.arranges { ch["stackPositioning"] = .some(nil as Data?) } }
      try patch(n.index, ch); if let t = places[k] { n.p.transform = t; if !parent.arranges { n.p.absolute = nil } }
      setHeadParent(n.index, home); setHeadOrder(n.index, keys[k])
      if leaves[k] { for i in family(n.index) { note(i, s); try patch(i, ["componentPropRefs": nil as Data?, "parameterConsumptionMap": unowned(own(i)["parameterConsumptionMap"]), "overrideKey": nil as Data?]) } }
    }
    enlist(l.map(\.index))
    for q in unique(was.compactMap { $0 }) where q !== parent { q.children = q.children.filter { !mine.contains($0.index) } }
    arrange(parent, adding: l); for n in l { n.dirty() }
  }

  /// Moves layers one step, or all the way, among their siblings. Several layers keep their own order.
  public func reorder(_ nodes: [Node], up: Bool, all: Bool) throws -> Step {
    let l = tops(nodes)
    for n in l { if n.insideInstance { throw Refusal.instance }; if let q = n.parent, q.arranges, !arranges(q) { throw Refusal.grid } }
    return try step { s in
      watch(l.compactMap(\.parent).filter { $0.arranges || $0.isBundle }, s)
      for p in unique(l.compactMap(\.parent)) {
        let old = kids[holder(p)] ?? [], mine = Set(l.filter { $0.parent === p }.map(\.index)); var new = old
        if all { let a = old.filter { mine.contains($0) }, b = old.filter { !mine.contains($0) }; new = up ? b + a : a + b }
        else if up { for i in stride(from: new.count - 2, through: 0, by: -1) where mine.contains(new[i]) && !mine.contains(new[i + 1]) { new.swapAt(i, i + 1) } }
        else { for i in new.indices.dropFirst() where mine.contains(new[i]) && !mine.contains(new[i - 1]) { new.swapAt(i, i - 1) } }
        guard new != old else { continue }
        note(list: p, s); let by = Dictionary(p.children.map { ($0.index, $0) }, uniquingKeysWith: { a, _ in a })
        // Only the selected layers get new positions; each run fits between the neighbours that stayed.
        var i = 0; var set: [Int] = []
        while i < new.count {
          guard mine.contains(new[i]) else { i += 1; continue }
          var j = i; while j < new.count, mine.contains(new[j]) { j += 1 }
          let rest = new.filter { !mine.contains($0) }, spot = new[..<i].filter { !mine.contains($0) }.count
          for (k, key) in zip(new[i..<j], orders(rest, spot, j - i)) { if let n = by[k] { note(n, s) } else { note(k, s) }; set.append(k); try patch(k, ["parentIndex": parentField(heads[k].parent, key)]); setHeadOrder(k, key) }
          i = j
        }
        unlist(set); enlist(set); arrange(p)
      }
      // What a mask hides, and what is taken away from what, goes by the order too.
      try refit(unique(l.compactMap(\.parent)).filter { $0.arranges || $0.isBundle }, s)
    }
  }

  /// Puts layers in a new group, or in a new plain frame, where the front one is now.
  public func group(_ nodes: [Node], frame: Bool, stack: Bool = false, room: CGFloat = 10) throws -> (Step, Node) {
    let l = tops(nodes); guard let front = l.last, let p = front.parent else { throw Refusal.instance }
    for n in l { if let o = obstacle(n) { throw o }
      if n.parent !== p { try canLeave(n, for: p) }; if ["SECTION", "CANVAS"].contains(n.p.type ?? "") { throw Refusal(message: "Sections can't be grouped") }
      if n.p.type == "SYMBOL", isVariantSet(p) || n.parent.map(isVariantSet) == true { throw Refusal.variants } }
    if let o = obstacle(into: p) { throw o }
    // What a frame with auto layout leaves alone stays where it is, so what is put around it is left alone too.
    var made: Node!; let free = p.arranges && l.allSatisfy { $0.parent === p && $0.p.absolute == true }
    let s = try step { s in
      watch(l.compactMap(\.parent), s); let down = p.toPage.inverted(), r = l.reduce(CGRect.null) { $0.union(CGRect(origin: .zero, size: $1.p.size ?? .zero).applying($1.toPage.concatenating(down))) }
      guard r.width.isFinite, r.height.isFinite, r.minX.isFinite, r.minY.isFinite else { throw Refusal(message: "These layers have no size, so they can't be grouped") }
      let home = holder(p), all = kids[home] ?? [], key = orders(all, (all.firstIndex(of: front.index) ?? all.count - 1) + 1, 1)[0], id = fresh(), type = try typeID("FRAME"), name = frame ? "Frame" : "Group"
      var g = Writer(), ty = Writer(), nm = Writer(), sz = Writer(), one = Writer()
      g.uint(Int(id >> 32)); g.uint(Int(id & 0xffffffff)); ty.uint(type); nm.string(name); sz.float(r.width); sz.float(r.height); one.float(1)
      // The same fields a group has in files made elsewhere.
      let bytes = try rewrite("NodeChange", Data([0]), ["guid": g.d, "phase": Data([0]), "parentIndex": parentField(home, key), "type": ty.d, "name": nm.d, "visible": Data([1]), "opacity": one.d, "size": sz.d,
        "transform": matrix(CGAffineTransform(translationX: r.minX, y: r.minY)), "strokeWeight": one.d, "strokeAlign": Data([1]), "strokeJoin": Data([0]), "frameMaskDisabled": Data([stack ? 1 : 0]), "resizeToFit": frame ? nil as Data? : Data([1])])
      made = try include([insert(bytes, Head(guid: id, parent: home, order: key, type: type, name: name), s)], in: p, s)[0]
      note(list: made, s); let old = l.compactMap(\.parent); try put(l, in: made, at: 0, s); if free { try leaveAlone([made], s) }; if stack { try wrap(made, l, s, room: room) }; try refit(old + (stack ? [made] : []), s)
    }
    return (s, made)
  }
  /// Takes groups and frames away and leaves their layers where they are. Returns the layers.
  public func ungroup(_ nodes: [Node]) throws -> (Step, [Node]) {
    let l = tops(nodes).filter { (["FRAME", "TRANSFORM", "SECTION"].contains($0.p.type ?? "") || $0.isCombined) && $0.hasChildren && !$0.insideInstance }
    guard !l.isEmpty else { throw Refusal(message: "Select a group, a frame or a section to ungroup") }
    for n in l { if let o = obstacle(n) { throw o }; if isVariantSet(n) { throw Refusal(message: "Drag the variants out of the set to take it apart") } }
    var out: [Node] = []
    let s = try step { s in
      watch(l.compactMap(\.parent), s)
      for g in l {
        guard let p = g.parent, let at = kids[holder(p)]?.firstIndex(of: g.index) else { continue }
        let mine = g.children.filter { $0.p.size != nil }, free = g.p.absolute == true && p.arranges; note(list: g, s)
        try put(mine, in: p, at: at + 1, s); if free { try leaveAlone(mine, s) }; try drop([g], s); out += mine
      }
      try refit(l.compactMap(\.parent), s)
    }
    return (s, out)
  }
}
extension Scene {
  /// The frame around these layers arranges the others, but not them.
  func leaveAlone(_ l: [Node], _ s: Step) throws { for n in l where n.p.absolute != true { note(n, s); try setFlow(n, .absolute(true)) } }
}
private extension Node { var isGroupPart: Bool { parent?.isGroup == true } }

extension Scene {
  /// The fields of one message, still encoded.
  func parts(_ type: String, _ d: Data) throws -> [(name: String, value: Data)] {
    guard let def = doc.schema.index[type] else { throw FigError.badSchema(type) }
    return try d.withUnsafeBytes { raw in
      var r = Reader(raw.bindMemory(to: UInt8.self).baseAddress!, count: raw.count), out: [(String, Data)] = []
      while true { let id = try r.varuint(); if id == 0 { return out }; let f = try doc.schema.field(def, id), s = r.pos; try doc.schema.skip(f, &r); out.append((f.name, Data(bytes: r.base + s, count: r.pos - s))) } }
  }
}
