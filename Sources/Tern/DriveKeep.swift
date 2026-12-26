import AppKit
import FigCodec

extension Driver {
  /// Test commands for what a prototype keeps, and for the boxes that say so. nil for a line it does not know.
  func keeping(_ w: [String]) -> Double? {
    func boxes(_ v: NSView) -> [Toggle] { v.subviews.flatMap { ($0 as? Toggle).map { [$0] } ?? boxes($0) } }
    func word(_ v: NSView) -> String? {
      if let t = v as? NSTextField { return t.stringValue }; if let t = v as? Toggle { let on = t.isOn; return (on == nil ? "(-) " : on == true ? "(x) " : "( ) ") + t.title }
      if let b = v as? Button { return "[" + (b.title.isEmpty ? b.toolTip ?? "" : b.title) + "]" }
      if let d = v as? Dropdown { return "<" + (d.isMixed ? "Mixed" : d.items.indices.contains(d.index) ? d.items[d.index] : "") + ">" }; return nil }
    func words(_ v: NSView) -> [String] { var out: [String] = []; for k in v.subviews where !k.isHidden { if let s = word(k) { out.append(s) } else { out += words(k) } }; return out }
    let p = editor.browser.player
    /// A layer on the screen that is played, by the names that lead there. The first one is anywhere, on top first.
    func layer(_ s: String) -> Node? { guard let p, let g = editor.engine else { return nil }; let l = s.split(separator: "/").map { $0.replacingOccurrences(of: "_", with: " ") }
      return g.sync { var hit: Node?; p.now.stage.each { if $0.p.name == l[0] { hit = $0 }; return true }; for k in l.dropFirst() { hit = hit?.children.first { $0.p.name == k } }; return hit } }
    func spot(_ n: Node) -> CGPoint { let f = p!.now.canvas.screen(n.pageFrame); return CGPoint(x: f.midX, y: f.midY) }
    switch w[0] {
    case "asidewords":      // all words in the window beside the panel, with its lists, boxes and buttons
      log += "   window: \(SideWindow.current.map { words($0.page).joined(separator: " | ") } ?? "none")\n"
    case "panelwords": log += "   panel: \(words(editor.handover.panel).joined(separator: " | "))\n"
    case "tickbox":       // tickbox Reset scroll position : presses that box in the window or the panel
      let name = w.dropFirst().joined(separator: " "), l = (SideWindow.current.map { boxes($0.page) } ?? []) + boxes(editor.handover.panel); if let b = l.first(where: { $0.title == name }) { b.changed(b.isOn != true) } else { log += "   NOT FOUND box: \(l.map(\.title))\n" }; return 0.6
    case "olderlinks": if let g = editor.engine { log += "   older interactions: \(g.sync { g.scene.olderLinks() })\n" }
    case "playkept":  // which screen, how far it is scrolled, and what on it isn't as in the design
      guard let p, let g = editor.engine else { log += "   not playing\n"; break }; let s = p.now!, t = s.stage; log += "   " + g.sync { "\(g.scene.title(t.index)) at \(Int(s.canvas.origin.x.rounded())),\(Int(s.canvas.origin.y.rounded())), turned \(t.turned.map { "\($0.p.name ?? "") > \(t.state($0).map(g.scene.title) ?? "")" }.sorted()), scrolled \(t.moved.map { "\($0.node.p.name ?? "") \(Int($0.at.x)),\(Int($0.at.y))" }.sorted()), over \(t.over.count)" } + ", ready \(p.kept.count)\n"
    case "playwalk": // playwalk 40 : uses that many links one after the other, whatever starts them, and tells numbers only: no names
      guard let p, let g = editor.engine, let most = Int(w[1]) else { log += "   not playing\n"; break }; var tally: [String: Int] = [:], seen = Set([p.now.stage.index]), k = 0, worst = 0.0
      func next() {
        guard k < most, editor.browser.player === p else { log += "   walked \(k), screens \(seen.count), longest step \(Int(worst)) ms, made again \(p.renewTimes.count) times, " + tally.sorted { $0.value > $1.value }.map { "\($0.key) \($0.value)" }.joined(separator: ", ") + "\n"; return }
        let l = p.now.spots.flatMap { q in q.links.map { (q.node, $0) } }.filter { !$0.1.every.contains { if case .url = $0.kind { return true }; return false } }; k += 1; guard !l.isEmpty else { tally["no links here", default: 0] += 1; if k < most { p.goBack() }; DispatchQueue.main.asyncAfter(deadline: .now() + 0.4, execute: next); return }
        let (n, x) = l[(k * 13) % l.count], t = CACurrentMediaTime(); if let n { let did = p.run(x, n); tally["\(x.event) \(x.every.map { "\($0.kind)".prefix(5) }.joined(separator: "+"))\(did ? "" : " nothing")", default: 0] += 1 }; worst = max(worst, (CACurrentMediaTime() - t) * 1000); seen.insert(p.now.stage.index)
        let ok = g.sync { p.now.stage.holds(p.now.stage.screen) }; if !ok { tally["LOST", default: 0] += 1 }; DispatchQueue.main.asyncAfter(deadline: .now() + 0.3, execute: next) }
      next(); return Double(most) * 0.6 + 1
    case "playrare": // playrare 10 14 : looks for that many seconds which kinds of links the page has, then uses one of each kind on its own screen, at most 14
      guard let p, let g = editor.engine, let long = Double(w[1]), let most = Int(w[2]) else { log += "   not playing\n"; break }; typealias Found = (screen: Int, kind: String); var found: [String: Found] = [:], looked = 0, broken = 0; let end = Date().addingTimeInterval(long)
      func kind(_ x: Link) -> String { "\(x.event) " + x.every.map { "\($0.kind)".prefix(5) + ($0.curve.contains("SPRING") ? " spring" : $0.curve == "CUSTOM_CUBIC" ? " curve" : "") + ($0.resetsPlaces ? " resets" : "") + ($0.older ? " older" : "") }.joined(separator: "+") }
      for i in g.sync({ g.scene.screens(g.scene.pages[editor.pageIndex]) }) { guard Date() < end else { break }; looked += 1; autoreleasepool { g.sync { guard let st = try? Stage(g.scene, screen: i, ground: g.scene.pages[editor.pageIndex]) else { broken += 1; return }; st.each { n in for x in st.links(n) where !x.every.contains(where: { if case .url = $0.kind { return true }; return false }) { let q = kind(x); if found[q] == nil { found[q] = (i, q) } }; return true } } } }
      let l = found.values.sorted { $0.kind < $1.kind }.prefix(most); var said: [String] = [], k = 0
      func next() { guard k < l.count, editor.browser.player === p else { log += "   looked at \(looked) screens, \(broken) can't be played, kinds \(found.count): " + said.joined(separator: "; ") + "\n"; return }; let x = l[l.startIndex + k]; k += 1; p.restart(at: x.screen)
        DispatchQueue.main.asyncAfter(deadline: .now() + 0.7) { let was = p.now.stage.index, s = p.now.spots.lazy.compactMap { q in q.links.first { kind($0) == x.kind }.map { (q.node, $0) } }.first; if let s, let n = s.0 { let did = p.run(s.1, n); said.append("\(x.kind): \(did ? "yes" : "nothing")\(p.now.stage.index != was ? ", another screen" : "")") } else { said.append("\(x.kind): not found") }; DispatchQueue.main.asyncAfter(deadline: .now() + 0.5, execute: next) } }
      next(); return Double(l.count) * 1.35 + 1
    case "playstates": // playstates 12 : looks for that many seconds at links that change a state, and tells how many would do nothing and why. Numbers only
      guard let g = editor.engine, let long = Double(w[1]) else { break }; let end = Date().addingTimeInterval(long); var tally: [String: Int] = [:], some: [String: [String]] = [:], n = 0
      for i in g.sync({ g.scene.screens(g.scene.pages[editor.pageIndex]) }) { guard Date() < end else { break }; n += 1; autoreleasepool { g.sync { guard let st = try? Stage(g.scene, screen: i, ground: g.scene.pages[editor.pageIndex]) else { return }; for x in g.scene.stateLinks(st) { let k = "\(x.event) \(x.what.hasPrefix("no copy") ? "no copy" : x.what)"; tally[k, default: 0] += 1; if x.what != "done", some[k, default: []].count < 3 { some[k, default: []].append(g.scene.linkOrigins(st, x.layer).joined(separator: "; ") + " | screen #\(i) layer #\(x.layer.index) \(x.layer.p.type ?? "") in a copy \(x.layer.insideInstance) shows \(g.scene.component(of: x.layer).map { "#\($0)" } ?? "none") wants #\(x.to): \(x.what)") } } } } }
      log += "   \(n) screens, " + tally.sorted { $0.key < $1.key }.map { "\($0.key) \($0.value)" }.joined(separator: ", ") + "\n" + some.sorted { $0.key < $1.key }.flatMap { k, l in l.map { "   \(k): \($0)\n" } }.joined(); return 0.3
    case "playwaits": // playwaits 12 6 : looks for that many seconds for screens where a state changes after a delay, plays at most six of them, and tells which state shows when
      guard let p, let g = editor.engine, let long = Double(w[1]), let most = Int(w[2]) else { log += "   not playing\n"; break }; let end = Date().addingTimeInterval(long); var found: [(Int, Stage.Key?, Int, Double)] = []
      for i in g.sync({ g.scene.screens(g.scene.pages[editor.pageIndex]) }) { guard Date() < end, found.count < most else { break }; autoreleasepool { g.sync { guard let st = try? Stage(g.scene, screen: i, ground: g.scene.pages[editor.pageIndex]) else { return }; if let x = g.scene.stateLinks(st).first(where: { $0.event == .wait }), let q = st.links(x.layer).first(where: { $0.event == .wait }), let c = st.holder(x.layer, x.to) { found.append((i, st.key(c), x.to, q.wait)) } } } }
      var k = 0; func next() { guard k < found.count, editor.browser.player === p else { log += "   \(found.count) of them\n"; return }; let x = found[k]; k += 1; p.restart(at: x.0); var seen: [String] = [], at = Date()
        func look() { let s = g.sync { x.1.flatMap(p.now.stage.copy).flatMap(p.now.stage.state) }; let t = "\(s.map { "#\($0)" } ?? "none")"; if seen.last?.hasSuffix(t) != true { seen.append("\(Int(Date().timeIntervalSince(at) * 1000)) ms \(t)") }
          if Date().timeIntervalSince(at) < min(x.3 + 1.2, 4) { DispatchQueue.main.asyncAfter(deadline: .now() + 0.02, execute: look) } else { log += "   screen #\(x.0) waits \(Int(x.3 * 1000)) ms for #\(x.2): \(seen.prefix(6).joined(separator: ", ")), found by the player \(p.now.spots.contains { $0.links.contains { $0.event == .wait } })\n"; next() } }
        at = Date(); look() }
      next(); return Double(found.count) * 4.2 + 1
    case "flowlink": // flowlink : presses Copy link in the panel, tells what it copied without the file, and opens it
      func find(_ v: NSView) -> Button? { if let b = v as? Button, b.toolTip == "Copy link" { return b }; return v.subviews.lazy.compactMap(find).first }
      guard let b = find(editor.handover.panel) else { log += "   NOT FOUND Copy link\n"; break }; _ = b.accessibilityPerformPress(); guard let l = Share.board.string(forType: .string).flatMap(URL.init(string:)).flatMap(LayerLink.init) else { log += "   nothing copied\n"; break }
      log += "   copied a link to \(l.layer.map(Scene.name) ?? "nothing"), plays \(l.plays), this file \(l.file == editor.url?.standardizedFileURL.path)\n"; editor.go(link: l); return 1
    case "playdevice": // playdevice | playdevice Fixed size : what the options say about the device, or one of them
      guard let p else { log += "   not playing\n"; break }; let l = p.device == nil ? [] : p.deviceOptions { $0 }; if w.count > 1 { let t = w.dropFirst().joined(separator: " "); guard let e = l.first(where: { $0.title == t }) else { log += "   NOT FOUND \(t)\n"; break }; e.run() }
      func r(_ f: CGRect) -> String { "\(Int(f.minX)),\(Int(f.minY)) \(Int(f.width))x\(Int(f.height))" }; DispatchQueue.main.asyncAfter(deadline: .now() + 0.4) { let s = p.now!; self.log += "   device \(p.device.map { "\($0.name) \(Int($0.size.width))x\(Int($0.size.height))" } ?? "none"), body \(p.shell.isHidden ? "hidden" : r(p.shell.frame)), glass \(r(p.area.frame)) of \(r(p.yard.bounds)), zoom \(String(format: "%.3f", s.canvas.zoom)), screen \(Int(s.stage.size.width))x\(Int(s.stage.size.height)), chosen \((p.device == nil ? [] : p.deviceOptions { $0 }).filter(\.checked).map(\.title))\n" }; return 0.6
    case "playread": // playread | playread on : what a screen reader finds in the prototype, and what Tab stands on
      guard let p else { log += "   not playing\n"; break }; if w.count > 1 { p.voice.turn(w[1] == "on") }
      func say(_ l: [PlayVoice.Element]) -> String { l.map { e in "\(e.role.rawValue.replacingOccurrences(of: "AX", with: "")) “\(e.words)”" + (e.inner.isEmpty ? "" : " {" + say(e.inner) + "}") }.joined(separator: ", ") }
      log += "   reads \(p.voice.on): \(p.touch.accessibilityChildren().flatMap { $0 as? [PlayVoice.Element] }.map(say) ?? "one group"); on \(p.voice.focused.map { "“\($0.words)” \(Int($0.accessibilityFrame().width))x\(Int($0.accessibilityFrame().height))" } ?? "nothing"), keyboard \(p.window?.firstResponder === p.skip ? "Skip to content" : p.window?.firstResponder === p.touch ? "prototype" : "elsewhere")\n"
    case "nearflow": // nearflow : the pointer comes to the first flow of the list, or to the heading of the flow
      func find<T: NSView>(_ v: NSView, _ t: T.Type) -> T? { if let k = v as? T { return k }; return v.subviews.lazy.compactMap { find($0, t) }.first }
      guard let e = NSEvent.enterExitEvent(with: .mouseEntered, location: .zero, modifierFlags: [], timestamp: 0, windowNumber: editor.window.windowNumber, context: nil, eventNumber: 0, trackingNumber: 0, userData: nil) else { break }; if let r = find(editor.handover.panel, NearRow.self) { r.mouseEntered(with: e) } else { func all(_ v: NSView) -> [NSView] { [v] + v.subviews.flatMap(all) }; for v in all(editor.handover.panel) { for t in v.trackingAreas { (t.owner as? NearGroup)?.mouseEntered(with: e) } } }
    case "flowlater": // flowlater : copies the link of the flow, closes the file, and opens the link a second later
      func find(_ v: NSView) -> Button? { if let b = v as? Button, b.toolTip == "Copy link" { return b }; return v.subviews.lazy.compactMap(find).first }
      guard let b = find(editor.handover.panel), b.accessibilityPerformPress(), let l = Share.board.string(forType: .string).flatMap(URL.init(string:)).flatMap(LayerLink.init) else { log += "   NOT FOUND Copy link\n"; break }; let e = editor; e.browser.closeTab(); log += "   closed, open files \(Desk.sessions.count)\n"; DispatchQueue.main.asyncAfter(deadline: .now() + 1) { e.go(link: l) }; return 3
    case "tabkey": // tabkey | tabkey shift : Tab for whatever has the keyboard, the way the window gets it, and what has it then
      if let e = NSEvent.keyEvent(with: .keyDown, location: .zero, modifierFlags: w.count > 1 ? .shift : [], timestamp: ProcessInfo.processInfo.systemUptime, windowNumber: editor.window.windowNumber, context: nil, characters: "\t", charactersIgnoringModifiers: "\t", isARepeat: false, keyCode: 48) { if p?.takes(e) != true { editor.window.firstResponder?.keyDown(with: e) } }
      log += "   Tab: now on \((editor.window.firstResponder as? Button).map { $0.toolTip ?? $0.title } ?? editor.window.firstResponder.map { "\(type(of: $0))" } ?? "nothing")\n"
    case "playheavy": // playheavy 3 : on the largest screens of the page: turning on what screen readers get, the first Tab, and laying it out for another window. Numbers only
      guard let p, let g = editor.engine, let most = Int(w[1]) else { log += "   not playing\n"; break }; func size(_ i: Int) -> Int { g.scene.everything(in: i).reduce(0) { $0 + (g.scene.kind($1) == "INSTANCE" ? 20 : 1) } }
      let l = g.sync { g.scene.screens(g.scene.pages[editor.pageIndex]).map { ($0, size($0)) }.sorted { $0.1 > $1.1 }.prefix(most).map(\.0) }; if l.isEmpty { log += "   no screens\n" }; var k = 0; func ms(_ f: () -> Void) -> String { let t = CACurrentMediaTime(); f(); return String(format: "%.1f", (CACurrentMediaTime() - t) * 1000) }
      func next() { guard k < l.count, editor.browser.player === p else { return }; p.voice.turn(false); p.restart(at: l[k]); k += 1; DispatchQueue.main.asyncAfter(deadline: .now() + 1.5) { var n = 0; g.sync { p.now.stage.each { _ in n += 1; return true } }; let a = ms { p.voice.turn(true); _ = p.voice.children }, b = ms { _ = p.voice.tab(back: false) }, c = ms { _ = g.sync { try? p.now.stage.again(p.values, room: CGSize(width: 1000, height: 700)) } }; self.log += "   \(n) layers, looked through \(p.now.walked): on \(a) ms, Tab \(b) ms, \(p.voice.stops.count) stops, another window \(c) ms\n"; next() } }
      next(); return Double(most) * 1.8 + 1
    case "playroom": // playroom 900 600 : the window gets that size, and what the screen is laid out for then
      guard let p, w.count > 2, let x = Double(w[1]), let y = Double(w[2]) else { log += "   not playing\n"; break }; editor.window.setContentSize(NSSize(width: x, height: y)); DispatchQueue.main.asyncAfter(deadline: .now() + 0.6) { let s = p.now!; self.log += "   scale \(p.scale), room \(s.stage.room.map { "\(Int($0.width)) x \(Int($0.height))" } ?? "none"), screen \(Int(s.stage.size.width)) x \(Int(s.stage.size.height)) at \(Int(s.canvas.origin.x)),\(Int(s.canvas.origin.y)), zoom \(String(format: "%.2f", s.canvas.zoom))\n"; let v = s.canvas.visiblePage; for q in s.stage.over { let f = q.node.pageFrame; self.log += "   over: middle \(Int(f.midX - v.midX)),\(Int(f.midY - v.midY)) from that of the window, \(Int(v.maxY - f.maxY)) above its bottom, veil \(q.veil.map { $0.pageFrame.insetBy(dx: -1, dy: -1).contains(v.intersection(CGRect(origin: .zero, size: s.stage.size))) ? "covers it" : "is too small" } ?? "none")\n" } }; return 0.8
    case "playsame": // whether everything on the screen is up to date: a picture of it, everything drawn again, and another picture
      guard let p, let l = p.now.canvas.layer else { log += "   not playing\n"; break }; let c = p.now.canvas
      func shot() -> [UInt8] { c.inOrder(); CATransaction.flush(); let w = Int(l.bounds.width), h = Int(l.bounds.height); guard let q = CGContext(data: nil, width: w, height: h, bitsPerComponent: 8, bytesPerRow: w * 4, space: CGColorSpace(name: CGColorSpace.sRGB)!, bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue), let d = q.data else { return [] }; l.render(in: q); return Array(UnsafeBufferPointer(start: d.assumingMemoryBound(to: UInt8.self), count: w * h * 4)) }
      let a = shot(); c.invalidate([.infinite]); DispatchQueue.main.asyncAfter(deadline: .now() + 0.8) { let b = shot(), n = a.count == b.count ? Swift.zip(a, b).reduce(0) { $0 + (abs(Int($1.0) - Int($1.1)) > 8 ? 1 : 0) } : -1; self.log += "   drawn again: \(n) bytes differ of \(a.count)\n" }; return 1
    case "playsaid": log += "   said: \(editor.browser.player?.story.split(separator: "\n").filter { $0.hasPrefix("said") || $0 == "unknown" } ?? [])\n"
    case "playvalues": // what the prototype changed, what the screen has for it, and how long that took
      guard let p, let g = editor.engine else { log += "   not playing\n"; break }; log += "   " + g.sync { "values \(p.values?.words(g.scene.modes) ?? []), screen has them \(p.now.stage.values === p.values)" } + String(format: ", made again %d times, longest %.1f ms\n", p.renewTimes.count, p.renewTimes.max() ?? 0)
    case "playsee": // playsee Path/To_layer ... : what these layers show
      guard let p, let g = editor.engine else { log += "   not playing\n"; break }; for q in w.dropFirst() { guard let n = layer(q) else { log += "   NOT FOUND \(q)\n"; continue }; log += "   " + g.sync { let f = n.pageFrame; return "\(q): \(n.p.visible == false ? "hidden " : "")\(n.p.text.map { "\"\($0)\" " } ?? "")\(p.now.stage.state(n).map { g.scene.title($0) + " " } ?? "")\(n.p.fills?.first.map { "#" + $0.color.prefix(3).map { String(format: "%02X", Int(($0 * 255).rounded())) }.joined() + " " } ?? "")\(Int(f.minX)),\(Int(f.minY)) \(Int(f.width))x\(Int(f.height))" } + "\n" }
    case "protoground": // protoground 3366CC : types that color for around the prototypes. protoground open : opens the picker. Nothing: says it
      let f = editor.linker.ground.field; if w.count == 1 { log += "   background \(f.hex.value), shown \(f.window != nil)\n" } else if w[1] == "open" { f.swatch.open() } else { f.hex.commit(w[1]) }
    case "playlayers": // what lies on what at this moment, two levels deep
      guard let q = p?.layer?.presentation() else { log += "   not playing\n"; break }
      func tell(_ l: CALayer, _ deep: Int) { let b = l.backgroundColor?.components?.map { Int(($0 * 255).rounded()) } ?? []; log += "   " + String(repeating: "  ", count: deep) + "\(l.delegate.map { "\(type(of: $0))" } ?? "layer") \(l.isHidden ? "hidden " : "")\(l.opacity) \(b) \(Int(l.frame.minX)),\(Int(l.frame.minY)) \(Int(l.frame.width))x\(Int(l.frame.height))\(l.contents == nil ? "" : " picture")\n"; if deep < 3 { for k in l.sublayers ?? [] { tell(k, deep + 1) } } }
      tell(q, 0)
    case "playaround": // the color around the screens: what the page says, and what is there
      guard let p, let g = editor.engine else { log += "   not playing\n"; break }; let c = g.sync { g.scene.playSetting(editor.pageIndex).ground }, l = p.subviews.compactMap { v in v.layer?.backgroundColor.map { "\(type(of: v)) \($0.components?.map { Int(($0 * 255).rounded()) } ?? [])" } }
      log += "   page \(c.map { "\($0)" } ?? "none"), around \(p.around), layers \(p.layer?.backgroundColor?.components ?? []) \(l)\n"
    case "playon":    // playon Card/Inner_tick : a click on that layer
      guard let p, let n = layer(w[1]) else { log += "   NOT FOUND \(w[1])\n"; break }; let at = spot(n); p.move(at); p.down(at); p.up(at); return w.count > 2 ? 0.12 : 0.5   // playon Card now : goes on at once
    case "playover":  // playover To_two : the pointer goes there
      guard let p, let n = layer(w[1]) else { log += "   NOT FOUND \(w[1])\n"; break }; p.move(spot(n)); return 0.5
    case "playrollon": // playrollon List 0 -100 : the wheel over that layer
      guard let p, let n = layer(w[1]), let x = Double(w[2]), let y = Double(w[3]) else { log += "   NOT FOUND \(w[1])\n"; break }; p.wheel(spot(n), CGPoint(x: x, y: y)); return 0.4
    case "playwhere": // playwhere Head : where that layer is in the window
      guard let p, let n = layer(w[1]) else { log += "   NOT FOUND \(w[1])\n"; break }; let f = p.now.canvas.screen(n.pageFrame); log += "   \(w[1]) at \(Int(f.minX.rounded())),\(Int(f.minY.rounded())) \(Int(f.width.rounded()))x\(Int(f.height.rounded())), stuck \(Int(p.now.stage.stuck(n)))\n"
    default: return nil }
    return 0.3 }
}
