import Foundation
import CoreGraphics

/// Owns the document. One background thread draws and builds; the main thread takes turns with it through `sync`.
public final class Engine: @unchecked Sendable {
  public let archive: Archive, scene: Scene, painter: Painter
  /// Protects the scene and the painter. The drawing thread must never wait for the main thread while holding it.
  public let access = NSRecursiveLock()
  private let lock = NSCondition(); private var urgent: [(rank: Int, job: () -> Void)] = [], later: [(job: () -> Void, keep: Bool)] = [], spare: [() -> Void] = [], stopped = false, spent = 0.0
  private let gate = NSCondition(); private var waiting = 0
  private let loader = OperationQueue(), loadLock = NSLock(); private var loads: [Painter.ImageRequest: [(CGImage?) -> Void]] = [:]
  /// Building goes first for this long, so a tile is drawn once with many layers instead of once per layer.
  static let buildTurn = 0.03

  public init(_ url: URL) throws {
    archive = try Archive(url)
    guard let c = try archive.view("canvas.fig") else { throw FigError.badHeader }
    scene = try Scene(FigDocument(canvas: c)); painter = Painter(scene, archive)
    loader.maxConcurrentOperationCount = Painter.decoders; loader.qualityOfService = .userInitiated
    let t = Thread { [weak self] in while let job = self?.next() { autoreleasepool { self?.turn(job) } } }
    t.stackSize = 16 << 20; t.qualityOfService = .userInteractive; t.start()
  }
  private func turn(_ job: () -> Void) { letOthersIn(); access.lock(); job(); access.unlock() }
  private func next() -> (() -> Void)? {
    lock.lock(); defer { lock.unlock() }
    while urgent.isEmpty && later.isEmpty && spare.isEmpty && !stopped { lock.wait() }
    if stopped { return nil }
    if !urgent.isEmpty, later.isEmpty || spent >= Self.buildTurn { spent = 0; return urgent.removeFirst().job }
    if later.isEmpty { return spare.removeFirst() }
    let job = later.removeFirst().job
    return { [self] in let t = Date(); job(); spent += Date().timeIntervalSince(t) }     // only the drawing thread uses `spent`
  }
  /// `keep`: work for the whole file, which has to be done even when the page changes first.
  public func run(urgent u: Bool, keep: Bool = false, _ job: @escaping () -> Void) { if u { run(rank: 0, job) } else { lock.lock(); later.append((job, keep)); lock.signal(); lock.unlock() } }
  /// Urgent work in order of rank, lowest first. From `ahead` on it is only a preparation and waits until there is nothing else to do.
  public static let ahead = 8
  private func run(rank: Int, _ job: @escaping () -> Void) {
    lock.lock(); defer { lock.signal(); lock.unlock() }
    if rank >= Self.ahead { return spare.append(job) }
    urgent.insert((rank, job), at: (urgent.lastIndex { $0.rank <= rank } ?? -1) + 1)
  }
  public func dropBackground() { lock.lock(); later.removeAll { !$0.keep }; spare = []; lock.unlock() }
  public func stop() { lock.lock(); stopped = true; urgent = []; later = []; spare = []; lock.signal(); lock.unlock(); loader.cancelAllOperations() }

  /// Runs `f` with the document to itself. A tile being drawn stops at its next layer to make room.
  public func sync<T>(_ f: () throws -> T) rethrows -> T {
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

  /// Runs long work with the document on the calling thread, which must not be the main one. Calling `pause` now and then lets others in.
  public func shared<T>(_ f: (@escaping () -> Bool) throws -> T) rethrows -> T { letOthersIn(); access.lock(); defer { access.unlock() }; return try f { self.pause(); return true } }

  public enum Tile { case draft(CGImage), final(CGImage), cancelled }
  /// Draws one tile. Images still to be decoded are left out of a draft, and the final tile follows when they are ready.
  /// `live` and `done` run on the drawing thread and must not wait for the main thread.
  public func tile(_ page: Node, _ region: CGRect, scale: CGFloat, rank: Int = 0, live: @escaping () -> Bool, done: @escaping (Tile) -> Void) { tile(page, region, scale, rank, [:], live, done) }
  private func tile(_ page: Node, _ region: CGRect, _ scale: CGFloat, _ rank: Int, _ held: Painter.Decoded, _ live: @escaping () -> Bool, _ done: @escaping (Tile) -> Void) {
    run(rank: rank) { [weak self] in
      guard let self, live() else { return done(.cancelled) }
      guard let d = painter.draft(page, region, scale: scale, with: held, pause: { self.pause(); return live() }, apart: { work in self.access.unlock(); work(); self.letOthersIn(); self.access.lock() }) else { return done(.cancelled) }
      if d.missing.isEmpty { return done(.final(d.image)) }
      if held.isEmpty { done(.draft(d.image)) }
      // `held` keeps every image of the earlier passes, so each pass needs fewer and this ends.
      load(d.missing) { [weak self] got in self?.tile(page, region, scale, rank, d.held.merging(got) { $1 }, live, done) }
    }
  }
  /// Decodes away from the drawing thread. Tiles that share an image share the work.
  private func load(_ list: Set<Painter.ImageRequest>, _ done: @escaping (Painter.Decoded) -> Void) {
    var left = list.count, got: Painter.Decoded = [:]     // guarded by loadLock
    loadLock.lock(); defer { loadLock.unlock() }
    for r in list {
      let arrived: (CGImage?) -> Void = { got.updateValue($0, forKey: r); left -= 1; if left == 0 { done(got) } }
      if loads[r] != nil { loads[r]!.append(arrived); continue }
      loads[r] = [arrived]
      loader.addOperation { [weak self, painter] in
        let im = painter.decoded(r)
        guard let self else { return }
        loadLock.lock(); defer { loadLock.unlock() }
        for f in loads.removeValue(forKey: r) ?? [] { f(im) }
      }
    }
  }
}
