import AppKit
import FigCodec

/// Test driver lines for agent access.
///   agent-open <path>, agent-size <w> <h>   open another file in this window, or resize it
///   agents              who is here, what they are doing and where their cursors are
///   agent-menu          every item in the Agent Access menu, plus the undo menu titles
///   agent-pick <title>  choose an item from that menu
///   agent-shot <name>   open the menu from the chip and take a picture of it
///   agent-hold <path>   wait until a file appears at <path>, logging the longest stutter and the memory used
///   agent-hold <path> pan   the same, with a person scrolling around the whole time
extension Driver {
  func agentLine(_ w: [String], _ line: String) -> String? {
    let a = editor.agents
    switch w[0] {
    case "agents": return a.here.map { "agent: \($0.name) busy=\($0.busy) doing=\($0.doing) page=\($0.page) hidden=\($0.mark.isHidden) cursor=\(Int($0.mark.at.x)),\(Int($0.mark.at.y))\n" }.joined() + (a.here.isEmpty ? "agent: none\n" : "") + "chip: hidden=\(editor.agentChips.isHidden) width=\(Int(editor.agentChips.frame.width))\n"
    case "agent-menu":
      func say(_ m: NSMenu, _ d: String) -> String { m.items.map { d + ($0.isSeparatorItem ? "--" : ($0.state == .on ? "✓ " : "") + $0.title + ($0.isEnabled ? "" : " (off)")) + "\n" + ($0.submenu.map { say($0, d + "    ") } ?? "") }.joined() }
      a.build(a.menu); return say(a.menu, "  ") + "  edit menu: \(editor.undo.undoMenuItemTitle) | \(editor.undo.redoMenuItemTitle)\n" + a.menu.items.compactMap { ($0.representedObject as? String).flatMap { $0.contains(" mcp add ") ? "  copies: \(Agents.setup($0))\n" : nil } }.joined()
    case "agent-pick": return a.pick(String(line.dropFirst(11))) ? "picked\n" : "NOT FOUND\n"
    case "agent-shot":
      _ = editor.agentChips.accessibilityPerformPress()
      DispatchQueue.main.asyncAfter(deadline: .now() + 0.3) { self.windows(w[1]); Popup.current?.close() }
      return "chip menu: " + a.entries().map { $0.kind == .separator ? "|" : ($0.checked ? "✓ " : "") + $0.title + ($0.usable || $0.kind == .header ? "" : " (off)") }.joined(separator: ", ") + "\n"
    case "agent-hold": hold(w[1], pan: w.count > 2); return ""
    case "agent-open": editor.open(URL(fileURLWithPath: String(line.dropFirst(11)))); return ""
    case "agent-size": var f = editor.window.frame; f.size = NSSize(width: Double(w[1]) ?? 1200, height: Double(w[2]) ?? 800); editor.window.setFrame(f, display: true); return ""
    default: return nil }
  }
  private static var meter: Timer?, tick = Date(), worst = 0.0, from = 0.0, peak = 0.0, slow = 0, ticks = 0
  /// The app runs normally meanwhile: the line puts itself back until the file is there.
  private func hold(_ path: String, pan: Bool) {
    if Self.meter == nil {
      Self.tick = Date(); Self.worst = 0; Self.slow = 0; Self.ticks = 0; Self.from = memory(); Self.peak = Self.from
      Self.meter = Timer.scheduledTimer(withTimeInterval: 0.004, repeats: true) { [weak self] _ in
        let n = Date(), gap = n.timeIntervalSince(Self.tick); Self.worst = max(Self.worst, gap); if gap > 0.016 { Self.slow += 1 }; Self.tick = n; Self.ticks += 1
        guard pan, Self.ticks % 4 == 0, let c = self?.editor.canvas, let e = CGEvent(scrollWheelEvent2Source: nil, units: .pixel, wheelCount: 2, wheel1: Self.ticks % 800 < 400 ? 6 : -6, wheel2: Self.ticks % 1600 < 800 ? 6 : -6, wheel3: 0).flatMap(NSEvent.init(cgEvent:)) else { return }
        c.scrollWheel(with: e) } }
    Self.peak = max(Self.peak, memory())
    guard FileManager.default.fileExists(atPath: path) else { lines.insert("agent-hold " + path + (pan ? " pan" : ""), at: 0); return }
    Self.meter?.invalidate(); Self.meter = nil
    log += String(format: "held: longest stutter %.0f ms, over 16 ms: %d times, memory %.0f MB -> %.0f MB, peak %.0f MB\n", Self.worst * 1000, Self.slow, Self.from, memory(), Self.peak)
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
