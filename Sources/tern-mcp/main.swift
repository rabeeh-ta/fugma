import Foundation
import AgentKit

// Speaks MCP over stdin and stdout, and passes each call to the Tern app over its local socket.
// It holds no design data and enforces nothing: Tern decides what an agent may do.
//   tern-mcp                                    MCP server
//   tern-mcp tools                              list the tools
//   tern-mcp call <tool> ['<json>'] [--name N]  one call, for agents without MCP
signal(SIGPIPE, SIG_IGN)
let version = "0.1", modern = ["2026-07-28"], legacy = ["2025-11-25", "2025-06-18", "2025-03-26", "2024-11-05"]
let meta = "io.modelcontextprotocol/"

struct Trouble: Error { let text: String }

/// Connections to running Terns, kept open so the person sees one steady participant.
final class Link {
  var name = "Agent", session = UUID().uuidString, once = false
  private var open: [Int32: (fd: Int32, reader: LineReader)] = [:], count = 0

  private func drop(_ pid: Int32) { if let c = open.removeValue(forKey: pid) { close(c.fd) } }
  /// nil when nothing listens there.
  private func line(_ pid: Int32) -> (fd: Int32, reader: LineReader)? {
    if let c = open[pid] {
      var b: UInt8 = 0; let n = recv(c.fd, &b, 1, MSG_PEEK | MSG_DONTWAIT)
      if n < 0 && (errno == EAGAIN || errno == EINTR) { return c }
      drop(pid)     // Tern closed it since the last call
    }
    guard let fd = Wire.connect(pid) else { return nil }
    var t = timeval(tv_sec: 180, tv_usec: 0); setsockopt(fd, SOL_SOCKET, SO_RCVTIMEO, &t, socklen_t(MemoryLayout<timeval>.size))
    open[pid] = (fd, LineReader(fd, limit: Wire.replyLimit)); return open[pid]
  }
  private func ask(_ pid: Int32, _ method: String, _ params: JSON) throws -> JSON {
    guard let c = line(pid) else { throw Trouble(text: "\(appName) isn't running. Ask the person to open \(appName) and a .fig file.") }
    count += 1; let id = count
    guard Wire.send(c.fd, ["jsonrpc": "2.0", "id": id, "method": method, "params": params]) else { drop(pid); throw Trouble(text: "\(appName) closed the connection. Nothing was sent. Try again.") }
    while case .line(let d) = c.reader.next() {
      guard let o = (try? JSONSerialization.jsonObject(with: d)) as? JSON, o["id"] as? Int == id else { continue }
      if let r = o["result"] as? JSON { return r }
      throw Trouble(text: (o["error"] as? JSON)?["message"] as? String ?? "\(appName) sent an answer that could not be read.")
    }
    drop(pid); throw Trouble(text: "\(appName) closed or stopped answering during this call. If it was a change, read the layer again to see whether it was made.")
  }
  /// Every reachable Tern, without joining it.
  private func windows() -> [(pid: Int32, state: JSON)] { Wire.sockets().compactMap { p in (try? ask(p, "status", [:])).map { (p, $0) } } }

  func call(_ tool: String, _ args: JSON) throws -> JSON {
    let want = args["file"] as? String, all = windows()
    guard !all.isEmpty else { throw Trouble(text: "\(appName) isn't running. Ask the person to open \(appName) and a .fig file.") }
    let allowed = all.filter { $0.state["access"] as? String != "off" }
    guard !allowed.isEmpty else { throw Trouble(text: all[0].state["message"] as? String ?? "Agent access is off in \(appName).") }
    let files = allowed.filter { $0.state["file_id"] is String }
    if tool == "list_open_files" { let s = Wire.encode(["files": files.map(\.state)]); return Wire.text(String(decoding: s, as: UTF8.self)) }
    guard !files.isEmpty else { throw Trouble(text: "No file is open in \(appName). Ask the person to open a .fig file.") }
    let pick: [(pid: Int32, state: JSON)] = want.map { w in files.filter { $0.state["file_id"] as? String == w } } ?? files
    guard let to = pick.first else { throw Trouble(text: "That file is no longer open in \(appName). Call list_open_files to see what is.") }
    guard pick.count == 1 else { throw Trouble(text: "Several files are open in \(appName). Pass one of these as file: " + files.map { "\($0.state["file_id"] ?? "") (\($0.state["name"] ?? ""))" }.joined(separator: ", ")) }
    _ = try ask(to.pid, "join", ["name": name, "session": session, "once": once])
    return try ask(to.pid, "call", ["name": tool, "arguments": args])
  }
}
let link = Link()
func run(_ tool: String, _ args: JSON) -> JSON { do { return try link.call(tool, args) } catch { return Wire.text((error as? Trouble)?.text ?? "\(error)", error: true) } }

let argv = Array(CommandLine.arguments.dropFirst())
if let first = argv.first {
  func stop(_ s: String) -> Never { FileHandle.standardError.write(Data((s + "\n").utf8)); exit(2) }
  let usage = "Usage:\n  tern-mcp                                      MCP server on stdin and stdout\n  tern-mcp tools                                list the tools\n  tern-mcp call <tool> ['<json>'] [--name NAME]  make one call\nget_screenshot writes the PNG to stdout, so send it to a file: tern-mcp call get_screenshot '{\"id\":\"1:2\"}' > layer.png"
  switch first {
  case "tools": for t in Tool.all { print("\(t.name)\n    \(t.about)\n    \(String(decoding: Wire.encode(t.schema), as: UTF8.self))") }; exit(0)
  case "--version", "-v": print("tern-mcp \(version)"); exit(0)
  case "--help", "-h", "help": print(usage); exit(0)
  case "call":
    var rest = Array(argv.dropFirst()), name = "Agent"
    if let i = rest.firstIndex(of: "--name") { guard i + 1 < rest.count else { stop(usage) }; name = rest[i + 1]; rest.removeSubrange(i...(i + 1)) }
    guard let tool = rest.first, rest.count <= 2 else { stop(usage) }
    guard Tool.named[tool] != nil else { stop("There is no tool called \(tool). Run tern-mcp tools to see them.") }
    guard let args = (try? JSONSerialization.jsonObject(with: Data((rest.count > 1 ? rest[1] : "{}").utf8))) as? JSON else { stop("The arguments must be a JSON object, such as '{\"id\":\"1:2\"}'.") }
    link.name = name; link.once = true; link.session = "cli:" + name
    let r = run(tool, args), bad = r["isError"] as? Bool ?? false
    let parts = r["content"] as? [JSON] ?? [], picture = parts.compactMap { ($0["data"] as? String).flatMap { Data(base64Encoded: $0) } }.first
    if picture != nil, isatty(1) == 1 { stop("This is a PNG. Send it to a file: tern-mcp call \(tool) '…' > layer.png") }
    for p in parts { if let t = p["text"] as? String { (bad || picture != nil ? FileHandle.standardError : .standardOutput).write(Data((t + "\n").utf8)) } }
    if let picture { FileHandle.standardOutput.write(picture) }
    exit(bad ? 1 : 0)
  default: stop(usage) }
}

// MCP. Revisions up to 2025-11-25 open with `initialize`; from 2026-07-28 every request carries its own version and nothing is remembered.
var greeted = false
let me: JSON = ["name": appName.lowercased(), "title": appName, "version": version]
func answer(_ o: JSON) -> JSON? {
  guard let method = o["method"] as? String else { return o["result"] != nil || o["error"] != nil ? nil : Wire.failure(o["id"], -32600, "Not a JSON-RPC request") }
  guard let id = o["id"] else { return nil }     // a notification
  guard id is String || id is NSNumber, o["jsonrpc"] as? String == "2.0" else { return Wire.failure(nil, -32600, "Not a JSON-RPC 2.0 request") }
  guard o["params"] == nil || o["params"] is JSON else { return Wire.failure(id, -32602, "params must be an object") }
  let p = o["params"] as? JSON ?? [:], m = p["_meta"] as? JSON ?? [:], asked = m[meta + "protocolVersion"], now = asked != nil
  if now {
    guard let v = asked as? String, modern.contains(v) else { return Wire.failure(id, -32022, "Unsupported protocol version", ["supported": modern, "requested": asked as? String ?? ""]) }
    guard m[meta + "clientCapabilities"] is JSON else { return Wire.failure(id, -32602, "_meta is missing \(meta)clientCapabilities") }
  }
  func done(_ r: JSON) -> JSON { var r = r; if now { r["resultType"] = "complete"; r["_meta"] = [meta + "serverInfo": me] }; return Wire.reply(id, r) }
  func know(_ info: Any?) { if let i = info as? JSON, let n = i["name"] as? String { link.name = n } }
  let caching: JSON = now ? ["ttlMs": 3_600_000, "cacheScope": "public"] : [:]

  if method == "initialize", !now {
    guard let v = p["protocolVersion"] as? String else { return Wire.failure(id, -32602, "protocolVersion is required", ["supported": legacy + modern]) }
    know(p["clientInfo"]); greeted = true
    return done(["protocolVersion": legacy.contains(v) ? v : legacy[0], "capabilities": ["tools": JSON()], "serverInfo": me, "instructions": Tool.instructions])
  }
  if method == "ping" { return done([:]) }
  guard now || greeted else { return Wire.failure(id, -32602, "Send initialize first, or include \(meta)protocolVersion in _meta") }
  if now { know(m[meta + "clientInfo"]) }
  switch method {
  case "server/discover" where now: return done(["supportedVersions": modern, "capabilities": ["tools": JSON()], "instructions": Tool.instructions].merging(caching) { a, _ in a })
  case "tools/list": return done(["tools": Tool.all.map(\.listing)].merging(caching) { a, _ in a })
  case "tools/call":
    guard let name = p["name"] as? String, Tool.named[name] != nil else { return Wire.failure(id, -32602, "Unknown tool: \((p["name"] as? String ?? "").prefix(80))") }
    guard p["arguments"] == nil || p["arguments"] is JSON else { return Wire.failure(id, -32602, "arguments must be an object") }
    return done(run(name, p["arguments"] as? JSON ?? [:]))
  default: return Wire.failure(id, -32601, "Unknown method: \(method.prefix(80))") }
}
let input = LineReader(0, limit: Wire.requestLimit)
reading: while true {
  switch input.next() {
  case .closed: break reading
  case .tooLong: Wire.send(1, Wire.failure(nil, -32600, "That message is larger than \(Wire.requestLimit >> 20) MB"))
  case .line(let d):
    if d.allSatisfy({ [32, 9, 13].contains($0) }) { continue }
    autoreleasepool {
      guard let any = try? JSONSerialization.jsonObject(with: d, options: .fragmentsAllowed) else { Wire.send(1, Wire.failure(nil, -32700, "Not valid JSON")); return }
      guard let o = any as? JSON else { Wire.send(1, Wire.failure(nil, -32600, "Send one JSON-RPC request per line")); return }
      if let r = answer(o) { Wire.send(1, r) }
    } }
}
