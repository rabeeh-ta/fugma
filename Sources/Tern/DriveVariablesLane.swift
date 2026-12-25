import AppKit
import FigCodec

/// Test commands for variables and styles from and to files. Files are beside the script:
///   vexport k name, vexports name    one mode of the open collection, or all of them as a zip
///   vimport k name                   a file into one mode
///   vdrop name…, vaim on|off         files dropped on the window, and what is shown while they are over it
///   vscope n CODE…                   where the variable in a row is offered; nothing means nowhere
///   vfield menu|say help             a right click on the number with this help, or what it shows, also in a window beside the panel
///   slotmarks                        how many slots have a line around them
extension Driver {
  func tokensLine(_ w: [String], _ line: String) -> Double? {
    if w[0] == "vfield" { return field(w) }
    if let t = slotLine(w) { return t }
    if w[0] == "slotmarks" { let c = editor.slotMarks?.count; log += "   slots around the pointer \(c?.near ?? 0), always shown \(c?.always ?? 0), of the selected \(c?.chosen ?? 0)\n"; return 0.1 }
    guard ["vexport", "vexports", "vimport", "vdrop", "vaim", "vscope"].contains(w[0]) else { return parts(w, line) ?? styleList(w, line) }
    defer { if let e = NSEvent.otherEvent(with: .applicationDefined, location: .zero, modifierFlags: [], timestamp: 0, windowNumber: 0, context: nil, subtype: 0, data1: 0, data2: 0) { NSApp.postEvent(e, atStart: false) } }
    guard let l = editor.modes.list else { log += "FAILED: the list is closed\n"; return 0.1 }; let dir = URL(fileURLWithPath: ProcessInfo.processInfo.environment["TERN_DRIVE"] ?? "").deletingLastPathComponent()
    func file(_ s: String) -> URL { dir.appendingPathComponent(s) }
    switch w[0] {
    case "vexport": guard let g = l.set, let k = Int(w[1]), g.modes.indices.contains(k) else { log += "FAILED: no such mode\n"; break }; l.export(g.id, mode: g.modes[k].id, to: file(w[2]))
    case "vexports": guard let g = l.set else { break }; l.export(g.id, mode: nil, to: file(w[1]))
    case "vimport": guard let g = l.set, let k = Int(w[1]), g.modes.indices.contains(k) else { log += "FAILED: no such mode\n"; break }; l.importMode(file(w[2]), g, k)
    case "vscope": guard let i = Int(w[1]), l.table.rows.indices.contains(i), let v = l.table.rows[i].item else { log += "FAILED: no such row\n"; break }; l.act { try $0.offer([v.id], in: Array(w.dropFirst(2))) }
    case "vdrop": l.take(w.dropFirst().map(file))
    default: l.aim(w[1] == "on") }
    return 0.8 }
  private func field(_ w: [String]) -> Double {
    func fields(_ v: NSView) -> [Field] { (v as? Field).map { [$0] } ?? v.subviews.flatMap(fields) }
    let help = w.dropFirst(2).joined(separator: " "), windows: [NSWindow] = [editor.window] + Self.floats, all = windows.compactMap(\.contentView).flatMap(fields).filter { $0.toolTip?.hasPrefix(help) == true }
    guard let f = all.first, let e = NSEvent.mouseEvent(with: .rightMouseDown, location: f.convert(NSPoint(x: 8, y: 8), to: nil), modifierFlags: [], timestamp: 0, windowNumber: f.window!.windowNumber, context: nil, eventNumber: 0, clickCount: 1, pressure: 1) else { log += "NOT FOUND \(help)\n"; return 0.1 }
    if w[1] == "menu" { f.rightMouseDown(with: e) } else { log += "   \(help): \(f.value), \(f.variable?.name ?? "no variable")\n" }
    return 0.4 }
}
