import Foundation

public typealias JSON = [String: Any]

/// The local connection between Tern and `tern-mcp`: one JSON-RPC message per line over a Unix domain socket.
public enum Wire {
  /// Longest request Tern reads, and longest reply `tern-mcp` reads.
  /// Pictures travel in requests, as text.
  public static let requestLimit = 40 << 20, replyLimit = 128 << 20

  /// Every running Tern has its own socket here, named by process id.
  public static var folder: URL { FileManager.default.urls(for: .applicationSupportDirectory, in: .userDomainMask)[0].appendingPathComponent("Tern") }
  public static func path(_ pid: Int32) -> String { folder.appendingPathComponent("\(pid).sock").path }
  /// Process ids with a socket, whether or not anything still listens on it.
  public static func sockets() -> [Int32] {
    ((try? FileManager.default.contentsOfDirectory(atPath: folder.path)) ?? []).filter { $0.hasSuffix(".sock") }.compactMap { Int32($0.dropLast(5)) }.sorted()
  }

  public static func address(_ path: String) -> sockaddr_un? {
    var a = sockaddr_un(); a.sun_family = sa_family_t(AF_UNIX)
    let bytes = Array(path.utf8), room = MemoryLayout.size(ofValue: a.sun_path)
    guard bytes.count < room else { return nil }
    withUnsafeMutableBytes(of: &a.sun_path) { $0.copyBytes(from: bytes) }
    a.sun_len = UInt8(MemoryLayout<sockaddr_un>.size); return a
  }
  public static func withAddress<T>(_ a: sockaddr_un, _ f: (UnsafePointer<sockaddr>, socklen_t) -> T) -> T {
    var a = a; return withUnsafePointer(to: &a) { $0.withMemoryRebound(to: sockaddr.self, capacity: 1) { f($0, socklen_t(MemoryLayout<sockaddr_un>.size)) } }
  }
  /// The other end must belong to the same person.
  public static func sameUser(_ fd: Int32) -> Bool { var u = uid_t.max, g = gid_t.max; return getpeereid(fd, &u, &g) == 0 && u == geteuid() }
  public static func prepare(_ fd: Int32, wait seconds: Int) {
    var on: Int32 = 1, t = timeval(tv_sec: seconds, tv_usec: 0)
    setsockopt(fd, SOL_SOCKET, SO_NOSIGPIPE, &on, socklen_t(MemoryLayout<Int32>.size))
    setsockopt(fd, SOL_SOCKET, SO_SNDTIMEO, &t, socklen_t(MemoryLayout<timeval>.size))
    _ = fcntl(fd, F_SETFD, FD_CLOEXEC)
  }
  public static func connect(_ pid: Int32) -> Int32? {
    guard let a = address(path(pid)) else { return nil }
    let fd = socket(AF_UNIX, SOCK_STREAM, 0); guard fd >= 0 else { return nil }
    guard withAddress(a, { Foundation.connect(fd, $0, $1) }) == 0, sameUser(fd) else { close(fd); return nil }
    prepare(fd, wait: 20); return fd
  }

  public static func encode(_ o: JSON) -> Data {
    (try? JSONSerialization.data(withJSONObject: o, options: [.sortedKeys, .withoutEscapingSlashes])) ?? Data("{}".utf8)
  }
  @discardableResult public static func send(_ fd: Int32, _ o: JSON) -> Bool {
    var d = encode(o); d.append(10)
    return d.withUnsafeBytes { raw in
      var at = 0
      while at < raw.count { let n = write(fd, raw.baseAddress! + at, raw.count - at); if n < 0 { if errno == EINTR { continue }; return false }; at += n }
      return true }
  }
  public static func reply(_ id: Any?, _ result: JSON) -> JSON { ["jsonrpc": "2.0", "id": id ?? NSNull(), "result": result] }
  public static func failure(_ id: Any?, _ code: Int, _ message: String, _ data: JSON? = nil) -> JSON {
    var e: JSON = ["code": code, "message": message]; if let data { e["data"] = data }
    return ["jsonrpc": "2.0", "id": id ?? NSNull(), "error": e]
  }
  /// A tool result, in the shape MCP uses.
  public static func text(_ s: String, error: Bool = false) -> JSON { ["content": [["type": "text", "text": s]], "isError": error] }

  /// "claude-code" becomes "Claude". Anything else is shortened and cleaned for display.
  public static func displayName(_ raw: String) -> String {
    let low = raw.lowercased()
    for (k, v) in [("claude", "Claude"), ("codex", "Codex"), ("cursor", "Cursor"), ("gemini", "Gemini"), ("copilot", "Copilot")] where low.contains(k) { return v }
    let clean = String(raw.unicodeScalars.filter { !CharacterSet.controlCharacters.contains($0) && $0.properties.generalCategory != .format }).trimmingCharacters(in: .whitespaces)
    return clean.isEmpty ? "Agent" : String(clean.prefix(24))
  }
}

/// Reads one line at a time and never holds more than `limit` bytes of it.
public final class LineReader {
  public enum Line { case line(Data), tooLong, closed }
  private let fd: Int32, limit: Int
  private var held = Data(), seen = 0, dropping = false, chunk = [UInt8](repeating: 0, count: 1 << 16)
  public init(_ fd: Int32, limit: Int) { self.fd = fd; self.limit = limit }
  public func next() -> Line {
    while true {
      if let at = held[(held.startIndex + seen)...].firstIndex(of: 10) {
        let line = Data(held[held.startIndex..<at]); held = Data(held[(at + 1)...]); seen = 0
        if dropping { dropping = false; return .tooLong }
        if line.count > limit { return .tooLong }
        return .line(line)
      }
      seen = held.count
      if held.count > limit { dropping = true; held = Data(); seen = 0 }
      let n = read(fd, &chunk, chunk.count)
      if n < 0 && errno == EINTR { continue }
      guard n > 0 else { return .closed }
      held.append(contentsOf: chunk[0..<n])
    }
  }
}
