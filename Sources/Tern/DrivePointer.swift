import AppKit
import FigCodec

extension Driver {
  /// Test words for the pointer over a prototype, in the window or in the small one, with the events the window would send. nil for a line it does not know.
  func pointing(_ words: [String]) -> Double? {
    var w = words; let pause = w.last.flatMap { $0.hasPrefix("+") ? Double($0.dropFirst()) : nil } ?? 0.35; if w.last?.hasPrefix("+") == true { w.removeLast() }     // +0.1 : how long to wait before it tells
    guard w[0] == "pt", w.count > 1 else { return nil }; guard let p = editor.browser.player ?? editor.browser.preview?.player, let g = editor.engine else { log += "   not playing\n"; return 0.1 }; let v = p.touch
    /// A layer on the screen or open over it, by the names that lead there.
    func place(_ s: String) -> CGPoint? { let l = s.split(separator: "/").map { $0.replacingOccurrences(of: "_", with: " ") }
      let n = g.sync { () -> Node? in var hit: Node?; p.now.stage.each { if $0.p.name == l[0] { hit = $0 }; return true }; for k in l.dropFirst() { hit = hit?.children.first { $0.p.name == k } }; return hit }
      return n.map { let f = p.now.canvas.screen($0.pageFrame); return CGPoint(x: f.midX, y: f.midY) } }
    func send(_ t: NSEvent.EventType, _ q: CGPoint) { Self.pen = q; guard let e = NSEvent.mouseEvent(with: t, location: v.convert(q, to: nil), modifierFlags: [], timestamp: ProcessInfo.processInfo.systemUptime, windowNumber: editor.window.windowNumber, context: nil, eventNumber: 0, clickCount: 1, pressure: 1) else { return }
      switch t { case .leftMouseDown: v.mouseDown(with: e); case .leftMouseUp: v.mouseUp(with: e); case .leftMouseDragged: v.mouseDragged(with: e); default: v.mouseMoved(with: e) } }
    let to = w.count > 2 ? place(w[2]) : nil; if w.count == 3, to == nil { log += "   NOT FOUND \(w[2])\n"; return 0.1 }
    func way(_ t: NSEvent.EventType, _ b: CGPoint) { let a = Self.pen; for i in 1...5 { let k = CGFloat(i) / 5; send(t, CGPoint(x: a.x + (b.x - a.x) * k, y: a.y + (b.y - a.y) * k)) } }
    switch w[1] {
    case "move": way(.mouseMoved, to ?? Self.pen)                                     // pt move Hover_go : the pointer goes there, in steps
    case "by": if w.count > 3, let x = Double(w[2]), let y = Double(w[3]) { let b = CGPoint(x: Self.pen.x + x, y: Self.pen.y + y); way(w.count > 4 ? .leftMouseDragged : .mouseMoved, b) }     // pt by 10 0 [held]
    case "down": if let to { way(.mouseMoved, to) }; send(.leftMouseDown, Self.pen)
    case "drag": if let to { way(.leftMouseDragged, to) }                             // pt drag Menu/Item : with the button held
    case "up": send(.leftMouseUp, Self.pen)
    case "click": if let to { way(.mouseMoved, to) }; send(.leftMouseDown, Self.pen); send(.leftMouseUp, Self.pen)
    case "off": way(.mouseMoved, CGPoint(x: 4, y: v.bounds.height - 4))
    case "tell": break
    default: log += "   ?? pt \(w[1])\n" }
    let said = w.dropFirst().joined(separator: " "); DispatchQueue.main.asyncAfter(deadline: .now() + pause) { [weak self] in guard let self else { return }; let s = p.now!; let t = g.sync { () -> String in let st = s.stage
        func words(_ n: String) -> String { var out = "-"; st.each { if $0.p.name == n { out = $0.p.text ?? "-" }; return true }; return out }
        return "\(g.scene.title(st.index))" + (st.over.isEmpty ? "" : " under " + st.over.map { o in let f = o.node.pageFrame; return "\(g.scene.title(o.index)) \(Int(f.minX)),\(Int(f.minY)) \(Int(f.width))x\(Int(f.height))\(o.veil == nil ? "" : " veil")\(o.closes ? " closes" : "")" }.joined(separator: " and ")) + ", states \(st.turned.map { "\($0.p.name ?? "") \(st.state($0).map(g.scene.title) ?? "")" }.sorted()), at \(Int(s.canvas.origin.y.rounded())), counts \(words("Count")) \(words("Outside count"))" }
      self.log += "   \(said): \(t)\n" }
    return pause + 0.05 }
  private static var pen = CGPoint.zero
}
