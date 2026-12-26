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
  /// Tests that never show the window, so nobody is disturbed.
  static let hidden = ProcessInfo.processInfo.environment["TERN_HIDDEN_TEST_WINDOW"] != nil && ProcessInfo.processInfo.environment["TERN_DRIVE"] != nil
  static var asked = 0
  static var smooth: Smooth?
  static var memory: Int { var i = task_vm_info_data_t(), n = mach_msg_type_number_t(MemoryLayout<task_vm_info_data_t>.size / 4); _ = withUnsafeMutablePointer(to: &i) { $0.withMemoryRebound(to: integer_t.self, capacity: Int(n)) { task_info(mach_task_self_, task_flavor_t(TASK_VM_INFO), $0, &n) } }; return Int(i.phys_footprint >> 20) }
  /// Runs one command. nil when it is not a browsing command.
  func browse(_ w: [String], _ line: String) -> Double? {
    let b = editor.browser, c = editor.canvas; if let p = modesLine(w) { return p }
    switch w[0] {
    case "new": b.newDesign(); return 0.02
    case "home": b.goHome(); return 0.02
    case "remove": editor.deleteLayer()
    case "save": editor.save(); return 0.3
    case "saveas": editor.write(to: URL(fileURLWithPath: String(line.dropFirst(7))), saving: true); return 0.3
    case "screen": let n = w.dropFirst().joined(separator: " "); if let z = Editor.sizes.flatMap(\.sizes).first(where: { $0.name == n }) ?? Editor.sizes.first(where: { $0.group == n })?.sizes.first { editor.addScreen(z.name, z.size) }
    case "file": log += "   asked \(Driver.asked) file: \(b.session.map { "\($0.title) own \($0.own) draft \($0.draft)" } ?? "none") button \(editor.keepButton?.title ?? "") drafts \((try? FileManager.default.contentsOfDirectory(atPath: Drafts.folder.path).count) ?? 0) recent \(Recent.all.first?.lastPathComponent ?? "")\n"
    case "open": editor.open(URL(fileURLWithPath: String(line.dropFirst(5)))); return 0.02
    case "tab": editor.top.browser.pick(Int(w[1])!); return 0.02
    case "closetab": let i = Int(w[1])!; RunLoop.main.perform { b.close(i) }     // outside the main queue, so the script goes on while an alert is up
    case "quit": RunLoop.main.perform { NSApp.terminate(nil) }
    case "pose":     // pose hover|press|focus Kind … : shows every control of these kinds that way
      func all(_ v: NSView) -> [Control] { ((v as? Control).map { [$0] } ?? []) + v.subviews.flatMap(all) }; let kinds = w.dropFirst(2), roots = ([editor.window, NSApp.modalWindow] + Self.floats).compactMap { $0?.contentView }
      let l = roots.flatMap(all).filter { kinds.contains(String(describing: type(of: $0))) }; for c in l { c.hovering = w[1] == "hover"; c.pressed = w[1] == "press"; c.showsFocus = w[1] == "focus" }; log += "   \(l.count) controls\n"
    case "until": // waits until the file has been read and drawn
      func check(_ n: Int) { if (editor.complete && c.idle) || b.session?.problem != nil || n > 100 { log += String(format: "   ready after %.0f ms\n", Date().timeIntervalSince(editor.started) * 1000); held = false } else { DispatchQueue.main.asyncAfter(deadline: .now() + 0.02) { check(n + 1) } } }; held = true; check(0); return 0.02
    case "tabs": log += "   tabs: " + b.sessions.map { s in "\(s === b.session ? "*" : "")\(s.title.prefix(6))[\(s === b.session ? (editor.engine == nil ? "none" : "live") : s.engine == nil ? "asleep" : "awake")\(s.tiles != nil ? " tiles" : "")\(s.picture != nil ? " picture" : "")\((s === b.session ? editor.unsaved : s.unsaved) ? " edited" : "")\(s.problem.map { " problem: " + $0.title } ?? "")]" }.joined(separator: " ") + " undo=\(editor.undo.canUndo) memory=\(Self.memory) MB\n"
    case "sleep": b.tidy(keep: 0, after: 0)
    case "mem": log += "   memory \(Self.memory) MB\n"
    case "page": log += "   page \(editor.pageIndex) of \(editor.pages.items.count), layers \(c.page?.children.count ?? 0), rows \(editor.layers.numberOfRows), preview \(c.previewShown), showing \(b.showing.map { "\($0.at + 1)/\($0.screens.count)" } ?? "no")\n"
    case "names": log += "   names: \(c.names.shown.count) " + c.names.shown.prefix(6).map { "\($0.0.prefix(18))@\(Int($0.1.minX)),\(Int($0.1.minY)) w\(Int($0.1.width))" }.joined(separator: " | ") + "\n"
    case "nonames": c.names.hidden = w[1] == "on"
    case "clip": log += "   clipboard: \(Share.board.string(forType: .string) ?? "nothing")\n"
    case "windowed": Browser.windowed = true
    case "play":   // play [layer]: from that screen, or as ⇧Space does. Then: playmove x y, playclick x y, playwheel x y dy, playkey code, playstate, playshot
      let t = Date(); b.start(playing: w.count > 1 ? Int(w[1]) : nil); log += String(format: "   play: %@ in %.0f ms\n", b.player.map { "#\($0.now.stage.index)" } ?? "nothing", Date().timeIntervalSince(t) * 1000)
    case "playgo":   // playgo layer: opens its page first
      if let g = editor.engine, let t = g.sync({ g.scene.climb(Int(w[1])!) }) { b.goPage(t.page) }
    case "playauto": // playauto rounds: points at things that can be used, clicks them, scrolls and goes back
      held = true; var left = Int(w[1])!, r = SystemRandomNumberGenerator(), blank = 0, sharp: [Double] = [], moves: [Double] = [], none = 0
      func next() {
        guard left > 0, let p = b.player, let s = p.now else { log += String(format: "   auto: %d not whole after a click, %d without anything to use, sharp after %@ ms, longest pointer step %.1f ms\n", blank, none, sharp.map { String(format: "%.0f", $0) }.joined(separator: " "), moves.max() ?? 0); held = false; return }
        left -= 1; if left % 6 == 5 { p.goBack() }; if left % 5 == 3 { for _ in 0..<12 { p.wheel(CGPoint(x: p.bounds.midX, y: 300), CGPoint(x: 0, y: -40)) } }
        let away = p.now.spots.filter { $0.links.contains { $0.event == .click && $0.actions.contains { if case .go = $0.kind { return true }; return false } } }
        let v = s.canvas.visiblePage.insetBy(dx: 4, dy: 4), l = (left % 2 == 0 && !away.isEmpty ? away : p.now.spots).compactMap { q -> CGPoint? in guard let n = q.node, q.links.contains(where: { $0.event != .wait && $0.event != .key }) else { return nil }; let f = n.pageFrame; guard f.width > 4, f.width < 1300, v.contains(CGPoint(x: f.midX, y: f.midY)) else { return nil }; let q = s.canvas.screen(f); return CGPoint(x: q.midX, y: q.midY) }
        guard let at = l.randomElement(using: &r) else { none += 1; DispatchQueue.main.asyncAfter(deadline: .now() + 0.15) { next() }; return }
        let from = CGPoint(x: at.x - 60, y: at.y - 30); for k in 1...6 { let t = CACurrentMediaTime(); p.move(CGPoint(x: from.x + CGFloat(k) * 10, y: from.y + CGFloat(k) * 5)); moves.append((CACurrentMediaTime() - t) * 1000) }
        DispatchQueue.main.asyncAfter(deadline: .now() + 0.12) { p.down(at); p.up(at); let t = Date()
          func look() { let c = p.now.canvas; let ms = Date().timeIntervalSince(t) * 1000; if ms > 60, ms < 90, c.coverage.any < 0.999 { blank += 1 }; if c.idle || ms > 1500 { sharp.append(ms); DispatchQueue.main.asyncAfter(deadline: .now() + 0.12) { next() } } else { DispatchQueue.main.asyncAfter(deadline: .now() + 0.008) { look() } } }
          DispatchQueue.main.asyncAfter(deadline: .now() + 0.008) { look() } } }
      next()
    case "playmove": if let p = b.player { let q = p.now.canvas.screen(CGRect(x: Double(w[1])!, y: Double(w[2])!, width: 0, height: 0)).origin; p.move(q) }     // in the units of the design
    case "playclick": if let y = b.player { let p = y.now.canvas.screen(CGRect(x: Double(w[1])!, y: Double(w[2])!, width: 0, height: 0)).origin; y.move(p); y.down(p); y.up(p) }
    case "playwheel": b.player?.wheel(CGPoint(x: Double(w[1])!, y: Double(w[2])!), CGPoint(x: 0, y: Double(w[3])!))
    case "playback": b.player?.goBack()
    case "playtiles": log += "   squares: \(b.player?.now.canvas.held ?? "")\n"
    case "playsize": b.player?.nextScale()
    case "playflash": b.player?.showKinds()
    case "playclose": b.player?.close()
    case "playstate": if let p = b.player { log += "   on #\(p.now.stage.index), kept \(p.kept), spots \(p.now.spots.count), sharp \(p.isReady) \(p.now.canvas.coverage), states \(p.stateTimes.map { String(format: "%.1f", $0) }), switches \(p.switchTimes.map { String(format: "%.1f", $0) })\n\(p.story)" } else { log += "   not playing\n" }
    case "answer": if let v = NSApp.modalWindow?.contentView { func all(_ v: NSView) -> [NSButton] { v.subviews.flatMap { ($0 as? NSButton).map { [$0] } ?? all($0) } }; log += "   alert: \(all(v).map(\.title))\n"; all(v).first { $0.title == w.dropFirst().joined(separator: " ") }?.performClick(nil)
      func ours(_ v: NSView) -> [Button] { v.subviews.flatMap { ($0 as? Button).map { [$0] } ?? ours($0) } }; let l = ours(v); if !l.isEmpty { log += "   dialog: \(NSApp.modalWindow!.title) \(l.map(\.title)), alpha \(NSApp.modalWindow!.alphaValue), key \(NSApp.modalWindow!.isKeyWindow)\n"; _ = l.first { $0.title == w.dropFirst().joined(separator: " ") }?.accessibilityPerformPress() } } else { log += "   no alert\n" }
    case "find": // what the open search panel lists
      if let v = Popup.current?.stage?.subviews.first as? SearchPanel { log += "   search: \(v.note.stringValue) | rows \(v.box.list.kinds.count) | " + v.box.list.kinds.indices.prefix(7).map { let r = v.box.list.make($0); return r.title.prefix(30) + (r.detail.isEmpty ? "" : " <\(r.detail.prefix(20))>") }.joined(separator: "; ") + "\n" } else { log += "   no search panel\n" }
    case "look": let z = CGFloat(Double(w[3])!); c.zoom = z; c.origin = CGPoint(x: Double(w[1])! - c.bounds.width / 2 / z, y: Double(w[2])! - c.bounds.height / 2 / z); c.arrange(); return 0.02   // look x y zoom
    case "fills":  // after a move: how long until the design shows everywhere, and until it is sharp
      held = true; let t = Date(); var whole: Double?
      func look() { let k = c.coverage, ms = Date().timeIntervalSince(t) * 1000; if whole == nil, k.any > 0.999 { whole = ms }
        if k.sharp > 0.999 || ms > 20000 { log += String(format: "   design everywhere after %.0f ms, sharp after %.0f ms\n", whole ?? -1, k.sharp > 0.999 ? ms : -1); held = false } else { DispatchQueue.main.asyncAfter(deadline: .now() + 0.004) { look() } } }
      look(); return 0.02
    case "scroll", "pinch": // scroll x y dx dy frames, pinch x y amount frames
      let p = at(w[1], w[2]), pinch = w[0] == "pinch", n = Int(w[pinch ? 4 : 5])!, x = Double(w[3])!, y = pinch ? 0 : Double(w[4])!; held = true; let z0 = c.zoom, o0 = c.origin; var seen: [(any: Double, sharp: Double)] = []
      Self.smooth = Smooth(editor, line, n, { [weak self] _ in guard let self else { return }; seen.append(c.coverage)
        if pinch { let e = Pinch(); e.amount = x; e.place = p; c.magnify(with: e) }
        else if let g = CGEvent(scrollWheelEvent2Source: nil, units: .pixel, wheelCount: 2, wheel1: Int32(y), wheel2: Int32(x), wheel3: 0), let e = NSEvent(cgEvent: g) { let v = self.editor.window.contentView!.hitTest(p) ?? c; v.scrollWheel(with: e) } }) { [weak self] r in
          let a = seen.map(\.any), s = seen.map(\.sharp), m = Double(max(seen.count, 1))
          self?.log += String(format: "   design showing: mean %.0f%%, least %.0f%%, frames with a gap %d of %d | sharp: mean %.0f%%\n", a.reduce(0, +) / m * 100, (a.min() ?? 1) * 100, a.filter { $0 < 0.999 }.count, seen.count, s.reduce(0, +) / m * 100)
          self?.log += "   " + r + String(format: " | zoom %.3f to %.3f, moved %.0f,%.0f, memory %d MB\n", z0, c.zoom, c.origin.x - o0.x, c.origin.y - o0.y, Self.memory); self?.held = false }
      return 0.02
    default: return nil }
    return 0.3
  }
}

/// For hidden tests: alerts and file choosers are never shown, and count as cancelled.
final class QuietApp: NSApplication {
  override func runModal(for w: NSWindow) -> NSApplication.ModalResponse { Driver.asked += 1; w.orderOut(nil); return .cancel }
}
