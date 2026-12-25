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
    case "type": if let t = e.window.firstResponder as? NSTextView { t.insertText(rest, replacementRange: t.selectedRange()) } else { say("nothing to type in") }
    case "links": if let g = e.engine, let n = e.canvas.selected { say("links: " + g.sync { g.scene.devLinks(n).map(\.url) }.joined(separator: ", ")) }
    case "side": func words(_ v: NSView) -> [String] { (v as? ValueRow).map { ["\($0.name)=\($0.value)"] } ?? (v as? VariableRow).map { ["*" + ($0.accessibilityLabel() ?? "")] } ?? (v as? CodeBox).map { ["{" + $0.text + "}"] } ?? (v as? Dropdown).map { ["<\($0.items.indices.contains($0.index) ? $0.items[$0.index] : "")>"] } ?? (v as? NSTextField).map { [$0.stringValue] } ?? v.subviews.flatMap(words) }
      say("side: " + (SideWindow.current.map { "\($0.aside.title): " + words($0.page).joined(separator: "; ") } ?? "none"))
    default: say("?? dev \(line)") }
    return 0.3 }
}
