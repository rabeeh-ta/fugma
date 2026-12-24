import Foundation

/// A long replacement beside everything else: it has a thread of its own and gives the document away every moment, so the window stays quick.
/// While it runs the design can be looked at, but nothing else may change it. It ends as one step, or leaves everything as it was.
public final class SwapWork: @unchecked Sendable {
  public enum End { case done(Step, SwapResult), stopped, failed(Error) }
  public static let busy = Refusal(message: "Still replacing. Wait a moment, or press Esc to stop")
  private let e: Engine, places: [Place], what: Swap, lock = NSLock(); private var halted = false, count = 0, ended: End?
  fileprivate var thread: Thread?
  /// The steps this work is in the middle of. They need their layers until the end.
  fileprivate var own: [Step] = []
  func isMaking(_ s: Step) -> Bool { own.contains { $0 === s } }
  /// The document as it was before, for keeping work safe while this one is halfway.
  fileprivate var before: FigDocument.Changes?
  public init(_ e: Engine, _ l: [Place], _ w: Swap) { self.e = e; places = l; what = w }
  public func stop() { lock.lock(); halted = true; lock.unlock() }
  /// How many texts it has been through.
  public var progress: Int { lock.lock(); defer { lock.unlock() }; return count }
  /// Set as soon as the document is whole again.
  public var end: End? { lock.lock(); defer { lock.unlock() }; return ended }
  /// `then` runs on the thread of the work, when the document is free again.
  public func start(_ then: @escaping () -> Void) {
    let t = Thread { [self] in autoreleasepool { run() }; then() }; thread = t; t.stackSize = 16 << 20; t.qualityOfService = .userInitiated
    e.sync { before = e.scene.doc.changes; e.scene.working = self }; t.start() }

  private func run() {
    let s = e.scene, r: End
    do { r = try e.shared { _ in defer { s.working = nil }
      let (step, out) = try s.swap(places, what, size: 96) { [self] n in
        // The next one who has the document must not find this work's notes in it.
        let mine = s.borrow(.init()); own = [mine.recorder, mine.making].compactMap { $0 }; e.breathe(); _ = s.borrow(mine)
        lock.lock(); defer { lock.unlock() }; count = n; return !halted }
      return .done(step, out) } } catch is CancellationError { r = .stopped } catch { r = .failed(error) }
    lock.lock(); ended = r; lock.unlock()
  }
}
extension Scene {
  /// What belongs to the piece of work at hand and not to the design.
  struct Notes { var recorder: Step?, making: Step?, shelf: Shelf?, shown: Node?, unseen = false }
  /// The page in the window goes back in its place while others have the document.
  fileprivate func borrow(_ n: Notes) -> Notes {
    let was = Notes(recorder: recorder, making: making, shelf: shelf, shown: shown, unseen: unseen)
    (recorder, making, shelf, unseen) = (n.recorder, n.making, n.shelf, n.unseen); if n.unseen { front = shown; shown = nil } else { shown = front }; return was }
  /// Throws while a long replacement is under way and somebody else wants to change the design.
  func mayChange() throws { if let w = working, w.thread !== Thread.current { throw SwapWork.busy } }
  /// All changes to the file so far. While a long replacement is under way these are the ones from before it, as halfway is no state to keep.
  public var steady: FigDocument.Changes { working?.before ?? doc.changes }
}
