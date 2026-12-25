import AppKit
import FigCodec

/// Test commands for what developers see. Each begins with "dev":
///   dev marks             the mark and note of the selected layer, and the marks shown on the canvas
///   dev tag n             presses the nth mark on the canvas
///   dev note words        types into the note of the open card, \n for a new line
///   dev escape            as the key does in that note
///   dev assets            the pictures and icons in the list
///   dev hover n, get n    puts the pointer on one, or presses its button
///   dev source n folder   downloads the picture as it was added; dev wrote folder says what came
///   dev opened, copied    the page that would have opened, and what is on the test clipboard
///   dev name n            presses the nth name of a variable in the code
///   dev side              what the window beside the panel says
///   dev focus words       gives the keyboard to the first control of the window beside the panel, or else of the main one, called so
///   dev at                which control has the keyboard
///   dev press key         a key for the window beside the panel, or else the main one
///   dev type words        types them into the field that has the keyboard, without leaving it; dev links says which links the layer has
///   dev code, menu        the first box of code, and what the open menu offers
///   dev ready             the designs with a status: how many, those of this page, and what the list over all pages shows
///   dev ready mark n      marks the first n designs of the page
///   dev ready press key cmd    a key for that list
///   dev ready go n, status n, filter n, order n    presses the nth card or its status, or chooses in the list
extension Driver {
  func devLine(_ w: [String], _ line: String) -> Double {
    func say(_ s: String) { log += "   " + s + "\n" }; let e = editor, rest = line.dropFirst(w.count > 1 ? w[1].count + 1 : 0).replacingOccurrences(of: "\\n", with: "\n")
    func find<T: NSView>(_ v: NSView?) -> T? { guard let v else { return nil }; return v as? T ?? v.subviews.lazy.compactMap { find($0) as T? }.first }
    func rows(_ v: NSView) -> [AssetRow] { (v as? AssetRow).map { [$0] } ?? v.subviews.flatMap(rows) }
    guard w.count > 1 else { return 0.02 }
    switch w[1] {
    case "marks": if let g = e.engine, let n = e.canvas.selected { let m = g.sync { g.scene.handoffMark(n) }; say("\(m.status) note \"\(m.note)\" can be marked: \(g.sync { g.scene.markRefusal(n)?.message ?? "yes" })") }
      for t in e.statusTags.shown { say("tag \(t.toolTip ?? "") at \(Int(t.frame.minX)),\(Int(t.frame.minY)) \(Int(t.frame.width)) wide") }
    case "tag": let l = e.statusTags.shown; if let i = Int(w[2]), l.indices.contains(i) { _ = l[i].accessibilityPerformPress() } else { say("no such tag") }
    case "note": if let c: StatusCard = find(Popup.current?.contentView) { c.note.edit(); c.note.text?.insertText(rest, replacementRange: NSRange(location: 0, length: (c.note.text?.string as NSString?)?.length ?? 0)) } else { say("NOT OPEN") }
    case "escape": if let t = Popup.current?.firstResponder as? NSTextView { t.doCommand(by: #selector(NSResponder.cancelOperation(_:))) } else { Popup.current?.close() }; say("open: \(Popup.current != nil)")
    case "assets": for (i, r) in rows(e.handover.panel).enumerated() { say("asset \(i) \(r.asset.picture == nil ? "icon" : "picture") \"\(r.asset.name)\" uses \(r.asset.uses)\(r.asset.missing ? " missing" : "")") }; say("assets: \(e.handover.assets.survey?.list.count ?? 0)")
    case "hover": let l = rows(e.handover.panel); if let i = Int(w[2]), l.indices.contains(i) { l[i].scrollToVisible(l[i].bounds.insetBy(dx: 0, dy: -40)); l[i].hover(true) } else { say("no such asset") }
    case "get": // dev get n folder : the button of an asset. For a picture it opens the menu
      let l = rows(e.handover.panel); if let i = Int(w[2]), l.indices.contains(i) { l[i].press() } else { say("no such asset") }
    case "source": let l = rows(e.handover.panel); if let i = Int(w[2]), l.indices.contains(i), let h = l[i].asset.picture { e.shareOut.run(source: h, name: l[i].asset.name, to: URL(fileURLWithPath: w[3])); return 0.8 } else { say("no such picture") }
    case "wrote": say("wrote: " + ((try? FileManager.default.contentsOfDirectory(atPath: w[2]))?.sorted().map { f in "\(f) \((try? Data(contentsOf: URL(fileURLWithPath: w[2] + "/" + f)).count) ?? 0) bytes" }.joined(separator: ", ") ?? "nothing") + " | \(e.shareOut.report)")
    case "opened": say("opened: \(Editor.opened?.absoluteString ?? "nothing")")
    case "copied": say("copied: \(Share.board.string(forType: .string)?.replacingOccurrences(of: "\n", with: " / ") ?? "nothing")")
    case "code": say("code: " + (e.handover.code?.text ?? "none").replacingOccurrences(of: "\n", with: " / "))
    case "menu": say("menu: " + (Popup.current?.contentView.map { v in func all(_ v: NSView) -> [String] { v.accessibilityChildren()?.compactMap { ($0 as? NSAccessibilityElement)?.accessibilityLabel() } ?? v.subviews.flatMap(all) }; return all(v).joined(separator: "; ") } ?? "none"))
    case "name": // dev name n : presses the nth name of a variable in the code
      func boxes(_ v: NSView) -> [CodeBox] { (v as? CodeBox).map { [$0] } ?? v.subviews.flatMap(boxes) }; var k = Int(w[2]) ?? 0, hit = false
      for b in boxes(e.handover.panel) { guard let t: NSTextView = find(b), let s = t.textStorage else { continue }; s.enumerateAttribute(.link, in: NSRange(location: 0, length: s.length)) { v, r, _ in if let v { say("name \((s.string as NSString).substring(with: r))"); if k == 0, !hit { hit = true; _ = b.textView(t, clickedOnLink: v, at: r.location) }; k -= 1 } } }; if !hit { say("no such name") }
    case "focus", "at":
      let w1: NSWindow = SideWindow.current ?? e.window; if w[1] == "focus" { if let v = w1.stops().first(where: { ($0.accessibilityLabel() ?? "").contains(rest) || ($0.toolTip ?? "").contains(rest) }) { w1.makeKey(); w1.makeFirstResponder(v); v.scrollToVisible(v.bounds.insetBy(dx: 0, dy: -40)) } else { say("nothing called \(rest) takes the keyboard") } }
      let v = w1.firstResponder as? NSView; say("keyboard at: \(v.map { "\(type(of: $0)) \([$0.accessibilityLabel(), $0.toolTip].compactMap { $0 }.first { !$0.isEmpty } ?? "")" } ?? "the window") of \(w1.stops().count)")
    case "press": // a hidden window doesn't get Tab from the system, so what Tab does is called instead
      if w[2] == "tab" { (SideWindow.current ?? e.window).selectNextKeyView(nil); return 0.3 }
      guard let w1 = SideWindow.current else { key(w[2], []); return 0.3 }; if let c = Self.codes[w[2]], let k = NSEvent.keyEvent(with: .keyDown, location: .zero, modifierFlags: [], timestamp: ProcessInfo.processInfo.systemUptime, windowNumber: w1.windowNumber, context: nil, characters: c.1, charactersIgnoringModifiers: c.1, isARepeat: false, keyCode: c.0) { w1.sendEvent(k) }
    case "type": if let t = (Popup.current as NSWindow?)?.firstResponder as? NSTextView ?? e.window.firstResponder as? NSTextView { t.insertText(rest, replacementRange: t.selectedRange()) } else { say("nothing to type in") }
    case "ready": let b = e.readyBoard, i = w.count > 3 ? Int(w[3]) ?? 0 : 0; func all<T: NSView>(_ v: NSView) -> [T] { (v as? T).map { [$0] } ?? v.subviews.flatMap { all($0) as [T] } }
      if w.count > 3, w[2] == "mark" { // the first n designs of the page, those in sections too
        if let g = e.engine, let p = e.canvas.page { let l = g.sync { (p.children + p.children.filter { $0.p.type == "SECTION" }.flatMap(\.children)).filter { g.scene.canMark($0) && $0.p.type != "SECTION" }.prefix(i).map { $0 } }; e.mark(l, .ready); say("marked \(l.count), the largest \(l.map { Int($0.p.size.map { $0.width * $0.height / 1000 } ?? 0) }.max() ?? 0) thousand points") }; return 0.3 }
      if w.count > 3, w[2] == "press" { // as the window would give it to the list first
        guard let v = b.view else { say("the list is closed"); return 0.02 }; let k = Self.codes[w[3]] ?? (0, w[3]); if let x = NSEvent.keyEvent(with: .keyDown, location: .zero, modifierFlags: flags(Array(w.dropFirst(4))), timestamp: ProcessInfo.processInfo.systemUptime, windowNumber: e.window.windowNumber, context: nil, characters: k.1, charactersIgnoringModifiers: k.1, isARepeat: false, keyCode: k.0) { let t = v.takes(x); say("the list \(t ? "takes" : "leaves") \(rest)"); if !t { (e.window.firstResponder as? NSView)?.keyDown(with: x) } }; return 0.3 }
      if w.count > 3 { guard let v = b.view else { say("the list is closed"); return 0.02 }; let l: [ReadyCard] = all(v)
        switch w[2] { case "go": if l.indices.contains(i) { _ = l[i].face.accessibilityPerformPress() } else { say("no such card") }; case "status": if l.indices.contains(i) { _ = l[i].badge.accessibilityPerformPress() } else { say("no such card") }
        case "filter": (all(v) as [Segmented]).first?.pick(i); default: if let d = (all(v) as [Dropdown]).first { d.index = i; d.pick(i) } }; return 0.3 }
      say("ready row \(b.row.isHidden ? "hidden" : "\(b.row.count)\(b.row.chosen ? " open" : "")"), here \(b.here.isHidden ? "hidden" : b.near.map(\.name).joined(separator: ", ")), marked pages \(e.pages.marks.sorted()), page \(e.pageIndex), selected \(e.picked.count), read in \(String(format: "%.1f", e.helpers.times["ready"] ?? 0)) ms, pictures \(b.view.map { String(format: "%.0f", $0.drawn) } ?? "0") ms")
      if let v = b.view { let l: [ReadyCard] = all(v); say("list: " + v.shown.map { "\($0.name) \($0.mark.status) p\($0.page)" }.joined(separator: "; ") + " | \(l.count) cards, \(l.filter { $0.face.picture != nil }.count) with a picture") } else { say("list: closed") }
    case "links": if let g = e.engine, let n = e.canvas.selected { say("links: " + g.sync { g.scene.devLinks(n).map(\.url) }.joined(separator: ", ")) }
    case "side": func words(_ v: NSView) -> [String] { (v as? ValueRow).map { ["\($0.name)=\($0.value)"] } ?? (v as? VariableRow).map { ["*" + ($0.accessibilityLabel() ?? "")] } ?? (v as? CodeBox).map { ["{" + $0.text + "}"] } ?? (v as? Dropdown).map { ["<\($0.items.indices.contains($0.index) ? $0.items[$0.index] : "")>"] } ?? (v as? NSTextField).map { [$0.stringValue] } ?? v.subviews.flatMap(words) }
      say("side: " + (SideWindow.current.map { "\($0.aside.title): " + words($0.page).joined(separator: "; ") } ?? "none"))
    case "solo": // dev solo : what the focus view says; dev solo open : the button beside the status on the canvas; dev solo keys k [shift cmd alt ctrl] : as the window would give it; dev solo time|tab; dev solo wide|high 420|mode n|reset|row n|note n|annotate|mark|list|page|back|fit|pull across|down 120 [hold]|handle [down]
      if w.count > 2, w[2] == "open" { let t = CACurrentMediaTime(), b0 = Extras.busy, l = e.statusTags.opens; if let b = l.first { _ = b.accessibilityPerformPress() }; say(String(format: "%d ways in, opened in %.1f ms, %.1f of it at work: %@", l.count, (CACurrentMediaTime() - t) * 1000, Extras.busy - b0, e.focusBoard.view == nil ? "no" : "yes")); return 0.6 }
      guard let v = e.focusBoard.view else { say("solo: closed, page \(e.pageIndex), \(e.handover.inspecting ? "dev" : "design"), list \(e.readyBoard.view == nil ? "closed" : "open"), selected " + e.picked.map { $0.p.name ?? "" }.joined(separator: ",") + " | at \(Int(e.canvas.origin.x)),\(Int(e.canvas.origin.y)) \(Int((e.canvas.zoom * 100).rounded()))%"); return 0.02 }
      if w.count == 2 { say("solo: " + v.told + " | file: " + e.picked.map { $0.p.name ?? "" }.joined(separator: ",") + " page \(e.pageIndex) | keys " + (e.window.firstResponder.map { "\(type(of: $0))\($0 === e.canvas ? " BEHIND" : "")" } ?? "none")); return 0.02 }
      if w[2] == "can" { var by: [String: [String]] = [:]; for c in e.allCommands(focus: v.canvas) where c.on { if case .page = c.kind { continue }; by[c.place, default: []].append(c.title) }; for (k, l) in by.sorted(by: { $0.key < $1.key }) { say("can \(k): " + l.joined(separator: ", ")) }; return 0.1 }
      switch w[2] { case "time": say("ms until there, until drawn: \(v.times.map { Int($0) }), slowest try \(Int(v.slowest)), most for the main thread " + String(format: "%.1f, of it at work %.1f", v.work.whole, v.work.busy))
      case "tab": var l: [String] = []; for _ in 0..<14 { e.window.walk(1); if let r = e.window.firstResponder as? NSView { l.append("\(type(of: r)) " + (r.accessibilityLabel() ?? "") + (r === e.canvas ? " BEHIND" : "")) } }; say("tab: " + l.joined(separator: " > "))
      case "keys": let k = Self.codes[w.count > 3 ? w[3] : ""] ?? (0, w.count > 3 ? w[3] : ""); if let x = NSEvent.keyEvent(with: .keyDown, location: .zero, modifierFlags: flags(Array(w.dropFirst(4))), timestamp: ProcessInfo.processInfo.systemUptime, windowNumber: e.window.windowNumber, context: nil, characters: k.1, charactersIgnoringModifiers: k.1, isARepeat: false, keyCode: k.0) { let t = v.takes(x); say("the view \(t ? "takes" : "leaves") " + w.dropFirst(3).joined(separator: " ")); if !t, !x.modifierFlags.contains(.command) { e.window.firstResponder?.keyDown(with: x) } }
      default: let t = CACurrentMediaTime(), b = Extras.busy, ok = v.press(Array(w.dropFirst(2))); say(ok ? String(format: "%@ took %.1f ms, %.1f of it at work", w[2], (CACurrentMediaTime() - t) * 1000, Extras.busy - b) : "no such thing") }; return 0.5
    case "pair": // dev pair : what the comparing window says; dev pair open|main : opens it for the two that are selected, or for one and its main component; dev pair pick n|overlay|side|slide 0.4|eye|in|out|fit|at x y|time|esc|tab; dev pair file : the values under the list of File > Compare with…
      if w.count > 2, w[2] == "file" { say("file: " + (Comparison.current.map { $0.panel.tells ? $0.panel.detail.told : "nothing" } ?? "closed")); return 0.02 }
      if w.count > 2, ["open", "main"].contains(w[2]) { let t = CACurrentMediaTime(); if w[2] == "open" { e.comparePair() } else if let n = e.canvas.selected { e.comparePair(n) }; say(String(format: "opened in %.1f ms: %@", (CACurrentMediaTime() - t) * 1000, PairWindow.current == nil ? "no" : "yes")); return 0.5 }
      guard let p = PairWindow.current else { say("pair: closed"); return 0.02 }; if w.count == 2 { say("pair: " + p.told); return 0.02 }
      switch w[2] { case "esc": p.cancelOperation(nil); say("open: \(PairWindow.current != nil)"); case "time": say("ms to both, to the layers: \(p.times.map { Int($0) }), most for the main thread: " + String(format: "%.1f", p.busy))
      case "tab": var l: [String] = []; for _ in 0..<14 { p.walk(1); if let v = p.firstResponder as? NSView { l.append("\(type(of: v)) " + (v.accessibilityLabel() ?? "")) } }; say("tab: " + l.joined(separator: " > "))
      default: if !p.press(Array(w.dropFirst(2))) { say("no such thing") } }; return 0.4
    case "play": // dev play : what the window says; dev play open|place : opens it, place with the button that inserts; dev play set Name=value; dev play press Name; dev play insert|tab|undo|esc
      if w.count > 2, ["open", "place"].contains(w[2]) { if let n = e.canvas.selected { let t = CACurrentMediaTime(); Playground.open(n, e, inserts: w[2] == "place"); say(String(format: "opened in %.1f ms", (CACurrentMediaTime() - t) * 1000)) } else { say("nothing selected") }; return 0.6 }
      if w.count > 3, w[2] == "any" { // dev play any n : the nth instance on the page that has something to choose, told without names
        guard let g = e.engine, let page = e.canvas.page else { return 0.02 }; var l: [Node] = [], todo = [page]; let from = CACurrentMediaTime(); var got = from; g.sync { got = CACurrentMediaTime(); while let k = todo.popLast(), l.count < 400 { for c in k.children { if c.p.type == "INSTANCE" { if !g.scene.properties(c).isEmpty { l.append(c) } } else if c.hasChildren { todo.append(c) } } } }
        let found = CACurrentMediaTime(); say(String(format: "waited %.0f ms for the engine, looked for %.0f ms", (got - from) * 1000, (found - got) * 1000)); guard !l.isEmpty else { say("no instances"); return 0.02 }; let n = l[(Int(w[3]) ?? 0) * 37 % l.count], t = CACurrentMediaTime(); Playground.open(n, e); say(String(format: "opened in %.1f ms", (CACurrentMediaTime() - t) * 1000)); return 1.5 }
      if w.count > 2, w[2] == "time" { say(Playground.current.map { String(format: "%d turns, slowest %.0f ms, window %.0f ms, %d controls, picture \($0.told.hasSuffix("none") ? "none" : "there")", $0.turns, $0.slowest, $0.filling, $0.stops().count) } ?? "closed"); return 0.02 }
      if w.count > 2, w[2] == "flip" { guard let c = Playground.current?.contentView else { return 0.02 }; func all(_ v: NSView) -> [NSView] { [v] + v.subviews.flatMap(all) }; for v in all(c).prefix(400) { if let t = v as? Toggle { t.changed(t.isOn != true); break }; if let d = v as? Dropdown, d.items.count > 1 { d.pick((d.index + 1) % d.items.count); break } }; return 1.5 }
      guard let p = Playground.current, let c = p.contentView else { say("play: closed"); return 0.02 }; func all<T: NSView>(_ v: NSView) -> [T] { (v as? T).map { [$0] } ?? v.subviews.flatMap { all($0) as [T] } }; let q = rest.dropFirst(w.count > 2 ? w[2].count + 1 : 0).split(separator: "=", maxSplits: 1).map(String.init)
      switch w.count > 2 ? w[2] : "" {
      case "set": if let f = (all(c) as [Field]).last(where: { $0.toolTip == q[0] }) { f.commit(q[1]) } else if let d = (all(c) as [Dropdown]).last(where: { $0.toolTip == q[0] }), let i = d.items.firstIndex(of: q[1]) { d.index = i; d.pick(i) } else if let t = (all(c) as [Toggle]).last(where: { $0.toolTip == q[0] }) { t.isOn = q[1] == "true"; t.changed(q[1] == "true") } else { say("no such control") }; return 0.5
      case "press": if let b = (all(c) as [Button]).last(where: { $0.toolTip == q[0] || $0.title == q[0] }) { _ = b.accessibilityPerformPress() } else { say("no such button") }; return 0.6
      case "tab": p.selectNextKeyView(nil); let v = p.firstResponder as? NSView; say("keyboard at: \(v.map { "\(type(of: $0)) \([$0.accessibilityLabel(), $0.toolTip].compactMap { $0 }.first { !$0.isEmpty } ?? "")" } ?? "the window")")
      case "undo", "copy": if let k = NSEvent.keyEvent(with: .keyDown, location: .zero, modifierFlags: .command, timestamp: ProcessInfo.processInfo.systemUptime, windowNumber: p.windowNumber, context: nil, characters: w[2] == "undo" ? "z" : "c", charactersIgnoringModifiers: w[2] == "undo" ? "z" : "c", isARepeat: false, keyCode: w[2] == "undo" ? 6 : 8) { say("taken: \(p.performKeyEquivalent(with: k))") }
      case "esc": p.cancelOperation(nil); say("open: \(Playground.current != nil)")
      default: say("play: " + p.told + String(format: " | %d turns, slowest %.0f ms", p.turns, p.slowest)) }
    default: say("?? dev \(line)") }
    return 0.3 }
}
