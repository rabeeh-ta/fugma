import AppKit
import FigCodec

extension Driver {
  /// Test commands for what a prototype offers and for a pointer that does less than a hand does.
  func fixPlay(_ w: [String]) -> Double? {
    let b = editor.browser; func at(_ i: Int) -> CGPoint { b.player!.now.canvas.screen(CGRect(x: Double(w[i])!, y: Double(w[i + 1])!, width: 0, height: 0)).origin }
    switch w[0] {
    case "playtap" where b.player != nil: let p = at(1); b.player!.down(p); b.player!.up(p)             // playtap x y: a click without a move before it
    case "playpull" where b.player != nil: b.player!.down(at(1)); b.player!.drag(at(3)); b.player!.up(at(3))   // playpull x y x y: pressed here, let go there
    case "playleave": b.player?.leave()
    case "playagain": b.player?.restart()
    case "playbegun": if let p = b.player { log += "   on #\(p.now.stage.index), at \(p.now.canvas.origin), zoom \(p.now.canvas.zoom), size \(p.now.stage.size), leads on \(b.editor.engine!.sync { b.editor.engine!.scene.leadsOn(p.now.stage.index) })\n" }
    case "playlinks": // playlinks page seconds [from]: for every screen, live click links that are offered, and how many of them a click can reach
      guard let g = editor.engine, let page = Int(w[1]), let most = Double(w[2]) else { break }; let end = Date().addingTimeInterval(most); var all = 0, got = 0, dead = 0, n = 0
      let l = g.sync { g.scene.screens(g.scene.pages[page]) }, from = w.count > 3 ? Int(w[3])! : 0
      for (k, i) in l.enumerated() where k >= from { guard Date() < end else { log += "   stopped before number \(k) of \(l.count)\n"; break }; n += 1
        autoreleasepool { g.sync { guard let st = try? Stage(g.scene, screen: i, ground: g.scene.pages[page]) else { log += "   #\(i) can't be played\n"; return }; var a = 0, r = 0, x = 0
          func goes(_ n: Node) -> Bool { st.links(n).contains { $0.event == .click && $0.actions.contains { if case .go = $0.kind { return true }; return false } } }
          st.each { n in if st.lost(n) != nil { x += 1 }; guard goes(n) else { return n.p.type != "BOOLEAN_OPERATION" }; a += 1; let f = n.pageFrame.intersection(st.area(n)); var hit = false
            if !f.isNull { for s in 0..<49 where !hit { let p = CGPoint(x: f.minX + f.width * (CGFloat(s % 7) + 0.5) / 7, y: f.minY + f.height * (CGFloat(s / 7) + 0.5) / 7)
              if let q = st.ways(p).first(where: { $0.contains { st.links($0).contains { $0.event == .click } } }), let u = q.first(where: { st.links($0).contains { $0.event == .click } }) { hit = u === n } } }
            if hit { r += 1 } else { log += "   #\(i): #\(n.index) \(n.p.type ?? "") can't be reached, \(f)\n" }; return true }
          all += a; got += r; dead += x; log += "   screen #\(i) live \(a) reached \(r) dead \(x)\n" } } }
      log += "   page \(page): \(n) screens, \(all) live links, \(got) can be reached, \(dead) dead\n"
    default: return connecting(w) ?? proto(w) }
    return 0.3 }
}
