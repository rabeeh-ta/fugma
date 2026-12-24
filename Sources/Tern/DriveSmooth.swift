import AppKit
import FigCodec

/// Test commands for stutter.
///   repeat <n> ... end   run the lines between them n times
///   table                median and worst stall of every line so far, then forget them
///   expect <words>       says FAILED unless the last lines of the log have these words, such as the state after a step
///   profile <name> <s>   sample this process for s seconds in the background, into <script>_<name>.sample
///   tap x y [keys]       a click with the time between moving, pressing and letting go that a hand needs
struct Stalls {
  /// Milliseconds: the longest gap between main-thread ticks, and how much of that gap the main thread was working.
  private(set) var seen: [(line: String, gap: [Double], work: [Double])] = []
  mutating func add(_ l: String, _ gap: Double, _ work: Double) {
    if let i = seen.firstIndex(where: { $0.line == l }) { seen[i].gap.append(gap * 1000); seen[i].work.append(work * 1000) } else { seen.append((l, [gap * 1000], [work * 1000])) } }
  mutating func table() -> String {
    defer { seen = [] }
    func mid(_ a: [Double]) -> Double { a.sorted()[a.count / 2] }
    let l = seen.filter { !["wait", "table", "profile", "until", "mem", "shot", "expect", "hear", "holder", "many", "seek", "theme", "tabs", "page", "text", "sel", "edits"].contains($0.line.split(separator: " ")[0]) }     // the others are the driver's own work
    return l.map { String(format: "STALL %5.1f median, %5.1f worst (working %5.1f, %5.1f) x%-3d %@ %@\n", mid($0.gap), $0.gap.max()!, mid($0.work), $0.work.max()!, $0.gap.count, mid($0.gap) > 16.7 ? "OVER" : $0.gap.max()! > 16.7 ? "over once" : "ok", String($0.line.prefix(70))) }.joined() + "STALLS \(l.filter { mid($0.gap) > 16.7 }.count) of \(l.count) steps are over 16.7 ms\n"
  }
  /// Processor time used by the calling thread, in seconds.
  static var used: Double { Double(clock_gettime_nsec_np(CLOCK_THREAD_CPUTIME_ID)) / 1e9 }
}

extension Driver {
  static func unroll(_ l: [String]) -> [String] {
    var out: [String] = [], i = 0
    while i < l.count { let w = l[i].split(separator: " ")
      if w.first == "repeat", let n = Int(w[1]), let j = l[i...].firstIndex(of: "end") { for _ in 0..<n { out += l[(i + 1)..<j] }; i = j + 1 } else { out.append(l[i]); i += 1 } }
    return out }
  /// Seconds to wait after a command, or nil when it is not one of these.
  func smooth(_ w: [String]) -> Double? {
    switch w[0] {
    case "table": log += stalls.table(); return 0.02
    case "tap": let p = at(w[1], w[2]), f = flags(Array(w.dropFirst(3))); mouse(.mouseMoved, p, f)
      DispatchQueue.main.asyncAfter(deadline: .now() + 0.05) { self.mouse(.leftMouseDown, p, f) }; DispatchQueue.main.asyncAfter(deadline: .now() + 0.13) { self.mouse(.leftMouseUp, p, f) }; return 0.4
    case "profile": let p = Process(); p.executableURL = URL(fileURLWithPath: "/usr/bin/sample"); p.arguments = ["\(getpid())", w[2], "1", "-mayDie", "-file", "\(base)_\(w[1]).sample"]; p.standardOutput = FileHandle.nullDevice; p.standardError = FileHandle.nullDevice; try? p.run(); return 0.8
    case "expect": let t = w.dropFirst().joined(separator: " "); log += log.split(separator: "\n").suffix(3).contains { $0.contains(t) } ? "ok: \(t)\n" : "FAILED: \(t)\n"; return 0.02
    case "hear": log += hear(w.count > 1); return 0.02
    case "holder": log += holder(); return 0.02
    default: return overlays(w) }
  }
}
