import AppKit
import FigCodec

/// Test commands for menus that show on the canvas what a choice would do, and for the numbers of effects.
extension Driver {
  private func menu() -> MenuRows? { func find(_ v: NSView) -> MenuRows? { v as? MenuRows ?? v.subviews.lazy.compactMap(find).first }; return Popup.current?.contentView.flatMap(find) }
  private func event(_ t: NSEvent.EventType, _ v: MenuRows, _ i: Int) -> NSEvent? { let r = v.rect(i); return NSEvent.mouseEvent(with: t, location: v.convert(NSPoint(x: r.midX, y: r.midY), to: nil), modifierFlags: [], timestamp: ProcessInfo.processInfo.systemUptime, windowNumber: v.window?.windowNumber ?? 0, context: nil, eventNumber: 0, clickCount: 1, pressure: 1) }
  /// Everything that would be written now, in a few letters. The same for the same changes.
  private func fingerprint() -> String { editor.engine.map { g in g.sync { g.scene.fingerprint(written: true) } } ?? "-" }
  func triesLine(_ w: [String], _ line: String) -> Double {
    let rest = w.dropFirst().joined(separator: " ")
    switch w[0] {
    case "menuover", "menupick":     // menuover Multiply : the pointer rests on that entry of the open list. menupick Multiply : clicks it
      guard let m = menu(), let i = m.entries.firstIndex(where: { $0.title == rest }) else { log += "NO ENTRY \(rest) in \(menu()?.entries.map(\.title) ?? [])\n"; return 0.02 }
      m.scrollToVisible(m.rect(i)); if let e = event(.mouseMoved, m, i) { m.mouseMoved(with: e) }; if w[0] == "menupick" { if let e = event(.leftMouseDown, m, i) { m.mouseDown(with: e) }; if let e = event(.leftMouseUp, m, i) { m.mouseUp(with: e) } }; return 0.4
    case "partover":     // partover Join = Round : the pointer rests on that part of a row of pictures. partover Join : it leaves
      let q = rest.components(separatedBy: " = "); func find(_ v: NSView) -> Segmented? { (v as? Segmented).flatMap { $0.toolTip == q[0] ? $0 : nil } ?? v.subviews.lazy.compactMap(find).first }
      guard let s = [SideWindow.current?.contentView, editor.root].compactMap({ $0 }).lazy.compactMap(find).first else { log += "NO PARTS \(rest)\n"; return 0.02 }; s.hot = q.count > 1 ? s.items.firstIndex { $0.help == q[1] } : nil; return 0.4
    case "menuleave": if let m = menu(), let e = event(.mouseMoved, m, 0) { m.mouseExited(with: e) }; return 0.4     // the pointer leaves the open list
    case "menuall":     // the pointer rests on every entry, one after the other
      guard let m = menu() else { log += "NO MENU\n"; return 0.02 }; let l = m.entries.indices.filter { m.entries[$0].usable }, can = l.filter { m.entries[$0].tries != nil }.count; log += "menu: \(l.count) entries, \(can) show on the canvas\n"
      for (k, i) in l.enumerated() { DispatchQueue.main.asyncAfter(deadline: .now() + 0.2 * Double(k)) { [weak self] in if let e = self?.event(.mouseMoved, m, i) { m.mouseMoved(with: e) } } }; return 0.2 * Double(l.count) + 0.3
    case "numbervars":     // a set with two modes and three numbers to follow
      editor.act { g in (try g.scene.recorded { let m = g.scene.modes, set = try m.addSet("Kit", modes: ["Light", "Dark"]).1; _ = try m.add([.init("Small", .number, [.number(8), .number(30)]), .init("Large", .number, [.number(24), .number(2)]), .init("Under", .number, [.number(-10), .number(10)])], to: set) }, nil) }; return 0.3
    case "variantvars":     // a component set with two sizes, a yes or no one, and variables for both; a frame with a copy of each, the first one selected
      editor.act { g in let s = g.scene, m = s.modes; var one: Node!
        let st = try s.recorded { guard let p = s.shown else { return }
          func part(_ name: String, _ x: CGFloat, _ y: CGFloat, _ z: CGFloat, _ letters: CGFloat) throws -> Node { var out: Node!; _ = try s.recorded { let f = try s.create("FRAME", name: name, in: p, frame: CGRect(x: x, y: y, width: z, height: z)); _ = try s.change([(f, [.fill([0.88, 0.92, 1]), .flow(.direction(1)), .flow(.pads([z / 5, z / 5, z / 5, z / 5])), .flow(.size(0, .hug)), .flow(.size(1, .hug))])])
            var t = TextModel(); t.base.size = letters; t.autoSize = 1; t.replace(0..<0, with: name, style: 0); _ = try s.createText(t, in: f, at: .zero); out = f }; return try s.makeComponent([out]).1 }
          let a = try s.makeSet([part("small", 0, 0, 40, 12), part("Large", 0, 80, 80, 24)]).1, b = try s.makeSet([part("False", 0, 240, 40, 12), part("True", 0, 320, 60, 16)]).1
          _ = try s.renameAxis(a.children[0], s.variantGrid(a.children[0])[0].name, to: "Size"); _ = try s.renameAxis(b.children[0], s.variantGrid(b.children[0])[0].name, to: "On")
          let set = try m.addSet("Room", modes: ["Tight", "Wide"]).1; _ = try m.add([.init("size", .text, [.text("small"), .text("large")]), .init("open", .bool, [.bool(false), .bool(true)]), .init("tone", .text, [.text("blue"), .text("red")]), .init("ink", .color, [.color([0, 0, 0, 1]), .color([1, 1, 1, 1])])], to: set)
          let home = try s.create("FRAME", name: "Home", in: p, frame: CGRect(x: 300, y: 0, width: 300, height: 300)); _ = try s.change([(home, [.fill([1, 1, 1]), .flow(.direction(2)), .flow(.gap(12)), .flow(.size(0, .hug)), .flow(.size(1, .hug))])])
          one = try s.placeCopy(of: a.children[0].index, in: home, at: CGPoint(x: 20, y: 20)).1; _ = try s.placeCopy(of: b.children[0].index, in: home, at: CGPoint(x: 20, y: 80)).1 }
        return (st, [one]) }; return 0.4
    case "nearrow":     // nearrow Size : the pointer over the row of that variant property. nearrow Size away : it leaves again
      func all(_ v: NSView) -> [NSView] { [v] + v.subviews.flatMap(all) }; let gone = rest.hasSuffix(" away"), name = gone ? String(rest.dropLast(5)) : rest
      guard let root = editor.root, let r = all(root).compactMap({ $0 as? HoverRow }).first(where: { r in all(r).contains { ($0 as? Button)?.accessibilityLabel()?.hasSuffix(" " + name) == true } }), let e = NSEvent.mouseEvent(with: .mouseMoved, location: r.convert(NSPoint(x: 4, y: 4), to: nil), modifierFlags: [], timestamp: ProcessInfo.processInfo.systemUptime, windowNumber: r.window?.windowNumber ?? 0, context: nil, eventNumber: 0, clickCount: 0, pressure: 0) else { log += "NO ROW \(name)\n"; return 0.02 }; if gone { r.mouseExited(with: e) } else { r.mouseEntered(with: e) }; return 0.2
    case "ties":     // what the copies in the page follow, and what they show
      if let g = editor.engine, let p = editor.canvas.page { g.sync { func go(_ n: Node) { if n.p.type == "INSTANCE" { log += "   \(n.p.name ?? ""): \(g.scene.component(of: n).map(g.scene.title) ?? "none") \(Int(n.p.size?.width ?? 0))x\(Int(n.p.size?.height ?? 0)) follows \(g.scene.variantLinks(n).map(\.name)) \(g.scene.turned([n]).isEmpty ? "" : "not in the file")\n" }; n.children.forEach(go) }; go(p) } }; return 0.02
    case "varfield":     // varfield Blur = key : "=" typed in that field. shift : a click with Shift held. drop : Delete while a variable has it
      let q = rest.components(separatedBy: " = "); func all(_ v: NSView) -> [NSView] { [v] + v.subviews.flatMap(all) }
      guard q.count == 2, let c = SideWindow.current?.contentView, let f = all(c).compactMap({ $0 as? Field }).first(where: { ($0.toolTip ?? "").components(separatedBy: "\n")[0] == q[0] }) else { log += "NO FIELD \(rest)\n"; return 0.02 }
      switch q[1] {
      case "key": if let t = all(f).compactMap({ $0 as? NSTextField }).first(where: \.isEditable) { f.window?.makeFirstResponder(t); (t.currentEditor() as? NSTextView)?.insertText("=", replacementRange: NSRange(location: 0, length: (t.stringValue as NSString).length)) }
      case "shift": if let e = NSEvent.mouseEvent(with: .leftMouseDown, location: f.convert(NSPoint(x: 20, y: f.bounds.midY), to: nil), modifierFlags: .shift, timestamp: ProcessInfo.processInfo.systemUptime, windowNumber: f.window?.windowNumber ?? 0, context: nil, eventNumber: 0, clickCount: 1, pressure: 1) { all(f).compactMap { $0 as? NSTextField }.first(where: \.isEditable)?.mouseDown(with: e) }
      case "drop": f.variable?.drop()
      default: log += "   \(q[0]): shows \(f.value), follows \(f.variable?.name ?? "nothing"), can follow \(f.variable != nil)\n" }; return 0.6
    case "menustep":     // menustep down : an arrow key in the open list
      if let m = menu(), let e = NSEvent.keyEvent(with: .keyDown, location: .zero, modifierFlags: [], timestamp: ProcessInfo.processInfo.systemUptime, windowNumber: m.window?.windowNumber ?? 0, context: nil, characters: rest == "up" ? "\u{F700}" : "\u{F701}", charactersIgnoringModifiers: rest == "up" ? "\u{F700}" : "\u{F701}", isARepeat: false, keyCode: rest == "up" ? 126 : 125) { m.keyDown(with: e); log += "   lit: \(m.hot.map { m.entries[$0].title } ?? "none")\n" }; return 0.4
    case "worksave": editor.safety.changed(editor); return 0.6     // the copy of unsaved work is written now, whatever is being tried
    case "workmark":     // workmark a : what would come back after a crash
      do {
        guard let s = editor.browser.session, let l = try? FileManager.default.contentsOfDirectory(at: SavedWork.folder, includingPropertiesForKeys: nil).filter({ $0.pathExtension == "work" }), l.count == 1 else { log += "NO SINGLE COPY\n"; return 0.02 }
        let real = SavedWork.folder, dir = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString); try FileManager.default.createDirectory(at: dir, withIntermediateDirectories: true); defer { SavedWork.folder = real; try? FileManager.default.removeItem(at: dir) }
        try FileManager.default.copyItem(at: l[0], to: dir.appendingPathComponent(l[0].lastPathComponent)); SavedWork.folder = dir; let a = try Archive(s.url)
        guard let f = SavedWork.find(s.url, a).first, let c = try a.view("canvas.fig") else { log += "NOTHING TO BRING BACK\n"; return 0.02 }
        let q = try Scene(FigDocument(canvas: c)); try q.restore(f, a); log += "work \(rest): \(q.fingerprint(written: true))\n"
      } catch { log += "work \(rest): \(error)\n" }; return 0.02
    case "filemark": log += "file \(rest): \(fingerprint()), undo \(editor.undo.canUndo ? editor.undo.undoMenuItemTitle : "none"), trying \(editor.hands.isTrying || editor.trial != nil)\n"; return 0.02
    default:     // fx : the effects of the selected layers
      for n in editor.canvas.selection { log += "   \(n.p.name ?? "") blend \(n.p.blend ?? 0) effects: " + (n.p.effects ?? []).map { e in "\(EffectChange.names[e.type] ?? "?") \(Blend.name(e.blend)) x \(e.offset.x) y \(e.offset.y) blur \(e.radius) spread \(e.spread)" + (e.extra.map { " size \($0.grain.x) x \($0.grain.y)" } ?? "") + ((e.vars ?? []).isEmpty ? "" : " follows \(e.vars!.map(\.0))") }.joined(separator: "; ") + "\n" }; return 0.02 }
  }
}
