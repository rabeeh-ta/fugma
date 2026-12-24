import Foundation
import CryptoKit

/// Changes that have not been exported yet, kept in a private folder so a crash loses nothing. The design file itself is never written to.
/// Each file is a list of small batches that is only ever added to, so an interrupted write can spoil the newest batch at most.
/// While Tern is running it holds a lock on its files. A crash releases the lock, and that is how leftover work is recognised.
public final class SavedWork {
  public struct Info: Codable { public var path: String, version: String, opened: Date, saved: String? }
  /// Work left behind by an earlier run.
  public struct Found { public let file: URL, info: Info, date: Date, layers: Int
    /// The design is still the version the work was made on.
    public let fits: Bool
    /// Put away on purpose when the design was closed, rather than left by a crash.
    public let kept: Bool
    /// The design was saved in between, and is still as it was then. The work goes on from the version before that, which is in `original`.
    public let follows: Bool
    /// A copy of that version, if the disk could make one without using space.
    public var original: URL? { let u = SavedWork.copy(of: file); return FileManager.default.fileExists(atPath: u.path) ? u : nil } }
  /// The state of everything that changed.
  struct State { var edits: [Int: Data] = [:], added = 0, blobs: [Data] = [], images: [String: Data] = [:], date = Date.distantPast, kept = false
    var bytes: Int { edits.values.reduce(0) { $0 + $1.count + 9 } + blobs.reduce(0) { $0 + $1.count + 9 } + images.values.reduce(0) { $0 + $1.count + 80 } } }
  private static let magic = Data("TERNWORK1\n".utf8)
  static func copy(of f: URL) -> URL { f.deletingPathExtension().appendingPathExtension("original") }
  public static var folder: URL = ProcessInfo.processInfo.environment["TERN_WORK"].map { URL(fileURLWithPath: $0) }
    ?? FileManager.default.urls(for: .applicationSupportDirectory, in: .userDomainMask)[0].appendingPathComponent("Tern/Unexported Work")

  public private(set) var file: URL; private let info: Info; private var handle: FileHandle?, last = State(), size = 0, needsCopy: URL?, source: Archive?

  /// New work on a design. Nothing is written until something changes.
  /// `saved` is the version now on disk, if the design was saved since it was opened.
  public init(_ design: URL, _ a: Archive, saved: String? = nil) { info = Info(path: design.path, version: a.version, opened: Date(), saved: saved); source = a; file = Self.folder.appendingPathComponent(UUID().uuidString + ".work"); needsCopy = design }
  /// Carries on with work that was found.
  public init(_ f: Found) throws {
    info = f.info; file = f.file; guard let h = Self.lock(f.file) else { throw CocoaError(.fileLocking) }
    let (_, s, good) = try Self.read(f.file); last = s; size = good; try h.truncate(atOffset: UInt64(good)); try h.seekToEnd(); handle = h
  }
  private static func lock(_ u: URL) -> FileHandle? { let fd = Darwin.open(u.path, O_RDWR); guard fd >= 0 else { return nil }; if flock(fd, LOCK_EX | LOCK_NB) != 0 { Darwin.close(fd); return nil }; return FileHandle(fileDescriptor: fd, closeOnDealloc: true) }

  // MARK: Writing
  private static func num(_ v: Int) -> Data { withUnsafeBytes(of: UInt32(truncatingIfNeeded: v).littleEndian) { Data($0) } }
  private static func part(_ kind: Character, _ i: Int, _ d: Data) -> Data { var o = Data([kind.asciiValue!]); o += num(i); o += num(d.count); o += d; return o }
  private static func batch(_ p: Data) -> Data { var c = Checksum(); c.add(p); return num(p.count) + num(c.value) + p }
  private static func same(_ a: Data, _ b: Data) -> Bool { a.count == b.count && a.withUnsafeBytes { x in b.withUnsafeBytes { y in x.baseAddress == y.baseAddress || memcmp(x.baseAddress ?? y.baseAddress!, y.baseAddress ?? x.baseAddress!, x.count) == 0 } } }

  /// Writes what is different from last time. Call from one background queue. Returns the bytes written.
  @discardableResult public func save(_ c: FigDocument.Changes, images: [String: Data]) throws -> Int {
    var out = Data()
    for (i, d) in c.edits { if let old = last.edits[i], Self.same(old, d) { continue }; out += Self.part("E", i, d) }
    for i in last.edits.keys where c.edits[i] == nil { out += Self.part("X", i, Data()) }
    for (i, d) in c.blobs.enumerated() { if i < last.blobs.count, Self.same(last.blobs[i], d) { continue }; out += Self.part("B", i, d) }
    if c.blobs.count < last.blobs.count { out += Self.part("b", c.blobs.count, Data()) }
    if c.added != last.added { out += Self.part("A", c.added, Data()) }
    for (n, d) in images where last.images[n] == nil { let k = Data(n.utf8); out += Self.part("P", k.count, k + d) }
    // Going back to how the design was opened is a change too, once it has been saved in between.
    guard !out.isEmpty || (handle == nil && info.saved != nil) else { return 0 }
    let now = Date(); out += Self.part("D", 0, withUnsafeBytes(of: now.timeIntervalSince1970) { Data($0) })
    let next = State(edits: c.edits, added: c.added, blobs: c.blobs, images: images, date: now)
    if handle == nil { try start(next); last = next; return size }
    // Old versions of layers pile up; once they are most of the file, write it afresh.
    if size + out.count > 8 << 20, size + out.count > next.bytes * 3 { try start(next); last = next; return size }
    let b = Self.batch(out); do { try handle!.write(contentsOf: b) } catch {
      // Half a batch would hide everything written after it. Without a clean end, the next save starts a new file.
      do { try handle!.truncate(atOffset: UInt64(size)); try handle!.seekToEnd() } catch { handle = nil }; throw error }
    size += b.count; last = next; return b.count
  }
  private func start(_ s: State) throws {
    let fm = FileManager.default; try fm.createDirectory(at: Self.folder, withIntermediateDirectories: true, attributes: [.posixPermissions: 0o700])
    // Work that goes on from before a save fits nothing but the version that is open, so without a copy of that it would be worthless.
    if info.saved != nil, let a = source { let to = Self.copy(of: file); if !fm.fileExists(atPath: to.path) { try a.d.write(to: to, options: .atomic); chmod(to.path, 0o600) }; needsCopy = nil }
    let temp = file.appendingPathExtension("new"); try? fm.removeItem(at: temp); guard fm.createFile(atPath: temp.path, contents: nil, attributes: [.posixPermissions: 0o600]), let h = Self.lock(temp) else { throw CocoaError(.fileWriteUnknown) }
    var p = Self.part("I", 0, try JSONEncoder().encode(info)); p += Self.part("A", s.added, Data())
    let first = Self.magic + Self.batch(p); try h.write(contentsOf: first); size = first.count
    var o = Data(); func send(_ all: Bool) throws { if all || o.count > 1 << 20 { let b = Self.batch(o); try h.write(contentsOf: b); size += b.count; o = Data() } }
    // The parts of one state must all arrive, so the date, which makes it count, comes last.
    for (i, d) in s.edits { o += Self.part("E", i, d); try send(false) }
    for (i, d) in s.blobs.enumerated() { o += Self.part("B", i, d); try send(false) }
    for (n, d) in s.images { let k = Data(n.utf8); o += Self.part("P", k.count, k + d); try send(false) }
    o += Self.part("D", 0, withUnsafeBytes(of: s.date.timeIntervalSince1970) { Data($0) }); try send(true)
    try h.synchronize(); guard rename(temp.path, file.path) == 0 else { throw CocoaError(.fileWriteUnknown) }; handle = h
    // A copy of the design as it is now shares its space on disk with the original until one of them changes.
    if let u = needsCopy { needsCopy = nil; let to = Self.copy(of: file); if clonefile(u.path, to.path, 0) == 0 { chmod(to.path, 0o600); if (try? Archive(to))?.version != info.version { try? fm.removeItem(at: to) } } }
  }
  /// Puts the work away for the next time the design is opened. It is safely on disk when this returns. Nothing can be added to it afterwards.
  public func keep() throws {
    guard let h = handle else { throw CocoaError(.fileWriteUnknown) }; try h.write(contentsOf: Self.batch(Self.part("K", 0, Data()))); try h.synchronize()
    let (_, s, _) = try Self.read(file); guard s.kept, s.edits.count == last.edits.count, s.blobs.count == last.blobs.count, s.images.count == last.images.count, s.added == last.added else { throw CocoaError(.fileWriteUnknown) }
    try h.close(); handle = nil }
  /// The work was exported, undone or thrown away.
  public func discard() { guard handle != nil else { return }; Self.delete(file); handle = nil; last = State(); size = 0; needsCopy = URL(fileURLWithPath: info.path) }
  public static func delete(_ f: URL) { try? FileManager.default.removeItem(at: f); try? FileManager.default.removeItem(at: copy(of: f)) }

  // MARK: Reading
  /// Designs that work was left for or is being kept for right now, and when the work was last written.
  public static var designs: [String: Date] {
    var out: [String: Date] = [:]; for f in (try? FileManager.default.contentsOfDirectory(at: folder, includingPropertiesForKeys: [.contentModificationDateKey])) ?? [] where f.pathExtension == "work" {
      if let (i, _, _) = try? read(f, infoOnly: true) { let d = (try? f.resourceValues(forKeys: [.contentModificationDateKey]))?.contentModificationDate ?? .distantPast; out[i.path] = max(out[i.path] ?? .distantPast, d) } }
    return out }
  public static func waiting(for u: URL) -> Bool { designs[u.path] != nil }
  /// Everything up to the first damaged batch, and how many bytes that is. A state counts once its date has arrived.
  static func read(_ u: URL, infoOnly: Bool = false) throws -> (Info, State, Int) {
    let d = try Data(contentsOf: u, options: .mappedIfSafe); guard d.starts(with: magic) else { throw FigError.badHeader }
    func num(_ o: Int) -> Int { Int(d.withUnsafeBytes { $0.loadUnaligned(fromByteOffset: o, as: UInt32.self) }) }
    var at = magic.count, info: Info?, s = State(), done = State(), good = 0
    while at + 8 <= d.count {
      let n = num(at), sum = num(at + 4), from = at + 8; guard n <= d.count - from else { break }
      var c = Checksum(); c.add(d[from..<from + n]); guard c.value == sum else { break }
      var p = from; let end = from + n
      while p + 9 <= end {
        let kind = Character(UnicodeScalar(d[p])), i = num(p + 1), len = num(p + 5); p += 9; guard len <= end - p else { throw FigError.truncated }; let b = d.subdata(in: p..<p + len); p += len
        switch kind {
        case "I": info = try JSONDecoder().decode(Info.self, from: b)
        case "E": s.edits[i] = b
        case "X": s.edits[i] = nil
        case "A": s.added = i
        case "B": while s.blobs.count <= i { s.blobs.append(Data()) }; s.blobs[i] = b
        case "b": s.blobs = Array(s.blobs.prefix(i))
        case "P": guard i <= b.count else { throw FigError.truncated }; s.images[String(decoding: b.prefix(i), as: UTF8.self)] = Data(b.dropFirst(i))
        case "D": s.date = Date(timeIntervalSince1970: b.withUnsafeBytes { $0.loadUnaligned(as: Double.self) }); done = s; good = end
        case "K": done.kept = true; good = end
        default: break }
      }
      at = end; if infoOnly { break }
    }
    guard let info else { throw FigError.badHeader }; return (info, done, good)
  }
  /// Work left from an earlier run on this design, newest first. Files of a Tern that is still running are skipped.
  public static func find(_ design: URL, _ a: Archive) -> [Found] {
    guard let l = try? FileManager.default.contentsOfDirectory(at: folder, includingPropertiesForKeys: nil) else { return [] }
    return l.filter { $0.pathExtension == "work" }.compactMap { f -> Found? in
      guard let (i, _, _) = try? read(f, infoOnly: true), i.path == design.path || i.version == a.version || i.saved == a.version, let h = lock(f) else { return nil }
      try? h.close(); guard let (_, s, _) = try? read(f), !s.edits.isEmpty || (i.saved != nil && s.date > .distantPast) else { return nil }
      let follows = i.version != a.version && i.saved == a.version && FileManager.default.fileExists(atPath: copy(of: f).path)
      return Found(file: f, info: i, date: s.date, layers: s.edits.count, fits: i.version == a.version, kept: s.kept, follows: follows) }.sorted { $0.date > $1.date }
  }
}

extension Archive {
  /// Tells versions of a file apart. The list at the end of an archive holds the size and checksum of everything in it.
  public var version: String {
    let n = d.count, tail = d.suffix(min(n, 22 + 4096)); var h = SHA256(); h.update(data: Data("\(n)".utf8))
    for (k, e) in entries.sorted(by: { $0.key < $1.key }) { h.update(data: Data("\(k)|\(e.offset)|\(e.size)|".utf8)) }
    if let at = listAt, at < n { h.update(data: d[at...]) } else { h.update(data: tail) }
    return h.finalize().map { String(format: "%02x", $0) }.joined() }
  private var listAt: Int? { var e = d.count - 22; while e >= 0, d.count - e < 70_000 { if (try? u(e, 4)) == 0x06054b50 { return try? u(e + 16, 4) }; e -= 1 }; return nil }
}

extension Scene {
  /// Puts saved work back. Only for a design that has just been opened and has no changes of its own.
  public func restore(_ f: SavedWork.Found, _ a: Archive) throws {
    let (_, s, _) = try SavedWork.read(f.file); guard f.info.version == a.version, !doc.hasChanges else { throw FigError.badSchema("another version") }
    let n = doc.nodes.count; guard s.edits.keys.allSatisfy({ $0 >= 0 && $0 < n + s.added }) else { throw FigError.truncated }
    struct Place { let guid: GUID, parent: GUID, order: String, type: Int, name: String }
    func place(_ d: Data) throws -> Place {
      let v = try fields("NodeChange", d); func need(_ k: String) throws -> Data { guard let x = v[k] else { throw FigError.truncated }; return x }
      let up = try v["parentIndex"].map { try read($0) { (try $0.guid(), try $0.string()) } }
      return Place(guid: try read(need("guid")) { try $0.guid() }, parent: up?.0 ?? 0, order: up?.1 ?? "", type: try read(need("type")) { try $0.varuint() }, name: try v["name"].map { try read($0) { try $0.string() } } ?? "") }
    // Everything is read before anything is changed, so a problem leaves the design as it was.
    let places = try s.edits.filter { !$0.value.isEmpty }.mapValues(place)
    for (i, p) in places where i < n && p.guid != guid(of: i) { throw FigError.badSchema("another version") }
    var gone: [Int] = [], here: [Int] = [], session: UInt64 = 0, local: UInt64 = 0
    for i in n..<(n + s.added) {
      _ = doc.addSlot(); let p = places[i]; appendHead(p.map { Head(guid: $0.guid, parent: $0.parent, order: $0.order, type: $0.type, name: $0.name) } ?? Head())
      if let p { here.append(i); if p.guid >> 32 > session { session = p.guid >> 32; local = 0 }; if p.guid >> 32 == session { local = max(local, p.guid & 0xffffffff) } } }
    for i in s.edits.keys where i < n { let h = heads[i]; guard let p = places[i] else { gone.append(i); continue }; if p.type != h.type { setHeadType(i, p.type) }; if p.parent != h.parent || p.order != h.order { gone.append(i); here.append(i) } }
    unlist(gone); for i in here where i < n { setHeadParent(i, places[i]!.parent); setHeadOrder(i, places[i]!.order) }
    doc.edits = s.edits; for b in s.blobs { _ = doc.addBlob(record: b) }; for (k, d) in s.images where a.entries[k] == nil { a.added[k] = d }
    listRecords(here); findPages(); trim(); varCache = [:]; modes.restart()
    let most = max(doc.columns.guid.lazy.map { $0 >> 32 }.max() ?? 0, session); if session > 0 { nextSession = most; nextLocal = session == most ? local : 0; if nextLocal == 0 { nextSession += 1; nextLocal = 1 } }
  }
}
