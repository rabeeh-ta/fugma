import AppKit
import FigCodec

/// Test driver lines for agent access.
///   agents              who is here, what they are doing and where their cursors are
///   agent-menu          every item in the Agent Access menu, plus the undo menu titles
///   agent-pick <title>  choose an item from that menu
///   agent-shot <name>   open the menu from the chip and take a picture of it
///   agent-hold <path>   wait until a file appears at <path>, logging the longest stutter and the memory used
extension Driver {
  func agentLine(_ w: [String], _ line: String) -> String? {
    let a = editor.agents
    switch w[0] {
    case "agents": return a.here.map { "agent: \($0.name) busy=\($0.busy) doing=\($0.doing) page=\($0.page) hidden=\($0.mark.isHidden) cursor=\(Int($0.mark.at.x)),\(Int($0.mark.at.y))\n" }.joined() + (a.here.isEmpty ? "agent: none\n" : "") + "chip: hidden=\(a.chips.isHidden) width=\(Int(a.chips.frame.width))\n"
    case "agent-menu":
      func say(_ m: NSMenu, _ d: String) -> String { m.items.map { d + ($0.isSeparatorItem ? "--" : ($0.state == .on ? "✓ " : "") + $0.title + ($0.isEnabled ? "" : " (off)")) + "\n" + ($0.submenu.map { say($0, d + "    ") } ?? "") }.joined() }
      a.build(a.menu); return say(a.menu, "  ") + "  edit menu: \(editor.undo.undoMenuItemTitle) | \(editor.undo.redoMenuItemTitle)\n"
    case "agent-pick": return a.pick(String(line.dropFirst(11))) ? "picked\n" : "NOT FOUND\n"
    case "agent-shot":
      _ = a.chips.accessibilityPerformPress()
      DispatchQueue.main.asyncAfter(deadline: .now() + 0.3) { self.windows(w[1]); Popup.current?.close() }
      return "chip menu: " + a.entries().map { $0.kind == .separator ? "|" : ($0.checked ? "✓ " : "") + $0.title + ($0.usable || $0.kind == .header ? "" : " (off)") }.joined(separator: ", ") + "\n"
    case "agent-hold": hold(w[1]); return ""
    default: return nil }
  }
  private static var meter: Timer?, tick = Date(), worst = 0.0, from = 0.0, peak = 0.0
  /// The app runs normally meanwhile: the line puts itself back until the file is there.
  private func hold(_ path: String) {
    if Self.meter == nil {
      Self.tick = Date(); Self.worst = 0; Self.from = memory(); Self.peak = Self.from
      Self.meter = Timer.scheduledTimer(withTimeInterval: 0.004, repeats: true) { _ in let n = Date(); Self.worst = max(Self.worst, n.timeIntervalSince(Self.tick)); Self.tick = n } }
    Self.peak = max(Self.peak, memory())
    guard FileManager.default.fileExists(atPath: path) else { lines.insert("agent-hold " + path, at: 0); return }
    Self.meter?.invalidate(); Self.meter = nil
    log += String(format: "held: longest stutter %.0f ms, memory %.0f MB -> %.0f MB, peak %.0f MB\n", Self.worst * 1000, Self.from, memory(), Self.peak)
  }
  private func memory() -> Double {
    var i = task_vm_info_data_t(), n = mach_msg_type_number_t(MemoryLayout<task_vm_info_data_t>.size / 4)
    _ = withUnsafeMutablePointer(to: &i) { $0.withMemoryRebound(to: integer_t.self, capacity: Int(n)) { task_info(mach_task_self_, task_flavor_t(TASK_VM_INFO), $0, &n) } }
    return Double(i.phys_footprint) / 1_048_576 }
  /// A picture of Tern's own windows, menus included. An app may always capture itself.
  private func windows(_ name: String) {
    typealias Make = @convention(c) (CGRect, UInt32, UInt32, UInt32) -> Unmanaged<CGImage>?
    let list = CGWindowListCopyWindowInfo([.optionOnScreenOnly], kCGNullWindowID) as? [[String: Any]] ?? []
    guard let f = dlsym(UnsafeMutableRawPointer(bitPattern: -2), "CGWindowListCreateImage") else { return }; var k = 0
    for w in list where w[kCGWindowOwnerPID as String] as? Int32 == getpid() && w[kCGWindowNumber as String] as? Int != editor.window.windowNumber {
      guard let id = w[kCGWindowNumber as String] as? UInt32, let im = unsafeBitCast(f, to: Make.self)(.null, 8, id, 1)?.takeRetainedValue() else { continue }
      if let d = CGImageDestinationCreateWithURL(URL(fileURLWithPath: "\(base)_\(name)\(k).png") as CFURL, "public.png" as CFString, 1, nil) { CGImageDestinationAddImage(d, im, nil); CGImageDestinationFinalize(d) }; k += 1 }
    log += "menu windows captured: \(k)\n" }
}
