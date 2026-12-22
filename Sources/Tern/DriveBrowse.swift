import AppKit
import FigCodec

/// Test commands for browsing: tabs, search, pages, names, showing, and smoothness of scroll and pinch.
final class Smooth: NSObject {
  let editor: Editor, name: String, done: (String) -> Void; private var link: CADisplayLink?, last = 0.0, gaps: [Double] = [], handler: [Double] = [], left: Int, step: (Int) -> Void, frame = 1.0 / 60
  init(_ e: Editor, _ n: String, _ count: Int, _ step: @escaping (Int) -> Void, done: @escaping (String) -> Void) { editor = e; name = n; left = count; self.step = step; self.done = done; super.init(); let l = e.canvas.displayLink(target: self, selector: #selector(tick(_:))); l.add(to: .main, forMode: .common); link = l }
  /// One event per frame, as a trackpad sends them.
  @objc func tick(_ l: CADisplayLink) {
    let now = CACurrentMediaTime(); if last > 0 { gaps.append(now - last) }; last = now; frame = l.duration
    if left == 0 { l.invalidate(); link = nil
      let s = gaps.sorted(), h = handler.sorted(), late = gaps.filter { $0 > frame * 1.5 }
      func p(_ a: [Double], _ q: Double) -> Double { a.isEmpty ? 0 : a[min(a.count - 1, Int(Double(a.count) * q))] * 1000 }
      done(String(format: "%@: %d frames at %.1f ms, late %d (%.1f%%), gap median %.1f, 99%% %.1f, worst %.1f ms | handler median %.2f, 99%% %.2f, worst %.2f ms", name, gaps.count, frame * 1000, late.count, Double(late.count) / Double(max(gaps.count, 1)) * 100, p(s, 0.5), p(s, 0.99), p(s, 1), p(h, 0.5), p(h, 0.99), p(h, 1))); return }
    let t = CACurrentMediaTime(); step(left); handler.append(CACurrentMediaTime() - t); left -= 1
  }
}
/// A pinch cannot be made with public event calls, so this carries the two values the canvas reads.
final class Pinch: NSEvent { var amount: CGFloat = 0, place = NSPoint.zero; override var magnification: CGFloat { amount }; override var locationInWindow: NSPoint { place } }

extension Driver {
  static var smooth: Smooth?
  static var memory: Int { var i = task_vm_info_data_t(), n = mach_msg_type_number_t(MemoryLayout<task_vm_info_data_t>.size / 4); _ = withUnsafeMutablePointer(to: &i) { $0.withMemoryRebound(to: integer_t.self, capacity: Int(n)) { task_info(mach_task_self_, task_flavor_t(TASK_VM_INFO), $0, &n) } }; return Int(i.phys_footprint >> 20) }
  /// Runs one command. nil when it is not a browsing command.
  func browse(_ w: [String], _ line: String) -> Double? {
    let b = editor.browser, c = editor.canvas
    switch w[0] {
    case "open": editor.open(URL(fileURLWithPath: String(line.dropFirst(5)))); return 0.02
    case "tab": b.activate(Int(w[1])!); return 0.02
    case "closetab": let i = Int(w[1])!; RunLoop.main.perform { b.close(i) }     // outside the main queue, so the script goes on while an alert is up
    case "quit": RunLoop.main.perform { NSApp.terminate(nil) }
    case "until": // waits until the file has been read and drawn
      func check(_ n: Int) { if (editor.complete && c.idle) || b.session?.problem != nil || n > 100 { log += String(format: "   ready after %.0f ms\n", Date().timeIntervalSince(editor.started) * 1000); held = false } else { DispatchQueue.main.asyncAfter(deadline: .now() + 0.02) { check(n + 1) } } }; held = true; check(0); return 0.02
    case "tabs": log += "   tabs: " + b.sessions.map { s in "\(s === b.session ? "*" : "")\(s.title.prefix(6))[\(s === b.session ? (editor.engine == nil ? "none" : "live") : s.engine == nil ? "asleep" : "awake")\(s.tiles != nil ? " tiles" : "")\(s.picture != nil ? " picture" : "")\((s === b.session ? editor.unsaved : s.unsaved) ? " edited" : "")\(s.problem.map { " problem: " + $0.title } ?? "")]" }.joined(separator: " ") + " undo=\(editor.undo.canUndo) memory=\(Self.memory) MB\n"
    case "sleep": b.tidy(keep: 0, after: 0)
    case "mem": log += "   memory \(Self.memory) MB\n"
    case "page": log += "   page \(editor.pageIndex) of \(editor.pages.items.count), layers \(c.page?.children.count ?? 0), rows \(editor.layers.numberOfRows), preview \(c.previewShown), showing \(b.showing.map { "\($0.at + 1)/\($0.screens.count)" } ?? "no")\n"
    case "names": log += "   names: \(c.names.shown.count) " + c.names.shown.prefix(6).map { "\($0.0.prefix(18))@\(Int($0.1.minX)),\(Int($0.1.minY)) w\(Int($0.1.width))" }.joined(separator: " | ") + "\n"
    case "nonames": c.names.hidden = w[1] == "on"
    case "clip": log += "   clipboard: \(NSPasteboard.general.string(forType: .string) ?? "nothing")\n"
    case "windowed": Browser.windowed = true
    case "answer": if let v = NSApp.modalWindow?.contentView { func all(_ v: NSView) -> [NSButton] { v.subviews.flatMap { ($0 as? NSButton).map { [$0] } ?? all($0) } }; log += "   alert: \(all(v).map(\.title))\n"; all(v).first { $0.title == w.dropFirst().joined(separator: " ") }?.performClick(nil) } else { log += "   no alert\n" }
    case "find": // what the open search panel lists
      if let v = Popup.current?.contentView?.subviews.first as? SearchPanel { log += "   search: \(v.note.stringValue) | rows \(v.box.list.kinds.count) | " + v.box.list.kinds.indices.prefix(7).map { let r = v.box.list.make($0); return r.title.prefix(30) + (r.detail.isEmpty ? "" : " <\(r.detail.prefix(20))>") }.joined(separator: "; ") + "\n" } else { log += "   no search panel\n" }
    case "scroll", "pinch": // scroll x y dx dy frames, pinch x y amount frames
      let p = at(w[1], w[2]), pinch = w[0] == "pinch", n = Int(w[pinch ? 4 : 5])!, x = Double(w[3])!, y = pinch ? 0 : Double(w[4])!; held = true; let z0 = c.zoom, o0 = c.origin
      Self.smooth = Smooth(editor, line, n, { [weak self] _ in guard let self else { return }
        if pinch { let e = Pinch(); e.amount = x; e.place = p; c.magnify(with: e) }
        else if let g = CGEvent(scrollWheelEvent2Source: nil, units: .pixel, wheelCount: 2, wheel1: Int32(y), wheel2: Int32(x), wheel3: 0), let e = NSEvent(cgEvent: g) { let v = self.editor.window.contentView!.hitTest(p) ?? c; v.scrollWheel(with: e) } }) { [weak self] r in
          self?.log += "   " + r + String(format: " | zoom %.3f to %.3f, moved %.0f,%.0f, memory %d MB\n", z0, c.zoom, c.origin.x - o0.x, c.origin.y - o0.y, Self.memory); self?.held = false }
      return 0.02
    default: return nil }
    return 0.3
  }
}
