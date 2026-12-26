import AppKit
import FigCodec

/// Test driver. TERN_DRIVE=/path/script sends ordinary mouse and key events through the app's own event queue,
/// so hit-testing, focus, menus and field editing all run as they do for a person. Results go to <script>.log.
final class Driver {
  /// The window in front.
  var editor: Editor { Desk.front }
  let base: String; var lines: [String], log = "", last = Date(), worst = 0.0, beat: Timer?, held = false, seeks = 0, stalls = Stalls(), used = 0.0, work = 0.0
  init?() {
    guard let p = ProcessInfo.processInfo.environment["TERN_DRIVE"], let s = try? String(contentsOfFile: p, encoding: .utf8) else { return nil }
    base = p; lines = Self.unroll(s.split(separator: "\n").map(String.init).filter { !$0.hasPrefix("#") })
    // Longest gap between main-thread ticks: what a person feels as a stutter.
    beat = Timer(timeInterval: 0.004, repeats: true) { [weak self] _ in guard let self else { return }; let n = Date(), u = Stalls.used, gap = n.timeIntervalSince(self.last); if gap > self.worst { self.worst = gap; self.work = u - self.used }; self.last = n; self.used = u }
    RunLoop.main.add(beat!, forMode: .common)     // also while a button follows the pointer
    waitReady()
  }
  func waitReady(_ n: Int = 0) { DispatchQueue.main.asyncAfter(deadline: .now() + 0.2) { if n == 75 { self.log += "NOT READY after 15 s: files \(self.editor.browser.sessions.count), layers \(self.editor.complete), drawn \(self.editor.canvas.idle), \(self.editor.canvas.waitingFor)\n" }; if n >= 75 || (self.editor.complete && self.editor.canvas.idle) || self.editor.browser.session?.problem != nil || (self.editor.browser.sessions.isEmpty && ProcessInfo.processInfo.environment["TERN_HOME"] != nil) { self.next() } else { self.waitReady(n + 1) } } }
  func at(_ x: String, _ y: String) -> NSPoint { NSPoint(x: Double(x) ?? 0, y: editor.window.contentView!.frame.height - (Double(y) ?? 0)) }
  func flags(_ s: [String]) -> NSEvent.ModifierFlags { var f: NSEvent.ModifierFlags = []; for m in s { switch m { case "cmd": f.insert(.command); case "shift": f.insert(.shift); case "alt": f.insert(.option); case "ctrl": f.insert(.control); default: break } }; return f }
  /// The keys that go with a press in a test. The system knows nothing of them.
  static var held: NSEvent.ModifierFlags?
  /// Where the scripted pointer is. The app asks for the real one in a few places, which a script can't move.
  static var last: NSPoint?
  func mouse(_ t: NSEvent.EventType, _ p: NSPoint, _ f: NSEvent.ModifierFlags, _ n: Int = 1) {
    Self.held = f; defer { Self.held = nil }; Self.last = p
    if let e = NSEvent.mouseEvent(with: t, location: p, modifierFlags: f, timestamp: ProcessInfo.processInfo.systemUptime, windowNumber: editor.window.windowNumber, context: nil, eventNumber: 0, clickCount: n, pressure: 1) { send(e) }
  }
  static let codes: [String: (UInt16, String)] = ["return": (36, "\r"), "tab": (48, "\t"), "space": (49, " "), "delete": (51, "\u{7f}"), "esc": (53, "\u{1b}"), "l": (37, "l"), "left": (123, "\u{F702}"), "right": (124, "\u{F703}"), "down": (125, "\u{F701}"), "up": (126, "\u{F700}"),
    "1": (18, "1"), "2": (19, "2"), "0": (29, "0"), "=": (24, "="), "-": (27, "-"), "]": (30, "]"), "[": (33, "["), "v": (9, "v"), "h": (4, "h"), "a": (0, "a"), "d": (2, "d"), "z": (6, "z"), "f": (3, "f"), "r": (15, "r"), "o": (31, "o"), "g": (5, "g"), "c": (8, "c"), "x": (7, "x"), "s": (1, "s"), "n": (45, "n"), "p": (35, "p"), "b": (11, "b"), "w": (13, "w"), "t": (17, "t"), "\\": (42, "\\"), "k": (40, "k"), "e": (14, "e"), "/": (44, "/"), "u": (32, "u"), "i": (34, "i"), "j": (38, "j"), "m": (46, "m"), "q": (12, "q"), "y": (16, "y"), ";": (41, ";"), ".": (47, "."), ",": (43, ","), "?": (44, "?"), "pageup": (116, "\u{F72C}"), "pagedown": (121, "\u{F72D}"), "f6": (97, "\u{F709}")]
  /// A key press as the keyboard makes it. Made up by hand, ⌘K would also find the menu item for ⇧⌘K.
  static func press(_ k: String, _ f: NSEvent.ModifierFlags) -> NSEvent? {
    guard let c = codes[k], let g = CGEvent(keyboardEventSource: nil, virtualKey: c.0, keyDown: true) else { return nil }
    g.flags = CGEventFlags(rawValue: UInt64(f.rawValue)); return NSEvent(cgEvent: g) }
  func key(_ k: String, _ f: NSEvent.ModifierFlags) {
    if Self.hidden, f.contains(.command), let e = Self.press(k, f) { send(e); return }
    let c = Self.codes[k] ?? (0xFFFF, k)
    // Shifted shortcuts come from the system itself, which works out the characters just as it does for a keyboard.
    if !Self.hidden, f.contains(.shift), f.contains(.command), c.0 != 0xFFFF {
      for down in [true, false] { if let g = CGEvent(keyboardEventSource: nil, virtualKey: c.0, keyDown: down) { g.flags = CGEventFlags(rawValue: UInt64(f.rawValue)); if let e = NSEvent(cgEvent: g) { NSApp.postEvent(e, atStart: false) } } }
      return }
    let s = f.contains(.shift) && c.1.count == 1 ? c.1.uppercased() : c.1     // as a keyboard sends it
    for t in [NSEvent.EventType.keyDown, .keyUp] { if let e = NSEvent.keyEvent(with: t, location: .zero, modifierFlags: f, timestamp: ProcessInfo.processInfo.systemUptime, windowNumber: (NSApp.modalWindow ?? (Self.hidden ? nil : NSApp.keyWindow) ?? Popup.current ?? editor.window).windowNumber, context: nil, characters: s, charactersIgnoringModifiers: s, isARepeat: false, keyCode: c.0) { send(e) } }
  }
  func next() {
    guard !lines.isEmpty else { try? log.write(toFile: base + ".log", atomically: true, encoding: .utf8); Desk.editors.forEach { $0.unsaved = false }; Desk.sessions.forEach { $0.session.unsaved = false }; NSApp.terminate(nil); return }
    let line = lines.removeFirst(), w = line.split(separator: " ").map(String.init); var pause = 0.3
    worst = 0; work = 0; last = Date(); used = Stalls.used
    switch w[0] {
    case "click": let p = at(w[1], w[2]), f = flags(Array(w.dropFirst(3))); mouse(.mouseMoved, p, f); mouse(.leftMouseDown, p, f); mouse(.leftMouseUp, p, f)
    case "double": let p = at(w[1], w[2]), f = flags(Array(w.dropFirst(3))); for n in 1...2 { mouse(.leftMouseDown, p, f, n); mouse(.leftMouseUp, p, f, n) }
    case "drag":
      let a = at(w[1], w[2]), b = at(w[3], w[4]), f = flags(Array(w.dropFirst(5))); mouse(.leftMouseDown, a, f)
      for i in 1...12 { let k = Double(i) / 12; mouse(.leftMouseDragged, NSPoint(x: a.x + (b.x - a.x) * k, y: a.y + (b.y - a.y) * k), f) }; mouse(.leftMouseUp, b, f)
    case "key": key(w[1], flags(Array(w.dropFirst(2))))
    case "type": for c in line.dropFirst(5) { key(String(c), []) }
    case "hover": let p = at(w[1], w[2]); mouse(.mouseMoved, p, flags(Array(w.dropFirst(3))))
    case "png": try? editor.picture(CGFloat(Double(w[1]) ?? 1))?.write(to: URL(fileURLWithPath: base + "_layer.png"))
    case "menu": log += "menu: " + (editor.canvas.selected.map { editor.menu($0).items.map { $0.isSeparatorItem ? "|" : $0.title + ($0.isEnabled ? "" : " (off)") }.joined(separator: ", ") } ?? "nothing selected") + "\n"
    case "probe": let v = editor.window.contentView!, h = v.hitTest(at(w[1], w[2])); log += "probe: hit=\(h.map { String(describing: type(of: $0)) } ?? "nil") tool=\(editor.canvas.shape ?? "move") hand=\(editor.canvas.hand) key=\(editor.window.isKeyWindow) active=\(NSApp.isActive) children=\(editor.canvas.selected?.parent?.children.count ?? -1)\n"
    case "text": log += editor.textReport() + "\n"
    case "seek":   // tries for 10 seconds: a layer that isn't on the page would never be found
      if editor.seek(Int(w[1])!) { seeks = 0 } else if seeks < 20 { seeks += 1; lines.insert(line, at: 0) } else { seeks = 0; log += "NOT FOUND layer \(w[1])\n" }; pause = 0.5
    case "away": NSApp.deactivate()
    case "theme": NSApp.appearance = NSAppearance(named: w[1] == "dark" ? .darkAqua : .aqua)
    case "rows":
      // What the list shows, against what it should show given which rows are open.
      let l = editor.layers; func want(_ p: Node?) -> [Node] { editor.kids(p).reversed().flatMap { [$0] + (l.isItemExpanded($0) ? want($0) : []) } }
      let shown = (0..<l.numberOfRows).compactMap { l.item(atRow: $0) as? Node }, right = want(nil)
      log += "rows: \(shown.count) \(shown.count == right.count && zip(shown, right).allSatisfy { $0 === $1 } ? "match" : "WRONG, expected \(right.count)") selected row \(l.selectedRow)\n"
    case "where":
      if let p = Popup.current { let a = p.frame, h = editor.window.frame; log += String(format: "popup: left %.0f, right %.0f, top %.0f, bottom %.0f from window edges, inside=%@\n", a.minX - h.minX, h.maxX - a.maxX, h.maxY - a.maxY, a.minY - h.minY, h.contains(a) ? "yes" : "NO") } else { log += "no popup open\n" }
    case "movewin": editor.window.setFrameOrigin(NSPoint(x: editor.window.frame.minX + (Double(w[1]) ?? 0), y: editor.window.frame.minY + (Double(w[2]) ?? 0)))
    case "popdrag":
      if let win = Popup.current, let h = win.contentView?.frame.height {
        let v = w.dropFirst().map { Double($0) ?? 0 }
        for i in 0...10 { let k = Double(i) / 10, p = NSPoint(x: v[0] + (v[2] - v[0]) * k, y: h - (v[1] + (v[3] - v[1]) * k))
          if let e = NSEvent.mouseEvent(with: i == 0 ? .leftMouseDown : i == 10 ? .leftMouseUp : .leftMouseDragged, location: p, modifierFlags: [], timestamp: ProcessInfo.processInfo.systemUptime, windowNumber: win.windowNumber, context: nil, eventNumber: 0, clickCount: 1, pressure: 1) { NSApp.postEvent(e, atStart: false) } }
      } else { log += "no popup open\n" }
    case "pop": if let v = Popup.current?.contentView, let r = v.bitmapImageRepForCachingDisplay(in: v.bounds) { v.cacheDisplay(in: v.bounds, to: r); try? r.representation(using: .png, properties: [:])?.write(to: URL(fileURLWithPath: base + "_\(w[1]).png")) } else { log += "no popup open\n" }
    case "paint": log += "fill: \(editor.canvas.selected?.p.fills?.first.map { "\($0.color) \($0.opacity)" } ?? "none") undo=\(editor.undo.canUndo) trial=\(editor.trial != nil) colours=\(editor.colours.count)\n"
    case "live": if let n = editor.canvas.selected { for i in 0..<20 { editor.tryOut(n, [.paint(.fills, .color(0, [CGFloat(i) / 20, 0.2, 0.4]))]) } }
    case "wait": pause = Double(w[1]) ?? 0.5
    case _ where vector(w): break
    case "export": editor.write(to: URL(fileURLWithPath: String(line.dropFirst(7)))); pause = 0.02
    case "shot": shot(w[1])
    case "finding": findingLine(w, line)
    case "keycursor": keyCursorLine()
    case "smart": smartLine()
    case "memory": memoryLine(w.count > 1 ? w[1] : nil)
    case "qi", "tree", "swapin", "putin", "multi": pause = partsLine(w, line) ?? pause
    case "dev": pause = devLine(w, String(line.dropFirst(4)))
    case "limits": limitLine(w)
    case "enter2", "dragfield", "mixed", "letters", "pick", "panelat", "openfill", "mix", "rowsof", "sides", "titled", "dropset", "segset", "placepics", "cover": pause = fieldLine(w, line) ?? pause
    case "dropmove", "droppress", "dropsee", "droptake", "dropspeed", "dropmake", "dropstart", "dropout": pause = dropLine(w)
    case "gifmake", "gifsee", "gifplay": pause = gifLine(w)
    case "profile", "profilegrid": pause = profileLine(w)
    case "cropsee", "crophand", "cropend", "cropat", "cropspeed", "cropopen": pause = cropLine(w)
    case "menuover", "partover", "menupick", "numbervars", "variantvars", "nearrow", "ties", "varfield", "menuleave", "menuall", "menustep", "filemark", "worksave", "workmark", "fx": pause = triesLine(w, line)
    case "lay": layoutLine(w, line)
    case "linksee", "linkset", "linkcard", "leaving", "answer": linkLine(w)
    case "pintab", "unpintab", "tablist", "tabcross", "tabcard", "tabsee": pause = tabLine(w)
    case _ where drawings(w, line): break
    case _ where sketchLine(w, line): break
    case _ where flowsLine(w, line): break
    case _ where devview(w, line): break
    default: if let p = updating(w) ?? windowed(w) ?? checking(w) ?? windowLine(w, line) { pause = p; break }; if properties(w, line) || rightPanel(w, line) || points(w) || handles(w) || pageLine(w) || plusLine(w) || spellLine(w) || emojiLine(w) || pivotLine(w) || making(w, line) || arrange(w, line) || paintwork(w, line) || handover(w, line) || finish(w) || commands(w, line) || sizing(w, line) { break }; if let t = agentLine(w, line) { log += t } else if let p = linking(w) ?? browse(w, line) ?? styling(w, line) ?? smooth(w) ?? settings(w) ?? comparing(w, line) ?? speed(w, line) ?? extraThings(w, line) { pause = p } else if let p = gaps(w, line) ?? variablesLine(w, line) { pause = p } else if let p = helping(w, line) { pause = p } else { log += "?? \(line)\n" } }
    DispatchQueue.main.asyncAfter(deadline: .now() + pause) { self.settle(line, 0) }
  }
  func settle(_ line: String, _ n: Int) {
    if held || (!editor.canvas.idle && n < 40) { DispatchQueue.main.asyncAfter(deadline: .now() + 0.05) { self.settle(line, n + 1) }; return }
    let s = editor.canvas.selected, f = s?.pageFrame ?? .zero
    log += String(format: "%@  ->  sel=%@ [%.0f,%.0f %.0fx%.0f] zoom=%.0f%% edited=%@ focus=%@ stall=%.0fms active=%@ tool=%@\n", line, s.map { "\($0.p.type ?? "?") '\($0.p.name ?? "")'\($0.insideInstance ? " (in component)" : "")" } ?? "none", f.minX, f.minY, f.width, f.height, editor.canvas.zoom * 100, editor.unsaved ? "yes" : "no", String(describing: type(of: editor.window.firstResponder ?? editor.window)), worst * 1000, NSApp.isActive && editor.window.isKeyWindow ? "yes" : "NO", editor.canvas.shape ?? "move")
    stalls.add(line, worst, work)
    try? log.write(toFile: base + ".log", atomically: true, encoding: .utf8)   // kept up to date, in case a step never ends
    if !editor.canvas.distances.isEmpty { log += "   distances: \(editor.canvas.distances)\n" }
    next()
  }
  func shot(_ name: String) {
    guard let v = editor.window.contentView, let l = v.layer, let c = CGContext(data: nil, width: Int(v.frame.width * 2), height: Int(v.frame.height * 2), bitsPerComponent: 8, bytesPerRow: 0, space: CGColorSpace(name: CGColorSpace.sRGB)!, bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue) else { return }
    func sort(_ v: NSView) { (v as? Canvas)?.inOrder(); v.subviews.forEach(sort) }; sort(v)
    c.saveGState(); c.scaleBy(x: 2 * UI.scale, y: 2 * UI.scale); l.render(in: c); c.restoreGState(); c.scaleBy(x: 2, y: 2)
    // Menus, pickers and tooltips are windows of their own, so they are drawn on top where they are.
    let open = editor.window.childWindows ?? [], hidden = ([PairWindow.current, Playground.current, SideWindow.current, PaintWindow.current, PaintWindow.current?.side, Popup.current] as [NSWindow?]).compactMap { $0 }.filter { k in !open.contains { $0 === k } }
    for k in open + hidden { k.contentView.map(sort); if let p = k.contentView, let r = p.bitmapImageRepForCachingDisplay(in: p.bounds) { p.cacheDisplay(in: p.bounds, to: r)
      if let im = r.cgImage { let o = editor.window.contentLayoutOrigin(of: k); c.draw(im, in: CGRect(origin: o, size: k.frame.size)) } } }
    if let im = c.makeImage(), let d = CGImageDestinationCreateWithURL(URL(fileURLWithPath: "\(base)_\(name).png") as CFURL, "public.png" as CFString, 1, nil) { CGImageDestinationAddImage(d, im, nil); CGImageDestinationFinalize(d) }
  }
}
