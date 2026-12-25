import Foundation
import CoreGraphics
import ImageIO

/// The moving picture of a paint: the name of its bytes, and which of its pictures the canvas shows.
public final class Gif: Sendable { public let hash: String, frame: Int; init(_ h: String, _ f: Int) { hash = h; frame = f }
  /// One of its pictures, as the painter asks for it.
  public func name(_ i: Int) -> String { "\(hash)#\(i)" } }

extension Paint {
  /// Moves in the player. On the canvas it stands still.
  public var isGif: Bool { type == 5 && gif != nil }
  /// The picture the canvas shows: the one that was kept for that, or the chosen one of the moving picture itself.
  public var still: String? { guard let g = gif, image == nil || image == g.hash else { return image }; return g.name(g.frame) }
}

/// How a moving picture goes: how long each picture stays, and how often it all plays.
public struct GifTime: Sendable, Equatable {
  /// When each picture ends, in seconds from the start.
  public let ends: [Double]
  /// 0 plays for ever.
  public let rounds: Int
  public var length: Double { ends.last ?? 0 }
  public init(delays: [Double], rounds: Int) { var t = 0.0; ends = delays.map { t += $0 < 0.011 ? 0.1 : $0; return t }; self.rounds = max(rounds, 0) }      // as browsers do it: without a time, or with less than two hundredths, a picture stays for a tenth
  /// From the bytes of a file. nil when it holds no moving picture.
  public init?(_ d: Data) {
    guard d.starts(with: [0x47, 0x49, 0x46, 0x38]), let s = CGImageSourceCreateWithData(d as CFData, nil) else { return nil }; let n = CGImageSourceGetCount(s); guard n > 0 else { return nil }
    func own(_ p: CFDictionary?) -> [CFString: Any] { (p as? [CFString: Any])?[kCGImagePropertyGIFDictionary] as? [CFString: Any] ?? [:] }
    let l = (0..<n).map { i -> Double in let q = own(CGImageSourceCopyPropertiesAtIndex(s, i, nil)); return (q[kCGImagePropertyGIFUnclampedDelayTime] as? Double) ?? (q[kCGImagePropertyGIFDelayTime] as? Double) ?? 0 }
    // Without a number of rounds a GIF plays once. With one it plays that many times, and 0 means for ever.
    let r = own(CGImageSourceCopyProperties(s, nil))[kCGImagePropertyGIFLoopCount] as? Int; self.init(delays: l, rounds: r ?? 1) }
  /// The picture that shows `t` seconds after the start, and when the next one is due. nil for the time when it stays.
  public func at(_ t: Double) -> (frame: Int, next: Double?) {
    guard ends.count > 1, length > 0 else { return (0, nil) }; let round = Int(max(t, 0) / length); if rounds > 0, round >= rounds { return (ends.count - 1, nil) }
    let u = max(t, 0) - Double(round) * length; var lo = 0, hi = ends.count - 1; while lo < hi { let m = (lo + hi) / 2; if ends[m] > u { hi = m } else { lo = m + 1 } }
    if rounds > 0, round == rounds - 1, lo == ends.count - 1 { return (lo, nil) }; return (lo, Double(round) * length + ends[lo]) }
}

/// The opened moving pictures of a design. One of them is read from its start to the picture that is wanted, so it stays open while it plays.
final class Reels: @unchecked Sendable {
  private let lock = NSLock(); private var open: [(hash: String, source: CGImageSource, time: GifTime?)] = []; private static let most = 6
  private func reel(_ h: String, _ a: Archive) -> (source: CGImageSource, time: GifTime?)? {
    lock.lock(); if let i = open.firstIndex(where: { $0.hash == h }) { let r = open.remove(at: i); open.append(r); lock.unlock(); return (r.source, r.time) }; lock.unlock()
    guard let d = try? a.picture("images/" + h), let s = CGImageSourceCreateWithData(d as CFData, nil) else { return nil }; let t = GifTime(d)
    lock.lock(); defer { lock.unlock() }; if let r = open.first(where: { $0.hash == h }) { return (r.source, r.time) }; open.append((h, s, t)); if open.count > Self.most { open.removeFirst() }; return (s, t) }
  func time(_ h: String, _ a: Archive) -> GifTime? { reel(h, a)?.time }
  /// One picture, no larger than asked for. Past the last one it is the last one.
  func picture(_ h: String, _ i: Int, _ side: Int, _ a: Archive) -> CGImage? {
    guard let s = reel(h, a)?.source else { return nil }; let n = CGImageSourceGetCount(s); guard n > 0 else { return nil }
    return CGImageSourceCreateThumbnailAtIndex(s, min(max(i, 0), n - 1), [kCGImageSourceCreateThumbnailFromImageAlways: true, kCGImageSourceThumbnailMaxPixelSize: side, kCGImageSourceShouldCacheImmediately: true] as CFDictionary) }
}

extension Engine {
  /// How the moving picture of a paint goes. Reads the file, so ask for it beside the window.
  public func time(of g: Gif) -> GifTime? { painter.reels.time(g.hash, archive) }
  /// Shows another picture of the GIFs of a layer, on the page of a player only. True when something changed.
  public func show(_ n: Node, _ frame: (Gif) -> Int?) -> Bool {
    var any = false; func turned(_ l: [Paint]?) -> [Paint]? { guard var l else { return nil }; for i in l.indices { if l[i].isGif, let g = l[i].gif, let f = frame(g) { let t = g.name(f); if l[i].image != t { l[i].image = t; any = true } } }; return l }
    let f = turned(n.p.fills), s = turned(n.p.strokes); if any { n.p.fills = f; n.p.strokes = s; n.dirty() }; return any }
}
