import AppKit
import FigCodec

/// Test commands for Sketch files.
extension Driver {
  func sketchLine(_ w: [String], _ line: String) -> Bool {
    let b = editor.top.browser; func file() -> URL? { line.firstIndex(of: "/").map { URL(fileURLWithPath: String(line[$0...])) } }
    switch w[0] {
    case "opensketch": if let u = file() { editor.open(u) }       // opensketch /file : as chosen in Open
    case "sketches":      // how far the files on their way are, what was said last, and the design in front
      let s = b.session; log += "on their way: \(SketchOpening.line.count), waiting view \(b.shell.subviews.contains { $0 is Waiting } ? "shown" : "away"), said: \(SketchOpening.said)\n"
      log += "   tabs \(b.sessions.map(\.title)) in front \(s?.title ?? "none") draft \(s?.draft == true) unsaved \(b.editor.unsaved) losing \(s.map(b.losing) == true) pages \(s?.pages ?? []) asked \(Driver.asked) drafts \(((try? FileManager.default.contentsOfDirectory(atPath: Drafts.folder.path)) ?? []).filter { !$0.hasPrefix(".") }.count) waiting \(Drafts.waiting.count)\n"
    case "postesc":       // Esc the way the system hands it over, past everything that listens
      if let e = NSEvent.keyEvent(with: .keyDown, location: .zero, modifierFlags: [], timestamp: ProcessInfo.processInfo.systemUptime, windowNumber: b.editor.window.windowNumber, context: nil, characters: "\u{1b}", charactersIgnoringModifiers: "\u{1b}", isARepeat: false, keyCode: 53) { NSApp.postEvent(e, atStart: false) }
    case "stopsketch": SketchOpening.line.first?.stop()
    case "closesketch": if let s = b.session, let i = b.sessions.firstIndex(where: { $0 === s }) { log += "closed: \(b.close(i))\n" }
    case "keepsketch":    // put away for next time and closed, as Keep for Next Time does
      if let s = b.session, let i = b.sessions.firstIndex(where: { $0 === s }) { log += "kept: \(b.editor.safety.keep(s))"; s.unsaved = false; b.editor.unsaved = false; log += " closed: \(b.close(i))\n" }
    case "opendraft": if let u = Drafts.waiting.first { editor.open(u) }       // the newest design that was never saved, as from the start page
    default: return false }
    return true }
}
