import AppKit
import FigCodec

/// Test commands for long replacements. Their names start with "ed".
extension Driver {
  func longWork(_ w: [String]) -> Bool {
    guard w[0] == "edreplace", let r = editor.replacing else { return false }
    // edreplace done | stop | leave : replaces everything beside the window and watches how long the window waits meanwhile
    Replacing.always = true; defer { Replacing.always = false }; let was = editor.revision, t = CACurrentMediaTime(); r.replaceAll(); guard editor.replacement != nil else { log += "   replaced without going beside\n"; return true }
    var worst = 0.0, turns = 0
    while editor.replacement != nil, CACurrentMediaTime() - t < 40 { let a = CACurrentMediaTime(); turns += 1
      editor.engine?.sync {}; editor.canvas.origin.x += (turns % 2 == 0 ? 6 : -6) / editor.canvas.zoom; editor.canvas.needsDisplay = true; editor.canvas.displayIfNeeded()
      if editor.replacement != nil { worst = max(worst, CACurrentMediaTime() - a) }
      if turns == 5, let n = editor.canvas.page?.children.first { let at = editor.revision; editor.act { g in (try g.scene.change([(n, [.rename("Changed meanwhile")])]), nil) }; log += editor.revision == at ? "   another change is refused\n" : "   FAILED: another change went in\n" }
      if turns == 40 { if w[1] == "stop" { editor.replacement?.stop() } else if w[1] == "leave" { editor.replacement?.leave() } }
      RunLoop.main.run(until: Date().addingTimeInterval(0.004)) }
    log += String(format: "   beside: %.0f ms, %d turns, the window waited %.0f ms at most, %@\n", (CACurrentMediaTime() - t) * 1000, turns, worst * 1000, editor.revision == was ? "nothing changed" : "\(r.last?.layers ?? 0) layers changed")
    return true }
}
