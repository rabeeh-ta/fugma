import FigCodec
import Foundation

/// figtool folder mcptest path/to/tern-mcp [path/to/Tern] : the tools for what hands do on the canvas, through the real `tern-mcp`, as an agent uses them.
/// Without the app: the tools are listed and every call fits what they ask for. With the app: it runs with a hidden test window and settings of its own,
/// makes a design through the tools, saves it, and the file is read again. Only the file of that run is ever touched.
func mcpTest(_ dir: URL, _ mcp: URL, app: URL?) throws {
  var ok = 0, bad = 0; func check(_ w: String, _ b: Bool, _ more: String = "") { if b { ok += 1 } else { bad += 1; print("FAIL", w, more.prefix(300)) } }
  let line = try Conversation(mcp); defer { line.close() }
  guard let hello = line.ask("initialize", ["protocolVersion": "2025-06-18", "capabilities": [String: Any](), "clientInfo": ["name": "Test", "version": "1"]]) else { print("FAIL no answer from tern-mcp"); exit(1) }
  check("it says hello", (hello["serverInfo"] as? [String: Any]) != nil); line.tell("notifications/initialized")
  let tools = Dictionary((line.ask("tools/list", [:])?["tools"] as? [[String: Any]] ?? []).compactMap { t in (t["name"] as? String).map { ($0, t["inputSchema"] as? [String: Any] ?? [:]) } }) { a, _ in a }

  let svg = "<svg width=\"40\" height=\"20\" xmlns=\"http://www.w3.org/2000/svg\"><rect width=\"20\" height=\"20\" fill=\"#f00\"/><circle cx=\"30\" cy=\"10\" r=\"10\" fill=\"#00f\"/></svg>"
  func box(_ name: String, _ x: Double) -> [String: Any] { ["tool": "create_layer", "arguments": ["type": "RECTANGLE", "name": name, "x": x, "y": 0, "width": 50, "height": 50, "color": "#FF0000", "stroke": "#0000FF", "stroke_weight": 3] as [String: Any]] }
  let first: [[String: Any]] = [box("One", 0), box("Two", 60), box("Three", 170),
    ["tool": "space_layers", "arguments": ["ids": ["$0", "$1", "$2"], "across": 24] as [String: Any]], ["tool": "swap_fill_and_stroke", "arguments": ["id": "$1"]], ["tool": "set_locked", "arguments": ["id": "$2", "locked": true] as [String: Any]],
    ["tool": "create_from_svg", "arguments": ["svg": svg, "x": 0, "y": 200, "name": "Drawing"] as [String: Any]], ["tool": "set_opacity", "arguments": ["id": "$6", "opacity": 0.5] as [String: Any]],
    ["tool": "create_layer", "arguments": ["type": "FRAME", "name": "Holder", "x": 0, "y": 300, "width": 200, "height": 200] as [String: Any]], ["tool": "create_layer", "arguments": ["type": "RECTANGLE", "name": "Held", "parent": "$8", "x": 150, "y": 20, "width": 20, "height": 20] as [String: Any]],
    ["tool": "resize_layer", "arguments": ["id": "$8", "width": 100, "keep_contents": true] as [String: Any]]]
  let single: [(String, [String: Any])] = [("set_page_color", ["color": "#336699", "opacity": 0.5]), ("set_page_color", ["visible": false])]
  for (name, a) in first.map({ ($0["tool"] as! String, $0["arguments"] as! [String: Any]) }) + single {
    guard let s = tools[name] else { check("there is a tool called \(name)", false); continue }; let known = s["properties"] as? [String: Any] ?? [:], need = s["required"] as? [String] ?? []
    check("\(name) takes what it is given", a.keys.allSatisfy { known[$0] != nil } && need.allSatisfy { a[$0] != nil }) }
  check("a batch takes them all", { let e = (tools["batch"]?["properties"] as? [String: Any])?["edits"] as? [String: Any], t = ((e?["items"] as? [String: Any])?["properties"] as? [String: Any])?["tool"] as? [String: Any], l = t?["enum"] as? [String] ?? []; return first.allSatisfy { l.contains($0["tool"] as! String) } }())
  guard let app else { print("without the app:", ok, "right,", bad, "wrong"); if bad > 0 { exit(1) }; return }

  let fm = FileManager.default; try fm.createDirectory(at: dir, withIntermediateDirectories: true); let id = UUID().uuidString, u = dir.appendingPathComponent("mcp-\(id).fig"), v = dir.appendingPathComponent("mcp-out-\(id).fig"), s = dir.appendingPathComponent("mcp-\(id).drive"), go = dir.appendingPathComponent("mcp-\(id).go")
  let made = [u, v, s, go, s.appendingPathExtension("log")]; defer { made.forEach { try? fm.removeItem(at: $0) } }; try Blank.write(to: u)
  try "agent-open \(u.path)\nuntil\nagent-pick Read and write\nagent-hold \(go.path)\nexport \(v.path)\nwait 1.5\nagent-pick Off\n".write(to: s, atomically: true, encoding: .utf8)
  let p = Process(); p.executableURL = app; p.arguments = [u.path]; p.standardOutput = FileHandle.nullDevice; p.standardError = FileHandle.nullDevice
  p.environment = ProcessInfo.processInfo.environment.merging(["TERN_HIDDEN_TEST_WINDOW": "1", "TERN_DRIVE": s.path, "TERN_SETTINGS": "local.tern.agenttest"]) { $1 }; try p.run(); defer { if p.isRunning { p.terminate() } }

  // Another Fugma may be open with someone's own work. Every call names the file of this one.
  func call(_ tool: String, _ a: [String: Any]) -> (String, Bool) { let r = line.ask("tools/call", ["name": tool, "arguments": a]); return (((r?["content"] as? [[String: Any]])?.first?["text"] as? String) ?? "", r == nil || r?["isError"] as? Bool == true) }
  func json(_ t: String) -> [String: Any] { (try? JSONSerialization.jsonObject(with: Data(t.utf8))) as? [String: Any] ?? [:] }
  var file: String?; for _ in 0..<100 where file == nil && p.isRunning { usleep(200_000); file = (json(call("list_open_files", [:]).0)["files"] as? [[String: Any]])?.first { ($0["file_id"] as? String)?.hasPrefix("\(p.processIdentifier)-") == true && $0["name"] as? String == u.deletingPathExtension().lastPathComponent && $0["access"] as? String == "write" }?["file_id"] as? String }
  guard let file else { print("FAIL the test window never answered"); exit(1) }
  let (t, wrong) = call("batch", ["edits": first, "file": file]), ids = json(t)["new_ids"] as? [Any] ?? []; check("all of it in one go", !wrong, t); check("the drawing gives its id back", ids.count == first.count && ids[6] is String, t)
  for (n, a) in single { let (t, wrong) = call(n, a.merging(["file": file]) { $1 }); check(n, !wrong, t) }
  for (w, n, a) in [("one layer alone has no gap", "space_layers", ["ids": [ids.first as? String ?? ""], "across": 5] as [String: Any]), ("gaps or tidy, not both", "space_layers", ["ids": [ids.first as? String ?? "", "0:0"], "across": 5, "tidy": true]), ("no SVG", "create_from_svg", ["svg": "hello"]), ("nothing to change", "set_page_color", [:]), ("no such layer", "set_locked", ["id": "99:99", "locked": true])] { let (t, wrong) = call(n, a.merging(["file": file]) { $1 }); check(w + " is refused", wrong && !t.isEmpty, t) }
  // Two sets of variables, a layer that follows one, and the other in its place.
  func good(_ w: String, _ n: String, _ a: [String: Any]) -> [String: Any] { let (t, wrong) = call(n, a.merging(["file": file]) { $1 }); check(w, !wrong, t); return json(t) }
  func follows(_ o: [String: Any]) -> Int { (o["used_by"] as? [String: Any])?["layers"] as? Int ?? -1 }
  func kit(_ name: String, _ ink: String, _ more: [[String: Any]]) -> [String: Any] { ["set": name, "modes": ["Light", "Dark"], "variables": [["name": "ink", "type": "COLOR", "values": ["Light": ink, "Dark": "#FFFFFF"]] as [String: Any], ["name": "space", "type": "NUMBER", "value": 8] as [String: Any]] + more] }
  _ = good("a set of variables", "create_variables", kit("First", "#00FF00", [["name": "extra", "type": "NUMBER", "value": 1]])); _ = good("another", "create_variables", kit("Second", "#FF0000", []))
  _ = good("a layer follows one", "use_variable", ["id": ids.first as? String ?? "", "variable": "First/ink"])
  let all = good("how much every set is used", "get_variable_usage", [:])["sets"] as? [[String: Any]] ?? []; check("both sets, one in use", all.count == 2 && all.first { $0["name"] as? String == "First" }.map(follows) == 1 && all.first { $0["name"] as? String == "Second" }.map(follows) == 0, "\(all)")
  let spare = good("what nothing uses", "get_variable_usage", ["set": "First", "unused": true])["variables"] as? [[String: Any]] ?? []; check("two of three", spare.compactMap { $0["name"] as? String } == ["space", "extra"], "\(spare)")
  let who = good("who follows a variable", "get_variable_usage", ["variable": "First/ink"]); check("that layer", (who["layers"] as? [[String: Any]])?.compactMap { $0["id"] as? String } == [ids.first as? String ?? ""], "\(who)")
  let two = good("two sets compared", "compare_variable_sets", ["from": "First", "to": "Second"]); check("one value differs, one name is missing", two["different"] as? Int == 1 && two["same"] as? Int == 1 && two["only_in_from"] as? [String] == ["extra"], "\(two)")
  let swap = good("one for the other", "replace_variable_set", ["from": "First", "to": "Second"]); check("one layer went over", (swap["now_follow_the_new_set"] as? [String: Any])?["layers"] as? Int == 1 && (swap["still_follow_the_old_set"] as? [String: Any])?["layers"] as? Int == 0, "\(swap)")
  check("the second is used now", follows(good("asked again", "get_variable_usage", ["set": "Second"])) == 1)
  for (w, n, a) in [("the same set twice", "replace_variable_set", ["from": "First", "to": "First"]), ("an unknown set", "compare_variable_sets", ["from": "First", "to": "Nope"]), ("an unknown variable", "get_variable_usage", ["variable": "Nope"])] { let (t, wrong) = call(n, a.merging(["file": file]) { $1 }); check(w + " is refused", wrong && !t.isEmpty, t) }
  fm.createFile(atPath: go.path, contents: nil); for _ in 0..<100 where p.isRunning { usleep(200_000) }; check("it ended by itself", !p.isRunning)

  guard fm.fileExists(atPath: v.path) else { print("FAIL nothing was saved"); exit(1) }; let saved = try Engine(v), page = try saved.scene.page(0); defer { saved.stop() }     // layers are read from it to the end
  func find(_ n: String) -> Node? { var q = page.children, i = 0; while i < q.count { if q[i].p.name == n { return q[i] }; q += q[i].children; i += 1 }; return nil }
  check("in the file: equal gaps", [find("One"), find("Two"), find("Three")].map { $0?.pageFrame.minX ?? -1 } == [0, 74, 148])
  check("swapped", find("Two")?.p.fills?.first?.color.prefix(3) == [0, 0, 1] && find("Two")?.p.strokes?.first?.color.prefix(3) == [1, 0, 0]); check("only that one", find("One")?.p.fills?.first?.color.prefix(3) == [1, 0, 0])
  check("locked", find("Three")?.isLocked == true && find("One")?.isLocked == false); let d = find("Drawing"); check("the drawing", d?.children.count == 2 && d?.pageFrame == CGRect(x: 0, y: 200, width: 40, height: 20)); check("a later edit reached it", abs((d?.p.opacity ?? 1) - 0.5) < 0.001)
  check("the frame is smaller, what is in it stayed", find("Holder")?.p.size?.width == 100 && find("Held")?.pageFrame == CGRect(x: 150, y: 320, width: 20, height: 20)); check("the page colour is hidden", abs(page.ground[0] - 0.9) < 0.001)
  let m = saved.scene.modes, sets = m.groups(items: true, empty: true), uses = VariableSearch(saved.scene).count(); func used(_ n: String) -> Int { sets.first { $0.name == n }.map { uses.ofSet($0.id).layers } ?? -1 }
  check("both sets in the file, one layer on the second", used("First") == 0 && used("Second") == 1, "\(used("First")) \(used("Second"))")
  print(ok, "right,", bad, "wrong"); if bad > 0 { exit(1) }
}

/// MCP over the standard input and output of another program, one message per line.
private final class Conversation {
  private let p = Process(), to = Pipe(), from = Pipe(); private var held = Data(), count = 0
  init(_ u: URL) throws { p.executableURL = u; p.standardInput = to; p.standardOutput = from; try p.run() }
  func close() { try? to.fileHandleForWriting.close(); p.waitUntilExit() }
  func tell(_ m: String, _ a: [String: Any] = [:], id: Int? = nil) { var o: [String: Any] = ["jsonrpc": "2.0", "method": m, "params": a]; o["id"] = id; if var d = try? JSONSerialization.data(withJSONObject: o) { d.append(10); try? to.fileHandleForWriting.write(contentsOf: d) } }
  func ask(_ m: String, _ a: [String: Any]) -> [String: Any]? {
    count += 1; tell(m, a, id: count)
    while true {
      while let i = held.firstIndex(of: 10) { let d = Data(held[..<i]); held = Data(held[(i + 1)...]); if let o = (try? JSONSerialization.jsonObject(with: d)) as? [String: Any], o["id"] as? Int == count { return o["result"] as? [String: Any] } }
      let more = from.fileHandleForReading.availableData; if more.isEmpty { return nil }; held.append(more) } }
}
