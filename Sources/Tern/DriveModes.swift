import AppKit
import FigCodec

/// Test commands for modes: modes, flip, mode name|off, modeof layer n name|none, pagemode n name|none, vars [text], varset n, varpick mode, varcolor hex, looktime, flips n.
extension Driver {
  func modesLine(_ w: [String]) -> Double? {
    let m = editor.modes, c = editor.canvas
    // An empty event closes the undo step, as the next press of a key or button would.
    defer { if ["modeof", "pagemode", "varcolor"].contains(w[0]), let e = NSEvent.otherEvent(with: .applicationDefined, location: .zero, modifierFlags: [], timestamp: 0, windowNumber: 0, context: nil, subtype: 0, data1: 0, data2: 0) { NSApp.postEvent(e, atStart: false) } }
    func set(_ i: Int, _ t: String) -> GUID? { m.sets[i].modes.first { $0.name.lowercased() == t.lowercased() }?.id }
    switch w[0] {
    case "modes": log += "   modes: \(m.sets.map { "\($0.modes.count) modes" }) look \(editor.engine?.scene.modes.look.count ?? 0) on \(editor.engine?.scene.modes.on ?? false) edited \(editor.unsaved)\n"
    case "flip": m.flip(); return 0.001
    case "selecttop": let l = c.page?.children ?? []; c.selected = l.first { w.count > 1 && $0.index == Int(w[1]) } ?? (l + l.flatMap { $0.children }).first { $0.p.type == "FRAME" && $0.p.visible != false && $0.hasChildren }; editor.fill(c.selected)
    case "modeof": if !c.selection.isEmpty { m.choose(w[2] == "none" ? nil : set(Int(w[1])!, w[2]), m.sets[Int(w[1])!], c.selection) }
    case "pagemode": if let p = c.page { m.choose(w[2] == "none" ? nil : set(Int(w[1])!, w[2]), m.sets[Int(w[1])!], [p]) }
    case "vars": if m.list == nil { m.variables() }; if w.count > 1 { m.list?.search(w[1]) }
    case "panelend": if let v = editor.extra.arrangedSubviews.last { v.scrollToVisible(v.bounds) }
    case "undoit": let t = CACurrentMediaTime(); editor.undoEdit(); log += String(format: "   undone in %.1f ms\n", (CACurrentMediaTime() - t) * 1000)
    case "redoit": editor.redoEdit()
    case "varclose": m.closeList()
    case "varset": if let l = m.list { l.set(at: w[1] == "modes" ? l.groups.indices.first { l.groups[$0].modes.count > 1 && l.groups[$0].items.contains { $0.values.allSatisfy { if case .color? = $0 { true } else { false } } } } ?? 0 : Int(w[1])!) }
    case "varpick": log += "   picked \(m.list?.pickFirst(Int(w[1])!) != nil)\n"
    case "varcolor": if let l = m.list, let id = l.pickFirst(Int(w[1])!), let g = l.groups.first(where: { $0.items.contains { $0.id == id } }) { let v = Int(w[2], radix: 16)!; let t = CACurrentMediaTime(); var own = 0.0; editor.act { e in let t = CACurrentMediaTime(); defer { own = CACurrentMediaTime() - t }; return (try e.scene.modes.assign(.color([CGFloat(v >> 16) / 255, CGFloat(v >> 8 & 255) / 255, CGFloat(v & 255) / 255, 1]), to: id, mode: g.modes[Int(w[1])!].id), nil) }; log += String(format: "   value changed: %.1f ms on the main thread, of which records %.1f\n", (CACurrentMediaTime() - t) * 1000, own * 1000) }
    case "varstate": log += "   variables: \(m.list?.state ?? "closed")\n"
    case "looktime": let t = m.times; log += String(format: "   look: in view after %.1f ms, whole page after %.1f ms, main thread at most %.1f ms at a time, %d layers\n", t.seen, t.done, t.longest, t.layers)
    case "flips": // the time from the press until the canvas is sharp again, a few times over
      held = true; var left = Int(w[1])!, out: [String] = []; Driver.watch = Watch(); let was = NSEvent.pressedMouseButtons; _ = was
      func next() { guard left > 0 else { log += "   flips: \(out.joined(separator: ", ")) | \(Driver.watch!.stop())\n"; Driver.watch = nil; held = false; return }; left -= 1; let t = CACurrentMediaTime(); m.flip(); let own = (CACurrentMediaTime() - t) * 1000
        func look(_ n: Int) { if m.settled, c.idle || n > 3000 { let all = (CACurrentMediaTime() - t) * 1000; out.append(String(format: "press %.1f, in view %.1f, sharp %.1f ms", own, m.times.seen, all)); DispatchQueue.main.asyncAfter(deadline: .now() + 0.3) { next() } } else { DispatchQueue.main.asyncAfter(deadline: .now() + 0.001) { look(n + 1) } } }; look(0) }; next()
    default: return nil }
    return 0.05 }
  static var watch: Watch?
}
/// Notes how long the main thread was busy at a time.
final class Watch { private var from = 0.0, all: [Double] = [], a: CFRunLoopObserver?, b: CFRunLoopObserver?
  init() { a = CFRunLoopObserverCreateWithHandler(nil, CFRunLoopActivity.afterWaiting.rawValue, true, -9_000_000) { [weak self] _, _ in self?.from = CACurrentMediaTime() }; b = CFRunLoopObserverCreateWithHandler(nil, CFRunLoopActivity.beforeWaiting.rawValue, true, 9_000_000) { [weak self] _, _ in guard let self, self.from > 0 else { return }; self.all.append((CACurrentMediaTime() - self.from) * 1000); self.from = 0 }
    CFRunLoopAddObserver(CFRunLoopGetMain(), a, .commonModes); CFRunLoopAddObserver(CFRunLoopGetMain(), b, .commonModes) }
  func stop() -> String { CFRunLoopRemoveObserver(CFRunLoopGetMain(), a, .commonModes); CFRunLoopRemoveObserver(CFRunLoopGetMain(), b, .commonModes); let s = all.sorted(); return String(format: "main thread: %d turns, longest %.1f ms, %d over 16 ms", s.count, s.last ?? 0, s.filter { $0 > 16 }.count) } }
