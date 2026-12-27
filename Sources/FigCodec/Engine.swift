import Foundation
import CoreGraphics

/// Owns the document. One background thread builds layers; several others draw squares from read-only copies of the layers (see Stores).
/// The main thread takes turns with them through `sync`, and never waits for a square to be drawn: only for a layer to be read.
public final class Engine: @unchecked Sendable {
  public let archive: Archive, scene: Scene, painter: Painter
  /// Points that layers are turned about, by their index, as a share of width and height: while one is being moved, and for layers that can't keep one in the file. Only for the app's own thread.
  public var pivots: [Int: CGPoint] = [:]
  /// Protects the scene and its layers. Whoever holds it must never wait for the main thread, nor for a drawing thread.
  public let access = NSRecursiveLock()
  private struct Square { let rank: Int, page: Node, region: CGRect, scale: CGFloat, held: Painter.Decoded, live: () -> Bool, done: (Tile) -> Void; var wires: Wires = [] }
  // All guarded by `lock`.
  private let lock = NSCondition(); private var urgent: [() -> Void] = [], later: [(job: () -> Void, keep: Bool, page: ObjectIdentifier?)] = [], squares: [Square] = [], stopped = false, spent = 0.0, turns = 0, builder = false
  private let gate = NSCondition(); private var waiting = 0
  let reads = Reads()
  private var asides: [() -> Void] = [], besides = false, breath: UInt64 = 0
  private let loader = OperationQueue(), loadLock = NSLock(); private var loads: [Painter.ImageRequest: (work: Operation, then: [(CGImage?) -> Void])] = [:]
  /// Building goes first for this long, so a square is drawn once with many layers instead of once per layer.
  static let buildTurn = 0.03
  /// Squares drawn at once: one for each fast core.
  nonisolated(unsafe) public static var painters = { var n: Int32 = 0, s = 4; return sysctlbyname("hw.perflevel0.physicalcpu", &n, &s, nil, 0) == 0 && n > 0 ? min(max(Int(n), 1), 6) : 2 }()

  public convenience init(_ url: URL) throws {
    let a = try Archive(url); guard let c = try a.view("canvas.fig") else { throw FigError.badHeader }
    self.init(a, try Scene(FigDocument(canvas: c))); a.hold() }
  /// The same design once more as it is now, to look at it in another way: a scene, threads and memories of its own over the same bytes. What is done with it never reaches the file.
  /// Stop it when it isn't needed any more.
  public convenience init(beside e: Engine) {
    let (s, look, met) = e.sync { (Scene(beside: e.scene), e.scene.modes.look, e.scene.modes.explicit) }
    s.modes.start(); if !met.isEmpty { s.modes.met(Dictionary(uniqueKeysWithValues: met.map { ($0, 0) })) }; if !look.isEmpty || !met.isEmpty { s.modes.show(look) }; self.init(e.archive, s) }
  private init(_ a: Archive, _ s: Scene) {
    archive = a; scene = s; painter = Painter(s, a)
    let ids = s.doc.used; DispatchQueue.global(qos: .utility).asyncAfter(deadline: .now() + 1.5) { ids.start() }     // before the first new layer asks
    loader.maxConcurrentOperationCount = Painter.decoders; loader.qualityOfService = .userInitiated
    let t = Thread { [weak self] in while let job = self?.nextJob() { autoreleasepool { self?.turn(job) } } }
    t.stackSize = 16 << 20; t.qualityOfService = .userInteractive; t.start()
    for k in 0..<max(Self.painters, 1) {
      let mine = Painter(sharing: painter), t = Thread { [weak self] in while let q = self?.nextSquare(k < 2) { autoreleasepool { self?.draw(q, mine) } } }
      t.stackSize = 16 << 20; t.qualityOfService = .userInteractive; t.start()
    }
  }
  private func turn(_ job: () -> Void) { letOthersIn(); access.lock(); job(); access.unlock() }
  private func nextJob() -> (() -> Void)? {
    lock.lock(); defer { lock.unlock() }
    if builder { builder = false; if later.isEmpty { lock.broadcast() } }
    while urgent.isEmpty && later.isEmpty && !stopped { lock.wait() }
    if stopped { return nil }
    if !urgent.isEmpty { return urgent.removeFirst() }
    let job = later.removeFirst().job; builder = true
    return { [self] in let t = Date(); job(); let d = Date().timeIntervalSince(t); lock.lock(); let before = spent; spent += d; if before < Self.buildTurn, spent >= Self.buildTurn { lock.broadcast() }; lock.unlock() }
  }
  /// Preparations are left to two threads, so that what comes into view meanwhile finds free ones.
  private func nextSquare(_ prepares: Bool) -> Square? {
    lock.lock(); defer { lock.unlock() }
    while !stopped {
      if let q = squares.first, prepares || q.rank < Self.ahead {
        if later.isEmpty && !builder { return squares.removeFirst() }
        if q.rank < Self.ahead, spent >= Self.buildTurn { turns += 1; if turns >= Self.painters { turns = 0; spent = 0 }; return squares.removeFirst() }
      }
      lock.wait()
    }
    return nil
  }
  /// `keep`: work for the whole file, which has to be done even when the page changes first.
  public func run(urgent u: Bool, keep: Bool = false, for page: Node? = nil, _ job: @escaping () -> Void) { lock.lock(); if u { urgent.append(job) } else { later.append((job, keep, page.map(ObjectIdentifier.init))) }; lock.broadcast(); lock.unlock() }
  /// Squares are drawn in order of rank, lowest first. From `ahead` on one is only a preparation and waits until there is nothing else to do.
  public static let ahead = 8
  private func add(_ q: Square) {
    if Thread.isMainThread, gathered != nil { gathered!.append(q); return }
    lock.lock(); defer { lock.broadcast(); lock.unlock() }; line(q) }
  /// Only the main thread's: what it asks for within `together`.
  private var gathered: [Square]?
  /// Squares that are asked for in here are handed over at once. One by one, each would wake all drawing threads, and the next would have to wait for them.
  public func together(_ f: () -> Void) {
    guard Thread.isMainThread, gathered == nil else { return f() }; gathered = []; f(); let l = gathered ?? []; gathered = nil
    guard !l.isEmpty else { return }; lock.lock(); for q in l { line(q) }; lock.broadcast(); lock.unlock() }
  private func line(_ q: Square) {
    var a = 0, b = squares.count; while a < b { let m = (a + b) / 2; if squares[m].rank <= q.rank { a = m + 1 } else { b = m } }
    squares.insert(q, at: a)
  }
  /// What was to be read or drawn ahead isn't wanted any more. Pages that are shown elsewhere at the same time go on.
  public func dropBackground(sparing pages: [Node] = []) {
    let stay = Set(pages.map(ObjectIdentifier.init)); lock.lock(); later.removeAll { j in !j.keep && j.page.map(stay.contains) != true }; squares.removeAll { q in q.rank >= Self.ahead && !stay.contains(ObjectIdentifier(q.page)) }; lock.unlock() }
  public func stop() { lock.lock(); stopped = true; urgent = []; later = []; squares = []; lock.broadcast(); lock.unlock(); loader.cancelAllOperations() }
  /// For when the Mac is short of memory: everything that can be read or made again. Not on the main thread.
  public func ease() { sync { scene.trim() }; painter.ease() }
  /// Whether somebody waits for the document. Work that comes in pieces makes room then.
  public var isWanted: Bool { gate.lock(); defer { gate.unlock() }; return waiting > 0 }
  private var isStopped: Bool { lock.lock(); defer { lock.unlock() }; return stopped }

  /// Runs `f` with the document to itself. A layer being read stops at its next part to make room.
  public func sync<T>(_ f: () throws -> T) rethrows -> T {
    let aside = !Thread.isMainThread; if aside { reads.begin() }; defer { if aside { reads.end() } }
    gate.lock(); waiting += 1; gate.unlock()
    access.lock(); defer { access.unlock() }
    gate.lock(); waiting -= 1; if waiting == 0 { gate.broadcast() }; gate.unlock()
    return try f()
  }
  /// Like `sync`, but gives up after `seconds` and returns nil. A tile being drawn still makes room at its next layer.
  public func brief<T>(_ seconds: Double, _ f: () throws -> T) rethrows -> T? {
    var got = access.try()
    if !got {
      gate.lock(); waiting += 1; gate.unlock(); let end = DispatchTime.now().uptimeNanoseconds + UInt64(seconds * 1e9)
      repeat { usleep(100); got = access.try() } while !got && DispatchTime.now().uptimeNanoseconds < end
      gate.lock(); waiting -= 1; if waiting == 0 { gate.broadcast() }; gate.unlock()
    }
    guard got else { return nil }; defer { access.unlock() }; return try f()
  }
  /// Answers a question about layers from what is built already, without waiting for a drawing. `f` asks for contents through the function it gets.
  /// Only if some are missing does it ask again with the document to itself. For the main thread.
  public func peek<T>(_ f: ((Node) -> [Node]) -> T) -> T { var missing = false; let a = f { $0.ready ?? { missing = true; return [] }() }; return missing ? sync { f { $0.children } } : a }
  /// The same, but nil instead of waiting when something is missing and the document is busy.
  public func glance<T>(_ f: ((Node) -> [Node]) -> T) -> T? {
    var missing = false; let a = f { $0.ready ?? { missing = true; return [] }() }; if !missing { return a }
    guard access.try() else { return nil }; defer { access.unlock() }; return f { $0.children } }
  /// Only while not holding `access`: a waiting thread needs it to get going.
  private func letOthersIn() { gate.lock(); while waiting > 0 { gate.wait() }; gate.unlock() }
  private func pause() {
    gate.lock(); let asked = waiting > 0; gate.unlock()
    if asked { access.unlock(); letOthersIn(); access.lock() }
  }

  // MARK: Beside the drawing
  /// Work of some length that must not hold up anything on the screen: one piece after another, on a thread made for the first of them.
  /// It has the document while it runs, and calls `breathe` often to give it up for a moment.
  public func aside(_ job: @escaping () -> Void) {
    lock.lock(); asides.append(job); let first = !besides; besides = true; lock.broadcast(); lock.unlock(); guard first else { return }
    let t = Thread { [weak self] in while let job = self?.nextAside() { autoreleasepool { self?.turn(job) } } }; t.stackSize = 16 << 20; t.qualityOfService = .userInitiated; t.start() }
  private func nextAside() -> (() -> Void)? { lock.lock(); defer { lock.unlock() }; while asides.isEmpty && !stopped { lock.wait() }; return stopped ? nil : asides.removeFirst() }
  /// Draws for work of that kind only, as a picture can be half done when it breathes.
  public private(set) lazy var second = Painter(sharing: painter)
  public func breathe() {
    pause(); guard DispatchTime.now().uptimeNanoseconds > breath + 1_500_000 else { return }
    access.unlock(); usleep(50); letOthersIn(); access.lock(); breath = DispatchTime.now().uptimeNanoseconds }
  /// The same for a part that needs only files and pictures: others have the document until it is done.
  public func apart(_ f: () -> Void) { access.unlock(); f(); letOthersIn(); access.lock() }

  /// Runs long work with the document on the calling thread, which must not be the main one. Calling `pause` now and then lets others in.
  public func shared<T>(_ f: (@escaping () -> Bool) throws -> T) rethrows -> T { reads.begin(); defer { reads.end() }; letOthersIn(); access.lock(); defer { access.unlock() }; return try f { self.pause(); return true } }

  public enum Tile { case draft(CGImage), final(CGImage), cancelled }
  /// Draws one tile. Images still to be decoded are left out of a draft, and the final tile follows when they are ready.
  /// `live` and `done` run on a drawing thread and must not wait for the main thread.
  public func tile(_ page: Node, _ region: CGRect, scale: CGFloat, rank: Int = 0, wires: Wires = [], live: @escaping () -> Bool, done: @escaping (Tile) -> Void) {
    add(Square(rank: rank, page: page, region: region, scale: scale, held: [:], live: live, done: done, wires: wires)) }
  private func draw(_ q: Square, _ painter: Painter) {
    // Asking takes a lock, so not for every layer.
    var asked = 0; let going = { [unowned self] in asked += 1; return asked % 16 != 0 || q.live() && !isStopped }
    while q.live(), !isStopped {
      letOthersIn(); access.lock(); let page = q.page.copyForDrawing(note); painter.hiding = self.painter.hiding; painter.lifted = self.painter.lifted; painter.wear(scene.profile); access.unlock()
      // nil also when a layer changed after the copy was made: then again, with a new copy.
      // As pixels only when a pixel is larger than one on the screen.
      let dots = q.wires.dots.flatMap { $0 < q.scale ? $0 : nil }, area = dots.map { PixelLook.area(q.region, dots: $0) } ?? q.region
      func whole(_ im: CGImage) -> CGImage { dots == nil ? im : PixelLook.enlarge(im, of: area, to: q.region, scale: q.scale) { if let w = q.wires.rims { painter.ink($0, q.region, q.scale, w) } } ?? im }
      guard let d = painter.draft(page, area, scale: dots ?? q.scale, with: q.held, pause: going, fetch: { [unowned self] in fetch($0, going) }, source: { [unowned self] in source($0) }, wanted: { [unowned self] in loadLock.lock(); start($0, q.rank); loadLock.unlock() }, wires: q.wires.lines, rims: q.wires.rims.map { dots == nil ? $0 : 0 }) else { continue }
      if d.missing.isEmpty { return q.done(.final(whole(d.image))) }
      if q.held.isEmpty { q.done(.draft(whole(d.image))) }
      // `held` keeps every image of the earlier passes, so each pass needs fewer and this ends.
      return load(d.missing, q.rank) { [weak self] got in self?.add(Square(rank: q.rank, page: q.page, region: q.region, scale: q.scale, held: d.held.merging(got) { $1 }, live: q.live, done: q.done, wires: q.wires)) }
    }
    q.done(.cancelled)
  }
  /// Gets the contents of a copied layer. False when the layer has changed since it was copied, or nobody wants the square any more.
  private func fetch(_ c: Node, _ going: () -> Bool) -> Bool {
    letOthersIn(); access.lock(); defer { access.unlock() }
    guard let n = c.live, n.stamp == c.stamp else { return false }
    guard n.prepare({ self.pause(); return going() }), n.stamp == c.stamp else { return false }
    n.open(c, note); return true
  }
  /// A layer that a pattern repeats, with a copy to draw from.
  private func source(_ g: GUID) -> (live: Node, copy: Node)? {
    letOthersIn(); access.lock(); defer { access.unlock() }
    return painter.patternSource(g).map { ($0, $0.copyForDrawing(note)) }
  }
  /// What has to be known about a layer before anything drawn from a copy of it can be on screen.
  private func note(_ n: Node) { painter.note(n) }
  /// Decodes away from the drawing thread. Squares that share an image share the work.
  private func load(_ list: Set<Painter.ImageRequest>, _ rank: Int, _ done: @escaping (Painter.Decoded) -> Void) {
    var left = list.count, got: Painter.Decoded = [:]     // guarded by loadLock
    loadLock.lock(); defer { loadLock.unlock() }
    for r in list { start(r, rank); loads[r]!.then.append { got.updateValue($0, forKey: r); left -= 1; if left == 0 { done(got) } } }
  }
  /// Begins decoding an image if nobody has yet. What is in view goes before what is only being prepared. Only while holding `loadLock`.
  private func start(_ r: Painter.ImageRequest, _ rank: Int) {
    let first: Operation.QueuePriority = rank < Self.ahead ? .high : .low
    if let l = loads[r] { if first == .high, l.work.queuePriority != .high { l.work.queuePriority = .high }; return }
    let work = BlockOperation { [weak self, painter] in
      let im = painter.decoded(r)
      guard let self else { return }
      loadLock.lock(); defer { loadLock.unlock() }
      for f in loads.removeValue(forKey: r)?.then ?? [] { f(im) }
    }
    work.queuePriority = first; loads[r] = (work, []); loader.addOperation(work)
  }
}
